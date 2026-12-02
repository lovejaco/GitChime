import Foundation

public enum PendingActionKind: Sendable {
    case markRead(GitHubNotification)
    case markDone(GitHubNotification)
    case ignore(GitHubNotification)
    case bulkRead(repoFullName: String, notifications: [GitHubNotification])
    case bulkDone(repoFullName: String, notifications: [GitHubNotification])

    public var affectedIDs: Set<String> {
        switch self {
        case .markRead(let notification),
             .markDone(let notification),
             .ignore(let notification):
            return [notification.id]
        case .bulkRead(_, let notifications),
             .bulkDone(_, let notifications):
            return Set(notifications.map(\.id))
        }
    }

    public var message: String {
        switch self {
        case .markRead:
            return "읽음으로 표시함"
        case .markDone:
            return "완료 처리함"
        case .ignore:
            return "스레드 무시 및 완료 처리함"
        case .bulkRead(let repo, let items):
            return "\(repo) \(items.count)건 읽음 처리함"
        case .bulkDone(let repo, let items):
            return "\(repo) \(items.count)건 완료 처리함"
        }
    }
}

public struct PendingAction: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let affectedIDs: Set<String>
    public let message: String
    public let createdAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        affectedIDs: Set<String>,
        message: String,
        createdAt: Date,
        expiresAt: Date
    ) {
        self.id = id
        self.affectedIDs = affectedIDs
        self.message = message
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }
}

@MainActor
public final class UndoActionQueue: ObservableObject {
    private struct Entry {
        let action: PendingAction
        var task: Task<Void, Never>?
        let commit: @MainActor () async throws -> Void
        let onFailure: @MainActor (Error) -> Void
    }

    @Published public private(set) var pendingActions: [PendingAction] = []
    @Published public private(set) var suppressedIDs: Set<String> = []

    public let delay: Duration

    private var entries: [UUID: Entry] = [:]
    private var inFlightIDs: Set<String> = []

    public var latestPendingAction: PendingAction? {
        pendingActions.last
    }

    public init(delay: Duration = .seconds(3)) {
        self.delay = delay
    }

    @discardableResult
    public func enqueue(
        kind: PendingActionKind,
        onCommit: @escaping @MainActor () async throws -> Void,
        onFailure: @escaping @MainActor (Error) -> Void
    ) -> UUID {
        let id = UUID()
        let now = Date()
        let delaySeconds = Self.durationToTimeInterval(delay)
        let action = PendingAction(
            id: id,
            affectedIDs: kind.affectedIDs,
            message: kind.message,
            createdAt: now,
            expiresAt: now.addingTimeInterval(delaySeconds)
        )

        var entry = Entry(
            action: action,
            task: nil,
            commit: onCommit,
            onFailure: onFailure
        )

        entries[id] = entry
        pendingActions.append(action)
        recomputeSuppressedIDs()

        let task = Task { [weak self] in
            do {
                try await Task.sleep(for: self?.delay ?? .seconds(3))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.commitEntry(id: id)
        }
        entry.task = task
        entries[id] = entry

        return id
    }

    @discardableResult
    public func undo(id: UUID) -> Bool {
        guard let entry = entries.removeValue(forKey: id) else {
            return false
        }
        entry.task?.cancel()
        pendingActions.removeAll { $0.id == id }
        recomputeSuppressedIDs()
        return true
    }

    @discardableResult
    public func undoLatest() -> Bool {
        guard let latest = pendingActions.last else {
            return false
        }
        return undo(id: latest.id)
    }

    public func flushAllImmediately() async {
        let snapshot = pendingActions.compactMap { action -> (UUID, Entry)? in
            guard let entry = entries.removeValue(forKey: action.id) else {
                return nil
            }
            entry.task?.cancel()
            return (action.id, entry)
        }
        pendingActions.removeAll()

        for (_, entry) in snapshot {
            inFlightIDs.formUnion(entry.action.affectedIDs)
        }
        recomputeSuppressedIDs()

        for (_, entry) in snapshot {
            do {
                try await entry.commit()
            } catch {
                entry.onFailure(error)
            }
            inFlightIDs.subtract(entry.action.affectedIDs)
            recomputeSuppressedIDs()
        }
    }

    private func commitEntry(id: UUID) async {
        guard let entry = entries.removeValue(forKey: id) else {
            return
        }
        pendingActions.removeAll { $0.id == id }
        inFlightIDs.formUnion(entry.action.affectedIDs)
        recomputeSuppressedIDs()

        do {
            try await entry.commit()
        } catch {
            entry.onFailure(error)
        }

        inFlightIDs.subtract(entry.action.affectedIDs)
        recomputeSuppressedIDs()
    }

    private func recomputeSuppressedIDs() {
        var next = inFlightIDs
        for action in pendingActions {
            next.formUnion(action.affectedIDs)
        }
        suppressedIDs = next
    }

    private static func durationToTimeInterval(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}

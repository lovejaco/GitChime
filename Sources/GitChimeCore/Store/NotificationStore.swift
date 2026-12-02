import AppKit
import Combine
import Foundation

@MainActor
public final class NotificationStore: ObservableObject {
    @Published public private(set) var notifications: [GitHubNotification] = []
    @Published public var settings: AppSettings {
        didSet {
            settingsStore.save(settings)
            if settings.pollingInterval != oldValue.pollingInterval || settings.isPaused != oldValue.isPaused {
                reschedulePollingLoop()
            }
            if settings.systemNotificationsEnabled && !oldValue.systemNotificationsEnabled && hasToken {
                Task {
                    await systemNotifications.requestAuthorizationIfNeeded()
                }
            }
        }
    }
    @Published public var selectedTab: NotificationFilterTab = .all
    @Published public private(set) var collapsedRepositories: Set<String> = []
    @Published public private(set) var hasToken: Bool = false
    @Published public private(set) var username: String?
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var isValidatingToken: Bool = false
    @Published public private(set) var lastSyncedAt: Date?
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var isAuthError: Bool = false
    @Published public private(set) var serverPollInterval: Int?

    public let undoQueue: UndoActionQueue

    private let apiClient: any GitHubAPIClientProtocol
    private let tokenStore: any TokenStoreProtocol
    private let settingsStore: any SettingsStoreProtocol
    private let systemNotifications: any SystemNotificationServiceProtocol
    private let openURL: @MainActor (URL) -> Void

    private var token: String?
    private var lastModifiedHeader: String?
    private var hasCompletedInitialFetch = false
    private var knownUpdatedAtByID: [String: Date] = [:]
    private var pollingTask: Task<Void, Never>?
    private var undoCancellable: AnyCancellable?

    public init(
        apiClient: any GitHubAPIClientProtocol = GitHubAPIClient(),
        tokenStore: any TokenStoreProtocol = KeychainTokenStore(),
        settingsStore: any SettingsStoreProtocol = UserDefaultsSettingsStore(),
        systemNotifications: (any SystemNotificationServiceProtocol)? = nil,
        undoQueue: UndoActionQueue? = nil,
        openURL: (@MainActor (URL) -> Void)? = nil
    ) {
        let resolvedSystemNotifications = systemNotifications ?? SystemNotificationService()
        let resolvedUndoQueue = undoQueue ?? UndoActionQueue()
        let resolvedOpenURL = openURL ?? { url in
            NSWorkspace.shared.open(url)
        }

        self.apiClient = apiClient
        self.tokenStore = tokenStore
        self.settingsStore = settingsStore
        self.systemNotifications = resolvedSystemNotifications
        self.undoQueue = resolvedUndoQueue
        self.openURL = resolvedOpenURL
        self.settings = settingsStore.load()

        if let storedToken = try? tokenStore.loadToken(), !storedToken.isEmpty {
            self.token = storedToken
            self.hasToken = true
        }

        self.undoCancellable = resolvedUndoQueue.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }

        resolvedSystemNotifications.setOpenHandler { [weak self] url, threadID in
            self?.handleSystemNotificationOpen(url: url, threadID: threadID)
        }
    }

    deinit {
        pollingTask?.cancel()
    }

    // MARK: - Computed State

    public var pendingToast: PendingAction? {
        undoQueue.latestPendingAction
    }

    public var effectivePollIntervalSeconds: Int {
        max(settings.pollingInterval.rawValue, serverPollInterval ?? 60)
    }

    public var visibleNotifications: [GitHubNotification] {
        let hidden = Set(settings.hiddenRepositories)
        let suppressed = undoQueue.suppressedIDs
        return notifications.filter { notification in
            notification.unread
            && !hidden.contains(notification.repository.fullName)
            && !suppressed.contains(notification.id)
        }
    }

    public var unreadCount: Int {
        visibleNotifications.count
    }

    public var directAttentionCount: Int {
        visibleNotifications.filter { $0.notificationReason.isDirectAttention }.count
    }

    public var filteredNotifications: [GitHubNotification] {
        switch selectedTab {
        case .all:
            return visibleNotifications
        case .mentionsAndReviews:
            return visibleNotifications.filter { $0.notificationReason.isDirectAttention }
        }
    }

    public var repositoryGroups: [RepositoryGroup] {
        let grouped = Dictionary(grouping: filteredNotifications) { $0.repository.fullName }
        return grouped.compactMap { fullName, items in
            let sortedItems = items.sorted { $0.updatedAt > $1.updatedAt }
            guard let first = sortedItems.first else { return nil }
            return RepositoryGroup(
                id: fullName,
                repositoryFullName: fullName,
                repositoryHtmlUrl: first.repository.htmlUrl,
                isPrivate: first.repository.isPrivate,
                notifications: sortedItems,
                latestUpdatedAt: first.updatedAt
            )
        }
        .sorted { $0.latestUpdatedAt > $1.latestUpdatedAt }
    }

    // MARK: - Lifecycle & Polling

    public func start() {
        guard hasToken else { return }
        if settings.systemNotificationsEnabled {
            Task {
                await systemNotifications.requestAuthorizationIfNeeded()
            }
        }
        if !settings.isPaused {
            Task {
                await refreshNow(forceFullFetch: false)
            }
        }
        reschedulePollingLoop()
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    public func handleWakeOrReconnect() {
        guard hasToken, !settings.isPaused else { return }
        Task {
            await refreshNow(forceFullFetch: false)
        }
    }

    public func refreshNow(forceFullFetch: Bool = true) async {
        guard let token, !token.isEmpty else { return }
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await apiClient.fetchNotifications(
                token: token,
                ifModifiedSince: forceFullFetch ? nil : lastModifiedHeader
            )

            switch result {
            case .notModified(let lastModified, let pollInterval):
                if let lastModified {
                    self.lastModifiedHeader = lastModified
                }
                if let pollInterval, pollInterval > 0 {
                    self.serverPollInterval = pollInterval
                }
                self.lastSyncedAt = Date()
                self.errorMessage = nil
                self.isAuthError = false

            case .modified(let fetched, let lastModified, let pollInterval):
                if let lastModified {
                    self.lastModifiedHeader = lastModified
                }
                if let pollInterval, pollInterval > 0 {
                    self.serverPollInterval = pollInterval
                }

                let unreadFetched = fetched.filter(\.unread)
                let newItemsForBanner = computeNewBannerItems(from: unreadFetched)

                self.notifications = unreadFetched
                self.knownUpdatedAtByID = Dictionary(
                    uniqueKeysWithValues: unreadFetched.map { ($0.id, $0.updatedAt) }
                )
                self.hasCompletedInitialFetch = true
                self.lastSyncedAt = Date()
                self.errorMessage = nil
                self.isAuthError = false

                if !newItemsForBanner.isEmpty && settings.systemNotificationsEnabled {
                    await systemNotifications.deliverNewNotifications(newItemsForBanner)
                }
            }
        } catch let error as GitHubAPIError {
            self.errorMessage = error.localizedDescription
            switch error {
            case .unauthorized, .missingNotificationsScope:
                self.isAuthError = true
            default:
                self.isAuthError = false
            }
        } catch {
            self.errorMessage = error.localizedDescription
            self.isAuthError = false
        }
    }

    public func togglePause() {
        settings.isPaused.toggle()
        if !settings.isPaused && hasToken {
            Task {
                await refreshNow(forceFullFetch: false)
            }
        }
    }

    // MARK: - Authentication

    @discardableResult
    public func saveToken(_ rawToken: String) async -> Bool {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "토큰을 입력해 주세요."
            return false
        }

        isValidatingToken = true
        errorMessage = nil
        defer { isValidatingToken = false }

        do {
            let validation = try await apiClient.validateToken(trimmed)
            try tokenStore.saveToken(trimmed)
            self.token = trimmed
            self.hasToken = true
            self.username = validation.username
            self.isAuthError = false
            self.lastModifiedHeader = nil
            self.hasCompletedInitialFetch = false
            self.knownUpdatedAtByID = [:]

            if settings.systemNotificationsEnabled {
                await systemNotifications.requestAuthorizationIfNeeded()
            }

            await refreshNow(forceFullFetch: true)
            reschedulePollingLoop()
            return true
        } catch {
            self.errorMessage = error.localizedDescription
            return false
        }
    }

    public func signOut() {
        stop()
        try? tokenStore.deleteToken()
        token = nil
        hasToken = false
        username = nil
        notifications = []
        lastModifiedHeader = nil
        lastSyncedAt = nil
        hasCompletedInitialFetch = false
        knownUpdatedAtByID = [:]
        errorMessage = nil
        isAuthError = false
        serverPollInterval = nil
    }

    // MARK: - Notification Actions

    public func openNotification(_ notification: GitHubNotification) {
        let url = NotificationURLResolver.resolveURL(for: notification)
        openURL(url)
        markAsRead(notification)
    }

    public func openRepository(_ htmlUrlString: String) {
        if let url = URL(string: htmlUrlString) {
            openURL(url)
        }
    }

    public func markAsRead(_ notification: GitHubNotification) {
        guard let token else { return }
        undoQueue.enqueue(
            kind: .markRead(notification),
            onCommit: { [weak self] in
                try await self?.apiClient.markThreadAsRead(token: token, threadID: notification.id)
                self?.removeNotificationsLocally(ids: [notification.id])
            },
            onFailure: { [weak self] error in
                self?.errorMessage = error.localizedDescription
            }
        )
    }

    public func markAsDone(_ notification: GitHubNotification) {
        guard let token else { return }
        undoQueue.enqueue(
            kind: .markDone(notification),
            onCommit: { [weak self] in
                try await self?.apiClient.markThreadAsDone(token: token, threadID: notification.id)
                self?.removeNotificationsLocally(ids: [notification.id])
            },
            onFailure: { [weak self] error in
                self?.errorMessage = error.localizedDescription
            }
        )
    }

    public func ignore(_ notification: GitHubNotification) {
        guard let token else { return }
        undoQueue.enqueue(
            kind: .ignore(notification),
            onCommit: { [weak self] in
                try await self?.apiClient.ignoreThread(token: token, threadID: notification.id)
                self?.removeNotificationsLocally(ids: [notification.id])
            },
            onFailure: { [weak self] error in
                self?.errorMessage = error.localizedDescription
            }
        )
    }

    public func markRepositoryAsRead(_ group: RepositoryGroup) {
        guard let token, !group.notifications.isEmpty else { return }
        let items = group.notifications
        let ids = Set(items.map(\.id))
        undoQueue.enqueue(
            kind: .bulkRead(repoFullName: group.repositoryFullName, notifications: items),
            onCommit: { [weak self] in
                guard let self else { return }
                for item in items {
                    try await self.apiClient.markThreadAsRead(token: token, threadID: item.id)
                }
                self.removeNotificationsLocally(ids: ids)
            },
            onFailure: { [weak self] error in
                self?.errorMessage = error.localizedDescription
            }
        )
    }

    public func markRepositoryAsDone(_ group: RepositoryGroup) {
        guard let token, !group.notifications.isEmpty else { return }
        let items = group.notifications
        let ids = Set(items.map(\.id))
        undoQueue.enqueue(
            kind: .bulkDone(repoFullName: group.repositoryFullName, notifications: items),
            onCommit: { [weak self] in
                guard let self else { return }
                for item in items {
                    try await self.apiClient.markThreadAsDone(token: token, threadID: item.id)
                }
                self.removeNotificationsLocally(ids: ids)
            },
            onFailure: { [weak self] error in
                self?.errorMessage = error.localizedDescription
            }
        )
    }

    public func hideRepository(_ fullName: String) {
        guard !settings.hiddenRepositories.contains(fullName) else { return }
        settings.hiddenRepositories.append(fullName)
        settings.hiddenRepositories.sort()
    }

    public func unhideRepository(_ fullName: String) {
        settings.hiddenRepositories.removeAll { $0 == fullName }
    }

    public func toggleCollapseRepository(_ fullName: String) {
        if collapsedRepositories.contains(fullName) {
            collapsedRepositories.remove(fullName)
        } else {
            collapsedRepositories.insert(fullName)
        }
    }

    public func undoLatest() {
        undoQueue.undoLatest()
    }

    public func flushPendingActions() async {
        await undoQueue.flushAllImmediately()
    }

    // MARK: - Private Helpers

    private func handleSystemNotificationOpen(url: URL, threadID: String?) {
        openURL(url)
        if let threadID,
           let target = notifications.first(where: { $0.id == threadID }) {
            markAsRead(target)
        }
    }

    private func removeNotificationsLocally(ids: Set<String>) {
        notifications.removeAll { ids.contains($0.id) }
    }

    private func computeNewBannerItems(from unreadFetched: [GitHubNotification]) -> [GitHubNotification] {
        guard hasCompletedInitialFetch else {
            return []
        }

        let hidden = Set(settings.hiddenRepositories)
        let suppressed = undoQueue.suppressedIDs

        return unreadFetched.filter { item in
            guard !hidden.contains(item.repository.fullName),
                  !suppressed.contains(item.id) else {
                return false
            }
            guard let previousDate = knownUpdatedAtByID[item.id] else {
                return true
            }
            return item.updatedAt > previousDate
        }
    }

    private func reschedulePollingLoop() {
        pollingTask?.cancel()
        pollingTask = nil

        guard hasToken, !settings.isPaused else { return }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = self?.effectivePollIntervalSeconds ?? 60
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await self?.refreshNow(forceFullFetch: false)
            }
        }
    }
}

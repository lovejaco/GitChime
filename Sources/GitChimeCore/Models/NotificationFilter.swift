import Foundation

// MARK: - Subject Filter Category

public enum NotificationSubjectFilter: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case pullRequest = "pull_request"
    case issue = "issue"
    case release = "release"
    case discussion = "discussion"
    case commit = "commit"
    case other = "other"

    public static let repositoryFilterCases: [NotificationSubjectFilter] = [
        .pullRequest,
        .issue,
        .release,
        .discussion
    ]

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .pullRequest: return "PR"
        case .issue: return "Issue"
        case .release: return "Release"
        case .discussion: return "Discussion"
        case .commit: return "Commit"
        case .other: return "기타"
        }
    }

    public var symbolName: String {
        switch self {
        case .pullRequest: return "arrow.triangle.pull"
        case .issue: return "exclamationmark.circle"
        case .release: return "tag"
        case .discussion: return "bubble.left.and.bubble.right"
        case .commit: return "point.topleft.down.curvedto.point.bottomright.up"
        case .other: return "bell"
        }
    }

    /// Maps both current raw values and retired legacy raw values (`ci`, `security`, `invitation` -> `.other`).
    public init?(legacyOrCurrentRawValue rawValue: String) {
        if let current = Self(rawValue: rawValue) {
            self = current
            return
        }
        switch rawValue {
        case "ci", "security", "invitation":
            self = .other
        default:
            return nil
        }
    }
}

public extension SubjectKind {
    var filterCategory: NotificationSubjectFilter {
        switch self {
        case .pullRequest: return .pullRequest
        case .issue: return .issue
        case .release: return .release
        case .discussion: return .discussion
        case .commit: return .commit
        case .checkSuite, .repositoryVulnerabilityAlert, .repositoryInvitation, .other:
            return .other
        }
    }
}

// MARK: - Per-Repository Persistent Filter Rule

/// Persistent per-repository filter rule stored in `AppSettings`.
/// Key existence in `AppSettings.repositoryFilters` represents repository registration
/// (used by whitelist mode), independent of whether `allowedSubjectFilters` restricts types
/// or allows all types (`nil`).
public struct RepositoryFilterRule: Equatable, Codable, Hashable, Sendable {
    /// Allowed notification subject types for this repository.
    /// `nil` means all subject types are allowed while keeping the repository registered.
    public var allowedSubjectFilters: Set<NotificationSubjectFilter>?

    /// Optional preserved casing for display when registered manually before notifications arrive.
    public var displayName: String?

    public init(
        allowedSubjectFilters: Set<NotificationSubjectFilter>? = nil,
        displayName: String? = nil
    ) {
        self.allowedSubjectFilters = Self.normalizeFilters(allowedSubjectFilters)
        self.displayName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey {
        case allowedSubjectFilters
        case displayName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        if let rawValues = try container.decodeIfPresent([String].self, forKey: .allowedSubjectFilters) {
            let mapped = Set(rawValues.compactMap(NotificationSubjectFilter.init(legacyOrCurrentRawValue:)))
            self.allowedSubjectFilters = Self.normalizeFilters(mapped)
        } else {
            self.allowedSubjectFilters = nil
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let allowedSubjectFilters = Self.normalizeFilters(self.allowedSubjectFilters) {
            let ordered = NotificationSubjectFilter.repositoryFilterCases
                .filter { allowedSubjectFilters.contains($0) }
                .map(\.rawValue)
            try container.encode(ordered, forKey: .allowedSubjectFilters)
        }
        if let displayName, !displayName.isEmpty {
            try container.encode(displayName, forKey: .displayName)
        }
    }

    private static func normalizeFilters(
        _ filters: Set<NotificationSubjectFilter>?
    ) -> Set<NotificationSubjectFilter>? {
        guard let filters else { return nil }
        let supported = Set(NotificationSubjectFilter.repositoryFilterCases)
        let filtered = filters.intersection(supported)
        // Empty set or full supported set both normalize to `nil` (allow all types) so memory and persisted states match.
        if filtered.isEmpty || filtered == supported {
            return nil
        }
        return filtered
    }

    public var isDefault: Bool {
        allowedSubjectFilters == nil
    }

    public func matches(_ notification: GitHubNotification) -> Bool {
        guard let allowedSubjectFilters else { return true }
        return allowedSubjectFilters.contains(notification.subjectKind.filterCategory)
    }

    public func allows(_ filter: NotificationSubjectFilter) -> Bool {
        guard let allowedSubjectFilters else { return true }
        return allowedSubjectFilters.contains(filter)
    }

    /// Normalizes rule contents while preserving repository registration.
    public func normalized() -> RepositoryFilterRule {
        RepositoryFilterRule(
            allowedSubjectFilters: Self.normalizeFilters(allowedSubjectFilters),
            displayName: displayName
        )
    }

    /// Ordered allowed filters following `NotificationSubjectFilter.repositoryFilterCases`.
    public var orderedAllowedFilters: [NotificationSubjectFilter] {
        guard let allowedSubjectFilters else { return NotificationSubjectFilter.repositoryFilterCases }
        return NotificationSubjectFilter.repositoryFilterCases.filter { allowedSubjectFilters.contains($0) }
    }

    public var summaryLabel: String {
        guard allowedSubjectFilters != nil else { return "모든 타입" }
        let ordered = orderedAllowedFilters
        if ordered.count <= 2 {
            return ordered.map(\.label).joined(separator: " · ")
        }
        let head = ordered.prefix(2).map(\.label).joined(separator: " · ")
        return "\(head) +\(ordered.count - 2)"
    }
}

// MARK: - Active View Filter Criteria & Counts

public struct NotificationFilterCriteria: Equatable, Hashable, Sendable {
    public var tab: NotificationFilterTab
    public var subjectFilter: NotificationSubjectFilter?

    public init(
        tab: NotificationFilterTab = .all,
        subjectFilter: NotificationSubjectFilter? = nil
    ) {
        self.tab = tab
        self.subjectFilter = subjectFilter
    }

    public var isDefault: Bool {
        tab == .all && subjectFilter == nil
    }

    public func matchesTab(_ notification: GitHubNotification) -> Bool {
        switch tab {
        case .all:
            return true
        case .mentionsAndReviews:
            return notification.notificationReason.isDirectAttention
        }
    }

    public func matches(_ notification: GitHubNotification) -> Bool {
        guard matchesTab(notification) else { return false }
        if let subjectFilter {
            return notification.subjectKind.filterCategory == subjectFilter
        }
        return true
    }
}

public struct SubjectFilterCount: Identifiable, Equatable, Hashable, Sendable {
    public let filter: NotificationSubjectFilter
    public let count: Int

    public var id: NotificationSubjectFilter { filter }

    public init(filter: NotificationSubjectFilter, count: Int) {
        self.filter = filter
        self.count = count
    }
}

// MARK: - Stateless Filter Evaluation Engine

public enum NotificationFilterEngine {
    public static func normalizedRepositoryKey(_ fullName: String) -> String {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func visibleNotifications(
        from notifications: [GitHubNotification],
        settings: AppSettings,
        suppressedIDs: Set<String>,
        includeMutedRepositories: Bool = false
    ) -> [GitHubNotification] {
        let muted = includeMutedRepositories
            ? Set<String>()
            : Set(settings.hiddenRepositories.map(normalizedRepositoryKey))
        let normalizedFilters = normalizedRepositoryFilterMap(from: settings.repositoryFilters)

        return notifications.filter { notification in
            isVisible(
                notification,
                mutedRepositoryKeys: muted,
                repositoryFilters: normalizedFilters,
                onlyShowFilteredRepositories: settings.onlyShowFilteredRepositories,
                suppressedIDs: suppressedIDs
            )
        }
    }

    public static func filter(
        _ notifications: [GitHubNotification],
        criteria: NotificationFilterCriteria
    ) -> [GitHubNotification] {
        notifications.filter { criteria.matches($0) }
    }

    public static func subjectFilterCounts(
        in notifications: [GitHubNotification],
        selectedFilter: NotificationSubjectFilter? = nil
    ) -> [SubjectFilterCount] {
        var countsByFilter: [NotificationSubjectFilter: Int] = [:]
        for notification in notifications {
            let category = notification.subjectKind.filterCategory
            countsByFilter[category, default: 0] += 1
        }

        return NotificationSubjectFilter.allCases.compactMap { filter in
            let count = countsByFilter[filter] ?? 0
            guard count > 0 || filter == selectedFilter else { return nil }
            return SubjectFilterCount(filter: filter, count: count)
        }
    }

    public static func normalizedRepositoryFilterMap(
        from raw: [String: RepositoryFilterRule]
    ) -> [String: RepositoryFilterRule] {
        var result: [String: RepositoryFilterRule] = [:]
        for (repoKey, rule) in raw {
            let key = normalizedRepositoryKey(repoKey)
            guard !key.isEmpty else { continue }
            var normalizedRule = rule.normalized()
            if normalizedRule.displayName == nil || normalizedRule.displayName?.isEmpty == true {
                normalizedRule.displayName = repoKey.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            result[key] = normalizedRule
        }
        return result
    }

    private static func isVisible(
        _ notification: GitHubNotification,
        mutedRepositoryKeys: Set<String>,
        repositoryFilters: [String: RepositoryFilterRule],
        onlyShowFilteredRepositories: Bool,
        suppressedIDs: Set<String>
    ) -> Bool {
        guard notification.unread else { return false }
        let repoKey = normalizedRepositoryKey(notification.repository.fullName)
        guard !mutedRepositoryKeys.contains(repoKey),
              !suppressedIDs.contains(notification.id) else {
            return false
        }
        if let rule = repositoryFilters[repoKey] {
            return rule.matches(notification)
        }
        if onlyShowFilteredRepositories && !repositoryFilters.isEmpty {
            return false
        }
        return true
    }
}

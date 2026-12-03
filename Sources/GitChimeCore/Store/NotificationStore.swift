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
    @Published public var selectedSubjectFilter: NotificationSubjectFilter? = nil
    @Published public private(set) var collapsedRepositories: Set<String> = []
    @Published public private(set) var hasToken: Bool = false
    @Published public private(set) var username: String?
    @Published public private(set) var hasRepoScope: Bool?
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

    private struct ResolvedCommentCacheKey: Hashable {
        let notificationID: String
        let updatedAt: Date
    }

    private var token: String?
    private var tokenGeneration: UInt64 = 0
    private var lastModifiedHeader: String?
    private var hasCompletedInitialFetch = false
    private var knownUpdatedAtByID: [String: Date] = [:]
    private var resolvedCommentURLCache: [ResolvedCommentCacheKey: URL] = [:]
    private var attemptedCommentLookupKeys: Set<ResolvedCommentCacheKey> = []
    private var pollingTask: Task<Void, Never>?
    private var tokenMetadataTask: Task<Void, Never>?
    private var commentPrefetchTask: Task<Void, Never>?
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
        self.collapsedRepositories = Set(
            self.settings.hiddenRepositories.map(NotificationFilterEngine.normalizedRepositoryKey)
        )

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
        tokenMetadataTask?.cancel()
        commentPrefetchTask?.cancel()
    }

    // MARK: - Computed State

    public var pendingToast: PendingAction? {
        undoQueue.latestPendingAction
    }

    public var effectivePollIntervalSeconds: Int {
        max(settings.pollingInterval.rawValue, serverPollInterval ?? 60)
    }

    public var currentFilterCriteria: NotificationFilterCriteria {
        NotificationFilterCriteria(
            tab: selectedTab,
            subjectFilter: selectedSubjectFilter
        )
    }

    /// Active (non-muted) unread notifications used for badge counts and banner alerts.
    public var visibleNotifications: [GitHubNotification] {
        NotificationFilterEngine.visibleNotifications(
            from: notifications,
            settings: settings,
            suppressedIDs: undoQueue.suppressedIDs,
            includeMutedRepositories: false
        )
    }

    /// All displayable unread notifications including muted repositories (kept visible inline so users can unmute).
    public var displayableNotifications: [GitHubNotification] {
        NotificationFilterEngine.visibleNotifications(
            from: notifications,
            settings: settings,
            suppressedIDs: undoQueue.suppressedIDs,
            includeMutedRepositories: true
        )
    }

    public var unreadCount: Int {
        visibleNotifications.count
    }

    public var directAttentionCount: Int {
        visibleNotifications.filter { $0.notificationReason.isDirectAttention }.count
    }

    public var tabFilteredNotifications: [GitHubNotification] {
        NotificationFilterEngine.filter(
            visibleNotifications,
            criteria: NotificationFilterCriteria(tab: selectedTab, subjectFilter: nil)
        )
    }

    public var subjectFilterCounts: [SubjectFilterCount] {
        NotificationFilterEngine.subjectFilterCounts(
            in: tabFilteredNotifications,
            selectedFilter: selectedSubjectFilter
        )
    }

    public var filteredNotifications: [GitHubNotification] {
        // When a specific type chip is selected, filter only active (non-muted) notifications
        // so displayed items match the chip counts (M2). On the default All chip, muted repos
        // stay visible at the bottom so users can unmute inline.
        let source = (selectedSubjectFilter == nil) ? displayableNotifications : visibleNotifications
        return NotificationFilterEngine.filter(
            source,
            criteria: currentFilterCriteria
        )
    }

    public var hiddenByRepositoryFiltersCount: Int {
        let suppressed = undoQueue.suppressedIDs
        let totalUnread = notifications.filter { $0.unread && !suppressed.contains($0.id) }.count
        return max(0, totalUnread - displayableNotifications.count)
    }

    public var sortedRepositoryFilterEntries: [(key: String, repository: String, rule: RepositoryFilterRule)] {
        let liveNamesByKey = Dictionary(
            notifications.map {
                (
                    NotificationFilterEngine.normalizedRepositoryKey($0.repository.fullName),
                    $0.repository.fullName
                )
            },
            uniquingKeysWith: { first, _ in first }
        )

        return NotificationFilterEngine.normalizedRepositoryFilterMap(from: settings.repositoryFilters)
            .map { key, rule in
                let display = liveNamesByKey[key] ?? rule.displayName ?? key
                return (key: key, repository: display, rule: rule)
            }
            .sorted { $0.key < $1.key }
    }

    public var knownRepositories: [String] {
        var displayByKey: [String: String] = [:]
        for repo in settings.hiddenRepositories {
            let key = NotificationFilterEngine.normalizedRepositoryKey(repo)
            if !key.isEmpty { displayByKey[key] = repo }
        }
        for (rawKey, rule) in settings.repositoryFilters {
            let key = NotificationFilterEngine.normalizedRepositoryKey(rawKey)
            if !key.isEmpty {
                displayByKey[key] = rule.displayName ?? rawKey
            }
        }
        // Live notification repository names take precedence for canonical casing.
        for notification in notifications {
            let name = notification.repository.fullName
            let key = NotificationFilterEngine.normalizedRepositoryKey(name)
            if !key.isEmpty { displayByKey[key] = name }
        }
        return displayByKey
            .sorted { $0.key < $1.key }
            .map(\.value)
    }

    public var filterableCandidateRepositories: [String] {
        let configuredKeys = Set(sortedRepositoryFilterEntries.map(\.key))
        return knownRepositories.filter {
            !configuredKeys.contains(NotificationFilterEngine.normalizedRepositoryKey($0))
        }
    }

    public var repositoryGroups: [RepositoryGroup] {
        let mutedKeys = Set(settings.hiddenRepositories.map(NotificationFilterEngine.normalizedRepositoryKey))
        let grouped = Dictionary(grouping: filteredNotifications) {
            NotificationFilterEngine.normalizedRepositoryKey($0.repository.fullName)
        }
        return grouped.compactMap { repoKey, items in
            let sortedItems = items.sorted { $0.updatedAt > $1.updatedAt }
            guard let first = sortedItems.first else { return nil }
            return RepositoryGroup(
                id: repoKey,
                repositoryFullName: first.repository.fullName,
                repositoryHtmlUrl: first.repository.htmlUrl,
                isPrivate: first.repository.isPrivate,
                isMuted: mutedKeys.contains(repoKey),
                notifications: sortedItems,
                latestUpdatedAt: first.updatedAt
            )
        }
        .sorted { lhs, rhs in
            if lhs.isMuted != rhs.isMuted {
                return !lhs.isMuted
            }
            if lhs.latestUpdatedAt != rhs.latestUpdatedAt {
                return lhs.latestUpdatedAt > rhs.latestUpdatedAt
            }
            return lhs.id < rhs.id
        }
    }

    // MARK: - Lifecycle & Polling

    public func start() {
        guard hasToken else { return }
        if username == nil && hasRepoScope == nil {
            refreshTokenMetadataIfNeeded()
        }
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
        tokenMetadataTask?.cancel()
        tokenMetadataTask = nil
        commentPrefetchTask?.cancel()
        commentPrefetchTask = nil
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

                pruneCommentCache(keeping: unreadFetched)
                scheduleCommentURLPrefetch(for: unreadFetched)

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
            self.tokenMetadataTask?.cancel()
            self.tokenMetadataTask = nil
            self.commentPrefetchTask?.cancel()
            self.commentPrefetchTask = nil
            self.tokenGeneration &+= 1
            self.token = trimmed
            self.hasToken = true
            self.username = validation.username
            self.hasRepoScope = validation.hasRepoScope
            self.isAuthError = false
            self.lastModifiedHeader = nil
            self.hasCompletedInitialFetch = false
            self.knownUpdatedAtByID = [:]
            self.resolvedCommentURLCache = [:]
            self.attemptedCommentLookupKeys = []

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
        tokenGeneration &+= 1
        token = nil
        hasToken = false
        username = nil
        hasRepoScope = nil
        notifications = []
        lastModifiedHeader = nil
        lastSyncedAt = nil
        hasCompletedInitialFetch = false
        knownUpdatedAtByID = [:]
        resolvedCommentURLCache = [:]
        attemptedCommentLookupKeys = []
        errorMessage = nil
        isAuthError = false
        serverPollInterval = nil
    }

    // MARK: - Notification Actions

    public func resolvedURL(for notification: GitHubNotification) -> URL {
        let key = ResolvedCommentCacheKey(
            notificationID: notification.id,
            updatedAt: notification.updatedAt
        )
        return resolvedCommentURLCache[key] ?? NotificationURLResolver.resolveURL(for: notification)
    }

    public func openNotification(_ notification: GitHubNotification) {
        let url = resolvedURL(for: notification)
        openURL(url)
        if settings.markAsReadOnOpen {
            markAsRead(notification)
        }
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

    public func isRepositoryMuted(_ fullName: String) -> Bool {
        let key = NotificationFilterEngine.normalizedRepositoryKey(fullName)
        return settings.hiddenRepositories.contains {
            NotificationFilterEngine.normalizedRepositoryKey($0) == key
        }
    }

    public func toggleMuteRepository(_ fullName: String) {
        if isRepositoryMuted(fullName) {
            unhideRepository(fullName)
        } else {
            hideRepository(fullName)
        }
    }

    public func hideRepository(_ fullName: String) {
        let key = NotificationFilterEngine.normalizedRepositoryKey(fullName)
        guard !isRepositoryMuted(fullName) else { return }
        settings.hiddenRepositories.append(fullName.trimmingCharacters(in: .whitespacesAndNewlines))
        settings.hiddenRepositories.sort()
        collapsedRepositories.insert(key)
    }

    public func unhideRepository(_ fullName: String) {
        let key = NotificationFilterEngine.normalizedRepositoryKey(fullName)
        settings.hiddenRepositories.removeAll {
            NotificationFilterEngine.normalizedRepositoryKey($0) == key
        }
        collapsedRepositories.remove(key)
    }

    /// Sets allowed subject types for a repository.
    /// Keeps the repository registered even when all types are allowed (`filters == nil`),
    /// so whitelist mode never silently drops a repository whose types are broadened (H1).
    public func setAllowedSubjectFilters(
        _ filters: Set<NotificationSubjectFilter>?,
        for repositoryFullName: String
    ) {
        let trimmed = repositoryFullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = NotificationFilterEngine.normalizedRepositoryKey(trimmed)
        guard !key.isEmpty else { return }

        let existingDisplay = settings.repositoryFilters[key]?.displayName
        let canonicalDisplay = canonicalRepositoryDisplayName(for: key) ?? existingDisplay ?? trimmed
        let rule = RepositoryFilterRule(
            allowedSubjectFilters: filters,
            displayName: canonicalDisplay
        ).normalized()

        settings.repositoryFilters[key] = rule
    }

    public func toggleAllowedSubjectFilter(
        _ filter: NotificationSubjectFilter,
        for repositoryFullName: String
    ) {
        let supported = Set(NotificationSubjectFilter.repositoryFilterCases)
        guard supported.contains(filter) else { return }

        var current = settings.filterRule(for: repositoryFullName)?.allowedSubjectFilters
            ?? supported

        if current.contains(filter) {
            current.remove(filter)
        } else {
            current.insert(filter)
        }

        // Empty or full selection both normalize to allow-all (`nil`) while keeping registration intact.
        if current.isEmpty || current == supported {
            setAllowedSubjectFilters(nil, for: repositoryFullName)
        } else {
            setAllowedSubjectFilters(current, for: repositoryFullName)
        }
    }

    public func resetRepositoryFilter(for repositoryFullName: String) {
        let key = NotificationFilterEngine.normalizedRepositoryKey(repositoryFullName)
        settings.repositoryFilters.removeValue(forKey: key)
        disableWhitelistModeIfNoFiltersRemain()
    }

    public func isRepositoryFilterRegistered(_ repositoryFullName: String) -> Bool {
        let key = NotificationFilterEngine.normalizedRepositoryKey(repositoryFullName)
        return settings.repositoryFilters[key] != nil
    }

    private func canonicalRepositoryDisplayName(for normalizedKey: String) -> String? {
        notifications.first {
            NotificationFilterEngine.normalizedRepositoryKey($0.repository.fullName) == normalizedKey
        }?.repository.fullName
    }

    private func disableWhitelistModeIfNoFiltersRemain() {
        if sortedRepositoryFilterEntries.isEmpty && settings.onlyShowFilteredRepositories {
            settings.onlyShowFilteredRepositories = false
        }
    }

    public func clearActiveFilters() {
        selectedTab = .all
        selectedSubjectFilter = nil
    }

    public func resetPopoverSize() {
        settings.customPopoverWidth = nil
        settings.customPopoverHeight = nil
    }

    public func toggleCollapseRepository(_ idOrFullName: String) {
        let key = NotificationFilterEngine.normalizedRepositoryKey(idOrFullName)
        if collapsedRepositories.contains(key) {
            collapsedRepositories.remove(key)
        } else {
            collapsedRepositories.insert(key)
        }
    }

    public func undoLatest() {
        undoQueue.undoLatest()
    }

    public func flushPendingActions() async {
        await undoQueue.flushAllImmediately()
    }

    public func waitForCommentPrefetch() async {
        await commentPrefetchTask?.value
    }

    // MARK: - Private Helpers

    private func refreshTokenMetadataIfNeeded() {
        guard let currentToken = token, !currentToken.isEmpty else { return }
        let generation = tokenGeneration
        tokenMetadataTask?.cancel()
        tokenMetadataTask = Task { [weak self] in
            guard let self else { return }
            guard let validation = try? await self.apiClient.validateToken(currentToken) else {
                return
            }
            guard !Task.isCancelled, self.tokenGeneration == generation else { return }
            self.username = validation.username
            self.hasRepoScope = validation.hasRepoScope
        }
    }

    private func pruneCommentCache(keeping notifications: [GitHubNotification]) {
        let activeKeys = Set(
            notifications.map {
                ResolvedCommentCacheKey(notificationID: $0.id, updatedAt: $0.updatedAt)
            }
        )
        resolvedCommentURLCache = resolvedCommentURLCache.filter { activeKeys.contains($0.key) }
        attemptedCommentLookupKeys = attemptedCommentLookupKeys.intersection(activeKeys)
    }

    private func scheduleCommentURLPrefetch(for notifications: [GitHubNotification]) {
        guard let currentToken = token, !currentToken.isEmpty else { return }
        let generation = tokenGeneration
        let previousPrefetch = commentPrefetchTask
        let metadataTask = tokenMetadataTask

        commentPrefetchTask = Task { [weak self] in
            await metadataTask?.value
            await previousPrefetch?.value
            guard let self, !Task.isCancelled, self.tokenGeneration == generation else { return }

            let canAccessPrivateRepos = self.hasRepoScope != false
            var pending: [(key: ResolvedCommentCacheKey, request: CommentLookupRequest)] = []

            for notification in notifications {
                let key = ResolvedCommentCacheKey(
                    notificationID: notification.id,
                    updatedAt: notification.updatedAt
                )
                guard !self.attemptedCommentLookupKeys.contains(key),
                      let request = NotificationURLResolver.commentLookupRequest(for: notification) else {
                    continue
                }
                if request.isPrivateRepository && !canAccessPrivateRepos {
                    continue
                }
                pending.append((key: key, request: request))
            }

            guard !pending.isEmpty else { return }

            let resolvedByID = await self.apiClient.resolveCommentURLs(
                token: currentToken,
                requests: pending.map(\.request),
                username: self.username
            )
            guard !Task.isCancelled, self.tokenGeneration == generation else { return }

            for item in pending {
                self.attemptedCommentLookupKeys.insert(item.key)
                if let url = resolvedByID[item.request.notificationID] {
                    self.resolvedCommentURLCache[item.key] = url
                }
            }
        }
    }

    private func handleSystemNotificationOpen(url: URL, threadID: String?) {
        if let threadID,
           let target = notifications.first(where: { $0.id == threadID }) {
            openURL(resolvedURL(for: target))
            if settings.markAsReadOnOpen {
                markAsRead(target)
            }
            return
        }
        openURL(url)
    }

    private func removeNotificationsLocally(ids: Set<String>) {
        notifications.removeAll { ids.contains($0.id) }
    }

    private func computeNewBannerItems(from unreadFetched: [GitHubNotification]) -> [GitHubNotification] {
        guard hasCompletedInitialFetch else {
            return []
        }

        let visibleCandidates = NotificationFilterEngine.visibleNotifications(
            from: unreadFetched,
            settings: settings,
            suppressedIDs: undoQueue.suppressedIDs
        )

        return visibleCandidates.filter { item in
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

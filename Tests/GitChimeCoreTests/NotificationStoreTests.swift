import Foundation
import XCTest
@testable import GitChimeCore

private final class InMemoryTokenStore: TokenStoreProtocol, @unchecked Sendable {
    var token: String?
    init(token: String? = nil) { self.token = token }
    func loadToken() throws -> String? { token }
    func saveToken(_ token: String) throws { self.token = token }
    func deleteToken() throws { self.token = nil }
}

private final class InMemorySettingsStore: SettingsStoreProtocol, @unchecked Sendable {
    var settings: AppSettings
    init(settings: AppSettings = AppSettings()) { self.settings = settings }
    func load() -> AppSettings { settings }
    func save(_ settings: AppSettings) { self.settings = settings }
}

@MainActor
private final class MockSystemNotificationService: SystemNotificationServiceProtocol {
    var deliveredBatches: [[GitHubNotification]] = []
    var requestedAuthCount = 0
    private var openHandler: (@MainActor @Sendable (URL, String?) -> Void)?

    func requestAuthorizationIfNeeded() async {
        requestedAuthCount += 1
    }

    func deliverNewNotifications(_ notifications: [GitHubNotification]) async {
        deliveredBatches.append(notifications)
    }

    func setOpenHandler(_ handler: @escaping @MainActor @Sendable (URL, String?) -> Void) {
        openHandler = handler
    }
}

private final class MockGitHubAPIClient: GitHubAPIClientProtocol, @unchecked Sendable {
    var validationResult = TokenValidationResult(username: "octocat", scopes: ["notifications"])
    var fetchResults: [NotificationsFetchResult] = []
    var readThreadIDs: [String] = []
    var doneThreadIDs: [String] = []
    var ignoredThreadIDs: [String] = []
    var commentLookupResponses: [String: URL] = [:]
    var commentLookupBatches: [[CommentLookupRequest]] = []

    func validateToken(_ token: String) async throws -> TokenValidationResult {
        validationResult
    }

    func fetchNotifications(token: String, ifModifiedSince: String?) async throws -> NotificationsFetchResult {
        if fetchResults.isEmpty {
            return .notModified(lastModified: ifModifiedSince, pollInterval: 60)
        }
        return fetchResults.removeFirst()
    }

    func markThreadAsRead(token: String, threadID: String) async throws {
        readThreadIDs.append(threadID)
    }

    func markThreadAsDone(token: String, threadID: String) async throws {
        doneThreadIDs.append(threadID)
    }

    func ignoreThread(token: String, threadID: String) async throws {
        ignoredThreadIDs.append(threadID)
    }

    func resolveCommentURLs(
        token: String,
        requests: [CommentLookupRequest],
        username: String?
    ) async -> [String: URL] {
        commentLookupBatches.append(requests)
        return commentLookupResponses
    }
}

@MainActor
final class NotificationStoreTests: XCTestCase {
    func testRepositoryGroupingSortingAndFilterTabs() async {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let n1 = TestFixtures.makeNotification(
            id: "1",
            reason: "subscribed",
            updatedAt: now.addingTimeInterval(-300),
            repoFullName: "org/alpha"
        )
        let n2 = TestFixtures.makeNotification(
            id: "2",
            reason: "review_requested",
            updatedAt: now,
            repoFullName: "org/beta"
        )
        let n3 = TestFixtures.makeNotification(
            id: "3",
            reason: "mention",
            updatedAt: now.addingTimeInterval(-100),
            repoFullName: "org/alpha"
        )

        let api = MockGitHubAPIClient()
        api.fetchResults = [
            .modified(notifications: [n1, n2, n3], lastModified: "etag-1", pollInterval: 120)
        ]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        await store.refreshNow(forceFullFetch: true)

        XCTAssertEqual(store.unreadCount, 3)
        XCTAssertEqual(store.directAttentionCount, 2)
        XCTAssertEqual(store.repositoryGroups.map(\.repositoryFullName), ["org/beta", "org/alpha"])
        XCTAssertEqual(store.repositoryGroups[1].notifications.map(\.id), ["3", "1"])

        store.selectedTab = .mentionsAndReviews
        XCTAssertEqual(store.filteredNotifications.map(\.id), ["2", "3"])
        XCTAssertEqual(store.repositoryGroups.count, 2)
    }

    func testHideAndUnhideRepository() async {
        let n1 = TestFixtures.makeNotification(id: "1", repoFullName: "org/noisy")
        let n2 = TestFixtures.makeNotification(id: "2", repoFullName: "org/important")

        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [n1, n2], lastModified: nil, pollInterval: 60)]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        await store.refreshNow(forceFullFetch: true)
        XCTAssertEqual(store.unreadCount, 2)

        store.hideRepository("org/noisy")
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(store.subjectFilterCounts.reduce(0) { $0 + $1.count }, store.unreadCount)
        XCTAssertEqual(store.repositoryGroups.map(\.repositoryFullName), ["org/important", "org/noisy"])
        XCTAssertEqual(store.repositoryGroups.map(\.isMuted), [false, true])
        XCTAssertTrue(store.collapsedRepositories.contains("org/noisy"))

        store.toggleMuteRepository("org/noisy")
        XCTAssertEqual(store.unreadCount, 2)
        XCTAssertEqual(store.subjectFilterCounts.reduce(0) { $0 + $1.count }, store.unreadCount)
        XCTAssertEqual(store.repositoryGroups.map(\.isMuted), [false, false])
        XCTAssertFalse(store.collapsedRepositories.contains("org/noisy"))
    }

    func testOpenNotificationOpensURLAndSupportsUndoBeforeReadCommit() async throws {
        let item = TestFixtures.makeNotification(
            id: "77",
            subjectURL: "https://api.github.com/repos/octo/app/pulls/12",
            subjectType: "PullRequest",
            repoFullName: "octo/app",
            repoHtmlUrl: "https://github.com/octo/app"
        )

        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [item], lastModified: nil, pollInterval: 60)]
        var openedURLs: [URL] = []

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(70)),
            openURL: { url in openedURLs.append(url) }
        )

        await store.refreshNow(forceFullFetch: true)
        XCTAssertEqual(store.unreadCount, 1)

        store.openNotification(item)
        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://github.com/octo/app/pull/12"])
        XCTAssertEqual(store.unreadCount, 0)
        XCTAssertNotNil(store.pendingToast)

        store.undoLatest()
        XCTAssertEqual(store.unreadCount, 1)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(api.readThreadIDs.isEmpty)

        store.openNotification(item)
        try await Task.sleep(for: .milliseconds(140))
        XCTAssertEqual(api.readThreadIDs, ["77"])
        XCTAssertEqual(store.unreadCount, 0)
    }

    func testBannerNotificationSuppressedOnInitialFetchAndDeliveredForSubsequentNewNonHidden() async {
        let initial = TestFixtures.makeNotification(id: "1", repoFullName: "org/app")
        let newVisible = TestFixtures.makeNotification(id: "2", repoFullName: "org/app")
        let newHidden = TestFixtures.makeNotification(id: "3", repoFullName: "org/muted")

        let api = MockGitHubAPIClient()
        api.fetchResults = [
            .modified(notifications: [initial], lastModified: "t1", pollInterval: 60),
            .modified(notifications: [initial, newVisible, newHidden], lastModified: "t2", pollInterval: 180)
        ]

        let sysNotifications = MockSystemNotificationService()
        let settings = AppSettings(
            pollingInterval: .oneMinute,
            systemNotificationsEnabled: true,
            hiddenRepositories: ["org/muted"]
        )

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(settings: settings),
            systemNotifications: sysNotifications,
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        await store.refreshNow(forceFullFetch: false)
        XCTAssertTrue(sysNotifications.deliveredBatches.isEmpty)

        await store.refreshNow(forceFullFetch: false)
        XCTAssertEqual(sysNotifications.deliveredBatches.count, 1)
        XCTAssertEqual(sysNotifications.deliveredBatches[0].map(\.id), ["2"])
        XCTAssertEqual(store.effectivePollIntervalSeconds, 180)
    }

    func testSubjectFilterCountsAndFilteringAcrossTabs() async {
        let prReview = TestFixtures.makeNotification(
            id: "1",
            reason: "review_requested",
            subjectType: "PullRequest",
            repoFullName: "org/app"
        )
        let issueComment = TestFixtures.makeNotification(
            id: "2",
            reason: "comment",
            subjectType: "Issue",
            repoFullName: "org/app"
        )
        let ciFail = TestFixtures.makeNotification(
            id: "3",
            reason: "ci_activity",
            subjectType: "CheckSuite",
            repoFullName: "org/app"
        )

        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [prReview, issueComment, ciFail], lastModified: nil, pollInterval: 60)]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        await store.refreshNow(forceFullFetch: true)

        XCTAssertEqual(
            store.subjectFilterCounts,
            [
                SubjectFilterCount(filter: .pullRequest, count: 1),
                SubjectFilterCount(filter: .issue, count: 1),
                SubjectFilterCount(filter: .other, count: 1)
            ]
        )

        store.selectedSubjectFilter = .issue
        XCTAssertEqual(store.filteredNotifications.map(\.id), ["2"])

        store.selectedTab = .mentionsAndReviews
        XCTAssertTrue(store.filteredNotifications.isEmpty)
        // Selected chip remains visible with 0 count so user can see why the list is empty.
        XCTAssertEqual(
            store.subjectFilterCounts,
            [
                SubjectFilterCount(filter: .pullRequest, count: 1),
                SubjectFilterCount(filter: .issue, count: 0)
            ]
        )

        store.clearActiveFilters()
        XCTAssertEqual(store.selectedTab, .all)
        XCTAssertNil(store.selectedSubjectFilter)
        XCTAssertEqual(store.filteredNotifications.count, 3)
    }

    func testRepositoryFilterRuleAffectsVisibilityBannersAndToggleReset() async {
        let initialPR = TestFixtures.makeNotification(
            id: "1",
            subjectType: "PullRequest",
            repoFullName: "org/app"
        )
        let newPR = TestFixtures.makeNotification(
            id: "2",
            subjectType: "PullRequest",
            repoFullName: "org/app"
        )
        let newIssue = TestFixtures.makeNotification(
            id: "3",
            subjectType: "Issue",
            repoFullName: "org/app"
        )

        let api = MockGitHubAPIClient()
        api.fetchResults = [
            .modified(notifications: [initialPR], lastModified: "t1", pollInterval: 60),
            .modified(notifications: [initialPR, newPR, newIssue], lastModified: "t2", pollInterval: 60)
        ]

        let sysNotifications = MockSystemNotificationService()
        let settingsStore = InMemorySettingsStore()
        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: settingsStore,
            systemNotifications: sysNotifications,
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        store.setAllowedSubjectFilters([.pullRequest], for: "org/app")
        XCTAssertEqual(store.sortedRepositoryFilterEntries.map(\.repository), ["org/app"])

        await store.refreshNow(forceFullFetch: false)
        await store.refreshNow(forceFullFetch: false)

        // Issue notification is filtered out from both visible list and macOS banner delivery.
        XCTAssertEqual(store.unreadCount, 2)
        XCTAssertEqual(store.filteredNotifications.map(\.id), ["1", "2"])
        XCTAssertEqual(sysNotifications.deliveredBatches.count, 1)
        XCTAssertEqual(sysNotifications.deliveredBatches[0].map(\.id), ["2"])

        // Adding Issue via toggle exposes the previously filtered notification immediately.
        store.toggleAllowedSubjectFilter(.issue, for: "org/app")
        XCTAssertEqual(store.unreadCount, 3)

        // Unchecking the last remaining allowed filter keeps repository registered with allow-all (`isDefault == true`).
        store.setAllowedSubjectFilters([.pullRequest], for: "org/app")
        store.toggleAllowedSubjectFilter(.pullRequest, for: "org/app")
        XCTAssertTrue(store.settings.filterRule(for: "org/app")?.isDefault == true)
        XCTAssertTrue(store.isRepositoryFilterRegistered("org/app"))
        XCTAssertEqual(store.unreadCount, 3)

        // Explicit reset removes custom rule and registration.
        store.setAllowedSubjectFilters([.issue], for: "org/app")
        XCTAssertEqual(store.unreadCount, 1)
        store.resetRepositoryFilter(for: "org/app")
        XCTAssertNil(store.settings.filterRule(for: "org/app"))
        XCTAssertEqual(store.unreadCount, 3)
        XCTAssertTrue(store.sortedRepositoryFilterEntries.isEmpty)
    }

    func testKnownAndFilterableCandidateRepositories() async {
        let n1 = TestFixtures.makeNotification(id: "1", repoFullName: "org/beta")
        let n2 = TestFixtures.makeNotification(id: "2", repoFullName: "org/alpha")

        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [n1, n2], lastModified: nil, pollInterval: 60)]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(
                settings: AppSettings(hiddenRepositories: ["org/gamma"])
            ),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        await store.refreshNow(forceFullFetch: true)
        XCTAssertEqual(store.knownRepositories, ["org/alpha", "org/beta", "org/gamma"])
        XCTAssertEqual(store.filterableCandidateRepositories, ["org/alpha", "org/beta", "org/gamma"])

        store.setAllowedSubjectFilters([.pullRequest], for: "org/beta")
        XCTAssertEqual(store.filterableCandidateRepositories, ["org/alpha", "org/gamma"])
    }

    func testOnlyShowFilteredRepositoriesModeAndAutoResetWhenEmpty() async {
        let appPR = TestFixtures.makeNotification(id: "1", subjectType: "PullRequest", repoFullName: "org/app")
        let appIssue = TestFixtures.makeNotification(id: "2", subjectType: "Issue", repoFullName: "org/app")
        let otherPR = TestFixtures.makeNotification(id: "3", subjectType: "PullRequest", repoFullName: "org/other")

        let api = MockGitHubAPIClient()
        api.fetchResults = [
            .modified(notifications: [appPR, appIssue, otherPR], lastModified: "t1", pollInterval: 60),
            .modified(
                notifications: [
                    appPR,
                    appIssue,
                    otherPR,
                    TestFixtures.makeNotification(id: "4", subjectType: "PullRequest", repoFullName: "org/other"),
                    TestFixtures.makeNotification(id: "5", subjectType: "PullRequest", repoFullName: "org/app")
                ],
                lastModified: "t2",
                pollInterval: 60
            )
        ]

        let sysNotifications = MockSystemNotificationService()
        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: sysNotifications,
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        store.setAllowedSubjectFilters([.pullRequest], for: "org/app")
        await store.refreshNow(forceFullFetch: false)

        // Default OFF: shows org/app (PR only) + org/other (all).
        XCTAssertEqual(store.unreadCount, 2)
        XCTAssertEqual(Set(store.repositoryGroups.map(\.repositoryFullName)), ["org/app", "org/other"])

        // Turn ON whitelist mode: only registered repo org/app (PR) remains across list, counts, chips, and banners.
        store.settings.onlyShowFilteredRepositories = true
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(store.repositoryGroups.map(\.repositoryFullName), ["org/app"])
        XCTAssertEqual(store.subjectFilterCounts, [SubjectFilterCount(filter: .pullRequest, count: 1)])

        await store.refreshNow(forceFullFetch: false)
        XCTAssertEqual(sysNotifications.deliveredBatches.count, 1)
        XCTAssertEqual(sysNotifications.deliveredBatches[0].map(\.id), ["5"])

        // Removing the last registered repo automatically turns whitelist mode OFF so the list is never stranded empty.
        store.resetRepositoryFilter(for: "org/app")
        XCTAssertFalse(store.settings.onlyShowFilteredRepositories)
        XCTAssertEqual(store.unreadCount, 5)
    }

    func testWhitelistKeepsRepositoryWhenAllTypesAllowedOrLastTypeUnchecked() async {
        // H1 regression: enabling all 6 types or unchecking the last type must NOT drop registration in whitelist mode.
        let aPR = TestFixtures.makeNotification(id: "1", subjectType: "PullRequest", repoFullName: "org/a")
        let aIssue = TestFixtures.makeNotification(id: "2", subjectType: "Issue", repoFullName: "org/a")
        let bPR = TestFixtures.makeNotification(id: "3", subjectType: "PullRequest", repoFullName: "org/b")
        let newAPR = TestFixtures.makeNotification(id: "4", subjectType: "PullRequest", repoFullName: "org/a")

        let api = MockGitHubAPIClient()
        api.fetchResults = [
            .modified(notifications: [aPR, aIssue, bPR], lastModified: "t1", pollInterval: 60),
            .modified(notifications: [aPR, aIssue, bPR, newAPR], lastModified: "t2", pollInterval: 60)
        ]

        let sysNotifications = MockSystemNotificationService()
        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: sysNotifications,
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        let threeTypes = Set(NotificationSubjectFilter.repositoryFilterCases).subtracting([.discussion])
        store.setAllowedSubjectFilters(threeTypes, for: "org/a")
        store.setAllowedSubjectFilters([.pullRequest], for: "org/b")
        store.settings.onlyShowFilteredRepositories = true

        await store.refreshNow(forceFullFetch: false)
        XCTAssertEqual(store.unreadCount, 3)

        // Enabling the 4th supported type (all repository filter types allowed) keeps org/a registered and visible.
        store.toggleAllowedSubjectFilter(.discussion, for: "org/a")
        XCTAssertTrue(store.isRepositoryFilterRegistered("org/a"))
        XCTAssertTrue(store.settings.filterRule(for: "org/a")?.isDefault == true)
        XCTAssertEqual(store.unreadCount, 3)

        // New PR on org/a still triggers banner delivery.
        await store.refreshNow(forceFullFetch: false)
        XCTAssertEqual(sysNotifications.deliveredBatches.count, 1)
        XCTAssertEqual(sysNotifications.deliveredBatches[0].map(\.id), ["4"])

        // Unchecking the last remaining type on org/b resets org/b to allow-all while keeping registration.
        store.toggleAllowedSubjectFilter(.pullRequest, for: "org/b")
        XCTAssertTrue(store.isRepositoryFilterRegistered("org/b"))
        XCTAssertTrue(store.settings.onlyShowFilteredRepositories)
        XCTAssertEqual(store.unreadCount, 4)
    }

    func testCaseInsensitiveManualRepositoryRegistrationAndMutedChipConsistency() async {
        // M1 & M2 regression.
        let appPR = TestFixtures.makeNotification(id: "1", subjectType: "PullRequest", repoFullName: "org/app")
        let mutedIssue = TestFixtures.makeNotification(id: "2", subjectType: "Issue", repoFullName: "org/muted")

        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [appPR, mutedIssue], lastModified: nil, pollInterval: 60)]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        // Register with different casing before fetch.
        store.setAllowedSubjectFilters([.pullRequest], for: "Org/App")
        await store.refreshNow(forceFullFetch: true)

        XCTAssertEqual(store.knownRepositories, ["org/app", "org/muted"])
        XCTAssertEqual(store.sortedRepositoryFilterEntries.map(\.repository), ["org/app"])

        store.hideRepository("org/muted")
        // Selecting Issue chip excludes muted repo so displayed count matches chip count (0).
        store.selectedSubjectFilter = .issue
        XCTAssertTrue(store.filteredNotifications.isEmpty)
        XCTAssertEqual(
            store.subjectFilterCounts,
            [
                SubjectFilterCount(filter: .pullRequest, count: 1),
                SubjectFilterCount(filter: .issue, count: 0)
            ]
        )

        // Whitelist ON with mixed-case manual registration still matches org/app.
        store.selectedSubjectFilter = nil
        store.settings.onlyShowFilteredRepositories = true
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(store.hiddenByRepositoryFiltersCount, 1)
    }

    func testOpenNotificationSkipsAutoReadWhenMarkAsReadOnOpenIsDisabled() async throws {
        let item = TestFixtures.makeNotification(id: "42", repoFullName: "org/app")
        let api = MockGitHubAPIClient()
        api.fetchResults = [.modified(notifications: [item], lastModified: nil, pollInterval: 60)]

        var openedURLs: [URL] = []
        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(token: "pat"),
            settingsStore: InMemorySettingsStore(settings: AppSettings(markAsReadOnOpen: false)),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { openedURLs.append($0) }
        )

        await store.refreshNow(forceFullFetch: true)
        store.openNotification(item)

        XCTAssertEqual(openedURLs.count, 1)
        XCTAssertNil(store.pendingToast)
        XCTAssertEqual(store.unreadCount, 1)
        XCTAssertEqual(store.filteredNotifications.map(\.id), ["42"])

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(api.readThreadIDs.isEmpty)
        XCTAssertEqual(store.unreadCount, 1)
    }

    func testBackgroundCommentPrefetchCachesResolvedURLAndSkipsDuplicatePolling() async {
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_500)
        let prMention = TestFixtures.makeNotification(
            id: "pr-1134",
            reason: "mention",
            updatedAt: updatedAt,
            subjectURL: "https://api.github.com/repos/acme/client/pulls/1134",
            latestCommentURL: nil,
            subjectType: "PullRequest",
            repoFullName: "acme/client",
            repoHtmlUrl: "https://github.com/acme/client",
            isPrivate: true
        )
        let expectedURL = URL(string: "https://github.com/acme/client/pull/1134#discussion_r999")!

        let api = MockGitHubAPIClient()
        api.validationResult = TokenValidationResult(username: "lovejaco", scopes: ["notifications", "repo"])
        api.commentLookupResponses = ["pr-1134": expectedURL]
        api.fetchResults = [
            .modified(notifications: [prMention], lastModified: "t1", pollInterval: 60),
            .modified(notifications: [prMention], lastModified: "t2", pollInterval: 60)
        ]

        var openedURLs: [URL] = []
        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(),
            settingsStore: InMemorySettingsStore(settings: AppSettings(markAsReadOnOpen: false)),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { openedURLs.append($0) }
        )

        let saved = await store.saveToken("ghp_with_repo")
        XCTAssertTrue(saved)
        XCTAssertEqual(store.hasRepoScope, true)

        await store.waitForCommentPrefetch()
        XCTAssertEqual(api.commentLookupBatches.count, 1)
        XCTAssertEqual(api.commentLookupBatches[0].map(\.notificationID), ["pr-1134"])

        // Clicking opens cached comment URL immediately without extra API calls.
        store.openNotification(prMention)
        XCTAssertEqual(openedURLs, [expectedURL])

        // Re-polling with the same updatedAt does not re-query GraphQL.
        await store.refreshNow(forceFullFetch: true)
        await store.waitForCommentPrefetch()
        XCTAssertEqual(api.commentLookupBatches.count, 1)
    }

    func testPrivateRepoPrefetchSkippedWhenTokenLacksRepoScope() async {
        let privateMention = TestFixtures.makeNotification(
            id: "priv-1",
            reason: "mention",
            subjectURL: "https://api.github.com/repos/acme/private/pulls/10",
            latestCommentURL: nil,
            subjectType: "PullRequest",
            repoFullName: "acme/private",
            repoHtmlUrl: "https://github.com/acme/private",
            isPrivate: true
        )

        let api = MockGitHubAPIClient()
        api.validationResult = TokenValidationResult(username: "lovejaco", scopes: ["notifications"])
        api.fetchResults = [.modified(notifications: [privateMention], lastModified: "t1", pollInterval: 60)]

        let store = NotificationStore(
            apiClient: api,
            tokenStore: InMemoryTokenStore(),
            settingsStore: InMemorySettingsStore(),
            systemNotifications: MockSystemNotificationService(),
            undoQueue: UndoActionQueue(delay: .milliseconds(50)),
            openURL: { _ in }
        )

        let saved = await store.saveToken("ghp_notifications_only")
        XCTAssertTrue(saved)
        XCTAssertEqual(store.hasRepoScope, false)

        await store.waitForCommentPrefetch()
        XCTAssertTrue(api.commentLookupBatches.isEmpty)
    }
}

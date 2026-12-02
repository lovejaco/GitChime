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
        XCTAssertEqual(store.repositoryGroups.map(\.repositoryFullName), ["org/important"])

        store.unhideRepository("org/noisy")
        XCTAssertEqual(store.unreadCount, 2)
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
}

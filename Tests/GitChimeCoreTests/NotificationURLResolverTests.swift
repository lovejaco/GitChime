import XCTest
@testable import GitChimeCore

final class NotificationURLResolverTests: XCTestCase {
    func testPullRequestURLResolution() {
        let notification = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            subjectType: "PullRequest",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: notification).absoluteString,
            "https://github.com/apple/swift/pull/1234"
        )
    }

    func testIssueURLResolution() {
        let notification = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/apple/swift/issues/99",
            subjectType: "Issue",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: notification).absoluteString,
            "https://github.com/apple/swift/issues/99"
        )
    }

    func testCommitURLResolution() {
        let notification = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/octocat/repo/commits/deadbeef1234",
            subjectType: "Commit",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: notification).absoluteString,
            "https://github.com/octocat/repo/commit/deadbeef1234"
        )
    }

    func testDiscussionURLResolution() {
        let notification = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/octocat/repo/discussions/55",
            subjectType: "Discussion",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: notification).absoluteString,
            "https://github.com/octocat/repo/discussions/55"
        )
    }

    func testReleaseURLResolutionWithNumericIDAndTag() {
        let numericRelease = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/octocat/repo/releases/778899",
            subjectType: "Release",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: numericRelease).absoluteString,
            "https://github.com/octocat/repo/releases"
        )

        let taggedRelease = TestFixtures.makeNotification(
            subjectURL: "https://api.github.com/repos/octocat/repo/releases/tags/v1.2.0",
            subjectType: "Release",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: taggedRelease).absoluteString,
            "https://github.com/octocat/repo/releases/tag/v1.2.0"
        )
    }

    func testNilSubjectURLTypeSpecificFallbacks() {
        let checkSuite = TestFixtures.makeNotification(
            subjectURL: nil,
            subjectType: "CheckSuite",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: checkSuite).absoluteString,
            "https://github.com/octocat/repo/actions"
        )

        let vuln = TestFixtures.makeNotification(
            subjectURL: nil,
            subjectType: "RepositoryVulnerabilityAlert",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: vuln).absoluteString,
            "https://github.com/octocat/repo/security/dependabot"
        )

        let invite = TestFixtures.makeNotification(
            subjectURL: nil,
            subjectType: "RepositoryInvitation",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: invite).absoluteString,
            "https://github.com/octocat/repo/invitations"
        )
    }

    func testUnknownOrMalformedSubjectURLFallsBackToRepository() {
        let malformed = TestFixtures.makeNotification(
            subjectURL: "not a valid url",
            subjectType: "CustomType",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: malformed).absoluteString,
            "https://github.com/octocat/repo"
        )
    }
}

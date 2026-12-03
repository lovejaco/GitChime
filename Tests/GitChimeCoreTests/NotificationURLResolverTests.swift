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

    func testIssueAndPullRequestConversationCommentAnchor() {
        let issueMention = TestFixtures.makeNotification(
            reason: "mention",
            subjectURL: "https://api.github.com/repos/apple/swift/issues/99",
            latestCommentURL: "https://api.github.com/repos/apple/swift/issues/comments/123456789",
            subjectType: "Issue",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: issueMention).absoluteString,
            "https://github.com/apple/swift/issues/99#issuecomment-123456789"
        )

        let prConversationComment = TestFixtures.makeNotification(
            reason: "comment",
            subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            latestCommentURL: "https://api.github.com/repos/apple/swift/issues/comments/987654321",
            subjectType: "PullRequest",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: prConversationComment).absoluteString,
            "https://github.com/apple/swift/pull/1234#issuecomment-987654321"
        )
    }

    func testPullRequestReviewAndInlineCommentAnchors() {
        let inlineComment = TestFixtures.makeNotification(
            reason: "mention",
            subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            latestCommentURL: "https://api.github.com/repos/apple/swift/pulls/comments/555666",
            subjectType: "PullRequest",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: inlineComment).absoluteString,
            "https://github.com/apple/swift/pull/1234#discussion_r555666"
        )

        let reviewSubmission = TestFixtures.makeNotification(
            reason: "team_mention",
            subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            latestCommentURL: "https://api.github.com/repos/apple/swift/pulls/1234/reviews/777888",
            subjectType: "PullRequest",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: reviewSubmission).absoluteString,
            "https://github.com/apple/swift/pull/1234#pullrequestreview-777888"
        )
    }

    func testCommentAnchorSkippedForNonMentionOrCommentReasons() {
        for reason in ["review_requested", "assign", "author", "subscribed", "state_change"] {
            let notification = TestFixtures.makeNotification(
                reason: reason,
                subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
                latestCommentURL: "https://api.github.com/repos/apple/swift/issues/comments/987654321",
                subjectType: "PullRequest",
                repoFullName: "apple/swift",
                repoHtmlUrl: "https://github.com/apple/swift"
            )
            XCTAssertEqual(
                NotificationURLResolver.resolveURL(for: notification).absoluteString,
                "https://github.com/apple/swift/pull/1234",
                "Expected no comment anchor for reason=\(reason)"
            )
        }
    }

    func testCommitAndDiscussionCommentAnchors() {
        let commitComment = TestFixtures.makeNotification(
            reason: "comment",
            subjectURL: "https://api.github.com/repos/octocat/repo/commits/deadbeef1234",
            latestCommentURL: "https://api.github.com/repos/octocat/repo/comments/444333",
            subjectType: "Commit",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: commitComment).absoluteString,
            "https://github.com/octocat/repo/commit/deadbeef1234#commitcomment-444333"
        )

        let discussionComment = TestFixtures.makeNotification(
            reason: "mention",
            subjectURL: "https://api.github.com/repos/octocat/repo/discussions/55",
            latestCommentURL: "https://api.github.com/repos/octocat/repo/discussions/comments/222111",
            subjectType: "Discussion",
            repoFullName: "octocat/repo",
            repoHtmlUrl: "https://github.com/octocat/repo"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: discussionComment).absoluteString,
            "https://github.com/octocat/repo/discussions/55#discussioncomment-222111"
        )
    }

    func testCommentAnchorIgnoredWhenSameAsSubjectOrInvalidID() {
        let sameAsSubject = TestFixtures.makeNotification(
            reason: "mention",
            subjectURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            latestCommentURL: "https://api.github.com/repos/apple/swift/pulls/1234",
            subjectType: "PullRequest",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: sameAsSubject).absoluteString,
            "https://github.com/apple/swift/pull/1234"
        )

        let nonNumericID = TestFixtures.makeNotification(
            reason: "comment",
            subjectURL: "https://api.github.com/repos/apple/swift/issues/99",
            latestCommentURL: "https://api.github.com/repos/apple/swift/issues/comments/not-a-number",
            subjectType: "Issue",
            repoFullName: "apple/swift",
            repoHtmlUrl: "https://github.com/apple/swift"
        )
        XCTAssertEqual(
            NotificationURLResolver.resolveURL(for: nonNumericID).absoluteString,
            "https://github.com/apple/swift/issues/99"
        )
    }

    func testCommentLookupRequestExtractionForMissingOrStaleCommentURL() {
        let nullCommentPR = TestFixtures.makeNotification(
            id: "n-null",
            reason: "mention",
            subjectURL: "https://api.github.com/repos/acme/app/pulls/1134",
            latestCommentURL: nil,
            subjectType: "PullRequest",
            repoFullName: "acme/app",
            repoHtmlUrl: "https://github.com/acme/app",
            isPrivate: true
        )
        XCTAssertEqual(
            NotificationURLResolver.commentLookupRequest(for: nullCommentPR),
            CommentLookupRequest(
                notificationID: "n-null",
                owner: "acme",
                repo: "app",
                number: 1134,
                kind: .pullRequest,
                reason: .mention,
                isPrivateRepository: true
            )
        )

        let sameAsSubjectIssue = TestFixtures.makeNotification(
            id: "n-same",
            reason: "comment",
            subjectURL: "https://api.github.com/repos/acme/app/issues/4964",
            latestCommentURL: "https://api.github.com/repos/acme/app/issues/4964",
            subjectType: "Issue",
            repoFullName: "acme/app",
            repoHtmlUrl: "https://github.com/acme/app",
            isPrivate: false
        )
        XCTAssertEqual(
            NotificationURLResolver.commentLookupRequest(for: sameAsSubjectIssue)?.kind,
            .issue
        )

        // Already has concrete comment anchor -> no lookup needed.
        let alreadyResolved = TestFixtures.makeNotification(
            id: "n-ok",
            reason: "mention",
            subjectURL: "https://api.github.com/repos/acme/app/pulls/1134",
            latestCommentURL: "https://api.github.com/repos/acme/app/issues/comments/999",
            subjectType: "PullRequest",
            repoFullName: "acme/app",
            repoHtmlUrl: "https://github.com/acme/app"
        )
        XCTAssertNil(NotificationURLResolver.commentLookupRequest(for: alreadyResolved))

        // Non-mention/comment reasons never request comment lookup.
        let reviewRequest = TestFixtures.makeNotification(
            id: "n-rr",
            reason: "review_requested",
            subjectURL: "https://api.github.com/repos/acme/app/pulls/1134",
            latestCommentURL: nil,
            subjectType: "PullRequest",
            repoFullName: "acme/app",
            repoHtmlUrl: "https://github.com/acme/app"
        )
        XCTAssertNil(NotificationURLResolver.commentLookupRequest(for: reviewRequest))
    }
}

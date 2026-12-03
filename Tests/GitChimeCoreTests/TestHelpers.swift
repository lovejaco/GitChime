import Foundation
@testable import GitChimeCore

enum TestFixtures {
    static func makeNotification(
        id: String = "100",
        unread: Bool = true,
        reason: String = "review_requested",
        updatedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        title: String = "Fix race condition in poller",
        subjectURL: String? = "https://api.github.com/repos/octocat/Hello-World/pulls/42",
        latestCommentURL: String? = nil,
        subjectType: String = "PullRequest",
        repoID: Int = 1,
        repoFullName: String = "octocat/Hello-World",
        repoHtmlUrl: String = "https://github.com/octocat/Hello-World",
        isPrivate: Bool = false
    ) -> GitHubNotification {
        let parts = repoFullName.split(separator: "/").map(String.init)
        let ownerName = parts.first ?? "octocat"
        let repoName = parts.count > 1 ? parts[1] : "Hello-World"

        return GitHubNotification(
            id: id,
            unread: unread,
            reason: reason,
            updatedAt: updatedAt,
            lastReadAt: nil,
            subject: GitHubNotification.Subject(
                title: title,
                url: subjectURL,
                latestCommentUrl: latestCommentURL,
                type: subjectType
            ),
            repository: GitHubNotification.Repository(
                id: repoID,
                name: repoName,
                fullName: repoFullName,
                htmlUrl: repoHtmlUrl,
                isPrivate: isPrivate,
                owner: GitHubNotification.Owner(login: ownerName, avatarUrl: nil)
            )
        )
    }
}

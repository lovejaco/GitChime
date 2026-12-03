import Foundation

public struct CommentLookupRequest: Equatable, Hashable, Sendable {
    public enum ResourceKind: Equatable, Hashable, Sendable {
        case pullRequest
        case issue
    }

    public let notificationID: String
    public let owner: String
    public let repo: String
    public let number: Int
    public let kind: ResourceKind
    public let reason: NotificationReason
    public let isPrivateRepository: Bool

    public init(
        notificationID: String,
        owner: String,
        repo: String,
        number: Int,
        kind: ResourceKind,
        reason: NotificationReason,
        isPrivateRepository: Bool
    ) {
        self.notificationID = notificationID
        self.owner = owner
        self.repo = repo
        self.number = number
        self.kind = kind
        self.reason = reason
        self.isPrivateRepository = isPrivateRepository
    }
}

public enum NotificationURLResolver {
    public static func commentLookupRequest(for notification: GitHubNotification) -> CommentLookupRequest? {
        guard shouldAttachCommentAnchor(for: notification.notificationReason),
              let subjectURLString = notification.subject.url else {
            return nil
        }

        // If `latest_comment_url` already provides a concrete comment fragment, no API lookup is needed.
        if let latestCommentURLString = notification.subject.latestCommentUrl,
           resolveCommentFragment(
               from: latestCommentURLString,
               subjectURLString: subjectURLString
           ) != nil {
            return nil
        }

        guard let apiURL = URL(string: subjectURLString) else {
            return nil
        }
        let segments = apiURL.pathComponents.filter { $0 != "/" }
        guard segments.count >= 5, segments[0] == "repos" else {
            return nil
        }

        let owner = segments[1]
        let repo = segments[2]
        let resource = segments[3]
        guard let number = Int(segments[4]), number > 0 else {
            return nil
        }

        let kind: CommentLookupRequest.ResourceKind
        switch resource {
        case "pulls":
            kind = .pullRequest
        case "issues":
            kind = .issue
        default:
            return nil
        }

        return CommentLookupRequest(
            notificationID: notification.id,
            owner: owner,
            repo: repo,
            number: number,
            kind: kind,
            reason: notification.notificationReason,
            isPrivateRepository: notification.repository.isPrivate
        )
    }

    public static func resolveURL(for notification: GitHubNotification) -> URL {
        let repoBase = notification.repository.htmlUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if let subjectURLString = notification.subject.url,
           let resolved = resolveSubjectAPIURL(
               subjectURLString,
               latestCommentURLString: shouldAttachCommentAnchor(for: notification.notificationReason)
                   ? notification.subject.latestCommentUrl
                   : nil,
               repositoryHtmlUrl: repoBase
           ) {
            return resolved
        }

        switch notification.subjectKind {
        case .checkSuite:
            if let url = URL(string: "\(repoBase)/actions") {
                return url
            }
        case .repositoryVulnerabilityAlert:
            if let url = URL(string: "\(repoBase)/security/dependabot") {
                return url
            }
        case .repositoryInvitation:
            if let url = URL(string: "\(repoBase)/invitations") {
                return url
            }
        default:
            break
        }

        return URL(string: repoBase) ?? URL(string: "https://github.com/notifications")!
    }

    private static func resolveSubjectAPIURL(
        _ apiURLString: String,
        latestCommentURLString: String?,
        repositoryHtmlUrl: String
    ) -> URL? {
        guard let apiURL = URL(string: apiURLString) else {
            return nil
        }

        // If already a web URL, attach comment fragment if available and missing
        if apiURL.host == "github.com" {
            return appendingCommentFragmentIfNeeded(
                to: apiURL,
                latestCommentURLString: latestCommentURLString,
                subjectURLString: apiURLString
            )
        }

        let segments = apiURL.pathComponents.filter { $0 != "/" }
        // Expected: ["repos", "{owner}", "{repo}", "{resource}", ...]
        guard segments.count >= 4, segments[0] == "repos" else {
            return nil
        }

        let owner = segments[1]
        let repo = segments[2]
        let webBase = "https://github.com/\(owner)/\(repo)"
        let resource = segments[3]
        let remainder = Array(segments.dropFirst(4))

        switch resource {
        case "pulls":
            if let number = remainder.first, !number.isEmpty,
               let url = URL(string: "\(webBase)/pull/\(number)") {
                return appendingCommentFragmentIfNeeded(
                    to: url,
                    latestCommentURLString: latestCommentURLString,
                    subjectURLString: apiURLString
                )
            }
        case "issues":
            if let number = remainder.first, !number.isEmpty,
               let url = URL(string: "\(webBase)/issues/\(number)") {
                return appendingCommentFragmentIfNeeded(
                    to: url,
                    latestCommentURLString: latestCommentURLString,
                    subjectURLString: apiURLString
                )
            }
        case "commits":
            if let sha = remainder.first, !sha.isEmpty,
               let url = URL(string: "\(webBase)/commit/\(sha)") {
                return appendingCommentFragmentIfNeeded(
                    to: url,
                    latestCommentURLString: latestCommentURLString,
                    subjectURLString: apiURLString
                )
            }
        case "discussions":
            if let number = remainder.first, !number.isEmpty,
               let url = URL(string: "\(webBase)/discussions/\(number)") {
                return appendingCommentFragmentIfNeeded(
                    to: url,
                    latestCommentURLString: latestCommentURLString,
                    subjectURLString: apiURLString
                )
            }
        case "releases":
            if remainder.count >= 2, remainder[0] == "tags" {
                let tag = remainder[1]
                return URL(string: "\(webBase)/releases/tag/\(tag)")
            }
            return URL(string: "\(webBase)/releases")
        case "check-suites", "check-runs":
            return URL(string: "\(webBase)/actions")
        case "vulnerability-alerts":
            return URL(string: "\(webBase)/security/dependabot")
        default:
            break
        }

        return URL(string: repositoryHtmlUrl) ?? URL(string: webBase)
    }

    private static func appendingCommentFragmentIfNeeded(
        to baseURL: URL,
        latestCommentURLString: String?,
        subjectURLString: String
    ) -> URL {
        guard let latestCommentURLString,
              !latestCommentURLString.isEmpty,
              let fragment = resolveCommentFragment(
                  from: latestCommentURLString,
                  subjectURLString: subjectURLString
              ) else {
            return baseURL
        }

        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return baseURL
        }
        if let existing = components.fragment, !existing.isEmpty {
            return baseURL
        }
        components.fragment = fragment
        return components.url ?? baseURL
    }

    private static func resolveCommentFragment(
        from latestCommentURLString: String,
        subjectURLString: String
    ) -> String? {
        if latestCommentURLString == subjectURLString {
            return nil
        }

        guard let commentURL = URL(string: latestCommentURLString) else {
            return nil
        }

        if commentURL.host == "github.com" {
            if let fragment = commentURL.fragment, !fragment.isEmpty {
                return fragment
            }
            return nil
        }

        let segments = commentURL.pathComponents.filter { $0 != "/" }
        // Expected: ["repos", "{owner}", "{repo}", ...]
        guard segments.count >= 5, segments[0] == "repos" else {
            return nil
        }

        let tail = Array(segments.dropFirst(3))
        if tail.count >= 3, tail[0] == "issues", tail[1] == "comments", isNumericID(tail[2]) {
            return "issuecomment-\(tail[2])"
        }
        if tail.count >= 3, tail[0] == "pulls", tail[1] == "comments", isNumericID(tail[2]) {
            return "discussion_r\(tail[2])"
        }
        if tail.count >= 4, tail[0] == "pulls", tail[2] == "reviews", isNumericID(tail[3]) {
            return "pullrequestreview-\(tail[3])"
        }
        if tail.count >= 2, tail[0] == "comments", isNumericID(tail[1]) {
            return "commitcomment-\(tail[1])"
        }
        if tail.count >= 3, tail[0] == "discussions", tail[1] == "comments", isNumericID(tail[2]) {
            return "discussioncomment-\(tail[2])"
        }

        return nil
    }

    private static func shouldAttachCommentAnchor(for reason: NotificationReason) -> Bool {
        switch reason {
        case .mention, .teamMention, .comment:
            return true
        case .reviewRequested, .assign, .author, .stateChange, .subscribed,
             .ciActivity, .securityAlert, .invitation, .other:
            return false
        }
    }

    private static func isNumericID(_ value: String) -> Bool {
        !value.isEmpty && value.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

import Foundation

public struct GitHubNotification: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let unread: Bool
    public let reason: String
    public let updatedAt: Date
    public let lastReadAt: Date?
    public let subject: Subject
    public let repository: Repository

    public enum CodingKeys: String, CodingKey {
        case id
        case unread
        case reason
        case updatedAt = "updated_at"
        case lastReadAt = "last_read_at"
        case subject
        case repository
    }

    public init(
        id: String,
        unread: Bool,
        reason: String,
        updatedAt: Date,
        lastReadAt: Date? = nil,
        subject: Subject,
        repository: Repository
    ) {
        self.id = id
        self.unread = unread
        self.reason = reason
        self.updatedAt = updatedAt
        self.lastReadAt = lastReadAt
        self.subject = subject
        self.repository = repository
    }

    public var notificationReason: NotificationReason {
        NotificationReason(rawValue: reason)
    }

    public var subjectKind: SubjectKind {
        SubjectKind(rawValue: subject.type)
    }

    public struct Subject: Codable, Hashable, Sendable {
        public let title: String
        public let url: String?
        public let latestCommentUrl: String?
        public let type: String

        public enum CodingKeys: String, CodingKey {
            case title
            case url
            case latestCommentUrl = "latest_comment_url"
            case type
        }

        public init(
            title: String,
            url: String?,
            latestCommentUrl: String? = nil,
            type: String
        ) {
            self.title = title
            self.url = url
            self.latestCommentUrl = latestCommentUrl
            self.type = type
        }
    }

    public struct Repository: Codable, Hashable, Sendable {
        public let id: Int
        public let name: String
        public let fullName: String
        public let htmlUrl: String
        public let isPrivate: Bool
        public let owner: Owner

        public enum CodingKeys: String, CodingKey {
            case id
            case name
            case fullName = "full_name"
            case htmlUrl = "html_url"
            case isPrivate = "private"
            case owner
        }

        public init(
            id: Int,
            name: String,
            fullName: String,
            htmlUrl: String,
            isPrivate: Bool = false,
            owner: Owner
        ) {
            self.id = id
            self.name = name
            self.fullName = fullName
            self.htmlUrl = htmlUrl
            self.isPrivate = isPrivate
            self.owner = owner
        }
    }

    public struct Owner: Codable, Hashable, Sendable {
        public let login: String
        public let avatarUrl: String?

        public enum CodingKeys: String, CodingKey {
            case login
            case avatarUrl = "avatar_url"
        }

        public init(login: String, avatarUrl: String? = nil) {
            self.login = login
            self.avatarUrl = avatarUrl
        }
    }
}

public enum NotificationReason: Hashable, Sendable {
    case reviewRequested
    case mention
    case teamMention
    case assign
    case author
    case comment
    case stateChange
    case subscribed
    case ciActivity
    case securityAlert
    case invitation
    case other(String)

    public init(rawValue: String) {
        switch rawValue {
        case "review_requested": self = .reviewRequested
        case "mention": self = .mention
        case "team_mention": self = .teamMention
        case "assign": self = .assign
        case "author": self = .author
        case "comment": self = .comment
        case "state_change": self = .stateChange
        case "subscribed": self = .subscribed
        case "ci_activity": self = .ciActivity
        case "security_alert": self = .securityAlert
        case "invitation": self = .invitation
        default: self = .other(rawValue)
        }
    }

    public var isDirectAttention: Bool {
        switch self {
        case .reviewRequested, .mention, .teamMention, .assign:
            return true
        case .author, .comment, .stateChange, .subscribed, .ciActivity, .securityAlert, .invitation, .other:
            return false
        }
    }

    public var displayLabel: String {
        switch self {
        case .reviewRequested: return "리뷰 요청"
        case .mention: return "멘션"
        case .teamMention: return "팀 멘션"
        case .assign: return "담당자"
        case .author: return "작성자"
        case .comment: return "댓글"
        case .stateChange: return "상태 변경"
        case .subscribed: return "구독"
        case .ciActivity: return "CI"
        case .securityAlert: return "보안 경고"
        case .invitation: return "초대"
        case .other(let raw): return raw
        }
    }
}

public enum SubjectKind: Hashable, Sendable {
    case pullRequest
    case issue
    case release
    case discussion
    case commit
    case checkSuite
    case repositoryVulnerabilityAlert
    case repositoryInvitation
    case other(String)

    public init(rawValue: String) {
        switch rawValue {
        case "PullRequest": self = .pullRequest
        case "Issue": self = .issue
        case "Release": self = .release
        case "Discussion": self = .discussion
        case "Commit": self = .commit
        case "CheckSuite": self = .checkSuite
        case "RepositoryVulnerabilityAlert": self = .repositoryVulnerabilityAlert
        case "RepositoryInvitation": self = .repositoryInvitation
        default: self = .other(rawValue)
        }
    }

    public var symbolName: String {
        switch self {
        case .pullRequest: return "arrow.triangle.pull"
        case .issue: return "exclamationmark.circle"
        case .release: return "tag"
        case .discussion: return "bubble.left.and.bubble.right"
        case .commit: return "point.topleft.down.curvedto.point.bottomright.up"
        case .checkSuite: return "gearshape.2"
        case .repositoryVulnerabilityAlert: return "shield.lefthalf.filled"
        case .repositoryInvitation: return "envelope.badge.person.crop"
        case .other: return "bell"
        }
    }
}

public struct RepositoryGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let repositoryFullName: String
    public let repositoryHtmlUrl: String
    public let isPrivate: Bool
    public let isMuted: Bool
    public let notifications: [GitHubNotification]
    public let latestUpdatedAt: Date

    public init(
        id: String,
        repositoryFullName: String,
        repositoryHtmlUrl: String,
        isPrivate: Bool,
        isMuted: Bool = false,
        notifications: [GitHubNotification],
        latestUpdatedAt: Date
    ) {
        self.id = id
        self.repositoryFullName = repositoryFullName
        self.repositoryHtmlUrl = repositoryHtmlUrl
        self.isPrivate = isPrivate
        self.isMuted = isMuted
        self.notifications = notifications
        self.latestUpdatedAt = latestUpdatedAt
    }
}

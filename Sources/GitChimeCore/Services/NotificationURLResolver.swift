import Foundation

public enum NotificationURLResolver {
    public static func resolveURL(for notification: GitHubNotification) -> URL {
        let repoBase = notification.repository.htmlUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if let subjectURLString = notification.subject.url,
           let resolved = resolveSubjectAPIURL(subjectURLString, repositoryHtmlUrl: repoBase) {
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

    private static func resolveSubjectAPIURL(_ apiURLString: String, repositoryHtmlUrl: String) -> URL? {
        guard let apiURL = URL(string: apiURLString) else {
            return nil
        }

        // If already a web URL, return it directly
        if apiURL.host == "github.com" {
            return apiURL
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
            if let number = remainder.first, !number.isEmpty {
                return URL(string: "\(webBase)/pull/\(number)")
            }
        case "issues":
            if let number = remainder.first, !number.isEmpty {
                return URL(string: "\(webBase)/issues/\(number)")
            }
        case "commits":
            if let sha = remainder.first, !sha.isEmpty {
                return URL(string: "\(webBase)/commit/\(sha)")
            }
        case "discussions":
            if let number = remainder.first, !number.isEmpty {
                return URL(string: "\(webBase)/discussions/\(number)")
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
}

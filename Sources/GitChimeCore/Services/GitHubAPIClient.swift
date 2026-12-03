import Foundation

public enum GitHubAPIError: LocalizedError, Equatable, Sendable {
    case unauthorized
    case missingNotificationsScope
    case rateLimited(resetAt: Date?)
    case httpError(statusCode: Int, message: String?)
    case invalidResponse
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "GitHub 토큰이 유효하지 않거나 만료되었습니다."
        case .missingNotificationsScope:
            return "토큰에 'notifications' 권한(scope)이 없습니다."
        case .rateLimited(let resetAt):
            if let resetAt {
                let formatter = DateFormatter()
                formatter.timeStyle = .short
                return "GitHub API 요청 한도를 초과했습니다. \(formatter.string(from: resetAt)) 이후 다시 시도하세요."
            }
            return "GitHub API 요청 한도를 초과했습니다. 잠시 후 다시 시도하세요."
        case .httpError(let statusCode, let message):
            if let message, !message.isEmpty {
                return "GitHub API 오류 (\(statusCode)): \(message)"
            }
            return "GitHub API 오류 (\(statusCode))"
        case .invalidResponse:
            return "GitHub 서버 응답을 해석할 수 없습니다."
        case .networkError(let reason):
            return "네트워크 연결 오류: \(reason)"
        }
    }
}

public struct TokenValidationResult: Equatable, Sendable {
    public let username: String?
    public let scopes: [String]

    public init(username: String?, scopes: [String]) {
        self.username = username
        self.scopes = scopes
    }

    /// `true` when classic `repo` scope is confirmed, `false` when classic scopes are present without `repo`,
    /// and `nil` for fine-grained tokens where `X-OAuth-Scopes` is omitted.
    public var hasRepoScope: Bool? {
        guard !scopes.isEmpty else { return nil }
        return scopes.contains("repo")
    }
}

public enum NotificationsFetchResult: Equatable, Sendable {
    case modified(notifications: [GitHubNotification], lastModified: String?, pollInterval: Int?)
    case notModified(lastModified: String?, pollInterval: Int?)
}

public protocol GitHubAPIClientProtocol: Sendable {
    func validateToken(_ token: String) async throws -> TokenValidationResult
    func fetchNotifications(token: String, ifModifiedSince: String?) async throws -> NotificationsFetchResult
    func markThreadAsRead(token: String, threadID: String) async throws
    func markThreadAsDone(token: String, threadID: String) async throws
    func ignoreThread(token: String, threadID: String) async throws
    func resolveCommentURLs(
        token: String,
        requests: [CommentLookupRequest],
        username: String?
    ) async -> [String: URL]
}

public extension GitHubAPIClientProtocol {
    func resolveCommentURLs(
        token: String,
        requests: [CommentLookupRequest],
        username: String?
    ) async -> [String: URL] {
        [:]
    }
}

public final class GitHubAPIClient: GitHubAPIClientProtocol, Sendable {
    private let session: URLSession
    private let baseURL: URL
    private let maxPages: Int

    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://api.github.com")!,
        maxPages: Int = 5
    ) {
        self.session = session
        self.baseURL = baseURL
        self.maxPages = maxPages
    }

    public func validateToken(_ token: String) async throws -> TokenValidationResult {
        var components = URLComponents(url: baseURL.appendingPathComponent("notifications"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "per_page", value: "1")]
        guard let url = components?.url else {
            throw GitHubAPIError.invalidResponse
        }

        let (_, httpResponse) = try await performRequest(url: url, method: "GET", token: token)
        try validateStatusCode(httpResponse, data: Data())

        let scopesHeader = httpResponse.value(forHTTPHeaderField: "X-OAuth-Scopes") ?? ""
        let scopes = scopesHeader
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // Fine-grained PATs may omit X-OAuth-Scopes; only reject when classic scopes header is present without notifications
        if !scopes.isEmpty && !scopes.contains("notifications") {
            throw GitHubAPIError.missingNotificationsScope
        }

        let username = await fetchUsernameBestEffort(token: token)
        return TokenValidationResult(username: username, scopes: scopes)
    }

    public func fetchNotifications(
        token: String,
        ifModifiedSince: String?
    ) async throws -> NotificationsFetchResult {
        var components = URLComponents(url: baseURL.appendingPathComponent("notifications"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "all", value: "false"),
            URLQueryItem(name: "per_page", value: "50")
        ]
        guard let firstPageURL = components?.url else {
            throw GitHubAPIError.invalidResponse
        }

        let (firstData, firstResponse) = try await performRequest(
            url: firstPageURL,
            method: "GET",
            token: token,
            ifModifiedSince: ifModifiedSince
        )

        let lastModified = firstResponse.value(forHTTPHeaderField: "Last-Modified")
        let pollInterval = firstResponse.value(forHTTPHeaderField: "X-Poll-Interval").flatMap(Int.init)

        if firstResponse.statusCode == 304 {
            return .notModified(lastModified: lastModified ?? ifModifiedSince, pollInterval: pollInterval)
        }

        try validateStatusCode(firstResponse, data: firstData)

        let decoder = Self.makeJSONDecoder()
        var allNotifications: [GitHubNotification]
        do {
            allNotifications = try decoder.decode([GitHubNotification].self, from: firstData)
        } catch {
            throw GitHubAPIError.invalidResponse
        }

        var nextURL = Self.parseNextPageURL(from: firstResponse.value(forHTTPHeaderField: "Link"))
        var currentPage = 1

        while let pageURL = nextURL, currentPage < maxPages {
            currentPage += 1
            let (pageData, pageResponse) = try await performRequest(url: pageURL, method: "GET", token: token)
            try validateStatusCode(pageResponse, data: pageData)

            do {
                let pageItems = try decoder.decode([GitHubNotification].self, from: pageData)
                allNotifications.append(contentsOf: pageItems)
            } catch {
                throw GitHubAPIError.invalidResponse
            }

            nextURL = Self.parseNextPageURL(from: pageResponse.value(forHTTPHeaderField: "Link"))
        }

        return .modified(
            notifications: allNotifications,
            lastModified: lastModified,
            pollInterval: pollInterval
        )
    }

    public func markThreadAsRead(token: String, threadID: String) async throws {
        let url = baseURL.appendingPathComponent("notifications/threads/\(threadID)")
        let (data, response) = try await performRequest(url: url, method: "PATCH", token: token)
        try validateStatusCode(response, data: data, acceptedCodes: [200, 204, 205])
    }

    public func markThreadAsDone(token: String, threadID: String) async throws {
        let url = baseURL.appendingPathComponent("notifications/threads/\(threadID)")
        let (data, response) = try await performRequest(url: url, method: "DELETE", token: token)
        try validateStatusCode(response, data: data, acceptedCodes: [200, 204, 205])
    }

    public func ignoreThread(token: String, threadID: String) async throws {
        let subscriptionURL = baseURL.appendingPathComponent("notifications/threads/\(threadID)/subscription")
        let body = try JSONSerialization.data(withJSONObject: ["ignored": true])
        let (subData, subResponse) = try await performRequest(
            url: subscriptionURL,
            method: "PUT",
            token: token,
            body: body
        )
        try validateStatusCode(subResponse, data: subData, acceptedCodes: [200, 201, 204])
        try await markThreadAsDone(token: token, threadID: threadID)
    }

    public func resolveCommentURLs(
        token: String,
        requests: [CommentLookupRequest],
        username: String?
    ) async -> [String: URL] {
        guard !requests.isEmpty else { return [:] }

        let graphqlURL = baseURL.appendingPathComponent("graphql")
        let batchSize = 15
        var resolved: [String: URL] = [:]

        var startIndex = 0
        while startIndex < requests.count {
            if Task.isCancelled { break }
            let endIndex = min(startIndex + batchSize, requests.count)
            let batch = Array(requests[startIndex..<endIndex])
            startIndex = endIndex

            guard let payload = Self.buildCommentLookupGraphQLPayload(for: batch),
                  let (data, response) = try? await performRequest(
                      url: graphqlURL,
                      method: "POST",
                      token: token,
                      body: payload
                  ),
                  response.statusCode == 200 else {
                continue
            }

            let batchResolved = Self.parseCommentLookupGraphQLResponse(
                data: data,
                requests: batch,
                username: username
            )
            for (notificationID, url) in batchResolved {
                resolved[notificationID] = url
            }
        }

        return resolved
    }

    // MARK: - GraphQL Comment Lookup Helpers

    static func buildCommentLookupGraphQLPayload(for requests: [CommentLookupRequest]) -> Data? {
        guard !requests.isEmpty else { return nil }

        var variableDeclarations: [String] = []
        var fieldSelections: [String] = []
        var variables: [String: Any] = [:]

        for (index, request) in requests.enumerated() {
            let ownerVar = "o\(index)"
            let repoVar = "r\(index)"
            let numberVar = "n\(index)"
            variableDeclarations.append("$\(ownerVar): String!, $\(repoVar): String!, $\(numberVar): Int!")
            variables[ownerVar] = request.owner
            variables[repoVar] = request.repo
            variables[numberVar] = request.number

            let innerSelection: String
            switch request.kind {
            case .pullRequest:
                innerSelection = """
                pullRequest(number: $\(numberVar)) {
                  comments(last: 15) { nodes { url body createdAt } }
                  reviews(last: 15) { nodes { url body submittedAt } }
                  reviewThreads(last: 15) { nodes { comments(last: 5) { nodes { url body createdAt } } } }
                }
                """
            case .issue:
                innerSelection = """
                issue(number: $\(numberVar)) {
                  comments(last: 15) { nodes { url body createdAt } }
                }
                """
            }

            fieldSelections.append(
                "q\(index): repository(owner: $\(ownerVar), name: $\(repoVar)) { \(innerSelection) }"
            )
        }

        let query = "query(\(variableDeclarations.joined(separator: ", "))) { \(fieldSelections.joined(separator: " ")) }"
        let payloadObject: [String: Any] = [
            "query": query,
            "variables": variables
        ]
        return try? JSONSerialization.data(withJSONObject: payloadObject)
    }

    static func parseCommentLookupGraphQLResponse(
        data: Data,
        requests: [CommentLookupRequest],
        username: String?
    ) -> [String: URL] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataNode = root["data"] as? [String: Any] else {
            return [:]
        }

        var result: [String: URL] = [:]
        for (index, request) in requests.enumerated() {
            guard let repoNode = dataNode["q\(index)"] as? [String: Any] else { continue }
            let candidates = extractCommentCandidates(from: repoNode, kind: request.kind)
            if let selected = selectBestCommentURL(
                from: candidates,
                username: username,
                owner: request.owner,
                reason: request.reason
            ) {
                result[request.notificationID] = selected
            }
        }
        return result
    }

    private struct CommentCandidate {
        let url: URL
        let body: String
        let timestamp: Date
    }

    private static func extractCommentCandidates(
        from repoNode: [String: Any],
        kind: CommentLookupRequest.ResourceKind
    ) -> [CommentCandidate] {
        var candidates: [CommentCandidate] = []
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standardFormatter = ISO8601DateFormatter()
        standardFormatter.formatOptions = [.withInternetDateTime]

        func parseDate(_ string: String) -> Date? {
            fractionalFormatter.date(from: string) ?? standardFormatter.date(from: string)
        }

        func appendNodes(_ nodes: [[String: Any]]?, dateKey: String) {
            guard let nodes else { return }
            for node in nodes {
                guard let urlString = node["url"] as? String,
                      let url = URL(string: urlString),
                      url.scheme == "https",
                      url.host == "github.com",
                      let fragment = url.fragment,
                      !fragment.isEmpty else {
                    continue
                }
                let body = (node["body"] as? String) ?? ""
                let timestamp = (node[dateKey] as? String).flatMap(parseDate) ?? .distantPast
                candidates.append(CommentCandidate(url: url, body: body, timestamp: timestamp))
            }
        }

        switch kind {
        case .pullRequest:
            guard let prNode = repoNode["pullRequest"] as? [String: Any] else { return [] }
            let comments = (prNode["comments"] as? [String: Any])?["nodes"] as? [[String: Any]]
            appendNodes(comments, dateKey: "createdAt")

            let reviews = (prNode["reviews"] as? [String: Any])?["nodes"] as? [[String: Any]]
            appendNodes(reviews, dateKey: "submittedAt")

            if let threads = (prNode["reviewThreads"] as? [String: Any])?["nodes"] as? [[String: Any]] {
                for thread in threads {
                    let threadComments = (thread["comments"] as? [String: Any])?["nodes"] as? [[String: Any]]
                    appendNodes(threadComments, dateKey: "createdAt")
                }
            }

        case .issue:
            guard let issueNode = repoNode["issue"] as? [String: Any] else { return [] }
            let comments = (issueNode["comments"] as? [String: Any])?["nodes"] as? [[String: Any]]
            appendNodes(comments, dateKey: "createdAt")
        }

        return candidates
    }

    private static func selectBestCommentURL(
        from candidates: [CommentCandidate],
        username: String?,
        owner: String,
        reason: NotificationReason
    ) -> URL? {
        guard !candidates.isEmpty else { return nil }

        // 1. For direct mentions, prefer the most recent comment/review explicitly mentioning the current user.
        if reason == .mention,
           let username = username?.trimmingCharacters(in: .whitespacesAndNewlines),
           !username.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: username)
            if let regex = try? NSRegularExpression(
                pattern: "(?:^|[^A-Za-z0-9_-])@\(escaped)(?=$|[^A-Za-z0-9_/-])",
                options: [.caseInsensitive]
            ) {
                let userMentions = candidates.filter { matchesRegex(regex, in: $0.body) }
                if let latestMention = userMentions.max(by: { $0.timestamp < $1.timestamp }) {
                    return latestMention.url
                }
            }
        }

        // 2. For team mentions, prefer the most recent comment/review mentioning @owner/team.
        if reason == .teamMention {
            let escapedOwner = NSRegularExpression.escapedPattern(for: owner)
            if let regex = try? NSRegularExpression(
                pattern: "(?:^|[^A-Za-z0-9_-])@\(escapedOwner)/[A-Za-z0-9_-]+(?=$|[^A-Za-z0-9_-])",
                options: [.caseInsensitive]
            ) {
                let teamMentions = candidates.filter { matchesRegex(regex, in: $0.body) }
                if let latestTeamMention = teamMentions.max(by: { $0.timestamp < $1.timestamp }) {
                    return latestTeamMention.url
                }
            }
        }

        // 3. Fallback to the most recent non-empty comment/review, then any latest entry.
        let nonEmpty = candidates.filter { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if let latestNonEmpty = nonEmpty.max(by: { $0.timestamp < $1.timestamp }) {
            return latestNonEmpty.url
        }
        return candidates.max(by: { $0.timestamp < $1.timestamp })?.url
    }

    private static func matchesRegex(_ regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    // MARK: - Helpers

    private func fetchUsernameBestEffort(token: String) async -> String? {
        let url = baseURL.appendingPathComponent("user")
        guard let (data, response) = try? await performRequest(url: url, method: "GET", token: token),
              response.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let login = json["login"] as? String else {
            return nil
        }
        return login
    }

    private func performRequest(
        url: URL,
        method: String,
        token: String,
        ifModifiedSince: String? = nil,
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("GitChime/1.0", forHTTPHeaderField: "User-Agent")

        if let ifModifiedSince, !ifModifiedSince.isEmpty {
            request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since")
        }

        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GitHubAPIError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw GitHubAPIError.invalidResponse
        }

        return (data, httpResponse)
    }

    private func validateStatusCode(
        _ response: HTTPURLResponse,
        data: Data,
        acceptedCodes: Set<Int> = [200]
    ) throws {
        if acceptedCodes.contains(response.statusCode) {
            return
        }

        if response.statusCode == 401 {
            throw GitHubAPIError.unauthorized
        }

        if response.statusCode == 403 || response.statusCode == 429 {
            let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            if remaining == "0" || response.statusCode == 429 {
                let resetTimestamp = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init)
                let resetAt = resetTimestamp.map { Date(timeIntervalSince1970: $0) }
                throw GitHubAPIError.rateLimited(resetAt: resetAt)
            }
        }

        let message = Self.extractErrorMessage(from: data)
        if response.statusCode == 403 && (message?.localizedCaseInsensitiveContains("scope") == true) {
            throw GitHubAPIError.missingNotificationsScope
        }

        throw GitHubAPIError.httpError(statusCode: response.statusCode, message: message)
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? String else {
            return nil
        }
        return message
    }

    private static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: string) {
                return date
            }

            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: string) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date: \(string)"
            )
        }
        return decoder
    }

    static func parseNextPageURL(from linkHeader: String?) -> URL? {
        guard let linkHeader, !linkHeader.isEmpty else {
            return nil
        }

        for part in linkHeader.split(separator: ",") {
            let segments = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard segments.count >= 2 else { continue }
            let hasNextRel = segments.dropFirst().contains { segment in
                segment.contains("rel=\"next\"") || segment.contains("rel='next'")
            }
            if hasNextRel,
               let urlPart = segments.first,
               urlPart.hasPrefix("<"),
               urlPart.hasSuffix(">") {
                let rawURL = String(urlPart.dropFirst().dropLast())
                return URL(string: rawURL)
            }
        }
        return nil
    }
}

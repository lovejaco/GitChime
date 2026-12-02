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

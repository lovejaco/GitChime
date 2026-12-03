import Foundation
import XCTest
@testable import GitChimeCore

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var recordedRequests: [URLRequest] = []

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        handler = nil
        recordedRequests = []
    }

    static func setHandler(_ block: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        defer { lock.unlock() }
        handler = block
    }

    static func requests() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        MockURLProtocol.lock.lock()
        MockURLProtocol.recordedRequests.append(request)
        let currentHandler = MockURLProtocol.handler
        MockURLProtocol.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class GitHubAPIClientTests: XCTestCase {
    private var client: GitHubAPIClient!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        client = GitHubAPIClient(session: session)
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
        super.tearDown()
    }

    func testFetchNotifications200WithPaginationHeaders() async throws {
        let page1JSON = """
        [
          {
            "id": "1",
            "unread": true,
            "reason": "review_requested",
            "updated_at": "2026-12-01T10:00:00Z",
            "last_read_at": null,
            "subject": {
              "title": "PR One",
              "url": "https://api.github.com/repos/octo/repo/pulls/1",
              "latest_comment_url": null,
              "type": "PullRequest"
            },
            "repository": {
              "id": 10,
              "name": "repo",
              "full_name": "octo/repo",
              "html_url": "https://github.com/octo/repo",
              "private": false,
              "owner": { "login": "octo", "avatar_url": null }
            }
          }
        ]
        """.data(using: .utf8)!

        let page2JSON = """
        [
          {
            "id": "2",
            "unread": true,
            "reason": "mention",
            "updated_at": "2026-12-01T11:00:00.123Z",
            "last_read_at": null,
            "subject": {
              "title": "Issue Two",
              "url": "https://api.github.com/repos/octo/repo/issues/2",
              "latest_comment_url": null,
              "type": "Issue"
            },
            "repository": {
              "id": 10,
              "name": "repo",
              "full_name": "octo/repo",
              "html_url": "https://github.com/octo/repo",
              "private": false,
              "owner": { "login": "octo", "avatar_url": null }
            }
          }
        ]
        """.data(using: .utf8)!

        MockURLProtocol.setHandler { request in
            let urlString = request.url!.absoluteString
            if urlString.contains("page=2") {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (response, page2JSON)
            } else {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: [
                        "Last-Modified": "Tue, 01 Dec 2026 11:00:00 GMT",
                        "X-Poll-Interval": "90",
                        "Link": "<https://api.github.com/notifications?all=false&per_page=50&page=2>; rel=\"next\""
                    ]
                )!
                return (response, page1JSON)
            }
        }

        let result = try await client.fetchNotifications(token: "test-token", ifModifiedSince: nil)
        guard case .modified(let items, let lastModified, let pollInterval) = result else {
            return XCTFail("Expected .modified result")
        }

        XCTAssertEqual(items.map(\.id), ["1", "2"])
        XCTAssertEqual(lastModified, "Tue, 01 Dec 2026 11:00:00 GMT")
        XCTAssertEqual(pollInterval, 90)
    }

    func testFetchNotifications304SendsIfModifiedSinceHeader() async throws {
        MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "If-Modified-Since"), "Tue, 01 Dec 2026 11:00:00 GMT")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 304,
                httpVersion: nil,
                headerFields: ["X-Poll-Interval": "60"]
            )!
            return (response, Data())
        }

        let result = try await client.fetchNotifications(
            token: "test-token",
            ifModifiedSince: "Tue, 01 Dec 2026 11:00:00 GMT"
        )
        XCTAssertEqual(
            result,
            .notModified(lastModified: "Tue, 01 Dec 2026 11:00:00 GMT", pollInterval: 60)
        )
    }

    func testUnauthorizedAndRateLimitErrors() async {
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        do {
            _ = try await client.fetchNotifications(token: "bad", ifModifiedSince: nil)
            XCTFail("Expected unauthorized error")
        } catch let error as GitHubAPIError {
            XCTAssertEqual(error, .unauthorized)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 403,
                httpVersion: nil,
                headerFields: [
                    "X-RateLimit-Remaining": "0",
                    "X-RateLimit-Reset": "1800000000"
                ]
            )!
            return (response, Data())
        }

        do {
            _ = try await client.fetchNotifications(token: "ok", ifModifiedSince: nil)
            XCTFail("Expected rateLimited error")
        } catch let error as GitHubAPIError {
            XCTAssertEqual(error, .rateLimited(resetAt: Date(timeIntervalSince1970: 1_800_000_000)))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testValidateTokenRejectsMissingNotificationsScope() async {
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["X-OAuth-Scopes": "read:user, gist"]
            )!
            return (response, Data("[]".utf8))
        }

        do {
            _ = try await client.validateToken("token")
            XCTFail("Expected missingNotificationsScope")
        } catch let error as GitHubAPIError {
            XCTAssertEqual(error, .missingNotificationsScope)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testReadDoneAndIgnoreRequests() async throws {
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        try await client.markThreadAsRead(token: "tok", threadID: "42")
        try await client.markThreadAsDone(token: "tok", threadID: "42")
        try await client.ignoreThread(token: "tok", threadID: "42")

        let requests = MockURLProtocol.requests()
        XCTAssertEqual(requests.count, 4)
        XCTAssertEqual(requests[0].httpMethod, "PATCH")
        XCTAssertTrue(requests[0].url!.path.hasSuffix("/notifications/threads/42"))

        XCTAssertEqual(requests[1].httpMethod, "DELETE")
        XCTAssertTrue(requests[1].url!.path.hasSuffix("/notifications/threads/42"))

        XCTAssertEqual(requests[2].httpMethod, "PUT")
        XCTAssertTrue(requests[2].url!.path.hasSuffix("/notifications/threads/42/subscription"))

        XCTAssertEqual(requests[3].httpMethod, "DELETE")
        XCTAssertTrue(requests[3].url!.path.hasSuffix("/notifications/threads/42"))
    }

    func testResolveCommentURLsPrefersUserMentionAcrossInlineAndIssueComments() async throws {
        let prRequest = CommentLookupRequest(
            notificationID: "pr-1",
            owner: "acme",
            repo: "client",
            number: 1134,
            kind: .pullRequest,
            reason: .mention,
            isPrivateRepository: true
        )
        let issueRequest = CommentLookupRequest(
            notificationID: "issue-2",
            owner: "acme",
            repo: "client",
            number: 4964,
            kind: .issue,
            reason: .comment,
            isPrivateRepository: true
        )

        MockURLProtocol.setHandler { request in
            XCTAssertEqual(request.url?.path, "/graphql")
            XCTAssertEqual(request.httpMethod, "POST")

            let graphQLResponse = """
            {
              "data": {
                "q0": {
                  "pullRequest": {
                    "comments": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/pull/1134#issuecomment-100",
                          "body": "General latest comment without mention",
                          "createdAt": "2026-12-03T02:00:00Z"
                        }
                      ]
                    },
                    "reviews": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/pull/1134#pullrequestreview-200",
                          "body": "",
                          "submittedAt": "2026-12-03T02:05:00Z"
                        }
                      ]
                    },
                    "reviewThreads": {
                      "nodes": [
                        {
                          "comments": {
                            "nodes": [
                              {
                                "url": "https://github.com/acme/client/pull/1134#discussion_r300",
                                "body": "Hi @LoveJaco could you check this?",
                                "createdAt": "2026-12-03T01:30:00Z"
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                },
                "q1": {
                  "issue": {
                    "comments": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/issues/4964#issuecomment-400",
                          "body": "Older comment",
                          "createdAt": "2026-12-03T01:00:00Z"
                        },
                        {
                          "url": "https://github.com/acme/client/issues/4964#issuecomment-401",
                          "body": "Latest comment",
                          "createdAt": "2026-12-03T02:10:00Z"
                        }
                      ]
                    }
                  }
                }
              }
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(graphQLResponse.utf8))
        }

        let resolved = await client.resolveCommentURLs(
            token: "pat",
            requests: [prRequest, issueRequest],
            username: "lovejaco"
        )

        XCTAssertEqual(
            resolved["pr-1"]?.absoluteString,
            "https://github.com/acme/client/pull/1134#discussion_r300"
        )
        XCTAssertEqual(
            resolved["issue-2"]?.absoluteString,
            "https://github.com/acme/client/issues/4964#issuecomment-401"
        )
    }

    func testResolveCommentURLsCommentReasonPrefersLatestOverOldMentionAndRespectsBoundaries() async throws {
        let commentRequest = CommentLookupRequest(
            notificationID: "issue-comment",
            owner: "acme",
            repo: "client",
            number: 50,
            kind: .issue,
            reason: .comment,
            isPrivateRepository: true
        )
        let mentionBoundaryRequest = CommentLookupRequest(
            notificationID: "issue-mention",
            owner: "acme",
            repo: "client",
            number: 51,
            kind: .issue,
            reason: .mention,
            isPrivateRepository: true
        )
        let teamMentionRequest = CommentLookupRequest(
            notificationID: "issue-team",
            owner: "acme",
            repo: "client",
            number: 52,
            kind: .issue,
            reason: .teamMention,
            isPrivateRepository: true
        )

        MockURLProtocol.setHandler { request in
            let graphQLResponse = """
            {
              "data": {
                "q0": {
                  "issue": {
                    "comments": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/issues/50#issuecomment-10",
                          "body": "Old mention @octocat from yesterday",
                          "createdAt": "2026-12-02T01:00:00Z"
                        },
                        {
                          "url": "https://github.com/acme/client/issues/50#issuecomment-11",
                          "body": "Latest general reply",
                          "createdAt": "2026-12-03T02:00:00Z"
                        }
                      ]
                    }
                  }
                },
                "q1": {
                  "issue": {
                    "comments": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/issues/51#issuecomment-20",
                          "body": "Ping @octocat directly",
                          "createdAt": "2026-12-03T01:00:00Z"
                        },
                        {
                          "url": "https://github.com/acme/client/issues/51#issuecomment-21",
                          "body": "False prefix @octocat_bot and @octocat/core",
                          "createdAt": "2026-12-03T02:00:00Z"
                        }
                      ]
                    }
                  }
                },
                "q2": {
                  "issue": {
                    "comments": {
                      "nodes": [
                        {
                          "url": "https://github.com/acme/client/issues/52#issuecomment-30",
                          "body": "Please review @acme/ios-team",
                          "createdAt": "2026-12-03T01:00:00Z"
                        },
                        {
                          "url": "https://github.com/acme/client/issues/52#issuecomment-31",
                          "body": "Follow-up without team mention",
                          "createdAt": "2026-12-03T02:00:00Z"
                        }
                      ]
                    }
                  }
                }
              }
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(graphQLResponse.utf8))
        }

        let resolved = await client.resolveCommentURLs(
            token: "pat",
            requests: [commentRequest, mentionBoundaryRequest, teamMentionRequest],
            username: "octocat"
        )

        XCTAssertEqual(
            resolved["issue-comment"]?.absoluteString,
            "https://github.com/acme/client/issues/50#issuecomment-11"
        )
        XCTAssertEqual(
            resolved["issue-mention"]?.absoluteString,
            "https://github.com/acme/client/issues/51#issuecomment-20"
        )
        XCTAssertEqual(
            resolved["issue-team"]?.absoluteString,
            "https://github.com/acme/client/issues/52#issuecomment-30"
        )
    }
}

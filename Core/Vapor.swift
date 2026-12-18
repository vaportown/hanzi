import Foundation

/// Hanzi uses the Vapor device flow only to identify a local notebook. The
/// credential is never part of a profile, URL, backup, log or library request.
public struct VaporIdentity: Sendable {
    public struct Challenge: Sendable {
        public let url: URL
        public let code: String
        public let expires: Date
        public let delay: Int
        fileprivate let secret: String
    }

    public struct Account: Sendable {
        public let id: String
        public let disconnected: Bool
    }

    public enum Problem: Error { case unavailable, expired, invalid }
    typealias Send = @Sendable (URLRequest) async throws -> Data
    private let send: Send
    private static let origin = "https://vapor.town"

    public init() { send = Self.remote }
    init(send: @escaping Send) { self.send = send }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func remote(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url,
              bytes.count <= 16_384 else { throw Problem.invalid }
        if http.statusCode == 410 { throw Problem.expired }
        guard http.statusCode == 200 else { throw Problem.unavailable }
        return bytes
    }

    private func post<T: Decodable>(_ route: String, body: [String: String]) async throws -> T {
        guard let url = URL(string: Self.origin + "/api/device/" + route) else { throw Problem.invalid }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        return try JSONDecoder().decode(T.self, from: data)
    }

    public func start(now: Date = .now) async throws -> Challenge {
        struct Start: Decodable {
            let ok: Bool
            let deviceCode, userCode, verificationUrl: String
            let expiresAtMs: Double
            let intervalSecs: Int
        }
        let response: Start = try await post("start", body: ["deviceName": "Hanzi on iPhone", "kind": "ios"])
        let code = response.userCode
        let deadline = Date(timeIntervalSince1970: response.expiresAtMs / 1000)
        guard response.ok, code.utf8.count == 9, code.range(of: #"^[A-Z0-9]{4}-[A-Z0-9]{4}$"#, options: .regularExpression) != nil,
              (1...512).contains(response.deviceCode.utf8.count),
              let link = URL(string: Self.origin + "/device?code=" + code),
              link.absoluteString == response.verificationUrl, (1...30).contains(response.intervalSecs),
              deadline > now else { throw Problem.invalid }
        return Challenge(url: link, code: code, expires: min(deadline, now.addingTimeInterval(600)),
                         delay: max(3, response.intervalSecs), secret: response.deviceCode)
    }

    public func poll(_ challenge: Challenge, now: Date = .now) async throws -> Account? {
        struct Response: Decodable {
            struct User: Decodable { let id: String }
            let ok: Bool
            let status: String
            let user: User?
            let token: String?
        }
        guard now < challenge.expires else { throw Problem.expired }
        let response: Response = try await post("poll", body: ["deviceCode": challenge.secret])
        guard response.ok else { throw Problem.invalid }
        if response.status == "pending" { return nil }
        guard response.status == "approved", let token = response.token,
              (1...512).contains(token.utf8.count),
              token.utf8.allSatisfy({ (33...126).contains($0) }),
              let url = URL(string: Self.origin + "/api/device/current") else { throw Problem.invalid }
        // Finish revocation even when the screen is dismissed during approval.
        let disconnected = await Task.detached { [send] in
            struct Result: Decodable { let ok: Bool }
            var request = URLRequest(url: url)
            request.httpMethod = "DELETE"
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            for _ in 0..<2 {
                if let data = try? await send(request),
                   (try? JSONDecoder().decode(Result.self, from: data).ok) == true { return true }
            }
            return false
        }.value
        guard let id = response.user?.id, (1...256).contains(id.utf8.count) else { throw Problem.invalid }
        return Account(id: id, disconnected: disconnected)
    }
}

import Foundation
import Testing
@testable import HanziKit

private actor TestVapor {
    let time: Date
    let forwarded: Bool
    let revoke: Bool
    var requests: [URLRequest] = []
    init(_ date: Date, forwarded: Bool = false, revoke: Bool = true) {
        time = date
        self.forwarded = forwarded
        self.revoke = revoke
    }

    func respond(_ request: URLRequest) throws -> Data {
        requests.append(request)
        switch request.url?.path {
        case "/api/device/start":
            let service = forwarded ? "elsewhere.example" : "vapor.town"
            return Data("""
                {"ok":true,"userCode":"ABCD-1234","deviceCode":"synthetic","expiresAtMs":\(Int(time.timeIntervalSince1970 + 600) * 1000),
                 "intervalSecs":3,"verificationUrl":"https://\(service)/device?code=ABCD-1234"}
                """.utf8)
        case "/api/device/poll":
            if requests.count == 2 { return Data(#"{"ok":true,"status":"pending"}"#.utf8) }
            return Data(#"{"ok":true,"status":"approved","user":{"id":"local"},"token":"test-only"}"#.utf8)
        case "/api/device/current":
            if !revoke { throw URLError(.timedOut) }
            return Data(#"{"ok":true}"#.utf8)
        default: throw URLError(.badURL)
        }
    }
}

@Test func vaporVerificationUsesLimitedLifetime() async throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let service = TestVapor(date)
    let client = VaporIdentity { try await service.respond($0) }
    let request = try await client.start(now: date)
    #expect(request.url.absoluteString == "https://vapor.town/device?code=ABCD-1234")
    let one = try await client.poll(request, now: date.addingTimeInterval(3))
    #expect(one == nil)
    let two = try await client.poll(request, now: date.addingTimeInterval(6))
    #expect(two?.id == "local")
    #expect(two?.disconnected == true)
    let requests = await service.requests
    #expect(requests.map(\.httpMethod) == ["POST", "POST", "POST", "DELETE"])
    #expect(requests.allSatisfy { $0.url?.host == "vapor.town" && $0.url?.scheme == "https" })
    #expect(requests.dropLast().allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    #expect(requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer test-only")
    #expect(requests.last?.url?.path == "/api/device/current")
    await #expect(throws: VaporIdentity.Problem.self) {
        try await client.poll(request, now: request.expires)
    }
    #expect(await service.requests.count == 4)
}

@Test func vaporDoesNotOpenUnrecognizedURL() async throws {
    let date = Date()
    let service = TestVapor(date, forwarded: true)
    let client = VaporIdentity { try await service.respond($0) }
    await #expect(throws: VaporIdentity.Problem.self) { try await client.start(now: date) }
    #expect(await service.requests.count == 1)
}

@Test func vaporWarnsIfReleaseWasNotConfirmed() async throws {
    let date = Date()
    let service = TestVapor(date, revoke: false)
    let client = VaporIdentity { try await service.respond($0) }
    let request = try await client.start(now: date)
    _ = try await client.poll(request, now: date.addingTimeInterval(3))
    let approved = try await client.poll(request, now: date.addingTimeInterval(6))
    #expect(approved?.disconnected == false)
    #expect(await service.requests.count == 5)
}

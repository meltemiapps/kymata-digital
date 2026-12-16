// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Synchronization
import Testing
@testable import KymataCore

final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Seen: Sendable { let method, path: String, auth: String?, body: String }
    static let status = Mutex(200), body = Mutex("{}"), seen = Mutex<[Seen]>([])
    static func session(_ code: Int, _ json: String = "{}") -> URLSession {
        status.withLock { $0 = code }; body.withLock { $0 = json }; seen.withLock { $0 = [] }
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: c)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = Data()
        if let s = request.httpBodyStream {
            s.open(); var buf = [UInt8](repeating: 0, count: 1024)
            while case let n = s.read(&buf, maxLength: 1024), n > 0 { body.append(contentsOf: buf[0..<n]) }
        }
        let item = Seen(method: request.httpMethod ?? "", path: request.url?.path() ?? "",
                        auth: request.value(forHTTPHeaderField: "Authorization"), body: String(decoding: body, as: UTF8.self))
        Self.seen.withLock { $0.append(item) }
        let code = Self.status.withLock { $0 }
        if code == 0 { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.withLock { $0 }.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct BrandMeisterTests {
    @Test func decodesDeviceWithMixedTypes() async throws {
        let json = #"{"id":235123401,"callsign":"M0ABC","hardware":"MMDVM_HS_Hat","firmware":"1.5","tx":"438.8000","rx":438.8,"colorcode":"1","status":3,"lastKnownMaster":2341,"last_seen":"2026-12-12 10:00:00","city":null}"#
        let d = try await BrandMeisterClient(token: nil, session: StubProtocol.session(200, json)).device(235_123_401)
        #expect(d.id == 235_123_401 && d.callsign == "M0ABC" && d.colorCode == 1 && d.master == 2341 && d.city == "")
        #expect(StubProtocol.seen.withLock { $0.first?.path } == "/v2/device/235123401")
        #expect(StubProtocol.seen.withLock { $0.first?.auth } == nil)
    }
    @Test func decodesProfileShapes() throws {
        let a = #"{"staticSubscriptions":[{"talkgroup":"235","slot":"0","repeaterid":"1"}],"dynamicSubscriptions":[]}"#
        let b = #"{"staticSubscriptions":[],"dynamicSubscriptions":{"3":{"talkgroup":91,"slot":2}}}"#
        #expect(try BrandMeisterClient.decode(BMProfile.self, from: Data(a.utf8)).statics == [BMSubscription(talkgroup: 235, slot: 0)])
        #expect(try BrandMeisterClient.decode(BMProfile.self, from: Data(b.utf8)).dynamics == [BMSubscription(talkgroup: 91, slot: 2)])
    }
    @Test func badJSON() { #expect(throws: BMError.badResponse) { try BrandMeisterClient.decode(BMDevice.self, from: Data("<html>".utf8)) } }

    @Test(arguments: [(401, BMError.unauthorized), (403, .unauthorized), (404, .notFound), (429, .rateLimited), (500, .server(500)), (0, .offline)])
    func mapsErrors(_ code: Int, _ error: BMError) async {
        await #expect(throws: error) { try await BrandMeisterClient(token: "t", session: StubProtocol.session(code)).device(1) }
    }
    @Test func writesNeedToken() async {
        await #expect(throws: BMError.missingToken) {
            try await BrandMeisterClient(token: "", session: StubProtocol.session(200)).addStatic(91, slot: 0, device: 1)
        }
        #expect(StubProtocol.seen.withLock { $0.isEmpty })
    }
    @Test func talkgroupManagementRequests() async throws {
        let c = BrandMeisterClient(token: "secret", session: StubProtocol.session(200))
        try await c.addStatic(235, slot: 2, device: 235_123_401)
        try await c.removeStatic(235, slot: 2, device: 235_123_401)
        try await c.unlink(slot: 0, device: 235_123_401)
        let seen = StubProtocol.seen.withLock { $0 }
        #expect(seen.map(\.method) == ["POST", "DELETE", "GET", "GET"])
        #expect(seen.map(\.path) == ["/v2/device/235123401/talkgroup", "/v2/device/235123401/talkgroup/2/235",
                                     "/v2/device/235123401/action/dropCallRoute/0", "/v2/device/235123401/action/dropDynamicGroups/0"])
        #expect(seen.allSatisfy { $0.auth == "Bearer secret" })
        let body = try JSONDecoder().decode([String: Int].self, from: Data(seen[0].body.utf8))
        #expect(body == ["group": 235, "slot": 2])
    }
    @Test func lastHeardFrames() {
        #expect(LastHeardProtocol.parse(#"0{"sid":"x"}"#) == .open)
        #expect(LastHeardProtocol.parse(#"40{"sid":"y"}"#) == .connected)
        #expect(LastHeardProtocol.parse("2") == .ping)
        #expect(LastHeardProtocol.join(talkgroup: nil) == #"42["join","everything"]"#)
        #expect(LastHeardProtocol.join(talkgroup: 91) == #"42["join","dst_91"]"#)
        let frame = #"42["mqtt",{"topic":"LH","payload":"{\"SessionID\":\"abc\",\"ContextID\":\"\",\"SourceCall\":\"M0ABC\",\"SourceName\":\"Ann\",\"SourceID\":2351234,\"DestinationID\":91,\"DestinationName\":\"World-wide\",\"Start\":1765557000,\"Stop\":1765557005,\"CallTypes\":[\"Group\",\"Voice\"],\"Event\":\"Session-Stop\"}"}]"#
        guard case .call(let c) = LastHeardProtocol.parse(frame) else { Issue.record("not parsed"); return }
        #expect(c.callsign == "M0ABC" && c.talkgroup == 91 && c.duration == 5 && c.isGroupVoice)
        #expect(LastHeardProtocol.parse(#"42["mqtt",{"topic":"LH","payload":"nope"}]"#) == .other)
    }
}

@Suite struct LastHeardSocketTests {
    @Test func quietTalkgroupsDoNotTimeOut() {
        // TG 91 can be silent for longer than an ordinary request timeout; the server pings every 25 s.
        #expect(LastHeardStream.session.configuration.timeoutIntervalForRequest > 25)
    }
    @Test func joinsTheTalkgroupRoom() {
        #expect(LastHeardProtocol.join(talkgroup: 91) == #"42["join","dst_91"]"#)
        #expect(LastHeardProtocol.join(talkgroup: nil) == #"42["join","everything"]"#)
    }
}

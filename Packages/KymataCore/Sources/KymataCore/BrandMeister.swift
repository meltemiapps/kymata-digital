// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

// BrandMeister sends numbers as strings and blanks in places, so decoding is tolerant.
struct LossyInt: Decodable, Sendable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let d = try? c.decode(Double.self) { value = Int(exactly: d.rounded()) }
        else if let s = try? c.decode(String.self) { value = Int(s.trimmingCharacters(in: .whitespaces)) }
        else { value = nil }
    }
}
extension KeyedDecodingContainer {
    func int(_ key: Key) -> Int? { (try? decodeIfPresent(LossyInt.self, forKey: key))?.value }
    func text(_ key: Key) -> String { ((try? decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "" }
}

public struct BMDevice: Decodable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let callsign, hardware, firmware, tx, rx, city, linkname, lastSeen: String
    public let master, colorCode, status: Int?
    enum CodingKeys: String, CodingKey {
        case id, callsign, hardware, firmware, tx, rx, city, linkname, status, colorcode, lastKnownMaster
        case lastSeen = "last_seen"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.int(.id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Device without an ID")
        }
        self.id = id
        callsign = c.text(.callsign); hardware = c.text(.hardware); firmware = c.text(.firmware)
        tx = c.text(.tx); rx = c.text(.rx); city = c.text(.city); linkname = c.text(.linkname)
        lastSeen = c.text(.lastSeen)
        master = c.int(.lastKnownMaster); colorCode = c.int(.colorcode); status = c.int(.status)
    }
}

public struct BMSubscription: Decodable, Sendable, Hashable, Identifiable {
    public let talkgroup, slot: Int
    public var id: String { "\(talkgroup)-\(slot)" }
    enum CodingKeys: String, CodingKey { case talkgroup, slot }
    public init(talkgroup: Int, slot: Int) { self.talkgroup = talkgroup; self.slot = slot }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let tg = c.int(.talkgroup) else {
            throw DecodingError.dataCorruptedError(forKey: .talkgroup, in: c, debugDescription: "Missing talkgroup")
        }
        talkgroup = tg; slot = c.int(.slot) ?? 0
    }
}

/// `dynamicSubscriptions` and `timedSubscriptions` arrive as an array or as a keyed object.
struct FlexibleList<Element: Decodable & Sendable>: Decodable, Sendable {
    let items: [Element]
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let a = try? c.decode([Element].self) { items = a }
        else if let d = try? c.decode([String: Element].self) { items = d.sorted { $0.key < $1.key }.map(\.value) }
        else { items = [] }
    }
}

public struct BMProfile: Decodable, Sendable, Equatable {
    public let statics, dynamics: [BMSubscription]
    enum CodingKeys: String, CodingKey { case staticSubscriptions, dynamicSubscriptions }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        statics = (try? c.decodeIfPresent(FlexibleList<BMSubscription>.self, forKey: .staticSubscriptions))?.items ?? []
        dynamics = (try? c.decodeIfPresent(FlexibleList<BMSubscription>.self, forKey: .dynamicSubscriptions))?.items ?? []
    }
}

public struct BMMaster: Decodable, Sendable, Identifiable, Hashable {
    public let id: Int
    public let country, address: String
}

public enum BMError: Error, Equatable, Sendable {
    case missingToken, unauthorized, notFound, rateLimited, server(Int), badResponse, offline
}

/// Async client for BrandMeister's v2 ("Halligan") REST API.
public struct BrandMeisterClient: Sendable {
    public static let base = URL(string: "https://api.brandmeister.network/v2/")!
    let session: URLSession
    let token: String?

    public init(token: String?, session: URLSession = BrandMeisterClient.privateSession) {
        self.token = token.flatMap { $0.isEmpty ? nil : $0 }
        self.session = session
    }

    /// No cookies, cache or credentials are written to disk.
    public static let privateSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()

    func request(_ path: String, method: String = "GET", body: [String: Int]? = nil, auth: Bool) throws -> URLRequest {
        var r = URLRequest(url: Self.base.appending(path: path))
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if auth {
            guard let token else { throw BMError.missingToken }
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            r.httpBody = try JSONEncoder().encode(body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    @discardableResult
    func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch is URLError { throw BMError.offline }
        guard let http = response as? HTTPURLResponse else { throw BMError.badResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401, 403: throw BMError.unauthorized
        case 404: throw BMError.notFound
        case 429: throw BMError.rateLimited
        default: throw BMError.server(http.statusCode)
        }
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw BMError.badResponse }
    }

    public func device(_ id: Int) async throws -> BMDevice {
        try Self.decode(BMDevice.self, from: await send(request("device/\(id)", auth: false)))
    }
    public func profile(_ id: Int) async throws -> BMProfile {
        try Self.decode(BMProfile.self, from: await send(request("device/\(id)/profile", auth: false)))
    }
    public func masters() async throws -> [BMMaster] {
        try Self.decode([BMMaster].self, from: await send(request("master", auth: false)))
    }
    public func addStatic(_ talkgroup: Int, slot: Int, device: Int) async throws {
        try await send(request("device/\(device)/talkgroup", method: "POST",
                               body: ["group": talkgroup, "slot": slot], auth: true))
    }
    public func removeStatic(_ talkgroup: Int, slot: Int, device: Int) async throws {
        try await send(request("device/\(device)/talkgroup/\(slot)/\(talkgroup)", method: "DELETE", auth: true))
    }
    public func dropCall(slot: Int, device: Int) async throws {
        try await send(request("device/\(device)/action/dropCallRoute/\(slot)", auth: true))
    }
    public func dropDynamics(slot: Int, device: Int) async throws {
        try await send(request("device/\(device)/action/dropDynamicGroups/\(slot)", auth: true))
    }
    /// What keying TG 4000 does: end the current call, then leave every dynamic talkgroup.
    public func unlink(slot: Int, device: Int) async throws {
        try await dropCall(slot: slot, device: device)
        try await dropDynamics(slot: slot, device: device)
    }
}

// MARK: - Last heard

public struct HeardCall: Sendable, Identifiable, Equatable {
    public let id: String
    public let callsign, name, talkerAlias, talkgroupName, link: String
    public let sourceID, talkgroup: Int
    public let start: Date
    public let end: Date?
    public let isGroupVoice: Bool
    public init(id: String, callsign: String, name: String, talkerAlias: String, talkgroupName: String, link: String,
                sourceID: Int, talkgroup: Int, start: Date, end: Date?, isGroupVoice: Bool) {
        self.id = id; self.callsign = callsign; self.name = name; self.talkerAlias = talkerAlias
        self.talkgroupName = talkgroupName; self.link = link; self.sourceID = sourceID; self.talkgroup = talkgroup
        self.start = start; self.end = end; self.isGroupVoice = isGroupVoice
    }
    public var duration: TimeInterval? { end.map { max(0, $0.timeIntervalSince(start)) } }
}

/// The last-heard feed is Socket.IO v4 over one WebSocket. Clients must join a room to receive anything.
public enum LastHeardProtocol {
    public static let url = URL(string: "wss://api.brandmeister.network/lh/?EIO=4&transport=websocket")!

    public static func join(talkgroup: Int?) -> String {
        "42[\"join\",\"\(talkgroup.map { "dst_\($0)" } ?? "everything")\"]"
    }

    private struct Envelope: Decodable { let payload: String }
    private struct Event: Decodable {
        let name: String
        let envelope: Envelope?
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            name = try c.decode(String.self)
            envelope = c.isAtEnd ? nil : try? c.decode(Envelope.self)
        }
    }
    struct Payload: Decodable {
        let call: HeardCall?
        enum K: String, CodingKey {
            case SessionID, SourceCall, SourceName, SourceID, DestinationID, DestinationName, TalkerAlias, LinkName, Start, Stop, CallTypes
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            let id = c.text(.SessionID), callsign = c.text(.SourceCall).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty, !callsign.isEmpty, let tg = c.int(.DestinationID), let start = c.int(.Start), start > 0 else {
                call = nil; return
            }
            let types = (try? c.decodeIfPresent([String].self, forKey: .CallTypes)) ?? []
            let stop = c.int(.Stop) ?? 0
            call = HeardCall(id: id, callsign: callsign, name: c.text(.SourceName), talkerAlias: c.text(.TalkerAlias),
                             talkgroupName: c.text(.DestinationName), link: c.text(.LinkName),
                             sourceID: c.int(.SourceID) ?? 0, talkgroup: tg,
                             start: Date(timeIntervalSince1970: TimeInterval(start)),
                             end: stop > 0 ? Date(timeIntervalSince1970: TimeInterval(stop)) : nil,
                             isGroupVoice: types.contains("Group") && types.contains("Voice"))
        }
    }

    public enum Frame: Equatable, Sendable { case open, connected, ping, call(HeardCall), other }

    public static func parse(_ text: String) -> Frame {
        if text.hasPrefix("42") {
            guard let e = try? JSONDecoder().decode(Event.self, from: Data(text.dropFirst(2).utf8)), e.name == "mqtt",
                  let payload = e.envelope?.payload,
                  let call = (try? JSONDecoder().decode(Payload.self, from: Data(payload.utf8)))?.call else { return .other }
            return .call(call)
        }
        if text.hasPrefix("40") { return .connected }
        if text.hasPrefix("0") { return .open }
        return text == "2" ? .ping : .other
    }
}

public struct LastHeardStream: Sendable {
    public init() {}
    /// A quiet talkgroup can go minutes without a call, and the server pings every 25 seconds,
    /// so the socket must not give up after the 15 seconds that suit ordinary requests.
    public static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 90
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()
    /// Yields group voice calls until cancelled. Throws when the socket drops, and the caller decides when to retry.
    /// `joined` runs once the server has put the socket in the talkgroup's room.
    public func calls(talkgroup: Int?, joined: @escaping @Sendable () -> Void = {}) -> AsyncThrowingStream<HeardCall, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(200)) { continuation in
            let socket = Self.session.webSocketTask(with: LastHeardProtocol.url)
            let task = Task {
                socket.resume()
                do {
                    while !Task.isCancelled {
                        guard case .string(let text) = try await socket.receive() else { continue }
                        switch LastHeardProtocol.parse(text) {
                        case .open: try await socket.send(.string("40"))
                        case .connected: try await socket.send(.string(LastHeardProtocol.join(talkgroup: talkgroup))); joined()
                        case .ping: try await socket.send(.string("3"))
                        case .call(let call) where call.isGroupVoice: continuation.yield(call)
                        default: break
                        }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in
                task.cancel()
                socket.cancel(with: .goingAway, reason: nil)
            }
        }
    }
}

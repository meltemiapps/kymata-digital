// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

/// The small part of MQTT 3.1.1 needed to talk to a hotspot: connect, subscribe, publish at QoS 0.
public enum MQTT {
    static func string(_ s: String) -> [UInt8] {
        let b = Array(s.utf8.prefix(65_535)); var d: [UInt8] = []
        d.append16(UInt16(b.count)); return d + b
    }
    static func packet(_ header: UInt8, _ body: [UInt8]) -> [UInt8] {
        var n = body.count, length: [UInt8] = []
        repeat {
            let b = UInt8(n % 128); n /= 128
            length.append(n > 0 ? b | 0x80 : b)
        } while n > 0
        return [header] + length + body
    }
    static func connect(clientID: String, username: String, password: String) -> [UInt8] {
        var flags: UInt8 = 0x02, tail: [UInt8] = []
        if !username.isEmpty {
            flags |= 0x80; tail += string(username)
            if !password.isEmpty { flags |= 0x40; tail += string(password) }
        }
        return packet(0x10, string("MQTT") + [4, flags, 0, 60] + string(clientID) + tail)
    }
    static func subscribe(_ topics: [String]) -> [UInt8] { packet(0x82, [0, 1] + topics.flatMap { string($0) + [0] }) }
    static func publish(_ topic: String, _ payload: String) -> [UInt8] { packet(0x30, string(topic) + Array(payload.utf8)) }
    static let ping: [UInt8] = [0xC0, 0], disconnect: [UInt8] = [0xE0, 0]

    enum Incoming: Equatable { case accepted, refused, message(topic: String, payload: String), other }

    /// Removes whole packets from the front of a TCP buffer.
    static func take(from buffer: inout [UInt8]) -> Incoming? {
        guard buffer.count >= 2 else { return nil }
        var length = 0, shift = 0, i = 1
        while true {
            guard i < buffer.count else { return nil }
            length |= Int(buffer[i] & 0x7F) << shift; shift += 7; i += 1
            if buffer[i - 1] & 0x80 == 0 { break }
            if shift > 21 { buffer = []; return .other }
        }
        guard buffer.count >= i + length else { return nil }
        let type = buffer[0] >> 4, qos = buffer[0] >> 1 & 3, body = Array(buffer[i..<(i + length)])
        buffer.removeFirst(i + length)
        switch type {
        case 2: return body.count >= 2 && body[1] == 0 ? .accepted : .refused
        case 3:
            guard body.count >= 2 else { return .other }
            let t = Int(body.be16(0)), start = 2 + t + (qos > 0 ? 2 : 0)
            guard body.count >= start else { return .other }
            return .message(topic: String(decoding: body[2..<(2 + t)], as: UTF8.self),
                            payload: String(decoding: body[start...], as: UTF8.self))
        default: return .other
        }
    }
}

public struct HotspotConfig: Hashable, Codable, Sendable {
    public enum Interface: String, Codable, Sendable, CaseIterable { case mqtt, udp }
    public var interface: Interface, host: String, port: UInt16, name: String, username: String
    /// What kind of hotspot answers at `host`. Set when the app finds it; nil reads as Pi-Star.
    public var kind: HotspotKind?
    /// Current MMDVM-Host takes commands over MQTT (port 1883). Releases before that used UDP port 7642.
    public init(interface: Interface = .mqtt, host: String = "", port: UInt16 = 1883, name: String = "host", username: String = "") {
        self.interface = interface; self.host = host; self.port = port; self.name = name; self.username = username
    }
}

public struct HotspotActivity: Equatable, Sendable {
    public let mode, source, destination, action: String

    /// MMDVM-Host publishes `{"DMR": {"action": "start", "src_info": "...", ...}}` on `<name>/json`.
    public init?(json: String) {
        guard let top = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let (mode, value) = top.first, ["D-Star", "DMR", "YSF", "NXDN", "P25"].contains(mode),
              let v = value as? [String: Any], let action = v["action"] as? String else { return nil }
        func text(_ keys: String...) -> String {
            for k in keys {
                if let s = v[k] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty { return s.trimmingCharacters(in: .whitespaces) }
                if let n = v[k] as? Int { return String(n) }
            }
            return ""
        }
        self.mode = mode; self.action = action
        source = text("src_callsign", "src_info", "src_id"); destination = text("dst_callsign", "dst_id", "dg-id")
    }
}

/// Switches a Pi-Star or WPSD hotspot between modes and reports what it hears.
public actor HotspotControl {
    public enum Event: Equatable, Sendable { case connected, reply(Bool), activity(HotspotActivity), failed(LinkError) }
    public nonisolated let events: AsyncStream<Event>
    private let sink: AsyncStream<Event>.Continuation
    private let config: HotspotConfig, password: String
    private var tcp: NWConnection?, udp: UDPLink?, buffer: [UInt8] = [], tasks: [Task<Void, Never>] = [], ready = false

    public init(_ config: HotspotConfig, password: String = "") {
        self.config = config; self.password = password
        (events, sink) = AsyncStream.makeStream()
    }

    public static func command(for mode: RadioMode) -> String? {
        switch mode {
        case .dmr: "mode dmr"; case .dstar: "mode d-star"; case .ysf: "mode ysf"; case .nxdn: "mode nxdn"; case .m17: nil
        }
    }

    public func connect() {
        if config.interface == .udp {
            guard let link = try? UDPLink(host: config.host, port: config.port) else { return fail(.badAddress) }
            udp = link
            tasks.append(Task {
                for await d in link.packets {
                    if !self.ready { self.ready = true; self.sink.yield(.connected) }
                    self.sink.yield(.reply(d.starts(with: "OK")))
                }
                self.ended()
            })
            return
        }
        guard !config.host.isEmpty, let port = NWEndpoint.Port(rawValue: config.port), config.port > 0 else { return fail(.badAddress) }
        let c = NWConnection(host: NWEndpoint.Host(config.host), port: port, using: .tcp)
        tcp = c
        c.stateUpdateHandler = { [weak self] state in Task { await self?.changed(state) } }
        c.start(queue: DispatchQueue(label: "uk.co.meltemiapps.kymatadigital.mqtt"))
        tasks.append(Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, !self.ready { self.fail(.timedOut) }
        })
    }
    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready:
            write(MQTT.connect(clientID: "kymata-\(UInt32.random(in: 1000...9999))", username: config.username, password: password))
            read()
        case .failed: ended()
        default: break
        }
    }
    private func write(_ d: [UInt8]) { tcp?.send(content: Data(d), completion: .idempotent) }
    private func read() {
        tcp?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            Task { await self?.received(data, ended: done || error != nil) }
        }
    }
    private func received(_ data: Data?, ended isOver: Bool) {
        if let data { buffer += data }
        while let packet = MQTT.take(from: &buffer) {
            switch packet {
            case .accepted:
                ready = true
                write(MQTT.subscribe(["\(config.name)/json", "\(config.name)/response"]))
                sink.yield(.connected)
                tasks.append(Task {
                    while !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); self.write(MQTT.ping) }
                })
            case .refused: return fail(.wrongPassword)
            case .message(let topic, let payload):
                if topic.hasSuffix("/response") { sink.yield(.reply(payload.hasPrefix("OK"))) }
                else if let a = HotspotActivity(json: payload) { sink.yield(.activity(a)) }
            case .other: break
            }
        }
        if isOver { ended() } else { read() }
    }
    public func send(_ command: String) {
        if let udp { udp.send(Array(command.utf8)) } else if ready { write(MQTT.publish("\(config.name)/command", command)) }
    }
    private func ended() { if tcp != nil || udp != nil { fail(.unreachable) } }
    private func fail(_ e: LinkError) { sink.yield(.failed(e)); disconnect() }
    public func disconnect() {
        if ready, tcp != nil { write(MQTT.disconnect) }
        ready = false
        tcp?.cancel(); tcp = nil; udp?.close(); udp = nil
        tasks.forEach { $0.cancel() }; tasks = []
        sink.finish()
    }
}

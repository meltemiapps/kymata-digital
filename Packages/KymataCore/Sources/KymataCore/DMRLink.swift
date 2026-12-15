// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation

/// Homebrew repeater protocol, the hotspot login used by BrandMeister masters and other DMR networks.
public enum Homebrew {
    static func tagged(_ tag: String, _ id: Int, _ rest: [UInt8] = []) -> [UInt8] {
        var d = Array(tag.utf8); d.append32(UInt32(id)); return d + rest
    }
    static func login(_ id: Int) -> [UInt8] { tagged("RPTL", id) }
    static func authorise(_ id: Int, salt: [UInt8], password: String) -> [UInt8] {
        tagged("RPTK", id, Array(SHA256.hash(data: salt + Array(password.utf8))))
    }
    static func ping(_ id: Int) -> [UInt8] { tagged("RPTPING", id) }
    static func close(_ id: Int) -> [UInt8] { tagged("RPTCL", id) }

    /// Fixed-width configuration block, 302 bytes in all. No location is ever sent.
    static func configuration(_ id: Int, callsign: String) -> [UInt8] {
        func pad(_ s: String, _ n: Int) -> String { String(s.prefix(n)).padding(toLength: n, withPad: " ", startingAt: 0) }
        let text = pad(callsign, 8) + "438800000" + "438800000" + "01" + "01" + "0.000000" + "00.000000" + "000"
            + pad("", 20) + pad("Kymata Digital", 19) + "4" + pad("", 124) + pad("KymataDigital", 40) + pad("KymataDigital_iOS", 40)
        return tagged("RPTC", id, Array(text.utf8))
    }

    public struct Data: Equatable, Sendable {
        public var sequence: UInt8, source: Int, destination: Int, repeater: Int
        public var slot: Int, isGroup: Bool
        public enum Frame: Equatable, Sendable { case sync(UInt8), voiceSync, voice(UInt8) }
        public var frame: Frame, stream: UInt32, burst: [UInt8]

        func encoded() -> [UInt8] {
            var d = Array("DMRD".utf8); d.append(sequence)
            d.append24(source); d.append24(destination); d.append32(UInt32(repeater))
            var flags: UInt8 = (slot == 2 ? 0x80 : 0) | (isGroup ? 0 : 0x40)
            switch frame {
            case .sync(let type): flags |= 0x20 | type
            case .voiceSync: flags |= 0x10
            case .voice(let n): flags |= n
            }
            d.append(flags); d.append32(stream)
            return d + burst + [0, 0]
        }
        init(sequence: UInt8, source: Int, destination: Int, repeater: Int, slot: Int, isGroup: Bool, frame: Frame, stream: UInt32, burst: [UInt8]) {
            self.sequence = sequence; self.source = source; self.destination = destination; self.repeater = repeater
            self.slot = slot; self.isGroup = isGroup; self.frame = frame; self.stream = stream; self.burst = burst
        }
        init?(_ d: [UInt8]) {
            guard d.count >= 53, d.starts(with: "DMRD") else { return nil }
            sequence = d[4]; source = d.be24(5); destination = d.be24(8)
            repeater = Int(d.be16(11)) << 16 | Int(d.be16(13))
            slot = d[15] & 0x80 != 0 ? 2 : 1; isGroup = d[15] & 0x40 == 0
            if d[15] & 0x20 != 0 { frame = .sync(d[15] & 0x0F) }
            else if d[15] & 0x10 != 0 { frame = .voiceSync } else { frame = .voice(d[15] & 0x0F) }
            stream = UInt32(d.be16(16)) << 16 | UInt32(d.be16(18)); burst = Array(d[20..<53])
        }
    }
}

/// DMR voice: a Homebrew network session with an AMBE chip on the local network doing the voice coding.
public actor DMRLink: VoiceLink {
    public struct Config: Sendable {
        public var master: Endpoint, vocoder: Endpoint, callsign: String, dmrID: Int, hotspotID: Int, password: String
        public init(master: Endpoint, vocoder: Endpoint, callsign: String, dmrID: Int, hotspotID: Int, password: String) {
            self.master = master; self.vocoder = vocoder; self.callsign = callsign
            self.dmrID = dmrID; self.hotspotID = hotspotID; self.password = password
        }
    }
    private enum Stage { case login, authorise, configure, running }

    public nonisolated let events: AsyncStream<LinkEvent>
    private let sink: AsyncStream<LinkEvent>.Continuation
    private let config: Config
    private var talkgroup: Int
    private var socket: UDPLink?, chip: AMBEServer?
    private var tasks: [Task<Void, Never>] = []
    private var stage = Stage.login, salt: [UInt8] = [], lastPong = ContinuousClock.now
    private var rxStream: UInt32?, rxLast = ContinuousClock.now

    private struct Transmission {
        let stream = UInt32.random(in: 1...UInt32.max), destination: Int, fragments: [[Bool]]
        var sequence: UInt8 = 0, burstIndex = 0, held: [UInt8] = [], pending = 0, ending = false
    }
    private var tx: Transmission?

    public init(_ config: Config, talkgroup: Int) {
        self.config = config; self.talkgroup = talkgroup
        (events, sink) = AsyncStream.makeStream()
    }

    public func select(talkgroup: Int) { self.talkgroup = talkgroup }

    public func connect() async {
        do {
            let chip = try AMBEServer(config.vocoder)
            self.chip = chip
            try await chip.start(.dmr)
            guard self.chip != nil else { return }
            tasks.append(Task { for await r in chip.output { self.vocoder(r) } })
            let socket = try UDPLink(host: config.master.host, port: config.master.port)
            self.socket = socket
            tasks.append(Task { for await p in socket.packets { self.receive(p) } ; self.socketEnded() })
            tasks.append(Task { await self.run() })
        } catch { fail(error) }
    }

    private func run() async {
        for _ in 0..<15 where stage != .running {
            resend()
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
        }
        guard stage == .running else { return fail(.timedOut) }
        var beat = 0
        while !Task.isCancelled {
            if beat % 10 == 0 { socket?.send(Homebrew.ping(config.hotspotID)) }
            beat += 1
            try? await Task.sleep(for: .milliseconds(500))
            if rxStream != nil, ContinuousClock.now - rxLast > .seconds(1) { endReceive() }
            if ContinuousClock.now - lastPong > .seconds(40) { return fail(.timedOut) }
        }
    }
    private func resend() {
        switch stage {
        case .login: socket?.send(Homebrew.login(config.hotspotID))
        case .authorise: socket?.send(Homebrew.authorise(config.hotspotID, salt: salt, password: config.password))
        case .configure: socket?.send(Homebrew.configuration(config.hotspotID, callsign: config.callsign))
        case .running: break
        }
    }
    private func socketEnded() { if socket != nil { fail(.unreachable) } }
    private func fail(_ e: LinkError) { sink.yield(.failed(e)); close() }
    public func disconnect() { close() }
    private func close() {
        if stage == .running { socket?.send(Homebrew.close(config.hotspotID)) }
        stage = .login; tx = nil
        let (s, c) = (socket, chip); socket = nil; chip = nil
        s?.close()
        if let c { Task { await c.stop() } }
        tasks.forEach { $0.cancel() }; tasks = []
        sink.finish()
    }

    private func receive(_ d: [UInt8]) {
        if d.starts(with: "RPTACK") {
            switch stage {
            case .login where d.count >= 10: salt = Array(d[6..<10]); stage = .authorise; resend()
            case .authorise: stage = .configure; resend()
            case .configure: stage = .running; lastPong = .now; sink.yield(.linked(config.master.host))
            default: break
            }
        } else if d.starts(with: "MSTPONG") { lastPong = .now
        } else if d.starts(with: "MSTNAK") { fail(stage == .authorise ? .wrongPassword : .refused)
        } else if d.starts(with: "MSTCL") { fail(.closed)
        } else if let p = Homebrew.Data(d), stage == .running { voice(p) }
    }

    private func voice(_ p: Homebrew.Data) {
        guard tx == nil else { return }
        if case .sync(let type) = p.frame {
            if type == DMRBurst.Kind.terminator.rawValue, p.stream == rxStream { endReceive() }
            guard type == DMRBurst.Kind.voiceHeader.rawValue else { return }
        }
        if rxStream != p.stream {
            if rxStream != nil { endReceive() }
            rxStream = p.stream
            sink.yield(.receiving(call: "", sourceID: p.source, target: p.isGroup ? "TG \(p.destination)" : "ID \(p.destination)"))
        }
        rxLast = .now
        if case .sync = p.frame { return }
        guard let chip else { return }
        let frames = DMRBurst.vocoderFrames(p.burst)
        Task { for f in frames { await chip.decode(f) } }
    }
    private func endReceive() { rxStream = nil; sink.yield(.receiveEnded) }

    private func vocoder(_ reply: AMBEPacket.Reply) {
        switch reply {
        case .speech(let pcm): if tx == nil { sink.yield(.audio(pcm)) }
        case .channel(let frame):
            guard tx != nil else { return }
            tx!.pending = max(0, tx!.pending - 1)
            tx!.held += frame
            if tx!.held.count >= 27 { sendBurst() }
            if tx!.ending, tx!.pending == 0 { finish() }
        default: break
        }
    }

    // MARK: Transmit

    private func post(_ frame: Homebrew.Data.Frame, _ burst: [UInt8]) {
        guard let t = tx else { return }
        socket?.send(Homebrew.Data(sequence: t.sequence, source: config.dmrID, destination: t.destination, repeater: config.hotspotID,
                                   slot: 2, isGroup: true, frame: frame, stream: t.stream, burst: burst).encoded())
        tx!.sequence &+= 1
    }
    private func control(_ kind: DMRBurst.Kind) {
        guard let t = tx else { return }
        post(.sync(kind.rawValue), DMRBurst.control(kind, source: config.dmrID, destination: t.destination, group: true))
    }
    private func open(_ destination: Int) {
        let lc = DMRBurst.linkControl(source: config.dmrID, destination: destination, group: true)
        tx = Transmission(destination: destination, fragments: DMRBurst.embeddedFragments(lc))
        control(.voiceHeader)
    }
    public func beginTransmit() { if stage == .running { open(talkgroup) } }
    public func send(_ pcm: [Int16]) async {
        guard let t = tx, !t.ending, let chip else { return }
        tx!.pending += 1
        await chip.encode(pcm)
    }
    public func endTransmit() async {
        guard let stream = tx?.stream else { return }
        tx!.ending = true
        if tx!.pending == 0 { return finish() }
        try? await Task.sleep(for: .milliseconds(400))
        if tx?.stream == stream { finish() }
    }
    private func sendBurst() {
        guard let t = tx else { return }
        let i = t.burstIndex
        post(i == 0 ? .voiceSync : .voice(UInt8(i)), DMRBurst.voice(Array(t.held[0..<27]), index: i, fragments: t.fragments))
        tx!.held.removeFirst(27); tx!.burstIndex = (i + 1) % 6
    }
    private func finish() {
        guard tx != nil else { return }
        if !tx!.held.isEmpty {
            while tx!.held.count < 27 { tx!.held += DMRBurst.silence }
            sendBurst()
        }
        control(.terminator); tx = nil
    }

    /// A brief silent call to TG 4000, which makes the master drop this hotspot's dynamic talkgroups.
    public func unlink() async {
        guard stage == .running, tx == nil else { return }
        open(Talkgroup.disconnect)
        for _ in 0..<6 {
            guard tx != nil else { return }
            tx!.held = DMRBurst.silence + DMRBurst.silence + DMRBurst.silence
            sendBurst()
            try? await Task.sleep(for: .milliseconds(60))
        }
        finish()
    }
}

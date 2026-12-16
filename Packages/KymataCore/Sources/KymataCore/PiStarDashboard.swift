// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation

/// The kinds of hotspot the app can read without any change on the hotspot.
public enum HotspotKind: String, Codable, Sendable, CaseIterable {
    /// Pi-Star and WPSD both serve the MMDVMHost dashboard on port 80, read-only and with no login.
    case piStar, wpsd
    /// SharkRF openSPOT answers its published HTTP API after a login with its web password.
    case openSpot
    public var name: String {
        switch self { case .piStar: "Pi-Star"; case .wpsd: "WPSD"; case .openSpot: "openSPOT" }
    }
    public var needsPassword: Bool { self == .openSpot }
}

/// One call the hotspot passed on.
public struct HotspotHeard: Equatable, Sendable, Identifiable {
    public let time, mode, callsign, target, source: String
    /// Seconds, or nil while the station is still transmitting.
    public var duration: Double?
    public let loss, ber: String
    public let isData: Bool
    public var id: String { "\(time)-\(callsign)-\(target)" }
    public var isLive: Bool { duration == nil && !isData }
    public var talkgroup: Int? { Int(target.replacingOccurrences(of: "TG", with: "").trimmingCharacters(in: .whitespaces)) }
    public var isRF: Bool { source == "RF" }
    public init(time: String, mode: String, callsign: String, target: String, source: String, duration: Double?, loss: String = "", ber: String = "", isData: Bool = false) {
        self.time = time; self.mode = mode; self.callsign = callsign; self.target = target; self.source = source
        self.duration = duration; self.loss = loss; self.ber = ber; self.isData = isData
    }
}

/// What the hotspot says about itself.
public struct HotspotStatus: Equatable, Sendable {
    /// Such as "Listening DMR", "RX DMR", "Standby: DMR" or "In call", in the hotspot's own words.
    public let state: String
    public let tx, rx, firmware, dmrID, colorCode: String?
    /// The network server it is linked to, such as "BM 2341 United Ki..", and the modes switched on.
    public var master: String?, modes: [String] = []
    /// Pi-Star leaves the state blank while nothing is happening.
    public var isIdle: Bool { state.isEmpty }
    public init(state: String, tx: String? = nil, rx: String? = nil, firmware: String? = nil, dmrID: String? = nil, colorCode: String? = nil,
                master: String? = nil, modes: [String] = []) {
        self.state = state; self.tx = tx; self.rx = rx; self.firmware = firmware; self.dmrID = dmrID; self.colorCode = colorCode
        self.master = master; self.modes = modes
    }
}

public enum DashboardError: Error, Equatable, Sendable {
    case badAddress, unreachable, notADashboard, needsPassword, wrongPassword
}

// MARK: - Pi-Star and WPSD

/// Reads the pages the Pi-Star and WPSD dashboards load into their own home page:
/// mmdvmhost/lh.php (last heard), repeaterinfo.php (Pi-Star) and radioinfo.php (WPSD).
public enum PiStarDashboard {
    public static func lastHeardURL(_ host: String) -> URL? { url(host, "/mmdvmhost/lh.php") }
    public static func statusURL(_ host: String) -> URL? { url(host, "/mmdvmhost/repeaterinfo.php") }
    public static func radioInfoURL(_ host: String) -> URL? { url(host, "/mmdvmhost/radioinfo.php") }

    public static func url(_ host: String, _ path: String) -> URL? {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["http://", "https://"] where h.lowercased().hasPrefix(prefix) { h.removeFirst(prefix.count) }
        while h.hasSuffix("/") { h.removeLast() }
        guard !h.isEmpty, !h.contains("/"), !h.contains(" ") else { return nil }
        return URL(string: "http://\(h)\(path)")
    }

    enum Column { case time, callsign, mode, target, source, duration, loss, ber }

    /// Pi-Star and WPSD put the columns in different orders, and WPSD adds country and name.
    /// The tooltip in each heading is English in every language, so it names the column.
    static func column(_ heading: String) -> Column? {
        let h = heading.lowercased()
        let order: [(String, Column)] = [("received from source", .source), ("duration", .duration), ("packet loss", .loss), ("bit error", .ber),
                                         ("transmitted mode", .mode), ("target", .target), ("callsign", .callsign), ("time", .time)]
        return order.first { h.contains($0.0) }?.1
    }

    public static func parseLastHeard(_ html: String) -> [HotspotHeard] {
        let rows = table(html)
        guard let header = rows.first(where: \.isHeader) else { return [] }
        var at: [Column: Int] = [:]
        for (i, h) in header.cells.enumerated() { if let c = column(h), at[c] == nil { at[c] = i } }
        // Pi-Star's order, for a dashboard whose headings say nothing useful.
        if at[.callsign] == nil || at[.time] == nil {
            at = [.time: 0, .mode: 1, .callsign: 2, .target: 3, .source: 4, .duration: 5, .loss: 6, .ber: 7]
        }
        return rows.filter { !$0.isHeader }.compactMap { row in
            func cell(_ c: Column) -> String { at[c].flatMap { $0 < row.cells.count ? row.cells[$0] : nil } ?? "" }
            let callsign = cleanCallsign(cell(.callsign)), time = cell(.time), tail = cell(.duration)
            guard !callsign.isEmpty, !time.isEmpty, !cell(.mode).isEmpty else { return nil }
            let isData = tail.hasSuffix("Data") || tail == "POCSAG"
            let live = tail.hasPrefix("TX") || tail.isEmpty
            return HotspotHeard(time: time, mode: cell(.mode), callsign: callsign, target: cell(.target), source: cell(.source),
                                duration: isData ? 0 : live ? nil : Double(tail) ?? 0,
                                loss: cell(.loss), ber: cell(.ber), isData: isData)
        }
    }

    /// Pi-Star's radio panel is a table of headings and values; WPSD's is a row of headings over a row of values.
    public static func parseStatus(_ html: String) -> HotspotStatus? {
        var pairs: [String: String] = [:]
        for m in matches(#"<th[^>]*>\s*([^<]+?)\s*</th>\s*<td[^>]*>(.*?)</td>"#, html) where pairs[m[0]] == nil { pairs[m[0]] = text(m[1]) }
        // A blank Trx cell is how Pi-Star shows an idle hotspot, so the radio panel itself is the sign it was read.
        if let state = pairs["Trx"], !state.isEmpty || pairs["Tx"] != nil || pairs["DMR ID"] != nil {
            func get(_ k: String) -> String? { pairs[k].flatMap { $0.isEmpty ? nil : $0 } }
            let master = matches(#">\s*DMR Master\s*</th>\s*</tr>\s*<tr[^>]*>\s*<td[^>]*>(.*?)</td>"#, html).first.map { text($0[0]) }
            return HotspotStatus(state: state, tx: get("Tx"), rx: get("Rx"), firmware: get("FW"), dmrID: get("DMR ID"), colorCode: get("DMR CC"),
                                 master: master.flatMap { $0.isEmpty ? nil : $0 }, modes: enabledModes(html))
        }
        let heads = matches(#"class="divTableHeadCell"[^>]*>(.*?)</div>"#, html).map { text($0[0]) }
        let values = matches(#"class="divTableCell[^"]*"[^>]*>(.*?)</div>"#, html).map { text($0[0]) }
        guard let i = heads.firstIndex(of: "Radio Status"), i < values.count else { return nil }
        var info: [String: String] = [:]
        for (k, h) in heads[i...].enumerated() where i + k < values.count && info[h] == nil { info[h] = values[i + k] }
        guard let state = info["Radio Status"], !state.isEmpty else { return nil }
        return HotspotStatus(state: state, tx: info["TX Freq."], rx: info["RX Freq."], firmware: info["Modem Firmware"])
    }

    /// Pi-Star paints a switched-on mode green (#0b0) in its "Modes Enabled" table.
    static func enabledModes(_ html: String) -> [String] {
        guard let start = html.range(of: "Modes Enabled") else { return [] }
        let rest = String(html[start.upperBound...]); let end = rest.range(of: "</table>")?.lowerBound ?? rest.endIndex
        return matches(#"<td[^>]*background:\s*#0b0[^>]*>(.*?)</td>"#, String(rest[..<end])).map { text($0[0]) }.filter { !$0.isEmpty }
    }

    /// The home page title is "<callsign> - Digital Voice Dashboard"; WPSD credits W0CHP on the page.
    public static func identify(home html: String) -> (kind: HotspotKind, callsign: String?) {
        let kind: HotspotKind = html.contains("WPSD") || html.contains("W0CHP") ? .wpsd : .piStar
        let title = matches(#"<title>(.*?)</title>"#, html).first.map { text($0[0]) } ?? ""
        let call = title.components(separatedBy: " - ").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return (kind, call.isEmpty || call.contains(" ") || call.count > 10 ? nil : call)
    }

    struct Row { var cells: [String]; var isHeader: Bool }

    static func table(_ html: String) -> [Row] {
        matches(#"<tr[^>]*>(.*?)</tr>"#, html).compactMap { r in
            var cells: [String] = [], headers = 0
            for c in matches(#"<t([hd])(\s[^>]*)?>(.*?)</t[hd]>"#, r[0]) {
                if c[0].lowercased() == "h" { headers += 1 }
                cells.append(text(c[2]))
                let span = matches(#"colspan\s*=\s*['"]?(\d+)"#, c[1]).first.flatMap { Int($0[0]) } ?? 1
                if span > 1 { cells += Array(repeating: "", count: min(span, 10) - 1) }
            }
            return cells.isEmpty ? nil : Row(cells: cells, isHeader: headers > 0 && headers == cells.count)
        }
    }

    static func matches(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in
            (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
        }
    }

    static func cleanCallsign(_ s: String) -> String {
        // The dashboard adds an APRS "(GPS)" link and splits a D-STAR suffix into its own element.
        s.replacingOccurrences(of: #"\(\s*GPS\s*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*/\s*"#, with: "/", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func text(_ html: String) -> String {
        var s = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&nbsp", " "), ("&#40;", "("), ("&#41;", ")"), ("&infin;", "∞"), ("&lt;", "<"), ("&gt;", ">"),
                               ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&amp;", "&")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: - openSPOT

/// SharkRF's published openSPOT HTTP API (github.com/sharkrf/osp-http-api).
public enum OpenSpotAPI {
    public static func digest(token: String, password: String) -> String {
        SHA256.hash(data: Data((token + password).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static let states = [0: "Standby", 1: "In call", 2: "No connector set", 3: "Connecting", 4: "Modem starting",
                                5: "Modem disconnected", 6: "Modem version mismatch", 7: "Updating modem firmware"]

    public struct Call: Equatable, Sendable {
        public let destination, source: String
        public let flags: Int
        public var isData: Bool { flags & 1 != 0 }
        public var isRF: Bool { flags & 2 != 0 }
        public var isPrivate: Bool { flags & 4 != 0 }
        public var isStart: Bool { flags & 8 != 0 }
        public var mode: String {
            if flags & (1 << 10) != 0 { return flags & (1 << 6) != 0 ? "DMR TS2" : "DMR TS1" }
            if flags & (1 << 11) != 0 { return "YSF" }
            if flags & (1 << 12) != 0 { return "D-Star" }
            return ""
        }
        public var target: String {
            guard flags & (1 << 10) != 0 else { return destination }
            return isPrivate ? destination : "TG \(destination)"
        }
    }

    public static func calls(_ json: Any?) -> [Call] {
        guard let d = json as? [String: Any], let list = d["callinfo"] as? [[Any]] else { return [] }
        return list.compactMap { e in
            guard e.count >= 3, let flags = (e[2] as? NSNumber)?.intValue else { return nil }
            return Call(destination: "\(e[0])", source: "\(e[1])", flags: flags)
        }
    }

    public static func mhz(_ hz: Any?) -> String? {
        guard let v = (hz as? NSNumber)?.doubleValue, v > 0 else { return nil }
        return String(format: "%.6f MHz", v / 1_000_000)
    }
}

// MARK: - Readers

public protocol HotspotReader: Sendable {
    func read() async throws(DashboardError) -> (status: HotspotStatus?, heard: [HotspotHeard])
}

public enum Hotspots {
    public static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 6
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    public static func reader(_ kind: HotspotKind, host: String, password: String) -> any HotspotReader {
        kind == .openSpot ? OpenSpotReader(host: host, password: password) : DashboardReader(host: host)
    }

    static func get(_ url: URL, session: URLSession, timeout: TimeInterval? = nil, bearer: String? = nil, body: Data? = nil) async throws -> (Int, Data) {
        var r = URLRequest(url: url)
        if let timeout { r.timeoutInterval = timeout }
        if let bearer { r.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body { r.httpMethod = "POST"; r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: r)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

public struct DashboardReader: HotspotReader {
    let host: String, session: URLSession
    public init(host: String, session: URLSession = Hotspots.session) { self.host = host; self.session = session }

    public func read() async throws(DashboardError) -> (status: HotspotStatus?, heard: [HotspotHeard]) {
        guard let lh = PiStarDashboard.lastHeardURL(host), let info = PiStarDashboard.statusURL(host),
              let radio = PiStarDashboard.radioInfoURL(host) else { throw .badAddress }
        async let a = page(lh), b = page(info)
        let (heardPage, infoPage) = (try? await a, try? await b)
        guard let heardPage else { throw .unreachable }
        var status = infoPage.flatMap(PiStarDashboard.parseStatus)
        if status == nil, let w = try? await page(radio) { status = PiStarDashboard.parseStatus(w) }
        guard status != nil || heardPage.localizedCaseInsensitiveContains("<table") else { throw .notADashboard }
        return (status, PiStarDashboard.parseLastHeard(heardPage))
    }

    private func page(_ url: URL) async throws -> String {
        let (code, data) = try await Hotspots.get(url, session: session)
        guard code == 200 else { throw DashboardError.notADashboard }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Logs in once, then keeps its own list of calls from the events each status poll returns.
public actor OpenSpotReader: HotspotReader {
    let host, password: String, session: URLSession
    private var jwt: String?, heard: [HotspotHeard] = [], started: [String: Date] = [:]
    private var frequency: String?
    public init(host: String, password: String, session: URLSession = Hotspots.session) {
        self.host = host; self.password = password; self.session = session
    }

    public func read() async throws(DashboardError) -> (status: HotspotStatus?, heard: [HotspotHeard]) {
        guard PiStarDashboard.url(host, "/") != nil else { throw .badAddress }
        guard !password.isEmpty else { throw .needsPassword }
        if jwt == nil { try await login() }
        var (code, data) = (0, Data())
        do { (code, data) = try await call("/status.cgi") } catch { throw .unreachable }
        if code == 403 { jwt = nil; try await login(); do { (code, data) = try await call("/status.cgi") } catch { throw .unreachable } }
        guard code == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw .notADashboard }
        for c in OpenSpotAPI.calls(json) { apply(c) }
        if frequency == nil, let (fc, fd) = try? await call("/modemfreq.cgi"), fc == 200,
           let f = try? JSONSerialization.jsonObject(with: fd) as? [String: Any] { frequency = OpenSpotAPI.mhz(f["tx_frequency"]) }
        let code_ = (json["status"] as? NSNumber)?.intValue ?? -1
        var state = OpenSpotAPI.states[code_] ?? "Unknown"
        if let to = json["connected_to"] as? String, !to.isEmpty, code_ <= 1 { state += " · \(to)" }
        return (HotspotStatus(state: state, tx: frequency), heard)
    }

    private func login() async throws(DashboardError) {
        guard let tok = PiStarDashboard.url(host, "/gettok.cgi"), let log = PiStarDashboard.url(host, "/login.cgi") else { throw .badAddress }
        guard let (c1, d1) = try? await Hotspots.get(tok, session: session) else { throw .unreachable }
        guard c1 == 200, let token = (try? JSONSerialization.jsonObject(with: d1) as? [String: Any])?["token"] as? String else { throw .notADashboard }
        let body = try? JSONSerialization.data(withJSONObject: ["token": token, "digest": OpenSpotAPI.digest(token: token, password: password)])
        guard let (c2, d2) = try? await Hotspots.get(log, session: session, body: body) else { throw .unreachable }
        if c2 == 401 { throw .wrongPassword }
        guard c2 == 200, let j = (try? JSONSerialization.jsonObject(with: d2) as? [String: Any])?["jwt"] as? String else { throw .notADashboard }
        jwt = j
    }

    private func call(_ path: String) async throws -> (Int, Data) {
        guard let u = PiStarDashboard.url(host, path) else { throw DashboardError.badAddress }
        return try await Hotspots.get(u, session: session, bearer: jwt)
    }

    private func apply(_ c: OpenSpotAPI.Call) {
        let key = "\(c.source)>\(c.destination)"
        if c.isStart {
            started[key] = .now
            heard.removeAll { $0.isLive && $0.callsign == c.source && $0.target == c.target }
            heard.insert(HotspotHeard(time: Date.now.formatted(date: .omitted, time: .standard), mode: c.mode, callsign: c.source, target: c.target,
                                      source: c.isRF ? "RF" : "Net", duration: c.isData ? 0 : nil, isData: c.isData), at: 0)
        } else if let i = heard.firstIndex(where: { $0.isLive && $0.callsign == c.source && $0.target == c.target }) {
            heard[i].duration = (started.removeValue(forKey: key).map { Date.now.timeIntervalSince($0) } ?? 0).rounded()
        }
        if heard.count > 50 { heard.removeLast(heard.count - 50) }
    }
}

// MARK: - Finding hotspots

public struct FoundHotspot: Hashable, Sendable, Identifiable {
    public let host: String, kind: HotspotKind, callsign: String?
    public var id: String { host }
    public init(host: String, kind: HotspotKind, callsign: String? = nil) { self.host = host; self.kind = kind; self.callsign = callsign }
}

public enum HotspotFinder {
    /// The names hotspots usually give themselves, tried before the scan.
    public static let knownNames = ["pi-star.local", "wpsd.local", "openspot.local"]

    /// Asks one address what it is. A Pi-Star or WPSD dashboard answers lh.php with its table;
    /// an openSPOT answers gettok.cgi without a login.
    public static func probe(_ host: String, session: URLSession = Hotspots.session, timeout: TimeInterval = 2) async -> FoundHotspot? {
        if let lh = PiStarDashboard.lastHeardURL(host), let (code, data) = try? await Hotspots.get(lh, session: session, timeout: timeout), code == 200 {
            let page = String(decoding: data, as: UTF8.self)
            if page.range(of: "callsign", options: .caseInsensitive) != nil, page.range(of: "<table", options: .caseInsensitive) != nil {
                var kind = HotspotKind.piStar, call: String?
                if let home = PiStarDashboard.url(host, "/"), let (c, d) = try? await Hotspots.get(home, session: session, timeout: timeout + 2), c == 200 {
                    (kind, call) = PiStarDashboard.identify(home: String(decoding: d, as: UTF8.self))
                }
                return FoundHotspot(host: host, kind: kind, callsign: call)
            }
        }
        if let tok = PiStarDashboard.url(host, "/gettok.cgi"), let (code, data) = try? await Hotspots.get(tok, session: session, timeout: timeout), code == 200,
           (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["token"] != nil {
            return FoundHotspot(host: host, kind: .openSpot)
        }
        return nil
    }

    /// Every address on this device's own network, up to one /24. This device stays in: asking it costs nothing.
    public static func addresses(ip: UInt32, mask: UInt32) -> [String] {
        let mask = max(mask, 0xFFFF_FF00)
        let net = ip & mask, broadcast = net | ~mask
        guard broadcast > net + 1 else { return [] }
        return (net + 1 ..< broadcast).map { a in
            [24, 16, 8, 0].map { String((a >> $0) & 0xFF) }.joined(separator: ".")
        }
    }

    /// This device's IPv4 address and mask on Wi-Fi or Ethernet.
    public static func localNetwork() -> (ip: UInt32, mask: UInt32)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var best: (UInt32, UInt32)?
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), let m = i.ifa_netmask,
                  i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: i.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let ip = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = m.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            // Private ranges only: never scan a public network.
            let isPrivate = ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8
            guard isPrivate else { continue }
            if best == nil || name == "en0" { best = (ip, mask) }
        }
        return best
    }

    /// Looks at the usual names, then every address on this network, 32 at a time. Reports each find as it comes.
    public static func scan(extra: [String] = [], session: URLSession = Hotspots.session,
                            progress: @escaping @Sendable (Double) -> Void = { _ in },
                            found: @escaping @Sendable (FoundHotspot) -> Void) async {
        var hosts = extra + knownNames
        if let n = localNetwork() { hosts += addresses(ip: n.ip, mask: n.mask) }
        var seen = Set<String>(), done = 0
        let total = Double(hosts.count)
        await withTaskGroup(of: FoundHotspot?.self) { group in
            var next = hosts.makeIterator()
            func add() -> Bool { guard let h = next.next() else { return false }; group.addTask { await probe(h, session: session) }; return true }
            for _ in 0..<32 { if !add() { break } }
            while let r = await group.next() {
                done += 1; progress(Double(done) / total)
                if let r, seen.insert(r.callsign.map { "\(r.kind)-\($0)" } ?? r.host).inserted { found(r) }
                if Task.isCancelled { group.cancelAll(); return }
                _ = add()
            }
        }
    }
}

/// A plain-text record of what the hotspot's pages returned, for the operator to share when the app can't read them.
/// It holds the pages as the hotspot sent them and what the app made of them. No password or login token goes in it.
public enum HotspotReport {
    public static let pagesFor: [HotspotKind: [String]] = [
        .piStar: ["/", "/mmdvmhost/lh.php", "/mmdvmhost/repeaterinfo.php", "/mmdvmhost/radioinfo.php", "/mmdvmhost/localtx.php"],
        .wpsd: ["/", "/mmdvmhost/lh.php", "/mmdvmhost/repeaterinfo.php", "/mmdvmhost/radioinfo.php", "/mmdvmhost/localtx.php"],
        .openSpot: ["/", "/gettok.cgi"],
    ]
    static let limit = 60_000

    public static func make(kind: HotspotKind, host: String, password: String, app: String,
                            session: URLSession = Hotspots.session) async -> String {
        var out = ["Kymata Digital \(app) hotspot report", "Type: \(kind.name)", "Address: \(host)", "Time: \(Date().formatted(.iso8601))", ""]
        do {
            let page = try await Hotspots.reader(kind, host: host, password: password).read()
            out.append("Read: status \(page.status.map { "\($0)" } ?? "none"), \(page.heard.count) calls")
            for h in page.heard.prefix(5) { out.append("  \(h)") }
        } catch { out.append("Read failed: \(error)") }
        for path in pagesFor[kind] ?? [] {
            out.append(""); out.append("===== \(path)")
            guard let url = PiStarDashboard.url(host, path) else { out.append("bad address"); continue }
            do {
                let (code, data) = try await Hotspots.get(url, session: session)
                var body = String(decoding: data, as: UTF8.self)
                if body.count > limit { body = String(body.prefix(limit)) + "\n[cut at \(limit) characters]" }
                out.append("HTTP \(code), \(data.count) bytes"); out.append(body)
            } catch { out.append("failed: \(error.localizedDescription)") }
        }
        return out.joined(separator: "\n")
    }
}

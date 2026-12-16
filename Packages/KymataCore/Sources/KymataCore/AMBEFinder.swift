// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// An AMBE chip that answered on the local network.
public struct FoundVocoder: Hashable, Sendable {
    public let host: String, port: UInt16, product: String
    public init(host: String, port: UInt16, product: String) { self.host = host; self.port = port; self.product = product }
}

/// Looks for AMBEserver on this device's own network by asking each address for the chip's name.
public enum AMBEFinder {
    public static let defaultPort: UInt16 = 2460

    public static func probe(_ host: String, port: UInt16 = defaultPort, timeout: Duration = .milliseconds(700)) async -> FoundVocoder? {
        guard let link = try? UDPLink(host: host, port: port) else { return nil }
        defer { link.close() }
        return await withTaskGroup(of: FoundVocoder?.self) { group in
            group.addTask {
                for await d in link.packets { if let name = AMBEPacket.productName(d) { return FoundVocoder(host: host, port: port, product: name) } }
                return nil
            }
            group.addTask {
                for _ in 0..<3 { link.send(AMBEPacket.productID); try? await Task.sleep(for: timeout / 3) }
                return nil
            }
            defer { group.cancelAll() }
            for await r in group { if let r { return r } else { break } }
            return nil
        }
    }

    /// Asks every address on this /24, 32 at a time, plus any address given.
    public static func scan(extra: [String] = [], progress: @escaping @Sendable (Double) -> Void,
                            found: @escaping @Sendable (FoundVocoder) -> Void) async {
        var hosts = extra
        if let net = HotspotFinder.localNetwork() { hosts += HotspotFinder.addresses(ip: net.ip, mask: net.mask).filter { !extra.contains($0) } }
        var done = 0
        for chunk in stride(from: 0, to: hosts.count, by: 32).map({ Array(hosts[$0 ..< min($0 + 32, hosts.count)]) }) {
            if Task.isCancelled { return }
            await withTaskGroup(of: FoundVocoder?.self) { g in
                for h in chunk { g.addTask { await probe(h) } }
                for await r in g { if let r { found(r) } }
            }
            done += chunk.count; progress(Double(done) / Double(max(1, hosts.count)))
        }
        progress(1)
    }
}

/// BrandMeister's master servers, from its public API, so the app can pick one without the operator typing an address.
public struct BrandMeisterMaster: Codable, Hashable, Sendable, Identifiable {
    public let id: Int, country: String, address: String
    public static let homebrewPort: UInt16 = 62031

    public static func list(session: URLSession = .shared) async throws -> [BrandMeisterMaster] {
        let (data, _) = try await session.data(from: URL(string: "https://api.brandmeister.network/v2/master/")!)
        return try JSONDecoder().decode([BrandMeisterMaster].self, from: data)
    }

    /// The master the operator's hotspot already uses ("BM 2341 United Ki.."), else one in their country, else none.
    public static func pick(from list: [BrandMeisterMaster], hotspotMaster: String?, region: String?) -> BrandMeisterMaster? {
        if let m = hotspotMaster, let id = m.split(separator: " ").compactMap({ Int($0) }).first, let hit = list.first(where: { $0.id == id }) { return hit }
        if let region { return list.filter { $0.country.uppercased() == region.uppercased() }.min { $0.id < $1.id } }
        return nil
    }
}

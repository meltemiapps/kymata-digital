// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network
import Synchronization

/// Acknowledges clients and repeats voice to everyone else, as mrefd does.
final class TinyReflector: Sendable {
    private let listener: NWListener
    private let clients = Mutex<[NWConnection]>([])
    private let queue = DispatchQueue(label: "reflector")
    init() throws { listener = try NWListener(using: .udp) }

    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return }
            self.clients.withLock { $0.append(c) }
            c.start(queue: self.queue); self.read(c)
        }
        return await withCheckedContinuation { done in
            listener.stateUpdateHandler = { [listener] in if case .ready = $0 { done.resume(returning: listener.port!.rawValue) } }
            listener.start(queue: queue)
        }
    }
    private func read(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data {
                let magic = String(decoding: data.prefix(4), as: UTF8.self)
                if magic == "CONN" || magic == "LSTN" { c.send(content: Data("ACKN".utf8), completion: .idempotent) }
                if magic == "M17 " {
                    for other in self.clients.withLock({ $0 }) where other !== c { other.send(content: data, completion: .idempotent) }
                }
            }
            self.read(c)
        }
    }
    func stop() { listener.cancel(); clients.withLock { $0.forEach { $0.cancel() } } }
}

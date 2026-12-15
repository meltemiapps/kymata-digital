// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

public enum LinkError: Error, Equatable, Sendable { case badAddress, timedOut, refused, wrongPassword, closed, unreachable, vocoder }

/// One UDP conversation. `packets` ends when the socket fails or is closed.
public final class UDPLink: Sendable {
    private let connection: NWConnection
    public let packets: AsyncStream<[UInt8]>
    private let sink: AsyncStream<[UInt8]>.Continuation

    public init(host: String, port: UInt16) throws(LinkError) {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, port > 0, let p = NWEndpoint.Port(rawValue: port) else { throw .badAddress }
        connection = NWConnection(host: NWEndpoint.Host(host), port: p, using: .udp)
        (packets, sink) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(256))
        let sink = sink
        connection.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled: sink.finish()
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "uk.co.meltemiapps.kymatadigital.udp"))
        receive()
    }
    deinit { connection.cancel() }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.sink.yield([UInt8](data)) }
            if error == nil { self.receive() } else { self.sink.finish() }
        }
    }
    public func send(_ bytes: [UInt8]) { connection.send(content: Data(bytes), completion: .idempotent) }
    /// Cancels once queued packets such as a goodbye have left.
    public func close() {
        let c = connection
        c.send(content: nil, contentContext: .finalMessage, completion: .contentProcessed { _ in c.cancel() })
        sink.finish()
    }
}

import Foundation
import Network

/// Jedna TCP veza sa drugim uređajem. Šalje i prima poruke u formatu
/// [UInt32 dužina zaglavlja][JSON zaglavlje][payload].
/// Sve radi na glavnom redu (queue .main) da bi kod bio jednostavan.
@MainActor
final class PeerConnection {
    private let connection: NWConnection

    var onStateChange: (@MainActor (NWConnection.State) -> Void)?
    var onMessage: (@MainActor (WireHeader, Data) -> Void)?

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                self?.onStateChange?(state)
            }
        }
        connection.start(queue: .main)
        readNextMessage()
    }

    func cancel() {
        connection.cancel()
    }

    func send(_ header: WireHeader, payload: Data = Data()) {
        var header = header
        header.payloadLength = payload.count
        guard let headerData = try? JSONEncoder().encode(header) else { return }

        let length = UInt32(headerData.count)
        var packet = Data([
            UInt8((length >> 24) & 0xff),
            UInt8((length >> 16) & 0xff),
            UInt8((length >> 8) & 0xff),
            UInt8(length & 0xff)
        ])
        packet.append(headerData)
        packet.append(payload)

        connection.send(content: packet, completion: .contentProcessed { error in
            if let error {
                print("EdgeDrop: slanje nije uspjelo: \(error)")
            }
        })
    }

    // MARK: - Čitanje

    private func readNextMessage() {
        read(4) { [weak self] lengthData in
            guard let self else { return }
            let length = lengthData.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }

            self.read(Int(length)) { headerData in
                guard let header = try? JSONDecoder().decode(WireHeader.self, from: headerData) else {
                    print("EdgeDrop: neispravno zaglavlje, prekidam vezu")
                    self.cancel()
                    return
                }
                self.read(header.payloadLength) { payload in
                    self.onMessage?(header, payload)
                    self.readNextMessage()
                }
            }
        }
    }

    /// Čita tačno `count` bajtova; podaci mogu stići u više dijelova.
    private func read(
        _ count: Int,
        into buffer: Data = Data(),
        completion: @escaping @Sendable @MainActor (Data) -> Void
    ) {
        guard count > buffer.count else {
            completion(buffer)
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: count - buffer.count) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                var buffer = buffer
                if let data { buffer.append(data) }

                if buffer.count == count {
                    completion(buffer)
                } else if error != nil || isComplete {
                    self.cancel()
                } else {
                    self.read(count, into: buffer, completion: completion)
                }
            }
        }
    }
}

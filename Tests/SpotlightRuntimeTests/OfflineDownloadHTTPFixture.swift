import Foundation
import Network

/// A real TCP/HTTP server, rather than URLProtocol or manually invoked delegates.
/// Exercises URLSession's actual temporary-file ownership and completion order.
final class OfflineDownloadHTTPFixture: @unchecked Sendable {
    let payload = Data(repeating: 0x1a, count: 2 * 1024 * 1024)
    private let queue = DispatchQueue(label: "offline-download-http-fixture")
    private var listener: NWListener?
    private var connections: [NWConnection] = []

    func start() async throws -> URL {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        return try await withCheckedThrowingContinuation { continuation in
            var awaitingReady = true
            listener.stateUpdateHandler = { state in
                guard awaitingReady else { return }
                switch state {
                case .ready:
                    awaitingReady = false
                    continuation.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/episode.mkv")!)
                case .failed(let error):
                    awaitingReady = false; continuation.resume(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { connection.cancel(); return }
                self.connections.append(connection)
                connection.start(queue: self.queue)
                self.receiveRequest(connection, buffer: Data())
            }
            listener.start(queue: queue)
        }
    }
    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, complete, error in
            guard let self, error == nil else { connection.cancel(); return }
            var request = buffer; request.append(data ?? Data())
            if request.range(of: Data("\r\n\r\n".utf8)) != nil {
                let header = "HTTP/1.1 200 OK\r\nContent-Type: video/x-matroska\r\nContent-Length: \(self.payload.count)\r\nContent-Disposition: attachment; filename=episode.mkv\r\nConnection: close\r\n\r\n"
                var response = Data(header.utf8); response.append(self.payload)
                connection.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
            } else if !complete && request.count < 65536 { self.receiveRequest(connection, buffer: request) }
            else { connection.cancel() }
        }
    }
    func stop() {
        queue.async { [self] in
            listener?.stateUpdateHandler = nil; listener?.newConnectionHandler = nil
            listener?.cancel(); listener = nil
            connections.forEach { $0.cancel() }; connections.removeAll()
        }
    }
}

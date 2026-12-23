import Foundation
import Network

public enum TCPFileSender {
    public static let payloadPort: UInt16 = 9021

    /// Sends only the file bytes and a TCP end-of-stream, with no application headers.
    /// Completion means the local TCP stack processed the bytes, not that the receiver executed them.
    public static func send(
        file: URL,
        to address: String,
        port: UInt16 = payloadPort,
        idleTimeout: TimeInterval = 30,
        progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }
    ) async throws -> Int64 {
        let host = try IPAddress.normalized(address)
        try Task.checkCancellation()
        let transfer = Transfer(file: file, host: host, port: port, timeout: idleTimeout, progress: progress)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                transfer.start(continuation)
            }
        } onCancel: {
            transfer.cancel()
        }
    }
}

// Every mutable property is confined to this transfer's serial queue.
private final class Transfer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "PayloadSender.transfer")
    private let file: URL
    private let host: String
    private let port: UInt16
    private let timeout: TimeInterval
    private let progress: @Sendable (Int64, Int64) -> Void
    private var continuation: CheckedContinuation<Int64, any Error>?
    private var connection: NWConnection?
    private var handle: FileHandle?
    private var timer: DispatchSourceTimer?
    private var total: Int64 = 0
    private var sent: Int64 = 0
    private var cancelled = false
    private var finished = false
    private var startedSending = false

    init(
        file: URL, host: String, port: UInt16, timeout: TimeInterval,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) {
        self.file = file
        self.host = host
        self.port = port
        self.timeout = max(0.05, timeout)
        self.progress = progress
    }

    func start(_ continuation: CheckedContinuation<Int64, any Error>) {
        queue.async { [self] in
            self.continuation = continuation
            guard !self.cancelled else {
                self.finish(.failure(CancellationError()))
                return
            }
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: self.file.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular,
                      let size = attributes[.size] as? NSNumber, size.int64Value > 0,
                      let endpointPort = NWEndpoint.Port(rawValue: self.port) else {
                    throw PayloadError.invalidFile
                }
                self.total = size.int64Value
                self.handle = try FileHandle(forReadingFrom: self.file)
                let connection = NWConnection(host: NWEndpoint.Host(self.host), port: endpointPort, using: .tcp)
                self.connection = connection
                connection.stateUpdateHandler = { [weak self] state in
                    guard let self, !self.finished else { return }
                    switch state {
                    case .ready:
                        guard !self.startedSending else { return }
                        self.startedSending = true
                        self.progress(0, self.total)
                        self.sendNextChunk()
                    case .failed(let error):
                        self.finish(.failure(error))
                    case .cancelled:
                        self.finish(.failure(CancellationError()))
                    default:
                        // Waiting includes the local-network permission prompt; allow time to answer it.
                        break
                    }
                }
                self.resetTimeout()
                connection.start(queue: self.queue)
            } catch {
                self.finish(.failure(error))
            }
        }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            if self.continuation != nil {
                self.finish(.failure(CancellationError()))
            }
        }
    }

    private func sendNextChunk() {
        guard !finished, let connection, let handle else { return }
        resetTimeout()
        if sent == total {
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { [weak self] error in
                guard let self, !self.finished else { return }
                if let error {
                    self.finish(.failure(error))
                } else {
                    self.finish(.success(self.sent))
                }
            })
            return
        }
        do {
            let count = Int(min(Int64(64 * 1024), total - sent))
            guard let data = try handle.read(upToCount: count), !data.isEmpty else {
                throw PayloadError.fileChanged
            }
            connection.send(content: data, completion: .contentProcessed { [weak self] error in
                guard let self, !self.finished else { return }
                if let error {
                    self.finish(.failure(error))
                    return
                }
                self.sent += Int64(data.count)
                self.progress(self.sent, self.total)
                self.sendNextChunk()
            })
        } catch {
            finish(.failure(error))
        }
    }

    private func resetTimeout() {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { [weak self] in self?.finish(.failure(PayloadError.timedOut)) }
        self.timer = timer
        timer.resume()
    }

    private func finish(_ result: Result<Int64, any Error>) {
        guard !finished else { return }
        finished = true
        timer?.cancel()
        timer = nil
        try? handle?.close()
        handle = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }
}

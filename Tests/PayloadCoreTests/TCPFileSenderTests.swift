import Darwin
import Foundation
import Testing
@testable import PayloadCore

@Suite("Raw TCP payload transfer", .serialized)
struct TCPFileSenderTests {
    @Test("Accept IPv4 and IPv6 literals", arguments: [
        ("192.168.1.100", "192.168.1.100"),
        (" 10.0.0.42\n", "10.0.0.42"),
        ("::1", "::1"),
        ("[fd00::42]", "fd00::42")
    ])
    func validAddresses(input: String, expected: String) throws {
        #expect(try IPAddress.normalized(input) == expected)
    }

    @Test("Reject URLs, hostnames, ports, and malformed addresses", arguments: [
        "", "192.168.1.999", "192.168.1", "https://192.168.1.1",
        "192.168.1.1:9021", "localhost", "[::1]:9021", "abc::xyz"
    ])
    func invalidAddresses(input: String) {
        #expect(throws: PayloadError.self) { try IPAddress.normalized(input) }
    }

    @Test("Send the supplied ELF byte-for-byte, followed by EOF")
    func bundledPayloadTransfer() async throws {
        let project = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = project.appendingPathComponent("Resources/pldmgr.elf")
        let expected = try Data(contentsOf: file)
        let server = try LoopbackReceiver()
        async let received = server.readToEnd()
        let count = try await TCPFileSender.send(file: file, to: "127.0.0.1", port: server.port)
        let actual = try await received
        #expect(count == Int64(expected.count))
        #expect(actual == expected)
        #expect(TCPFileSender.payloadPort == 9021)
    }

    @Test("Preserve binary data across chunk boundaries")
    func binaryTransfer() async throws {
        let data = Data((0..<(64 * 1024 * 3 + 17)).map { UInt8(truncatingIfNeeded: $0) })
        let file = try temporaryFile(data)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = try LoopbackReceiver()
        async let received = server.readToEnd()
        _ = try await TCPFileSender.send(file: file, to: "127.0.0.1", port: server.port)
        #expect(try await received == data)
    }

    @Test("Reject an empty payload before connecting")
    func emptyFile() async throws {
        let file = try temporaryFile(Data())
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: PayloadError.self) {
            try await TCPFileSender.send(file: file, to: "127.0.0.1")
        }
    }

    @Test("A receiver that stops reading triggers the idle timeout")
    func stalledReceiver() async throws {
        let file = try temporaryFile(Data(repeating: 0xA5, count: 16 * 1024 * 1024))
        defer { try? FileManager.default.removeItem(at: file) }
        let server = try LoopbackReceiver()
        do {
            _ = try await TCPFileSender.send(
                file: file, to: "127.0.0.1", port: server.port, idleTimeout: 0.2
            )
            Issue.record("The receiver never read the payload, but the transfer completed.")
        } catch PayloadError.timedOut {
            // Expected: queued writes stop making progress when the receive buffer fills.
        }
    }

    @Test("Cancel an active transfer without hanging or reporting success")
    func cancelTransfer() async throws {
        let file = try temporaryFile(Data(repeating: 0x5A, count: 16 * 1024 * 1024))
        defer { try? FileManager.default.removeItem(at: file) }
        let server = try LoopbackReceiver()
        let transfer = Task {
            try await TCPFileSender.send(file: file, to: "127.0.0.1", port: server.port)
        }
        try await Task.sleep(for: .milliseconds(100))
        transfer.cancel()
        await #expect(throws: CancellationError.self) { try await transfer.value }
    }

    @Test("Handle cancellation before a transfer starts")
    func cancelBeforeStart() async throws {
        let file = try temporaryFile(Data([0, 1, 2, 255]))
        defer { try? FileManager.default.removeItem(at: file) }
        let transfer = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await TCPFileSender.send(file: file, to: "127.0.0.1")
        }
        await #expect(throws: CancellationError.self) { try await transfer.value }
    }
}

private func temporaryFile(_ contents: Data) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try contents.write(to: file)
    return file
}

private enum ReceiverError: Error {
    case systemCall(String, Int32)
    case timedOut
}

// The listening descriptor is immutable, and each read uses its own accepted socket.
private final class LoopbackReceiver: @unchecked Sendable {
    private let descriptor: Int32
    let port: UInt16

    init() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ReceiverError.systemCall("socket", errno) }
        do {
            var bufferSize: Int32 = 4096
            guard setsockopt(descriptor, SOL_SOCKET, SO_RCVBUF, &bufferSize,
                             socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                throw ReceiverError.systemCall("setsockopt", errno)
            }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0, listen(descriptor, 1) == 0 else {
                throw ReceiverError.systemCall("bind/listen", errno)
            }
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let queried = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getsockname(descriptor, $0, &length)
                }
            }
            guard queried == 0 else { throw ReceiverError.systemCall("getsockname", errno) }
            self.descriptor = descriptor
            self.port = UInt16(bigEndian: address.sin_port)
        } catch {
            close(descriptor)
            throw error
        }
    }

    deinit { close(descriptor) }

    func readToEnd() async throws -> Data {
        try await Task.detached { [self] in
            try Self.waitUntilReadable(descriptor)
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { throw ReceiverError.systemCall("accept", errno) }
            defer { close(client) }
            var result = Data()
            var buffer = [UInt8](repeating: 0, count: 32 * 1024)
            while true {
                try Self.waitUntilReadable(client)
                let count = recv(client, &buffer, buffer.count, 0)
                guard count >= 0 else { throw ReceiverError.systemCall("recv", errno) }
                if count == 0 { return result }
                result.append(contentsOf: buffer.prefix(count))
            }
        }.value
    }

    private static func waitUntilReadable(_ descriptor: Int32) throws {
        var descriptor = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        let ready = poll(&descriptor, 1, 5000)
        guard ready > 0 else {
            if ready == 0 { throw ReceiverError.timedOut }
            throw ReceiverError.systemCall("poll", errno)
        }
    }
}

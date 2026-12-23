import Darwin
import Foundation

public enum IPAddress {
    public static func normalized(_ input: String) throws -> String {
        var address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.hasPrefix("["), address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        guard inet_pton(AF_INET, address, &ipv4) == 1
            || inet_pton(AF_INET6, address, &ipv6) == 1 else {
            throw PayloadError.invalidAddress
        }
        return address
    }
}

public enum PayloadError: LocalizedError, Sendable {
    case invalidAddress
    case invalidFile
    case fileChanged
    case timedOut
    case missingPayload

    public var errorDescription: String? {
        switch self {
        case .invalidAddress:
            "Enter a valid IPv4 or IPv6 address, without a port or URL."
        case .invalidFile:
            "The payload must be a nonempty, regular file."
        case .fileChanged:
            "The payload became unavailable during the transfer."
        case .timedOut:
            "The connection timed out. Check the IP, network access, and receiver on port 9021."
        case .missingPayload:
            "The bundled pldmgr.elf file is missing. Rebuild the app with its payload resource."
        }
    }
}

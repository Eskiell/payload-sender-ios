import Foundation
import SwiftUI
import UIKit

@MainActor
final class SenderViewModel: ObservableObject {
    @Published private(set) var isSending = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var status = "Ready to send"
    @Published private(set) var result: Outcome = .idle
    private var task: Task<Void, Never>?
    private var transferID = UUID()

    enum Outcome {
        case idle, success, failure
    }

    var payloadSize: String {
        guard let url = Bundle.main.url(forResource: "pldmgr", withExtension: "elf"),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return "Unavailable" }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    func send(to address: String) {
        guard !isSending else { return }
        do {
            let host = try IPAddress.normalized(address)
            guard let payload = Bundle.main.url(forResource: "pldmgr", withExtension: "elf") else {
                throw PayloadError.missingPayload
            }
            isSending = true
            progress = 0
            result = .idle
            status = "Connecting to \(host)…"
            let currentTransferID = UUID()
            transferID = currentTransferID
            UIApplication.shared.isIdleTimerDisabled = true
            task = Task { [self] in
                defer {
                    isSending = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    task = nil
                }
                do {
                    let count = try await TCPFileSender.send(file: payload, to: host) { [weak self] sent, total in
                        Task { @MainActor [weak self] in
                            guard let self, self.isSending,
                                  self.transferID == currentTransferID else { return }
                            self.progress = Double(sent) / Double(total)
                            self.status = "Sending… \(Int(self.progress * 100))%"
                        }
                    }
                    progress = 1
                    result = .success
                    let size = ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
                    status = "Sent \(size) to \(host):9021"
                } catch is CancellationError {
                    status = "Transfer cancelled"
                } catch {
                    result = .failure
                    status = error.localizedDescription
                }
            }
        } catch {
            result = .failure
            status = error.localizedDescription
        }
    }

    func cancel() {
        task?.cancel()
    }
}

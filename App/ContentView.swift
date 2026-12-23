import SwiftUI

struct ContentView: View {
    @AppStorage("targetIPAddress") private var address = ""
    @StateObject private var sender = SenderViewModel()
    @FocusState private var isAddressFocused: Bool
    private var isAddressValid: Bool { (try? IPAddress.normalized(address)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("IP Address")
                        TextField("192.168.1.100", text: $address)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isAddressFocused)
                            .submitLabel(.done)
                            .onSubmit { isAddressFocused = false }
                            .disabled(sender.isSending)
                            .accessibilityLabel("Target IP address")
                    }
                    LabeledContent("Port", value: "9021")
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Use the same network as the receiver, with its payload listener ready on port 9021.")
                }

                Section("Payload") {
                    LabeledContent {
                        Text("pldmgr.elf")
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("File", systemImage: "doc.fill")
                    }
                    LabeledContent("Size", value: sender.payloadSize)
                }

                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        Button {
                            isAddressFocused = false
                            sender.send(to: address)
                        } label: {
                            HStack(spacing: 10) {
                                if sender.isSending {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                }
                                Text(sender.isSending ? "Sending Payload…" : "Send Payload")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity, minHeight: 24)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!isAddressValid || sender.isSending)

                        if sender.isSending {
                            ProgressView(value: sender.progress)
                            Button("Cancel Transfer", role: .cancel) { sender.cancel() }
                                .frame(maxWidth: .infinity)
                        }

                        Label(sender.status, systemImage: statusIcon)
                            .font(.footnote)
                            .foregroundStyle(statusColor)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("transferStatus")
                    }
                    .padding(.vertical, 4)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Payload Sender")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isAddressFocused = false }
                }
            }
        }
        .tint(.blue)
    }

    private var statusIcon: String {
        switch sender.result {
        case .idle: "circle.dotted"
        case .success: "checkmark.circle.fill"
        case .failure: "exclamationmark.circle.fill"
        }
    }

    private var statusColor: Color {
        switch sender.result {
        case .idle: .secondary
        case .success: .green
        case .failure: .red
        }
    }
}

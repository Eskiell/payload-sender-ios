# Payload Sender for iPhone

A small native iPhone app that sends its bundled `pldmgr.elf` to an IP address over TCP port **9021**. Enter the IP and tap **Send payload**. The app remembers the IP and supports IPv4 and IPv6.

Inspired by [netcatgui-mac](https://github.com/drtaru/netcatgui-mac), with an original SwiftUI interface and Network.framework transport. There are no third-party dependencies. Only the raw file bytes are sent, followed by TCP end-of-stream, equivalent to:

```sh
nc TARGET_IP 9021 < Resources/pldmgr.elf
```

## Install from Xcode

Requires Xcode with an iOS SDK and an iPhone running **iOS 16 or later**.

1. Open `PayloadSender.xcodeproj` in Xcode.
2. Connect your iPhone to the Mac, unlock it, and accept **Trust This Computer** if prompted.
3. In **Xcode > Settings > Accounts**, add your Apple Account if needed.
4. Select the **PayloadSender** target, open **Signing & Capabilities**, leave **Automatically manage signing** enabled, and select your **Team**. If Xcode reports that the bundle identifier is unavailable, change `com.eskiell.PayloadSender` to a unique identifier.
5. Select your iPhone as the run destination and click **Run** (`Cmd+R`). Enable **Developer Mode** on the iPhone if Xcode requests it. Trust the development profile in **Settings > General > VPN & Device Management** if prompted.
6. Open the app, enter the receiver's IP, and tap **Send payload**. Allow **Local Network** access when iOS asks.

A free Apple Account can install the app through Xcode. Personal Team provisioning expires after seven days; run the app from Xcode again to renew it. See [Apple's developer account overview](https://developer.apple.com/help/account/basics/about-your-developer-account).

The receiver must already be listening on port 9021, and the iPhone must have a network route to it. Keep the app in the foreground while sending. If you deny the network permission, enable it in **Settings > Privacy & Security > Local Network**. See [Apple's local network privacy documentation](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).

The success message confirms that the local TCP stack processed all file bytes. This protocol has no acknowledgment of payload execution. Connection failures and cancellation do not trigger automatic retries; start a new transfer manually when the receiver is ready.

## Bundled payload

`Resources/pldmgr.elf` is the user-supplied binary, copied without modification:

- Size: **2,845,144 bytes**
- SHA-256: `43817f3d8bc7ab7fde0d38b042b16bd5593999ffca00cbcceef0d9efde087e43`

The binary is bundled as data and runs on the receiving device, not on the iPhone. To update it, replace `Resources/pldmgr.elf` and rebuild the app. Its original licensing terms remain applicable.

## Build and verify

Build for an iPhone without signing (compilation only):

```sh
xcodebuild -project PayloadSender.xcodeproj -scheme PayloadSender \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

Run the transport tests on macOS:

```sh
swift test
```

Tests use local TCP listeners to verify the bundled ELF and binary chunk boundaries byte-for-byte, EOF, idle timeout, cancellation, and IP validation. They do not send anything to a physical receiver.

The Xcode app target and Swift package compile the same transport source files under `Sources/PayloadCore`. The app icon can be regenerated on macOS with `swift scripts/generate-icon.swift`.

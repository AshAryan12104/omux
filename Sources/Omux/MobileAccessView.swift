import AppKit
import CoreImage.CIFilterBuiltins
import Darwin
import OmuxSessions
import SwiftUI

struct MobileAccessView: View {
    let host: RemoteSessionHost
    let deviceSharing: DesktopDeviceSharing
    let account: BrowserAccount
    @Environment(\.dismiss) private var dismiss
    @ViewState private var address = ""
    @ViewState private var addresses: [String] = []
    @ViewState private var copied = false
    @ViewState private var qr: NSImage?

    private var pairing: SessionPairing? { host.pairing(for: address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mobile Access").font(.title2.weight(.semibold))
            if account.identity != nil {
                if let status = deviceSharing.status {
                    Text(status).foregroundStyle(.secondary)
                }
            }
            if host.port != nil {
                Text("Add Another Device")
                    .font(.headline)
                Text("Scan this code on a phone using another account to share access to your terminals.")
                    .foregroundStyle(.secondary)
                HStack(alignment: .center, spacing: 15) {
                    if let qr {
                        Image(nsImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                            .frame(width: 158, height: 158)
                            .background(.white, in: RoundedRectangle(cornerRadius: 6))
                            .accessibilityLabel("Mobile pairing QR code")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Network for this QR code").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            TextField("IP address or hostname", text: $address).textFieldStyle(.roundedBorder)
                            if !addresses.isEmpty {
                                Menu("Networks") {
                                    ForEach(addresses, id: \.self) { value in
                                        Button("\(Self.isPrivateTunnelAddress(value) ? "Tailscale" : "Local network") · \(value)") {
                                            address = value
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                        }
                        Button(copied ? "Copied" : "Copy Pairing Link") { copyLink() }.disabled(pairing == nil)
                        Text(host.clientCount == 1 ? "1 phone connected" : "\(host.clientCount) phones connected")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else if host.starting {
                ProgressView("Starting mobile access…").controlSize(.small)
            } else {
                Text("View your Mac terminals and reply to prompts from your phone.")
                    .foregroundStyle(.secondary)
                Button("Enable Mobile Access") {
                    refreshAddresses()
                    deviceSharing.enable()
                    host.start()
                }
                .buttonStyle(.borderedProminent)
            }

            if let error = host.error {
                Text(error).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !addresses.contains(where: Self.isPrivateTunnelAddress) {
                Link("Set Up Tailscale for Access Away from Home",
                     destination: URL(string: "https://tailscale.com/docs/install/mac")!)
                    .font(.caption)
            }
            Divider()
            HStack {
                if host.port != nil || host.starting {
                    Button("Turn Off Mobile Access") {
                        host.stop()
                        deviceSharing.disable()
                        Task { await deviceSharing.unpublish(account: account) }
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .onAppear { refreshAddresses() }
        .onChange(of: pairing?.link, initial: true) { _, link in
            qr = link.flatMap(Self.makeQR)
            copied = false
        }
    }

    private func copyLink() {
        guard let pairing else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(pairing.link, forType: .string)
    }

    private func refreshAddresses() {
        addresses = Self.ipv4Addresses()
        if address.isEmpty {
            address = addresses.first { !Self.isPrivateTunnelAddress($0) } ?? addresses.first ?? ""
        }
    }

    static func isPrivateTunnelAddress(_ address: String) -> Bool {
        let numbers = address.split(separator: ".").compactMap { UInt8($0) }
        return numbers.count == 4 && numbers[0] == 100 && (64...127).contains(numbers[1])
    }

    private static func makeQR(_ link: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static func ipv4Addresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var local: [String] = []
        var privateTunnel: [String] = []
        var current: UnsafeMutablePointer<ifaddrs>? = head
        while let entry = current {
            let value = entry.pointee
            current = value.ifa_next
            guard value.ifa_flags & UInt32(IFF_UP) != 0, value.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let address = value.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let numbers = ip.split(separator: ".").compactMap { UInt8($0) }
            guard numbers.count == 4 else { continue }
            let tunnel = String(cString: value.ifa_name).hasPrefix("utun")
            if tunnel && isPrivateTunnelAddress(ip) {
                privateTunnel.append(ip)
            } else if !tunnel && (numbers[0] == 10
                        || (numbers[0] == 172 && (16...31).contains(numbers[1]))
                        || (numbers[0] == 192 && numbers[1] == 168)) {
                local.append(ip)
            }
        }
        var seen: Set<String> = []
        return (privateTunnel + local).filter { seen.insert($0).inserted }
    }
}

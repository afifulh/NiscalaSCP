import MacSCPCore
import SwiftUI

struct WakeOnLANSheet: View {
    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var macAddress = ""
    @State private var broadcastAddress = "255.255.255.255"
    @State private var port = 9
    @State private var statusMessage: String?
    @State private var isError = false

    private var savedHostsWithMAC: [ConnectionProfile] {
        appState.profiles.filter { !$0.macAddress.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "power.circle.fill")
                    .font(.title3)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wake-on-LAN (WoL)")
                        .font(.headline)
                    Text("Send a 102-byte Magic Packet over UDP to power on a sleeping machine")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("MAC Address")
                            .font(.callout)
                            .frame(width: 120, alignment: .leading)
                        TextField("AA:BB:CC:DD:EE:FF", text: $macAddress)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                    }

                    HStack {
                        Text("Broadcast IP")
                            .font(.callout)
                            .frame(width: 120, alignment: .leading)
                        TextField("255.255.255.255", text: $broadcastAddress)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                        Text("Port")
                            .font(.callout)
                        TextField("9", value: $port, format: .number.grouping(.never))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .frame(width: 60)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                    }
                }
                .padding(12)
                .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                if !savedHostsWithMAC.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Saved Hosts with MAC Address")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(savedHostsWithMAC) { host in
                                    HStack {
                                        HostDeviceIconView(icon: HostDeviceIcon.resolve(for: host), customImagePath: host.customIconPath, size: 22, cornerRadius: 5)
                                        Text(host.displayTitle)
                                            .font(.callout.weight(.medium))
                                        Spacer()
                                        Text(host.macAddress)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Button("Wake") {
                                            macAddress = host.macAddress
                                            sendPacket()
                                        }
                                        .controlSize(.small)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .frame(maxHeight: 130)
                    }
                }

                if let statusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isError ? .red : .green)
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(isError ? .red : .secondary)
                    }
                }

                Spacer()

                HStack {
                    Spacer()
                    Button {
                        sendPacket()
                    } label: {
                        Label("Send Magic Packet", systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(macAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(16)
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 500, height: 340)
    }

    private func sendPacket() {
        do {
            let safePort = UInt16(clamping: max(1, min(65535, port)))
            try WakeOnLAN.send(
                mac: macAddress,
                broadcastAddress: broadcastAddress.trimmingCharacters(in: .whitespacesAndNewlines),
                port: safePort
            )
            isError = false
            statusMessage = "Magic Packet sent to \(macAddress) via \(broadcastAddress):\(safePort)."
        } catch {
            isError = true
            statusMessage = error.localizedDescription
        }
    }
}

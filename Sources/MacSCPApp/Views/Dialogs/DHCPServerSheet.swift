import Darwin
import MacSCPCore
import SwiftUI

struct DHCPServerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appState: AppState

    @State private var selectedTab = 0 // 0 = Leases, 1 = Reservations, 2 = Event Log
    @State private var newResMAC = ""
    @State private var newResIP = ""
    @State private var newResLabel = ""
    @State private var interfaces: [(name: String, ip: String)] = []

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: appState.isDHCPServerRunning ? "network.badge.shield.half.filled" : "network")
                    .font(.title3)
                    .foregroundStyle(appState.isDHCPServerRunning ? .green : MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Built-in DHCP Server")
                        .font(.headline)
                    Text(appState.isDHCPServerRunning
                         ? "Running on UDP :\(String(appState.dhcpBoundPort)) • \(appState.dhcpLeases.count) active lease(s)"
                         : "RFC 2131 UDP DHCP Server with static reservations & PXE Option 66/67")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if appState.isDHCPServerRunning {
                    Button("Stop Server") {
                        appState.stopDHCPServer()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button("Start Server") {
                        appState.startDHCPServer()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            // LAN safety & port 67 guidance
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Use only on an isolated/lab network to avoid conflicting with an existing LAN DHCP server. Port 67 requires root privileges; port 1067 works without root for testing/relay.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.10))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Network Interface Pills
                    if !interfaces.isEmpty {
                        HStack(spacing: 6) {
                            Text("Interfaces:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(interfaces, id: \.ip) { iface in
                                        Button {
                                            applyInterfaceDefaults(ip: iface.ip)
                                        } label: {
                                            Text("\(iface.name): \(iface.ip)")
                                                .font(.caption2.monospaced())
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(
                                                    appState.dhcpServerIP == iface.ip ? MaterialTheme.primaryContainer : MaterialTheme.surfaceContainerHigh,
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(appState.dhcpServerIP == iface.ip ? MaterialTheme.onPrimaryContainer : .primary)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(appState.isDHCPServerRunning)
                                    }
                                }
                            }
                        }
                    }

                    // Pool & Network Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            labeledInput("Server IP", text: $appState.dhcpServerIP, disabled: appState.isDHCPServerRunning)
                            labeledInput("Subnet Mask", text: $appState.dhcpSubnetMask, disabled: appState.isDHCPServerRunning)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("UDP Port")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                TextField("1067", value: $appState.dhcpListenPort, format: .number.grouping(.never))
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(width: 72)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                                    .disabled(appState.isDHCPServerRunning)
                            }
                        }

                        HStack(spacing: 10) {
                            labeledInput("Pool Start", text: $appState.dhcpPoolStart, disabled: appState.isDHCPServerRunning)
                            labeledInput("Pool End", text: $appState.dhcpPoolEnd, disabled: appState.isDHCPServerRunning)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Lease (sec)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                TextField("3600", value: $appState.dhcpLeaseSeconds, format: .number.grouping(.never))
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(width: 72)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                                    .disabled(appState.isDHCPServerRunning)
                            }
                        }

                        HStack(spacing: 10) {
                            labeledInput("Gateway (Router)", text: $appState.dhcpRouter, disabled: appState.isDHCPServerRunning)
                            labeledInput("DNS Servers (comma)", text: $appState.dhcpDNS, disabled: appState.isDHCPServerRunning)
                        }

                        Divider()

                        Toggle("Enable PXE / TFTP Boot Options (Option 66 & 67)", isOn: $appState.dhcpEnablePXE)
                            .toggleStyle(.checkbox)
                            .font(.caption.weight(.medium))
                            .disabled(appState.isDHCPServerRunning)

                        if appState.dhcpEnablePXE {
                            HStack(spacing: 10) {
                                labeledInput("Option 66 (TFTP Server IP)", text: $appState.dhcpBootServer, disabled: appState.isDHCPServerRunning)
                                labeledInput("Option 67 (Boot Filename)", text: $appState.dhcpBootFilename, disabled: appState.isDHCPServerRunning)
                                Button("Use Server IP") {
                                    appState.dhcpBootServer = appState.dhcpServerIP
                                }
                                .controlSize(.small)
                                .padding(.top, 14)
                                .disabled(appState.isDHCPServerRunning)
                            }
                        }
                    }
                    .padding(12)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MaterialTheme.outlineVariant, lineWidth: 1))

                    // Lower tabs: Leases / Static Reservations / Event Log
                    Picker("", selection: $selectedTab) {
                        Text("Active Leases (\(appState.dhcpLeases.count))").tag(0)
                        Text("Static Reservations (\(appState.dhcpStaticReservations.count))").tag(1)
                        Text("Event Log (\(appState.dhcpEvents.count))").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if selectedTab == 0 {
                        leasesSection
                    } else if selectedTab == 1 {
                        reservationsSection
                    } else {
                        eventsSection
                    }
                }
                .padding(14)
            }
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 680, height: 600)
        .onAppear {
            interfaces = Self.activeIPv4Interfaces()
            if let first = interfaces.first, appState.dhcpServerIP == "192.168.10.1" {
                applyInterfaceDefaults(ip: first.ip)
            }
        }
    }

    private var leasesSection: some View {
        Group {
            if appState.dhcpLeases.isEmpty {
                Text("No active DHCP leases yet. Waiting for client DISCOVER / REQUEST packets…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 4) {
                    ForEach(appState.dhcpLeases) { lease in
                        HStack(spacing: 10) {
                            Text(lease.ipAddress)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .frame(width: 125, alignment: .leading)
                            Text(lease.macAddress)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 140, alignment: .leading)
                            Text(lease.hostname.isEmpty ? "—" : lease.hostname)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            Text(lease.isStatic ? "STATIC" : "DYNAMIC")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(MaterialTheme.primaryContainer.opacity(0.6), in: Capsule())
                            Text(lease.expiresAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
        }
    }

    private var reservationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("MAC (AA:BB:CC:DD:EE:FF)", text: $newResMAC)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                TextField("Fixed IP", text: $newResIP)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(width: 130)
                TextField("Label", text: $newResLabel)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Button("Add") {
                    guard let bytes = WakeOnLAN.parseMAC(newResMAC),
                          SubnetCalculator.parseIPv4(newResIP) != nil else { return }
                    appState.dhcpStaticReservations.append(
                        DHCPStaticReservation(
                            macAddress: WakeOnLAN.formatMAC(bytes),
                            ipAddress: newResIP.trimmingCharacters(in: .whitespaces),
                            label: newResLabel.trimmingCharacters(in: .whitespaces)
                        )
                    )
                    newResMAC = ""
                    newResIP = ""
                    newResLabel = ""
                }
                .controlSize(.small)
                .disabled(WakeOnLAN.parseMAC(newResMAC) == nil || SubnetCalculator.parseIPv4(newResIP) == nil || appState.isDHCPServerRunning)
            }

            if appState.dhcpStaticReservations.isEmpty {
                Text("No static MAC → IP reservations configured.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(appState.dhcpStaticReservations) { res in
                    HStack {
                        Text(res.macAddress)
                            .font(.system(size: 11.5, design: .monospaced))
                        Text("→")
                            .foregroundStyle(.tertiary)
                        Text(res.ipAddress)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        if !res.label.isEmpty {
                            Text("(\(res.label))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            appState.dhcpStaticReservations.removeAll { $0.id == res.id }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .disabled(appState.isDHCPServerRunning)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !appState.dhcpEvents.isEmpty {
                HStack {
                    Spacer()
                    Button("Clear Log") { appState.dhcpEvents.removeAll() }
                        .controlSize(.mini)
                }
            }
            if appState.dhcpEvents.isEmpty {
                Text("No DHCP events recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 4) {
                    ForEach(appState.dhcpEvents.reversed()) { ev in
                        HStack(spacing: 8) {
                            Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(ev.messageType)
                                .font(.caption2.weight(.bold))
                                .frame(width: 62, alignment: .leading)
                                .foregroundStyle(ev.messageType == "ACK" ? .green : (ev.messageType == "NAK" ? .red : MaterialTheme.primary))
                            Text(ev.macAddress)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Text(ev.detail)
                                .font(.caption2)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }

    private func labeledInput(_ title: String, text: Binding<String>, disabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(MaterialTheme.outlineVariant, lineWidth: 1))
                .disabled(disabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func applyInterfaceDefaults(ip: String) {
        appState.dhcpServerIP = ip
        appState.dhcpRouter = ip
        let parts = ip.split(separator: ".")
        if parts.count == 4 {
            let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
            appState.dhcpPoolStart = "\(prefix).100"
            appState.dhcpPoolEnd = "\(prefix).200"
        }
    }

    private static func activeIPv4Interfaces() -> [(name: String, ip: String)] {
        var results: [(String, String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let nullIdx = host.firstIndex(of: 0) ?? host.endIndex
                    let ip = String(decoding: host[..<nullIdx].map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    let name = String(cString: current.pointee.ifa_name)
                    if !ip.hasPrefix("169.254.") {
                        results.append((name, ip))
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return results
    }
}

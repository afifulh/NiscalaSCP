import AppKit
import MacSCPCore
import SwiftUI

struct SubnetCalculatorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cidrInput = "10.10.101.10/24"
    @State private var splitTargetPrefix = 26
    @State private var copiedField: String?

    private var calculation: SubnetCalculation? {
        SubnetCalculator.calculate(cidr: cidrInput)
    }

    private var splits: [SubnetSplitEntry] {
        guard let calc = calculation, splitTargetPrefix > calc.prefixLength else { return [] }
        return SubnetCalculator.split(cidr: cidrInput, intoPrefix: splitTargetPrefix)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "network")
                    .font(.title3)
                    .foregroundStyle(MaterialTheme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Subnet / CIDR Calculator")
                        .font(.headline)
                    Text("IPv4 network, broadcast, usable host range, netmask & wildcard mask")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
            .background(MaterialTheme.surfaceCard)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        TextField("e.g. 192.168.1.10/24", text: $cidrInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(calculation == nil ? Color.red.opacity(0.6) : MaterialTheme.outlineVariant, lineWidth: 1)
                            )

                        Menu("Presets") {
                            Button("10.0.0.0/8") { cidrInput = "10.0.0.0/8" }
                            Button("172.16.0.0/16") { cidrInput = "172.16.0.0/16" }
                            Button("192.168.1.0/24") { cidrInput = "192.168.1.0/24" }
                            Button("10.10.101.0/24") { cidrInput = "10.10.101.0/24" }
                            Button("10.10.0.0/30 (P2P)") { cidrInput = "10.10.0.0/30" }
                        }
                        .fixedSize()
                    }

                    if let calc = calculation {
                        VStack(spacing: 0) {
                            resultRow("CIDR Notation", calc.cidrNotation)
                            Divider()
                            resultRow("Network Address", calc.networkAddress)
                            Divider()
                            resultRow("Broadcast Address", calc.broadcastAddress)
                            Divider()
                            resultRow("Usable Host Range", "\(calc.firstUsableIP) – \(calc.lastUsableIP)")
                            Divider()
                            resultRow("Subnet Mask", calc.subnetMask)
                            Divider()
                            resultRow("Wildcard Mask (ACL)", calc.wildcardMask)
                            Divider()
                            resultRow("Usable Hosts / Total", "\(calc.usableHosts) usable (\(calc.totalAddresses) total)")
                            Divider()
                            resultRow("Classification", "\(calc.ipClass) • \(calc.isPrivate ? "Private / RFC 1918" : "Public")")
                            Divider()
                            resultRow("Binary Mask", calc.binaryMask)
                        }
                        .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                        )

                        if calc.prefixLength < 32 {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Split Subnet")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Picker("Into", selection: $splitTargetPrefix) {
                                        ForEach((calc.prefixLength + 1)...min(32, calc.prefixLength + 8), id: \.self) { p in
                                            Text("/\(p)").tag(p)
                                        }
                                    }
                                    .frame(width: 90)
                                    .controlSize(.small)
                                }

                                VStack(spacing: 4) {
                                    ForEach(splits) { entry in
                                        HStack {
                                            Text(entry.cidr)
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                .frame(width: 140, alignment: .leading)
                                            Text(entry.range)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text("BC: \(entry.broadcast)")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 6))
                                    }
                                }
                            }
                            .onChange(of: calc.prefixLength) { _, newPrefix in
                                if splitTargetPrefix <= newPrefix {
                                    splitTargetPrefix = min(32, newPrefix + 1)
                                }
                            }
                        }
                    } else {
                        Text("Enter a valid IPv4 address with optional prefix, e.g. 192.168.1.10/24.")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
            }
            .background(MaterialTheme.surfaceBackground)
        }
        .frame(width: 580, height: 560)
    }

    private func resultRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 165, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copiedField = label
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if copiedField == label { copiedField = nil }
                }
            } label: {
                Image(systemName: copiedField == label ? "checkmark" : "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(copiedField == label ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help("Copy \(label)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }
}

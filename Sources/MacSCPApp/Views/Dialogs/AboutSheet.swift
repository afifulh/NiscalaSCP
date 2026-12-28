import AppKit
import SwiftUI

struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    private var versionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.5"
    }

    var body: some View {
        VStack(spacing: 16) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            }

            VStack(spacing: 4) {
                Text("NiscalaSCP")
                    .font(.title2.weight(.bold))
                Text("Version \(versionString)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(MaterialTheme.primaryContainer, in: Capsule())
                    .foregroundStyle(MaterialTheme.onPrimaryContainer)
            }

            Text("Born from a quiet longing for WinSCP on macOS — crafted where no other tool quite felt like home, and thoughtfully shaped around the workflows I reach for every day.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(MaterialTheme.surfaceContainerHigh.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 6) {
                ForEach(["SFTP", "SCP", "FTP/FTPS", "WebDAV", "S3", "TFTP"], id: \.self) { proto in
                    Text(proto)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                Link("GitHub: afifulh/NiscalaSCP", destination: URL(string: "https://github.com/afifulh/NiscalaSCP")!)
                    .font(.caption)
                Spacer()
                Text("MITNC-1.1 License © 2026 afifulh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button("Close") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
        }
        .padding(22)
        .frame(width: 440)
    }
}

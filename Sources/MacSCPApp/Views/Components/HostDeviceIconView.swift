import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

extension HostDeviceIcon {
    var tintColor: Color {
        switch self {
        case .auto: return .accentColor
        case .custom: return .accentColor
        case .linux: return .orange
        case .ubuntu: return Color(red: 0.91, green: 0.33, blue: 0.13)
        case .debian: return Color(red: 0.84, green: 0.12, blue: 0.33)
        case .arch: return Color(red: 0.09, green: 0.58, blue: 0.82)
        case .manjaro: return Color(red: 0.21, green: 0.75, blue: 0.43)
        case .linuxMint: return Color(red: 0.42, green: 0.70, blue: 0.28)
        case .fedora: return Color(red: 0.17, green: 0.39, blue: 0.78)
        case .redHat: return Color(red: 0.93, green: 0.00, blue: 0.00)
        case .centos: return Color(red: 0.56, green: 0.34, blue: 0.78)
        case .rocky: return Color(red: 0.06, green: 0.73, blue: 0.51)
        case .alma: return Color(red: 0.16, green: 0.48, blue: 0.90)
        case .openSUSE: return Color(red: 0.45, green: 0.73, blue: 0.15)
        case .alpine: return Color(red: 0.05, green: 0.45, blue: 0.63)
        case .kali: return Color(red: 0.22, green: 0.48, blue: 0.84)
        case .gentoo: return Color(red: 0.33, green: 0.28, blue: 0.54)
        case .nixos: return Color(red: 0.32, green: 0.49, blue: 0.78)
        case .popOS: return Color(red: 0.28, green: 0.73, blue: 0.78)
        case .elementary: return Color(red: 0.40, green: 0.69, blue: 0.96)
        case .oracle: return Color(red: 0.78, green: 0.00, blue: 0.00)
        case .proxmox: return Color(red: 0.90, green: 0.44, blue: 0.00)
        case .amazonLinux: return Color(red: 1.00, green: 0.60, blue: 0.00)
        case .raspberryPi: return Color(red: 0.78, green: 0.15, blue: 0.36)
        case .macos: return Color(red: 0.35, green: 0.40, blue: 0.48)
        case .windows: return Color(red: 0.00, green: 0.47, blue: 0.84)
        case .freebsd: return Color(red: 0.72, green: 0.07, blue: 0.11)
        case .server: return Color(red: 0.25, green: 0.48, blue: 0.82)
        case .router: return Color(red: 0.08, green: 0.62, blue: 0.52)
        case .switchDevice: return Color(red: 0.00, green: 0.58, blue: 0.76)
        case .firewall: return Color(red: 0.86, green: 0.26, blue: 0.21)
        case .nas: return Color(red: 0.30, green: 0.56, blue: 0.30)
        case .cloud: return Color(red: 0.15, green: 0.56, blue: 0.92)
        case .database: return Color(red: 0.42, green: 0.36, blue: 0.80)
        case .docker: return Color(red: 0.09, green: 0.54, blue: 0.85)
        }
    }
}

enum HostIconStorage {
    static var iconsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("NiscalaSCP", isDirectory: true)
            .appendingPathComponent("Icons", isDirectory: true)
    }

    /// Presents NSOpenPanel and saves a resized 128x128 PNG copy into Application Support.
    @MainActor
    static func pickAndStoreCustomIcon(for profileID: UUID) -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose Host Icon Image"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .webP, .heic, .tiff, .gif, .bmp, .svg]
        guard panel.runModal() == .OK, let sourceURL = panel.url else { return nil }
        guard let image = NSImage(contentsOf: sourceURL) else { return nil }

        let targetSize = NSSize(width: 128, height: 128)
        let resized = NSImage(size: targetSize)
        resized.lockFocus()
        let srcSize = image.size
        let scale = max(targetSize.width / max(srcSize.width, 1), targetSize.height / max(srcSize.height, 1))
        let drawSize = NSSize(width: srcSize.width * scale, height: srcSize.height * scale)
        let drawOrigin = NSPoint(x: (targetSize.width - drawSize.width) / 2, y: (targetSize.height - drawSize.height) / 2)
        image.draw(in: NSRect(origin: drawOrigin, size: drawSize), from: .zero, operation: .copy, fraction: 1.0)
        resized.unlockFocus()

        guard let tiff = resized.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }

        do {
            try FileManager.default.createDirectory(at: iconsDirectory, withIntermediateDirectories: true)
            let dest = iconsDirectory.appendingPathComponent("\(profileID.uuidString).png")
            try png.write(to: dest, options: .atomic)
            return dest.path
        } catch {
            return nil
        }
    }
}

struct HostDeviceIconView: View {
    let icon: HostDeviceIcon
    var customImagePath: String? = nil
    var size: CGFloat = 32
    var cornerRadius: CGFloat = 8

    var body: some View {
        if icon == .custom,
           let path = customImagePath,
           let nsImage = NSImage(contentsOfFile: path) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(icon.tintColor.opacity(0.16))
                Image(systemName: icon.symbolName)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(icon.tintColor)
            }
            .frame(width: size, height: size)
        }
    }
}

struct HostIconPickerMenuItems: View {
    let currentIcon: HostDeviceIcon
    let onSelect: (HostDeviceIcon) -> Void
    var onUploadCustom: (() -> Void)? = nil

    var body: some View {
        Button {
            onSelect(.auto)
        } label: {
            Label(currentIcon == .auto ? "✓ Auto-Detect" : "Auto-Detect", systemImage: "sparkles")
        }

        if let onUploadCustom {
            Button(action: onUploadCustom) {
                Label(currentIcon == .custom ? "✓ Upload Custom Image…" : "Upload Custom Image…", systemImage: "photo.badge.plus")
            }
        }

        Divider()

        Menu {
            ForEach(HostDeviceIcon.linuxDistros) { icon in
                Button {
                    onSelect(icon)
                } label: {
                    Label(currentIcon == icon ? "✓ \(icon.displayName)" : icon.displayName, systemImage: icon.symbolName)
                }
            }
        } label: {
            Label("Linux Distributions", systemImage: "terminal.fill")
        }

        Menu {
            ForEach(HostDeviceIcon.operatingSystems) { icon in
                Button {
                    onSelect(icon)
                } label: {
                    Label(currentIcon == icon ? "✓ \(icon.displayName)" : icon.displayName, systemImage: icon.symbolName)
                }
            }
        } label: {
            Label("Operating Systems", systemImage: "desktopcomputer")
        }

        Menu {
            ForEach(HostDeviceIcon.infrastructureIcons) { icon in
                Button {
                    onSelect(icon)
                } label: {
                    Label(currentIcon == icon ? "✓ \(icon.displayName)" : icon.displayName, systemImage: icon.symbolName)
                }
            }
        } label: {
            Label("Network & Infrastructure", systemImage: "server.rack")
        }
    }
}

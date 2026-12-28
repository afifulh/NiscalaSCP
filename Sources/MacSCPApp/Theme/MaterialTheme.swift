import AppKit
import SwiftUI

/// Material Design 3 inspired semantic color & surface tokens for macOS (Light & Dark adaptive).
public enum MaterialTheme {
    // Primary Accent (Material Blue)
    public static let primary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.54, green: 0.71, blue: 0.98, alpha: 1.0) // #8AB4F8
            : NSColor(srgbRed: 0.10, green: 0.45, blue: 0.91, alpha: 1.0) // #1A73E8
    })

    public static let primaryContainer = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.14, green: 0.24, blue: 0.42, alpha: 1.0)
            : NSColor(srgbRed: 0.83, green: 0.89, blue: 0.99, alpha: 1.0)
    })

    public static let onPrimaryContainer = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.83, green: 0.89, blue: 0.99, alpha: 1.0)
            : NSColor(srgbRed: 0.04, green: 0.22, blue: 0.48, alpha: 1.0)
    })

    // Surface Hierarchy
    public static let surfaceBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 1.0) // #17191E
            : NSColor(srgbRed: 0.95, green: 0.96, blue: 0.98, alpha: 1.0) // #F2F4F8
    })

    public static let surfaceCard = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.13, green: 0.14, blue: 0.17, alpha: 1.0) // #21242B
            : NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1.0) // #FFFFFF
    })

    public static let surfaceContainerHigh = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.17, green: 0.18, blue: 0.22, alpha: 1.0)
            : NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1.0)
    })

    public static let outlineVariant = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.10)
            : NSColor(white: 0.0, alpha: 0.09)
    })

    // Always-Dark Terminal Palette
    public static let terminalBackgroundNS = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.102, alpha: 1.0) // #13151A
    public static let terminalHeader = Color(red: 0.105, green: 0.114, blue: 0.141) // #1B1D24
    public static let terminalForegroundNS = NSColor(srgbRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0) // #E6EAF2
    public static let terminalBackground = Color(nsColor: terminalBackgroundNS)

    public static let cornerRadius: CGFloat = 12
    public static let pillRadius: CGFloat = 10
}

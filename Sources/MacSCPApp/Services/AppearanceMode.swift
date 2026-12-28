import AppKit
import SwiftUI

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    public var iconName: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    @MainActor
    public func applyToApplication() {
        let targetAppearance: NSAppearance?
        switch self {
        case .auto:
            targetAppearance = nil
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        }
        NSApp?.appearance = targetAppearance
        for window in NSApp?.windows ?? [] {
            window.appearance = targetAppearance
        }
    }
}

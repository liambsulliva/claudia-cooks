//
//  AppPalette.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

extension ThemeColor {
    var nsColor: NSColor {
        switch self {
        case let .rgb(red, green, blue, alpha):
            NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        case .system(.windowBackground):
            .windowBackgroundColor
        case .system(.controlBackground):
            .controlBackgroundColor
        case .system(.textBackground):
            .textBackgroundColor
        }
    }
}

//* one theme's colours for AppKit and SwiftUI, each following the appearance it is drawn in
struct ThemeColors {
    let background: NSColor
    let surface: NSColor
    let inset: NSColor
    let raised: NSColor
    let sidebarTint: NSColor
    let secondaryText: NSColor

    init(theme: AppTheme) {
        background = Self.color(\.background, in: theme)
        surface = Self.color(\.surface, in: theme)
        inset = Self.color(\.inset, in: theme)
        raised = Self.color(\.raised, in: theme)
        sidebarTint = Self.color(\.sidebarTint, in: theme)
        secondaryText = Self.color(\.secondaryText, in: theme)
    }

    private static func color(_ slot: KeyPath<ThemePalette, ThemeColor>, in theme: AppTheme) -> NSColor {
        let light = theme.light[keyPath: slot].nsColor
        let dark = theme.dark[keyPath: slot].nsColor
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

// read through the theme store, so a view that draws one redraws when the theme changes
extension NSColor {
    static var appBackground: NSColor { ThemeStore.shared.colors.background }
    static var appSurface: NSColor { ThemeStore.shared.colors.surface }
    static var appInset: NSColor { ThemeStore.shared.colors.inset }
    static var appRaised: NSColor { ThemeStore.shared.colors.raised }
    static var appSidebarTint: NSColor { ThemeStore.shared.colors.sidebarTint }
    static var appSecondaryText: NSColor { ThemeStore.shared.colors.secondaryText }
}

extension Color {
    static var appBackground: Color { Color(nsColor: .appBackground) }
    static var appSurface: Color { Color(nsColor: .appSurface) }
    static var appInset: Color { Color(nsColor: .appInset) }
    static var appRaised: Color { Color(nsColor: .appRaised) }
    static var appSidebarTint: Color { Color(nsColor: .appSidebarTint) }
    static var appSecondaryText: Color { Color(nsColor: .appSecondaryText) }
}

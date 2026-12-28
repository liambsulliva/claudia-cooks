//
//  AppPalette.swift
//  claudia-cooks
//

import SwiftUI

#if os(iOS)
import UIKit

//* lets the colors below read the same on both platforms
typealias NSColor = UIColor

extension UIColor {
    convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension Color {
    init(nsColor: UIColor) { self.init(uiColor: nsColor) }
}
#else
import AppKit
#endif

extension ThemeColor {
    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

//* one theme's colours for AppKit and SwiftUI, each following the appearance it is drawn in
struct ThemeColors {
    let background: NSColor
    let surface: NSColor
    let inset: NSColor
    let raised: NSColor
    let sidebarTint: NSColor
    let dock: NSColor
    let secondaryText: NSColor
    //* the open recipe's row in the sidebar, which takes ink text in both halves
    let selectedRow: NSColor
    private let categoryCards: [IngredientCategory: NSColor]

    init(theme: AppTheme) {
        background = Self.color(\.background, in: theme)
        surface = Self.color(\.surface, in: theme)
        inset = Self.color(\.inset, in: theme)
        raised = Self.color(\.raised, in: theme)
        sidebarTint = Self.color(\.sidebarTint, in: theme)
        dock = Self.color(\.dock, in: theme)
        secondaryText = Self.color(\.secondaryText, in: theme)
        selectedRow = NSColor(light: theme.light.background, dark: .hex(0xCBBB81))
        categoryCards = Dictionary(uniqueKeysWithValues: IngredientCategory.allCases.map {
            ($0, NSColor(
                light: theme.light.categoryCard($0.accent, isDark: false), dark: theme.dark.categoryCard($0.accent, isDark: true)
            ))
        })
    }

    func card(for category: IngredientCategory) -> NSColor { categoryCards[category] ?? surface }

    private static func color(_ slot: KeyPath<ThemePalette, ThemeColor>, in theme: AppTheme) -> NSColor {
        NSColor(light: theme.light[keyPath: slot], dark: theme.dark[keyPath: slot])
    }
}

extension NSColor {
    convenience init(light: ThemeColor, dark: ThemeColor) {
        let light = light.nsColor
        let dark = dark.nsColor
        #if os(iOS)
        self.init { $0.userInterfaceStyle == .dark ? dark : light }
        #else
        self.init(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
        #endif
    }
}

// read through the theme store, so a view that draws one redraws when the theme changes
extension NSColor {
    static var appBackground: NSColor { ThemeStore.shared.colors.background }
    static var appSurface: NSColor { ThemeStore.shared.colors.surface }
    static var appInset: NSColor { ThemeStore.shared.colors.inset }
    static var appRaised: NSColor { ThemeStore.shared.colors.raised }
    static var appSidebarTint: NSColor { ThemeStore.shared.colors.sidebarTint }
    static var appDock: NSColor { ThemeStore.shared.colors.dock }
    static var appSelectedRow: NSColor { ThemeStore.shared.colors.selectedRow }
    static var appSecondaryText: NSColor { ThemeStore.shared.colors.secondaryText }
}

extension Color {
    static var appBackground: Color { Color(nsColor: .appBackground) }
    static var appSurface: Color { Color(nsColor: .appSurface) }
    static var appInset: Color { Color(nsColor: .appInset) }
    static var appRaised: Color { Color(nsColor: .appRaised) }
    static var appSidebarTint: Color { Color(nsColor: .appSidebarTint) }
    static var appDock: Color { Color(nsColor: .appDock) }
    static var appSelectedRow: Color { Color(nsColor: .appSelectedRow) }
    static var appSecondaryText: Color { Color(nsColor: .appSecondaryText) }

    static func appCard(for category: IngredientCategory) -> Color {
        Color(nsColor: ThemeStore.shared.colors.card(for: category))
    }
}

//* the colors every theme shares
extension Color {
    init(light: ThemeColor, dark: ThemeColor) {
        self.init(nsColor: NSColor(light: light, dark: dark))
    }

    static let appText = Color(light: .ink, dark: .cream)
    //* text and icons on a filled chip or button, dark in both halves
    static let appInk = Color(nsColor: ThemeColor.ink.nsColor)
    static let appFaint = Color(light: .hex(0x263E32, alpha: 0.1), dark: .hex(0xF0E6CF, alpha: 0.13))
    static let appChip = Color(light: .hex(0xFFFAEE), dark: .hex(0xF0E6CF, alpha: 0.08))
    static let appOn = Color(light: .hex(0xB9C49C), dark: .hex(0xA7B48C))
    static let appGood = Color(light: .hex(0x2C6B36), dark: .hex(0xB9DC9B))
    static let appWarning = Color(light: .hex(0x8A4A0A), dark: .hex(0xF1B272))
    static let appBad = Color(light: .hex(0xA8322A), dark: .hex(0xFFAB9D))
    static let appWorking = Color(light: .hex(0x24584C), dark: .hex(0x92C5B6))
    static let appMainButton = Color(light: .ink, dark: .hex(0xCBBB81))
    static let appMainButtonText = Color(light: .hex(0xFFF8E8), dark: .ink)
    static let appHighlight = Color(nsColor: ThemeColor.hex(0xAFC587).nsColor)
    //* switches, checkboxes and progress bars
    static let appControl = Color(nsColor: ThemeColor.hex(0x6F8F4C).nsColor)
}

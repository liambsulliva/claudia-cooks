//
//  AppTheme.swift
//  claudia-cooks
//

import Foundation

struct ThemeColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    // see-through, so the text keeps its strength on a tinted fill, the dark one matches the system label
    static let lightSecondaryText = ThemeColor(red: 0, green: 0, blue: 0, alpha: 0.6)
    static let darkSecondaryText = ThemeColor(red: 1, green: 1, blue: 1, alpha: 0.55)

    static func hex(_ value: UInt32, alpha: Double = 1) -> ThemeColor {
        ThemeColor(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}

struct ThemePalette: Equatable {
    let background: ThemeColor
    let surface: ThemeColor
    let inset: ThemeColor
    let raised: ThemeColor
    // laid over the sidebar's glass, so it keeps some alpha and the app content shows through
    let sidebarTint: ThemeColor
    let dock: ThemeColor
    let secondaryText: ThemeColor
}

//* a named pair of palettes, the system appearance picks which half shows
struct AppTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let light: ThemePalette
    let dark: ThemePalette
}

enum ThemeCatalog {
    static let all: [AppTheme] = [standard, midnightBlue, espresso, sage, plum, ink]

    static func theme(id: String?) -> AppTheme {
        all.first { $0.id == id } ?? standard
    }

    // the light half is the system's white as fixed values, and the dark half steps out from #111
    static let standard = AppTheme(
        id: "default",
        name: "Default",
        light: ThemePalette(
            background: .hex(0xFFFFFF),
            surface: .hex(0xFFFFFF),
            inset: .hex(0xFFFFFF),
            raised: .hex(0xFFFFFF),
            sidebarTint: .hex(0xEDEDED, alpha: 0.5),
            dock: .hex(0xF4F4F4),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x111111),
            surface: .hex(0x222222),
            inset: .hex(0x0C0C0C),
            raised: .hex(0x1C1C1C),
            sidebarTint: .hex(0x111111, alpha: 0.7),
            dock: .hex(0x1C1C1C),
            secondaryText: .darkSecondaryText
        )
    )

    static let midnightBlue = AppTheme(
        id: "midnight-blue",
        name: "Midnight Blue",
        light: ThemePalette(
            background: .hex(0xE6EEFB),
            surface: .hex(0xF6F9FE),
            inset: .hex(0xFFFFFF),
            raised: .hex(0xEDF3FC),
            sidebarTint: .hex(0xB4C9EB, alpha: 0.65),
            dock: .hex(0xF1F5FC),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x0B1322),
            surface: .hex(0x172339),
            inset: .hex(0x070D18),
            raised: .hex(0x111B2E),
            sidebarTint: .hex(0x03060C, alpha: 0.82),
            dock: .hex(0x131E33),
            secondaryText: .darkSecondaryText
        )
    )

    static let espresso = AppTheme(
        id: "espresso",
        name: "Espresso",
        light: ThemePalette(
            background: .hex(0xF3E5DC),
            surface: .hex(0xFBF5F1),
            inset: .hex(0xFEFCFA),
            raised: .hex(0xF7ECE5),
            sidebarTint: .hex(0xE9D3C5, alpha: 0.6),
            dock: .hex(0xF9F1EC),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x17110D),
            surface: .hex(0x271D16),
            inset: .hex(0x0F0B08),
            raised: .hex(0x1F1712),
            sidebarTint: .hex(0x17110D, alpha: 0.72),
            dock: .hex(0x221912),
            secondaryText: .darkSecondaryText
        )
    )

    static let sage = AppTheme(
        id: "sage",
        name: "Sage",
        light: ThemePalette(
            background: .hex(0xE7F0E9),
            surface: .hex(0xF5FAF7),
            inset: .hex(0xFCFEFD),
            raised: .hex(0xECF4EE),
            sidebarTint: .hex(0xB0D0BA, alpha: 0.65),
            dock: .hex(0xF1F7F3),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x0E1612),
            surface: .hex(0x1A2620),
            inset: .hex(0x090F0C),
            raised: .hex(0x141F19),
            sidebarTint: .hex(0x040705, alpha: 0.82),
            dock: .hex(0x17221C),
            secondaryText: .darkSecondaryText
        )
    )

    static let plum = AppTheme(
        id: "plum",
        name: "Plum",
        light: ThemePalette(
            background: .hex(0xF1ECF4),
            surface: .hex(0xFBF8FC),
            inset: .hex(0xFFFFFF),
            raised: .hex(0xF4F0F7),
            sidebarTint: .hex(0xCBB7DA, alpha: 0.65),
            dock: .hex(0xF8F4FA),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x160F1B),
            surface: .hex(0x251A2C),
            inset: .hex(0x0F0A13),
            raised: .hex(0x1D1424),
            sidebarTint: .hex(0x08050A, alpha: 0.82),
            dock: .hex(0x201727),
            secondaryText: .darkSecondaryText
        )
    )

    static let ink = AppTheme(
        id: "ink",
        name: "Ink",
        light: ThemePalette(
            background: .hex(0xDDEDF1),
            surface: .hex(0xF3F9FB),
            inset: .hex(0xFCFEFF),
            raised: .hex(0xE7F2F5),
            sidebarTint: .hex(0xC9E4EB, alpha: 0.6),
            dock: .hex(0xEEF6F8),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x000000),
            surface: .hex(0x151515),
            inset: .hex(0x080808),
            raised: .hex(0x0E0E0E),
            sidebarTint: .hex(0x000000, alpha: 0.8),
            dock: .hex(0x101010),
            secondaryText: .darkSecondaryText
        )
    )
}

//* the theme the user kept, plus the one the picker is trying out
struct ThemeSelection: Equatable {
    private(set) var keptID: String
    private(set) var previewedID: String?

    init(storedID: String?) {
        keptID = ThemeCatalog.theme(id: storedID).id
    }

    var active: AppTheme {
        ThemeCatalog.theme(id: previewedID ?? keptID)
    }

    mutating func preview(_ id: String) {
        previewedID = ThemeCatalog.theme(id: id).id
    }

    //* steps the preview through the catalogue from the theme now showing, and stops at either end
    mutating func movePreview(by offset: Int) {
        let themes = ThemeCatalog.all
        let current = themes.firstIndex { $0.id == active.id } ?? 0
        previewedID = themes[min(max(current + offset, 0), themes.count - 1)].id
    }

    mutating func cancelPreview() {
        previewedID = nil
    }

    mutating func keep(_ id: String) {
        keptID = ThemeCatalog.theme(id: id).id
        previewedID = nil
    }
}

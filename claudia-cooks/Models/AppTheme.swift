//
//  AppTheme.swift
//  claudia-cooks
//

import Foundation

enum ThemeSystemColor: Equatable {
    case windowBackground
    case controlBackground
    case textBackground
}

enum ThemeColor: Equatable {
    case rgb(red: Double, green: Double, blue: Double, alpha: Double)
    case system(ThemeSystemColor)

    static let clear = ThemeColor.rgb(red: 0, green: 0, blue: 0, alpha: 0)
    // see-through, so the text keeps its strength on a tinted fill, the dark one matches the system label
    static let lightSecondaryText = ThemeColor.rgb(red: 0, green: 0, blue: 0, alpha: 0.6)
    static let darkSecondaryText = ThemeColor.rgb(red: 1, green: 1, blue: 1, alpha: 0.55)

    static func hex(_ value: UInt32, alpha: Double = 1) -> ThemeColor {
        .rgb(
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
    // laid over the sidebar's glass, so it keeps some of its alpha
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

    // the light half keeps the system colours, and the dark half steps out from #111
    static let standard = AppTheme(
        id: "default",
        name: "Default",
        light: ThemePalette(
            background: .system(.windowBackground),
            surface: .system(.controlBackground),
            inset: .system(.textBackground),
            raised: .system(.windowBackground),
            sidebarTint: .clear,
            dock: .rgb(red: 0.955, green: 0.955, blue: 0.955, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x111111),
            surface: .hex(0x222222),
            inset: .hex(0x0C0C0C),
            raised: .hex(0x1C1C1C),
            sidebarTint: .hex(0x111111, alpha: 0.7),
            dock: .hex(0x1C1C1C, alpha: 0.97),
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
            sidebarTint: .hex(0xE1EEFF, alpha: 0.6),
            dock: .hex(0xF1F5FC, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x0B1322),
            surface: .hex(0x172339),
            inset: .hex(0x070D18),
            raised: .hex(0x111B2E),
            sidebarTint: .hex(0x0B1322, alpha: 0.72),
            dock: .hex(0x131E33, alpha: 0.97),
            secondaryText: .darkSecondaryText
        )
    )

    static let espresso = AppTheme(
        id: "espresso",
        name: "Espresso",
        light: ThemePalette(
            background: .hex(0xEEEEEE),
            surface: .hex(0xF8F8F8),
            inset: .hex(0xFDFDFD),
            raised: .hex(0xF2F2F2),
            sidebarTint: .hex(0xE6E6E6, alpha: 0.6),
            dock: .hex(0xF5F5F5, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x17110D),
            surface: .hex(0x271D16),
            inset: .hex(0x0F0B08),
            raised: .hex(0x1F1712),
            sidebarTint: .hex(0x17110D, alpha: 0.72),
            dock: .hex(0x221912, alpha: 0.97),
            secondaryText: .darkSecondaryText
        )
    )

    static let sage = AppTheme(
        id: "sage",
        name: "Sage",
        light: ThemePalette(
            background: .hex(0xE9F0E7),
            surface: .hex(0xF7FAF5),
            inset: .hex(0xFDFEFC),
            raised: .hex(0xEEF4EC),
            sidebarTint: .hex(0xE0F2DC, alpha: 0.6),
            dock: .hex(0xF3F7F1, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x0E1612),
            surface: .hex(0x1A2620),
            inset: .hex(0x090F0C),
            raised: .hex(0x141F19),
            sidebarTint: .hex(0x0E1612, alpha: 0.72),
            dock: .hex(0x17221C, alpha: 0.97),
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
            sidebarTint: .hex(0xF4EAFB, alpha: 0.6),
            dock: .hex(0xF8F4FA, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x160F1B),
            surface: .hex(0x251A2C),
            inset: .hex(0x0F0A13),
            raised: .hex(0x1D1424),
            sidebarTint: .hex(0x160F1B, alpha: 0.72),
            dock: .hex(0x201727, alpha: 0.97),
            secondaryText: .darkSecondaryText
        )
    )

    static let ink = AppTheme(
        id: "ink",
        name: "Ink",
        light: ThemePalette(
            background: .hex(0xF2F2F2),
            surface: .hex(0xFFFFFF),
            inset: .hex(0xFFFFFF),
            raised: .hex(0xF8F8F8),
            sidebarTint: .hex(0xE8E8E8, alpha: 0.6),
            dock: .hex(0xFFFFFF, alpha: 0.97),
            secondaryText: .lightSecondaryText
        ),
        dark: ThemePalette(
            background: .hex(0x000000),
            surface: .hex(0x151515),
            inset: .hex(0x080808),
            raised: .hex(0x0E0E0E),
            sidebarTint: .hex(0x000000, alpha: 0.8),
            dock: .hex(0x101010, alpha: 0.97),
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

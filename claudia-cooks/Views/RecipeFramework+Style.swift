//
//  RecipeFramework+Style.swift
//  claudia-cooks
//

import SwiftUI

extension RecipeFramework {
    //* for fills, with ink text on them
    var accentColor: Color { Self.accentColors[self] ?? .appOn }

    //* for text and icons on white paper
    var deepColor: Color { Color(nsColor: deep.nsColor) }

    //* for icons and outlines on a card or the window
    var signColor: Color { Self.signColors[self] ?? .appText }

    private static let accentColors = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Color(nsColor: $0.accent.nsColor)) })
    private static let signColors = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Color(light: $0.deep, dark: $0.accent)) })

    //* the hills behind a framework card
    var curveColor: Color { Color(nsColor: curve.nsColor) }

    var accent: ThemeColor {
        switch self {
        case .handhelds: .hex(0xECCA78)
        case .bowls: .hex(0xAFC587)
        case .soups: .hex(0xF1B272)
        case .sautes: .hex(0xEE9A7B)
        case .braises: .hex(0xD99CB3)
        case .bakes: .hex(0xC6ADD6)
        }
    }

    var deep: ThemeColor {
        switch self {
        case .handhelds: .hex(0x6A4A0C)
        case .bowls: .hex(0x3C5A2A)
        case .soups: .hex(0x7B440F)
        case .sautes: .hex(0x96371A)
        case .braises: .hex(0x742F4B)
        case .bakes: .hex(0x5A3D72)
        }
    }

    private var curve: ThemeColor {
        switch self {
        case .handhelds: .hex(0xE0B658)
        case .bowls: .hex(0x9AB56E)
        case .soups: .hex(0xE59D57)
        case .sautes: .hex(0xE98E6E)
        case .braises: .hex(0xD391A9)
        case .bakes: .hex(0xBB9ECD)
        }
    }
}

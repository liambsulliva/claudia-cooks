//
//  IngredientCategory+Style.swift
//  claudia-cooks
//

import SwiftUI

extension IngredientCategory {
    //* for fills, with ink text on them
    var accentColor: Color { Self.accentColors[self] ?? .appOn }

    //* for text, icons and outlines on a card or the window
    var signColor: Color { Self.signColors[self] ?? .appText }

    //! two colors that follow the appearance never compare as equal, so making one on each read would redraw every view that uses it
    private static let accentColors = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Color(nsColor: $0.accent.nsColor)) })
    private static let signColors = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Color(light: $0.deep, dark: $0.accent)) })

    var accent: ThemeColor {
        switch self {
        case .protein: .hex(0xE9A095)
        case .carbs: .hex(0xECCA78)
        case .produce: .hex(0xAFC587)
        case .dairy: .hex(0xA9C9D2)
        case .fats: .hex(0xF1B272)
        case .aromatics: .hex(0xC6ADD6)
        case .spices: .hex(0xD9966F)
        case .acids: .hex(0xCCD766)
        case .liquids: .hex(0x92C5B6)
        case .enhancers: .hex(0xD99CB3)
        }
    }

    var deep: ThemeColor {
        switch self {
        case .protein: .hex(0x8A3431)
        case .carbs: .hex(0x6A4A0C)
        case .produce: .hex(0x3C5A2A)
        case .dairy: .hex(0x2B5563)
        case .fats: .hex(0x7B440F)
        case .aromatics: .hex(0x5A3D72)
        case .spices: .hex(0x793414)
        case .acids: .hex(0x4E580E)
        case .liquids: .hex(0x24584C)
        case .enhancers: .hex(0x742F4B)
        }
    }
}

//
//  IngredientCategory+Style.swift
//  claudia-cooks
//

import SwiftUI

extension IngredientCategory {
    var accentColor: Color { Color(nsColor: accent.nsColor) }

    var accent: ThemeColor {
        switch self {
        case .protein: ThemeColor(red: 0.88, green: 0.42, blue: 0.38, alpha: 1)
        case .carbs: ThemeColor(red: 0.93, green: 0.72, blue: 0.28, alpha: 1)
        case .produce: ThemeColor(red: 0.36, green: 0.72, blue: 0.46, alpha: 1)
        case .dairy: ThemeColor(red: 0.96, green: 0.78, blue: 0.34, alpha: 1)
        case .fats: ThemeColor(red: 0.98, green: 0.62, blue: 0.22, alpha: 1)
        case .aromatics: ThemeColor(red: 0.58, green: 0.48, blue: 0.86, alpha: 1)
        case .spices: ThemeColor(red: 0.52, green: 0.68, blue: 0.32, alpha: 1)
        case .acids: ThemeColor(red: 0.95, green: 0.55, blue: 0.18, alpha: 1)
        case .liquids: ThemeColor(red: 0.28, green: 0.62, blue: 0.78, alpha: 1)
        case .enhancers: ThemeColor(red: 0.72, green: 0.38, blue: 0.48, alpha: 1)
        }
    }

    //* the wash on a category's card, grey where a warm accent would fade to cream on white, and only carbs stay cream
    func surfaceTint(isDark: Bool) -> ThemeColor {
        let isWarm = accent.red > accent.blue
        return isWarm && !isDark && self != .carbs ? .hex(0x8C8C8C) : accent
    }
}

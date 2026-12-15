//
//  IngredientCategory+HTML.swift
//  claudia-cooks
//

import Foundation

extension IngredientCategory {
    var htmlAccentHex: String {
        switch self {
        case .protein: "#E06B61"
        case .carbs: "#EDB847"
        case .produce: "#5CB875"
        case .dairy: "#F5C757"
        case .fats: "#FA9E38"
        case .aromatics: "#947ADB"
        case .spices: "#85AD52"
        case .acids: "#F28C2E"
        case .liquids: "#479EC7"
        case .enhancers: "#B8617A"
        }
    }
}

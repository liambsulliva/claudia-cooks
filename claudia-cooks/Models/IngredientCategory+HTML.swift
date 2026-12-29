//
//  IngredientCategory+HTML.swift
//  claudia-cooks
//

import Foundation

extension IngredientCategory {
    //* protein, carbs and fats are a shade stronger here, for the macro ring on white
    var htmlAccentHex: String {
        switch self {
        case .protein: "#E08D80"
        case .carbs: "#E6BD5A"
        case .produce: "#AFC587"
        case .dairy: "#A9C9D2"
        case .fats: "#EC9C55"
        case .aromatics: "#C6ADD6"
        case .spices: "#D9966F"
        case .acids: "#CCD766"
        case .liquids: "#92C5B6"
        case .enhancers: "#D99CB3"
        }
    }
}

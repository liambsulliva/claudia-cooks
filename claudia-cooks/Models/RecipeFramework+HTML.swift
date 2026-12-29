//
//  RecipeFramework+HTML.swift
//  claudia-cooks
//

import Foundation

extension RecipeFramework {
    //* the deep color, since the page writes with it on white
    var htmlAccentHex: String {
        switch self {
        case .handhelds: "#6A4A0C"
        case .bowls: "#3C5A2A"
        case .soups: "#7B440F"
        case .sautes: "#96371A"
        case .braises: "#742F4B"
        case .bakes: "#5A3D72"
        }
    }

    //* the card color, behind the step numbers
    var htmlFillHex: String {
        switch self {
        case .handhelds: "#ECCA78"
        case .bowls: "#AFC587"
        case .soups: "#F1B272"
        case .sautes: "#EE9A7B"
        case .braises: "#D99CB3"
        case .bakes: "#C6ADD6"
        }
    }
}

//
//  IngredientCategory.swift
//  claudia-cooks
//

import Foundation

enum IngredientCategory: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case protein
    case carbs
    case produce
    case dairy
    case fats
    case aromatics
    case spices
    case acids
    case liquids
    case enhancers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .protein: "Protein"
        case .carbs: "Carbs/Starch"
        case .produce: "Produce"
        case .dairy: "Dairy"
        case .fats: "Fat Sources"
        case .aromatics: "Aromatics"
        case .spices: "Spices/Herbs"
        case .acids: "Acids/Citrus"
        case .liquids: "Liquids/Bases"
        case .enhancers: "Flavor Enhancers"
        }
    }

    var promptLabel: String {
        switch self {
        case .protein: "Protein"
        case .carbs: "Carbs and starch"
        case .produce: "Produce"
        case .dairy: "Dairy"
        case .fats: "Fat sources"
        case .aromatics: "Aromatics"
        case .spices: "Spices and herbs"
        case .acids: "Acids and citrus"
        case .liquids: "Liquids and bases"
        case .enhancers: "Flavor enhancers"
        }
    }

    var icon: String {
        switch self {
        case .protein: "food-chicken-leg"
        case .carbs: "food-grain"
        case .produce: "food-carrot"
        case .dairy: "food-milk-carton"
        case .fats: "food-olive"
        case .aromatics: "food-garlic"
        case .spices: "food-herbs-bundle"
        case .acids: "food-cut-lemon"
        case .liquids: "food-jug"
        case .enhancers: "food-pestle-mortar"
        }
    }

    var maxSelectionCount: Int {
        switch self {
        case .protein, .carbs, .fats, .acids, .liquids: 2
        case .dairy, .aromatics, .enhancers: 3
        case .produce, .spices: 4
        }
    }

    /// Resolves persisted selection keys and legacy classifier labels.
    init?(storageKey: String) {
        let normalized = storageKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let category = IngredientCategory(rawValue: normalized) {
            self = category
            return
        }

        switch normalized {
        case "veg", "vegetables", "vegetable":
            self = .produce
        case "cheese":
            self = .dairy
        case "sauces", "sauce", "condiments":
            self = .enhancers
        case "starch", "carbs_starch", "carb":
            self = .carbs
        case "fat", "oil", "oils":
            self = .fats
        case "herbs", "spice", "dried_herbs":
            self = .spices
        case "acid", "citrus", "vinegar":
            self = .acids
        case "liquid", "broth", "wine", "base", "bases":
            self = .liquids
        case "umami", "flavor_enhancers", "flavor_enhancer", "enhancer":
            self = .enhancers
        default:
            return nil
        }
    }
}

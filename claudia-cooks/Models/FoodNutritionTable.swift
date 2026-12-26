//
//  FoodNutritionTable.swift
//  claudia-cooks
//

import Foundation

//* what 100 g of a food holds, and what a cup or one piece of it weighs
struct FoodNutrition: WeighedFood, Equatable {
    let names: [String]
    let per100g: IngredientFacts.Nutrition
    var gramsPerCup: Double?
    //* by portion word, such as clove or can, with "each" for an item counted without one
    var gramsPerPiece: [String: Double]
}

typealias FoodNutritionTable = FoodTable<FoodNutrition>

extension FoodTable where Food == FoodNutrition {
    static var shared: FoodNutritionTable { FoodTables.nutrition }
}

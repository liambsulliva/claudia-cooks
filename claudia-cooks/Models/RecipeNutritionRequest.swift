//
//  RecipeNutritionRequest.swift
//  claudia-cooks
//

import Foundation

//* one short model request, for a recipe whose page has no nutrition and whose ingredients the app can't weigh
struct RecipeNutritionRequest {
    private static let calorieRange = 10...4000

    let recipe: GeneratedRecipe

    var modelRequest: IdleModelRequest {
        IdleModelRequest(
            systemPrompt: """
            You estimate the nutrition of a home cook's recipe.
            Add up what every ingredient holds, then divide by the number of servings. Count only the frying oil the food takes up.
            Reply with one line in this form and nothing else, with the numbers for one serving:
            N: 4 servings, 520 kcal, 38 P, 42 C, 22 F
            """,
            userPrompt: """
            Recipe: \(recipe.title)
            Servings: \(recipe.servingCount)
            Ingredients:
            \(recipe.ingredients.map { "- \($0)" }.joined(separator: "\n"))
            """,
            maxCompletionTokens: 64,
            temperature: 0.2
        )
    }

    //* the reply's numbers with the recipe's own serving count, or nil when one of them is missing
    func macros(from reply: String) -> RecipeMacros? {
        guard let read = RecipeResponseParser.recipe(from: reply, expecting: .nutrition)?.macros,
              let calories = read.calories, Self.calorieRange.contains(calories),
              let protein = read.proteinGrams, let carbs = read.carbsGrams, let fat = read.fatGrams else {
            return nil
        }
        return RecipeMacros(
            servings: recipe.servingCount, calories: calories, proteinGrams: protein, carbsGrams: carbs, fatGrams: fat
        )
    }
}

//
//  RecipeMacroCalculator.swift
//  claudia-cooks
//

import Foundation

//* works out per-serving RecipeMacros from USDA food data when it covers enough of the recipe
enum RecipeMacroCalculator {
    static let defaultServings = 4
    static let minimumCoverage = 0.75

    enum MacroPromptMode: Equatable, Sendable {
        case servingsOnly
        case full
    }

    //* asks for nutrition whenever it is on, since the calculator can't cover every recipe
    static func promptMode(includeMacros: Bool) -> MacroPromptMode {
        includeMacros ? .full : .servingsOnly
    }

    struct Quantity: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case grams(Double)
            case cups(Double)
        }

        let kind: Kind
    }

    //* returns deterministic USDA macros when coverage passes the threshold, else falls back to the model's N: estimate or its serving count
    static func resolvedMacros(
        for recipe: GeneratedRecipe,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared,
        foods: FoodNutritionTable = .shared
    ) -> RecipeMacros? {
        if let calculated = calculate(for: recipe, servings: servings, library: library, foods: foods) {
            return calculated
        }
        if let existing = recipe.macros, existing.hasNutrition || (existing.servings ?? 0) > 0 {
            return existing
        }
        return nil
    }

    //* what a new recipe keeps, which always has a serving count and has nutrition only when that setting is on
    static func finalMacros(
        for recipe: GeneratedRecipe,
        includeMacros: Bool,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared,
        foods: FoodNutritionTable = .shared
    ) -> RecipeMacros {
        let count = servings.flatMap { $0 > 0 ? $0 : nil } ?? recipe.servingCount
        guard includeMacros else { return RecipeMacros(servings: count) }
        var macros = resolvedMacros(for: recipe, servings: count, library: library, foods: foods) ?? RecipeMacros()
        if (macros.servings ?? 0) <= 0 { macros.servings = count }
        return macros
    }

    //* computes per-serving macros from ingredient quantities and USDA per100g/gramsPerCup data, or nil when coverage is too low
    static func calculate(
        for recipe: GeneratedRecipe,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared,
        foods: FoodNutritionTable = .shared
    ) -> RecipeMacros? {
        let entries = resolvedEntries(for: recipe)
        guard !entries.isEmpty else {
            return nil
        }

        var considered = 0
        var resolved = 0
        var totalKcal = 0.0
        var totalProtein = 0.0
        var totalCarbs = 0.0
        var totalFat = 0.0

        for entry in entries {
            let quantityText = entry.quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = IngredientSense.resolved(entry.name.trimmingCharacters(in: .whitespacesAndNewlines), amount: quantityText)
            guard !name.isEmpty, !isNegligiblePantryItem(name: name, quantity: quantityText) else {
                continue
            }

            let weighed = weighed(name: name, variant: entry.variant ?? "", quantity: quantityText, library: library, foods: foods)
            guard let weighed, weighed.grams > 0 else {
                if !isSeasoning(name: name, quantity: quantityText, per100g: weighed?.per100g) { considered += 1 }
                continue
            }

            considered += 1
            resolved += 1
            let factor = weighed.grams / 100.0
            totalKcal += weighed.per100g.kcal * factor
            totalProtein += weighed.per100g.protein * factor
            totalCarbs += weighed.per100g.carbs * factor
            totalFat += weighed.per100g.fat * factor
        }

        guard considered > 0,
              resolved > 0,
              Double(resolved) / Double(considered) >= minimumCoverage,
              totalKcal > 0 else {
            return nil
        }

        let portionCount = max(1, servings ?? recipe.macros?.servings ?? defaultServings)
        let divisor = Double(portionCount)
        return RecipeMacros(
            servings: portionCount,
            calories: max(1, Int((totalKcal / divisor).rounded())),
            proteinGrams: max(0, Int((totalProtein / divisor).rounded())),
            carbsGrams: max(0, Int((totalCarbs / divisor).rounded())),
            fatGrams: max(0, Int((totalFat / divisor).rounded()))
        )
    }

    //* converts a parsed quantity string into grams using direct weights or volume times gramsPerCup
    static func grams(forQuantity text: String, facts: IngredientFacts) -> Double? {
        guard let quantity = parseQuantity(text) else {
            return nil
        }
        switch quantity.kind {
        case .grams(let value):
            return value
        case .cups(let cups):
            guard let gramsPerCup = facts.gramsPerCup, gramsPerCup > 0 else {
                return nil
            }
            return cups * gramsPerCup
        }
    }

    //* what an ingredient weighs and holds, with no grams when its amount says nothing the data can weigh
    static func weighed(
        name: String, variant: String, quantity: String, library: IngredientFactsLibrary, foods: FoodNutritionTable
    ) -> (per100g: IngredientFacts.Nutrition, grams: Double)? {
        let notes = "\(variant) \(quantity)"
        var match = foods.match(for: name, notes: notes)
        if !variant.isEmpty, let cut = foods.match(for: "\(name) \(variant)", notes: notes), cut.length > (match?.length ?? 0) { match = cut }

        // a catalogue item with a longer name is the closer one, as goat cheese is to cheese
        let facts = nutritionFacts(for: name, in: library)
        if let facts, let nutrition = facts.per100g, IngredientNameKey.words(facts.name).count > (match?.length ?? 0) {
            return (nutrition, grams(forQuantity: quantity, facts: facts) ?? 0)
        }
        guard let food = match?.food else { return nil }

        let grams = switch parseQuantity(quantity)?.kind {
        case .grams(let value): value
        case .cups(let cups): cups * (food.gramsPerCup ?? 0)
        case nil: food.grams(ofPieces: quantity, name: name) ?? 0
        }
        return (food.per100g, isFryingOil(food, grams: grams, text: "\(name) \(notes)") ? grams * absorbedFryingOil : grams)
    }

    //* the share of a pan of frying oil that ends up in the food
    private static let absorbedFryingOil = 0.1
    private static let cupOfOil = 215.0

    private static func isFryingOil(_ food: FoodNutrition, grams: Double, text: String) -> Bool {
        guard food.per100g.fat >= 99 else { return false }
        let isForFrying = !Set(IngredientNameKey.words(text)).isDisjoint(with: ["fry", "frying", "deep"])
        return grams >= (isForFrying ? cupOfOil / 4 : cupOfOil)
    }

    //* whether a line the data can't weigh is too small to change the numbers, such as a teaspoon of sumac or parsley to serve
    private static func isSeasoning(name: String, quantity: String, per100g: IngredientFacts.Nutrition?) -> Bool {
        if let measured = RecipeAmount.measured(quantity) { return measured.value <= 15 }
        if !Set(IngredientNameKey.words("\(quantity) \(name)")).isDisjoint(with: ["sprig", "leaf", "spray"]) { return true }
        return quantity.isEmpty && per100g.map { $0.kcal < 100 } ?? false
    }

    //* reads a weight or a volume out of any amount a recipe writes
    static func parseQuantity(_ raw: String) -> Quantity? {
        guard let measured = RecipeAmount.measured(raw), measured.value > 0 else {
            return nil
        }
        return Quantity(kind: measured.isWeight ? .grams(measured.value) : .cups(measured.value / RecipeUnit.cup.base))
    }

    //* the record of the name itself, or of the catalogue item it is a kind or a cut of, so almond butter never reads as butter
    static func facts(for name: String, in library: IngredientFactsLibrary) -> IngredientFacts? {
        if let direct = library.facts(for: name) {
            return direct
        }
        return IngredientCatalogIndex.current.itemNames(for: IngredientSelectionLabel.baseOption(from: name))
            .lazy.compactMap { library.facts(for: $0) }.first
    }

    //* the same, past any record that has no nutrition, such as the text Gemma writes for an ingredient's panel
    static func nutritionFacts(for name: String, in library: IngredientFactsLibrary) -> IngredientFacts? {
        if let direct = library.facts(for: name), direct.per100g != nil {
            return direct
        }
        return IngredientCatalogIndex.current.itemNames(for: IngredientSelectionLabel.baseOption(from: name))
            .lazy.compactMap { library.facts(for: $0) }.first { $0.per100g != nil }
    }

    static func resolvedEntries(for recipe: GeneratedRecipe) -> [GeneratedIngredient] {
        let structured = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        if !structured.isEmpty {
            return structured
        }
        return recipe.ingredients.map { GeneratedIngredient.fromIngredientLine($0) }
    }

    private static func isNegligiblePantryItem(name: String, quantity: String) -> Bool {
        if isNegligiblePantryName(name) {
            return true
        }
        let lowerQuantity = quantity.lowercased()
        let pinchMarkers = ["to taste", "pinch", "dash", "as needed", "optional", "for garnish", "for serving"]
        return pinchMarkers.contains { lowerQuantity.contains($0) }
    }

    private static func isNegligiblePantryName(_ name: String) -> Bool {
        let words = Set(IngredientNameKey.words(name))
        guard !words.isEmpty else {
            return true
        }
        if words == ["salt"] || words == ["kosher", "salt"] || words == ["sea", "salt"] || words == ["flaky", "salt"] {
            return true
        }
        if words == ["pepper"] || words == ["black", "pepper"] || words == ["cracked", "black", "pepper"]
            || words == ["salt", "pepper"] || words == ["salt", "and", "pepper"] {
            return true
        }
        return isWater(name)
    }

    static func isWater(_ name: String) -> Bool {
        let words = Set(IngredientNameKey.words(name))
        return words == ["water"] || words == ["cold", "water"] || words == ["warm", "water"]
            || words == ["hot", "water"] || words == ["ice"]
    }
}

extension RecipeMacros {
    var nutrition: RecipeMacros? {
        guard hasNutrition else { return nil }
        return RecipeMacros(calories: calories, proteinGrams: proteinGrams, carbsGrams: carbsGrams, fatGrams: fatGrams)
    }
}

//
//  RecipeMacroCalculator.swift
//  claudia-cooks
//

import Foundation

//* computes per-serving RecipeMacros from vetted USDA IngredientFactsLibrary data when coverage is high enough
enum RecipeMacroCalculator {
    static let defaultServings = 4
    static let minimumCoverage = 0.75

    enum MacroPromptMode: Equatable, Sendable {
        case servingsOnly
        case full
    }

    struct Quantity: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case grams(Double)
            case cups(Double)
        }

        let kind: Kind
    }

    //* asks for the serving count alone when nutrition is off, or when every selected ingredient has USDA per100g data and no custom prompt adds unlisted items
    static func promptMode(
        includeMacros: Bool,
        framework: RecipeFramework,
        selections: RecipeSelections?,
        library: IngredientFactsLibrary = .shared
    ) -> MacroPromptMode {
        guard includeMacros else {
            return .servingsOnly
        }
        guard let selections,
              selections.normalizedCustomPrompt.isEmpty,
              hasFullUSDACoverage(for: selections, categories: framework.applicableCategories, library: library) else {
            return .full
        }
        return .servingsOnly
    }

    //* true when the user picked at least one ingredient and every non-pantry pick has USDA per100g data
    static func hasFullUSDACoverage(
        for selections: RecipeSelections,
        categories: [IngredientCategory],
        library: IngredientFactsLibrary = .shared
    ) -> Bool {
        let active = selections.activeIngredients(for: categories)
            .filter { !isNegligiblePantryName($0.label) }
        guard !active.isEmpty else {
            return false
        }
        return active.allSatisfy { item in
            facts(for: item.label, in: library)?.per100g != nil
        }
    }

    //* returns deterministic USDA macros when coverage passes the threshold, else falls back to the model's N: estimate or its serving count
    static func resolvedMacros(
        for recipe: GeneratedRecipe,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared
    ) -> RecipeMacros? {
        if let calculated = calculate(for: recipe, servings: servings, library: library) {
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
        library: IngredientFactsLibrary = .shared
    ) -> RecipeMacros {
        let count = servings.flatMap { $0 > 0 ? $0 : nil } ?? recipe.servingCount
        guard includeMacros else { return RecipeMacros(servings: count) }
        var macros = resolvedMacros(for: recipe, servings: count, library: library) ?? RecipeMacros()
        if (macros.servings ?? 0) <= 0 { macros.servings = count }
        return macros
    }

    //* computes per-serving macros from ingredient quantities and USDA per100g/gramsPerCup data, or nil when coverage is too low
    static func calculate(
        for recipe: GeneratedRecipe,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared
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
            guard !name.isEmpty else {
                continue
            }
            if isNegligiblePantryItem(name: name, quantity: quantityText) {
                continue
            }

            considered += 1
            guard let facts = facts(for: name, in: library),
                  let nutrition = facts.per100g,
                  let grams = grams(forQuantity: quantityText, facts: facts),
                  grams > 0 else {
                continue
            }

            resolved += 1
            let factor = grams / 100.0
            totalKcal += nutrition.kcal * factor
            totalProtein += nutrition.protein * factor
            totalCarbs += nutrition.carbs * factor
            totalFat += nutrition.fat * factor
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

    private static func resolvedEntries(for recipe: GeneratedRecipe) -> [GeneratedIngredient] {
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
        if words == ["water"] || words == ["cold", "water"] || words == ["warm", "water"]
            || words == ["hot", "water"] || words == ["ice"] {
            return true
        }
        return false
    }
}

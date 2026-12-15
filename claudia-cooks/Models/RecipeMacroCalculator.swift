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
        case off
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

    //* uses servings-only prompt when every selected ingredient has USDA per100g data and no custom prompt adds unlisted items
    static func promptMode(
        includeMacros: Bool,
        framework: RecipeFramework,
        selections: RecipeSelections?,
        library: IngredientFactsLibrary = .shared
    ) -> MacroPromptMode {
        guard includeMacros else {
            return .off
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

    //* returns deterministic USDA macros when coverage passes the threshold, else falls back to the model's N: estimate
    static func resolvedMacros(
        for recipe: GeneratedRecipe,
        servings: Int? = nil,
        library: IngredientFactsLibrary = .shared
    ) -> RecipeMacros? {
        if let calculated = calculate(for: recipe, servings: servings, library: library) {
            return calculated
        }
        if let existing = recipe.macros, existing.hasMinimumContent {
            return existing
        }
        return nil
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
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                continue
            }
            let quantityText = entry.quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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

    //* parses a leading weight or volume quantity, including fractions, mixed numbers and ranges
    static func parseQuantity(_ raw: String) -> Quantity? {
        let normalized = normalizeFractions(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return nil
        }

        let tokens = normalized.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else {
            return nil
        }

        // handle compact forms such as "450g", "200ml", "1.5kg"
        if let compact = splitCompactNumberAndUnit(tokens[0]),
           let value = parseNumberValue(compact.number),
           let unit = parseUnit(compact.unit) {
            return quantity(value: value, unit: unit)
        }

        var index = 0
        guard let firstValue = parseLeadingNumber(tokens, index: &index) else {
            return nil
        }

        var value = firstValue
        if index < tokens.count {
            let connector = tokens[index].lowercased()
            if connector == "-" || connector == "–" || connector == "to" {
                var nextIndex = index + 1
                if let high = parseLeadingNumber(tokens, index: &nextIndex) {
                    value = (firstValue + high) / 2.0
                    index = nextIndex
                }
            }
        }

        guard index < tokens.count else {
            return nil
        }

        // support two-word "fl oz" before single-word units
        if index + 1 < tokens.count,
           tokens[index].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "fl",
           tokens[index + 1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,")) == "oz" {
            return quantity(value: value, unit: .fluidOunce)
        }

        guard let unit = parseUnit(tokens[index]) else {
            return nil
        }
        return quantity(value: value, unit: unit)
    }

    //* matches an ingredient name directly or by longest built-in catalog item name
    static func facts(for name: String, in library: IngredientFactsLibrary) -> IngredientFacts? {
        if let direct = library.facts(for: name) {
            return direct
        }
        let words = Set(IngredientNameKey.words(IngredientSelectionLabel.baseOption(from: name)))
        guard !words.isEmpty else {
            return nil
        }

        var best: (facts: IngredientFacts, wordCount: Int, length: Int)?
        for category in IngredientCategory.allCases {
            for group in IngredientCatalog.defaultOptionGroups(for: category) {
                for option in group.options {
                    let optionWords = Set(IngredientNameKey.words(option))
                    guard !optionWords.isEmpty, optionWords.isSubset(of: words) else {
                        continue
                    }
                    guard let candidate = library.facts(for: option) else {
                        continue
                    }
                    let isBetter = best.map {
                        optionWords.count > $0.wordCount
                            || (optionWords.count == $0.wordCount && option.count > $0.length)
                    } ?? true
                    if isBetter {
                        best = (candidate, optionWords.count, option.count)
                    }
                }
            }
        }
        return best?.facts
    }

    private enum Unit {
        case gram, kilogram, ounce, pound
        case cup, tablespoon, teaspoon, milliliter, liter, fluidOunce
    }

    private static func quantity(value: Double, unit: Unit) -> Quantity? {
        guard value > 0 else {
            return nil
        }
        switch unit {
        case .gram: return Quantity(kind: .grams(value))
        case .kilogram: return Quantity(kind: .grams(value * 1000.0))
        case .ounce: return Quantity(kind: .grams(value * 28.3495))
        case .pound: return Quantity(kind: .grams(value * 453.592))
        case .cup: return Quantity(kind: .cups(value))
        case .tablespoon: return Quantity(kind: .cups(value / 16.0))
        case .teaspoon: return Quantity(kind: .cups(value / 48.0))
        case .milliliter: return Quantity(kind: .cups(value / 236.588))
        case .liter: return Quantity(kind: .cups(value * 1000.0 / 236.588))
        case .fluidOunce: return Quantity(kind: .cups(value / 8.0))
        }
    }

    private static func parseUnit(_ token: String) -> Unit? {
        let cleaned = token.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,;()"))
        switch cleaned {
        case "g", "gram", "grams": return .gram
        case "kg", "kilo", "kilos", "kilogram", "kilograms": return .kilogram
        case "oz", "ounce", "ounces": return .ounce
        case "lb", "lbs", "pound", "pounds": return .pound
        case "c", "cup", "cups": return .cup
        case "tbsp", "tbsps", "tbs", "tablespoon", "tablespoons": return .tablespoon
        case "tsp", "tsps", "teaspoon", "teaspoons": return .teaspoon
        case "ml", "milliliter", "milliliters", "millilitre", "millilitres": return .milliliter
        case "l", "liter", "liters", "litre", "litres": return .liter
        case "floz": return .fluidOunce
        default: return nil
        }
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

    private static func normalizeFractions(_ text: String) -> String {
        let replacements: [(String, String)] = [
            ("¼", " 1/4"), ("½", " 1/2"), ("¾", " 3/4"),
            ("⅓", " 1/3"), ("⅔", " 2/3"),
            ("⅛", " 1/8"), ("⅜", " 3/8"), ("⅝", " 5/8"), ("⅞", " 7/8")
        ]
        var result = text
        for (unicode, ascii) in replacements {
            result = result.replacingOccurrences(of: unicode, with: ascii)
        }
        return result
    }

    private static func splitCompactNumberAndUnit(_ token: String) -> (number: String, unit: String)? {
        guard let splitIndex = token.firstIndex(where: { $0.isLetter }) else {
            return nil
        }
        let number = String(token[..<splitIndex])
        let unit = String(token[splitIndex...])
        guard !number.isEmpty, !unit.isEmpty else {
            return nil
        }
        return (number, unit)
    }

    private static func parseLeadingNumber(_ tokens: [String], index: inout Int) -> Double? {
        guard index < tokens.count else {
            return nil
        }
        let token = tokens[index]

        // handle inline ranges such as "1-2" or "1–2"
        for dash in ["-", "–"] where token.contains(dash) && !token.hasPrefix(dash) {
            let parts = token.components(separatedBy: dash)
            if parts.count == 2,
               let low = parseNumberValue(parts[0]),
               let high = parseNumberValue(parts[1]) {
                index += 1
                return (low + high) / 2.0
            }
        }

        guard let first = parseNumberValue(token) else {
            return nil
        }
        index += 1

        if index < tokens.count,
           tokens[index].contains("/"),
           let fraction = parseFraction(tokens[index]) {
            index += 1
            return first + fraction
        }
        return first
    }

    private static func parseNumberValue(_ token: String) -> Double? {
        if token.contains("/") {
            return parseFraction(token)
        }
        return Double(token)
    }

    private static func parseFraction(_ token: String) -> Double? {
        let parts = token.split(separator: "/")
        guard parts.count == 2,
              let numerator = Double(parts[0]),
              let denominator = Double(parts[1]),
              denominator > 0 else {
            return nil
        }
        return numerator / denominator
    }
}

//
//  DiaryLine.swift
//  claudia-cooks
//

import Foundation

//* one ingredient as MyFitnessPal gets it, a weight and a plain food, beside the line it came from
struct DiaryLine: Identifiable, Equatable {
    enum Doubt: Equatable {
        case tooSmall
        case tooLarge
        case fryingOil
    }

    let id: Int
    let original: String
    var text: String
    var isIncluded: Bool
    var doubt: Doubt?

    static func lines(
        for recipe: GeneratedRecipe, library: IngredientFactsLibrary = .shared, foods: FoodNutritionTable = .shared
    ) -> [DiaryLine] {
        RecipeMacroCalculator.resolvedEntries(for: recipe).enumerated().map { index, entry in
            line(entry, id: index, servings: recipe.servingCount, library: library, foods: foods)
        }
    }

    static func clipboardText(_ lines: [DiaryLine]) -> String {
        lines.filter(\.isIncluded)
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func line(
        _ entry: GeneratedIngredient, id: Int, servings: Int, library: IngredientFactsLibrary, foods: FoodNutritionTable
    ) -> DiaryLine {
        var quantity = ModelText.withoutEmphasis(entry.quantity ?? "").trimmingCharacters(in: .whitespaces)
        var unmeasured = entry
        unmeasured.quantity = nil
        var written = ModelText.withoutEmphasis(unmeasured.displayLine)
        // bold around an amount hides it from the parser until the markup is gone
        if quantity.isEmpty, case let parsed = IngredientLineParser.parse(written), let amount = parsed.amount {
            (quantity, written) = (amount, parsed.name)
        }
        // the weight in "½ cup (113 g) cottage cheese" is closer than the cup
        if let groups = bracketed.groups(in: written), let note = groups[1], let name = groups[2] {
            if RecipeAmount.measured(note)?.isWeight == true { quantity = note }
            written = name
        }
        let main = mainFood(written)
        let food = plainFood(main, quantity: quantity)
        let measured = RecipeAmount.measured(quantity)
        let weighed = RecipeMacroCalculator.weighed(
            name: IngredientSense.resolved(main, amount: quantity), variant: written.localizedCaseInsensitiveContains("frying") ? "frying" : "",
            quantity: quantity, library: library, foods: foods
        )
        let grams = measured.flatMap { $0.isWeight ? $0.value : nil } ?? weighed?.grams ?? 0
        let hasAmount = quantity.contains(where: \.isNumber) || grams > 0

        var line = DiaryLine(id: id, original: ModelText.withoutEmphasis(entry.displayLine), text: food, isIncluded: hasAmount && !RecipeMacroCalculator.isWater(food))
        guard grams > 0 else {
            if hasAmount { line.text = "\(quantity) \(food)" }
            return line
        }
        line.text = "\(max(1, Int(grams.rounded()))) g \(food)"

        let isMainFood = [.protein, .produce].contains(RecipeMarkdownIngredientsParser.catalogCategory(for: food))
        if let measured, !measured.isWeight, let fat = weighed?.per100g.fat, fat >= 99, grams < measured.value * 0.3 {
            line.doubt = .fryingOil
        } else if grams > 700 * Double(servings), line.isIncluded {
            line.doubt = .tooLarge
        } else if isMainFood, measured == nil, grams < 5 * Double(servings) {
            line.doubt = .tooSmall
        }
        return line
    }

    // MARK: - The food's plain name

    private static let bracketed = ModelPattern(#"^\(([^)]*)\)\s*(\S.*)$"#)
    private static let choice = ModelPattern(#"(?i)^(breast|thigh|wing|leg|drumstick|chop|shoulder|loin|belly)s? or \S+ (\p{L}[\p{L} ]*)$"#)
    private static let cuts: Set<String> = [
        "sliced", "chopped", "diced", "minced", "cubed", "grated", "shredded", "julienned", "torn", "shaved", "crumbled", "peeled",
        "seeded", "cored", "trimmed", "halved", "quartered", "pitted", "rinsed", "drained", "softened", "melted", "beaten", "chilled",
        "cold", "fresh", "freshly", "finely", "roughly", "coarsely", "thinly", "thickly", "packed", "leftover", "floret", "florets", "ripe"
    ]
    private static let keptStates: Set<String> = [
        "raw", "cooked", "canned", "tinned", "jarred", "frozen", "dried", "smoked", "cured", "roasted", "toasted", "grilled", "steamed",
        "boiled", "pickled", "rotisserie", "ground"
    ]
    private static let meats: Set<String> = ["chicken", "turkey", "beef", "pork", "lamb", "duck", "salmon", "shrimp", "cod", "fish"]

    //* the first food a line names, still with how it's cut, since a floret weighs less than a head
    private static func mainFood(_ name: String) -> String {
        let phrase = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let groups = choice.groups(in: phrase), let cut = groups[1], let meat = groups[2] else {
            return IngredientCatalogIndex.mainPhrase(of: phrase)
        }
        return "\(meat) \(cut)"
    }

    private static func plainFood(_ phrase: String, quantity: String) -> String {
        let words = phrase.split(separator: " ").map(String.init)
        let kept = words.filter { !cuts.contains($0.lowercased()) }
        let plain = (kept.isEmpty ? words : kept).joined(separator: " ")
        let all = Set((plain + " " + quantity).lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))

        if !all.isDisjoint(with: ["can", "cans", "tin", "tins"]), all.isDisjoint(with: keptStates) { return "canned \(plain)" }
        guard all.isDisjoint(with: keptStates.subtracting(["ground"])) else { return plain }
        let category = RecipeMarkdownIngredientsParser.catalogCategory(for: plain)
        let isRawMeat = category == .protein && !all.isDisjoint(with: meats)
        return isRawMeat || category == .produce ? "\(plain), raw" : plain
    }
}

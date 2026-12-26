//
//  RecipeCostCalculator.swift
//  claudia-cooks
//

import Foundation

//* one food's share of a recipe, over every line that uses it
struct FoodCost: Equatable {
    let food: FoodPrice
    let price: FoodPrice.Price
    //* as bought, before peeling and trimming
    var grams: Double

    var used: Double { price.dollars * grams / price.gramsPerUnit }
    //! the 1% margin keeps a rounded weight, such as 425 g for a 15 oz can, from adding a package
    var packages: Int { max(1, Int((grams / price.gramsPerPackage * 0.99).rounded(.up))) }
    var toBuy: Double { Double(packages) * price.packageDollars }
}

struct RecipeCost: Equatable {
    var foods: [FoodCost]
    let servings: Int
    let unpriced: Int
    //* false when too few of the ingredients have a price for a total
    let hasTotal: Bool

    var used: Double { foods.reduce(0) { $0 + $1.used } }
    var toBuy: Double { foods.reduce(0) { $0 + $1.toBuy } }
    var perServing: Double { used / Double(max(1, servings)) }

    static func dollars(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
    }
}

//* works out what a recipe costs from US average prices, by the same names and weights the macro calculator reads
enum RecipeCostCalculator {
    static func cost(
        for recipe: GeneratedRecipe, library: IngredientFactsLibrary = .shared, prices: FoodPriceTable = .shared
    ) -> RecipeCost? {
        var foods: [FoodCost] = []
        var considered = 0, priced = 0, unpriced = 0

        for entry in RecipeMacroCalculator.resolvedEntries(for: recipe) {
            let quantity = amount(of: entry), name = name(of: entry)
            guard !name.isEmpty, !RecipeMacroCalculator.isNegligiblePantryItem(name: name, quantity: quantity) else { continue }

            guard let food = food(name: name, variant: entry.variant ?? "", quantity: quantity, library: library, prices: prices),
                  let price = food.price, let grams = grams(of: food, price: price, name: name, quantity: quantity) else {
                unpriced += 1
                if !RecipeMacroCalculator.isSeasoning(name: name, quantity: quantity, per100g: nil) { considered += 1 }
                continue
            }

            considered += 1
            priced += 1
            if let index = foods.firstIndex(where: { $0.food == food }) {
                foods[index].grams += grams
            } else {
                foods.append(FoodCost(food: food, price: price, grams: grams))
            }
        }

        guard considered + unpriced > 0 else { return nil }
        return RecipeCost(
            foods: foods, servings: recipe.servingCount, unpriced: unpriced,
            hasTotal: priced > 0 && Double(priced) / Double(considered) >= RecipeMacroCalculator.minimumCoverage
        )
    }

    //* the priced food behind an ingredient line
    static func food(
        for entry: GeneratedIngredient, library: IngredientFactsLibrary = .shared, prices: FoodPriceTable = .shared
    ) -> FoodPrice? {
        food(name: name(of: entry), variant: entry.variant ?? "", quantity: amount(of: entry), library: library, prices: prices)
    }

    private static func amount(of entry: GeneratedIngredient) -> String {
        entry.quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func name(of entry: GeneratedIngredient) -> String {
        IngredientSense.resolved(entry.name.trimmingCharacters(in: .whitespacesAndNewlines), amount: amount(of: entry))
    }

    private static func food(
        name: String, variant: String, quantity: String, library: IngredientFactsLibrary, prices: FoodPriceTable
    ) -> FoodPrice? {
        guard let match = prices.match(for: name, variant: variant, notes: "\(variant) \(quantity)") else { return nil }
        // a catalogue item with a longer name is another food, as goat cheese is to cheese
        if let facts = RecipeMacroCalculator.nutritionFacts(for: name, in: library), IngredientNameKey.words(facts.name).count > match.length {
            return nil
        }
        return match.food
    }

    //* the grams to buy for an amount, where a written weight is taken as bought
    private static func grams(of food: FoodPrice, price: FoodPrice.Price, name: String, quantity: String) -> Double? {
        let edible = price.edibleShare ?? 1
        let grams: Double? = switch RecipeMacroCalculator.parseQuantity(quantity)?.kind {
        case .grams(let value): value
        case .cups(let cups): food.gramsPerCup.map { cups * $0 / edible }
        case nil: food.grams(ofPieces: quantity, name: name).map { $0 / edible }
        }
        guard let grams, grams > 0 else { return nil }
        return grams * (price.gramsBoughtPerGram ?? 1)
    }
}

//* remembers what each recipe's page costs until its text or the prices change
final class RecipeCosts {
    static let shared = RecipeCosts()

    private struct Known {
        let markdown: String
        let prices: FoodPriceTable
        let cost: RecipeCost?
    }

    private var known: [UUID: Known] = [:]

    func cost(of id: UUID, markdown: String?, framework: RecipeFramework, prices: FoodPriceTable = .shared) -> RecipeCost? {
        guard let markdown, !markdown.isEmpty else { return nil }
        if let known = known[id], known.markdown == markdown, known.prices === prices { return known.cost }
        let cost = RecipeMarkdownRecipeParser.parse(markdown, framework: framework).flatMap { RecipeCostCalculator.cost(for: $0, prices: prices) }
        known[id] = Known(markdown: markdown, prices: prices, cost: cost)
        return cost
    }
}

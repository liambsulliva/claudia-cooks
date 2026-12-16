//
//  FoodNutritionTable.swift
//  claudia-cooks
//

import Foundation

//* what 100 g of a food holds, and what a cup or one piece of it weighs
struct FoodNutrition: Codable, Equatable {
    let names: [String]
    let per100g: IngredientFacts.Nutrition
    var gramsPerCup: Double?
    //* by portion word, such as clove or can, with "each" for an item counted without one
    var gramsPerPiece: [String: Double]
}

//* the bundled foods the macro calculator weighs, found by the food an ingredient line names
final class FoodNutritionTable {
    static let shared = FoodNutritionTable(url: Bundle.main.url(forResource: "FoodNutrition", withExtension: "json"))

    struct Match {
        let food: FoodNutrition
        //* how many words of the line name the food, so the closest of two names wins
        let length: Int
    }

    private struct Contents: Decodable {
        let version: Int
        let foods: [FoodNutrition]
    }

    private struct Entry {
        let words: [String]
        let food: FoodNutrition
    }

    //* entries by the last word of their name, which the line has to hold
    private let entries: [String: [Entry]]

    init(foods: [FoodNutrition]) {
        entries = Dictionary(grouping: foods.flatMap { food in
            food.names.map { Entry(words: IngredientNameKey.words($0), food: food) }
        }, by: { $0.words.last ?? "" })
    }

    convenience init(url: URL?) {
        let contents = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }
        self.init(foods: contents?.version == 1 ? contents?.foods ?? [] : [])
    }

    //* the food with the longest name in the line, where words such as "ground" and "cooked" may also come from the notes or the amount
    func match(for name: String, notes: String = "") -> Match? {
        let name = name.replacing(Self.towelled, with: " "), notes = notes.replacing(Self.towelled, with: " ")
        let phrase = IngredientCatalogIndex.mainPhrase(of: name)
        let main = IngredientNameKey.words(phrase)
        let all = Set(main + IngredientNameKey.words("\(name) \(notes)"))
            .reduce(into: Set<String>()) { $0.formUnion([$1, Self.states[$1] ?? $1]) }

        var best: (entry: Entry, position: Int)?
        for (position, word) in main.enumerated() {
            guard let known = entries[word] else { continue }
            let after = main[(position + 1)...]
            guard after.allSatisfy(IngredientSense.cuts.contains) || IngredientCatalogIndex.isOnlyPreparation(after.joined(separator: " ")) else {
                continue
            }
            for entry in known where all.isSuperset(of: entry.words) {
                let others = main.filter { !entry.words.contains($0) }
                guard !IngredientSense.isDerived([word], with: others) else { continue }
                if let best, (best.entry.words.count, best.position) >= (entry.words.count, position) { continue }
                best = (entry, position)
            }
        }
        return best.map { Match(food: $0.entry.food, length: $0.entry.words.count) }
    }

    //* a wet food dried off, such as chickpeas "drained and patted dry", which isn't a dried food
    private static let towelled = #/\b(?:pat|patted|wiped|spun|squeezed|drained|rinsed|washed)(?:[\s,-]+(?:and|then|well|thoroughly))*[\s,-]+(?:dry|dried)\b/#.ignoresCase()

    //* other words for a food that is already cooked, dried or in a can
    private static let states = [
        "leftover": "cooked", "steamed": "cooked", "boiled": "cooked", "precooked": "cooked", "can": "canned", "tin": "canned", "tinned": "canned"
    ]
}

extension FoodNutrition {
    //* grams of a counted amount such as "3 cloves" or "2", or nil for a portion with no known weight
    func grams(ofPieces amount: String, name: String) -> Double? {
        let text = RecipeAmount.afterLead(amount[...])
        let count: Double
        if let number = RecipeAmount.leading(text) {
            count = number.value
        } else if let first = IngredientNameKey.words(amount).first, ["a", "an", "handful", "bunch"].contains(first) {
            count = 1
        } else {
            return nil
        }

        let written = IngredientNameKey.words(amount)
        if let word = (written + IngredientNameKey.words(name)).first(where: { gramsPerPiece[$0] != nil }), let grams = gramsPerPiece[word] {
            return count * grams
        }
        // "2 packages" of a food with no package weight could be any amount
        guard !written.contains(where: RecipeAmount.portions.contains) || written.contains(where: Self.single.contains) else { return nil }
        return gramsPerPiece["each"].map { count * $0 }
    }

    private static let single: Set<String> = ["piece", "pc", "head", "bulb", "fillet", "stalk", "ear"]
}

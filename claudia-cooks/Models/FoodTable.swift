//
//  FoodTable.swift
//  claudia-cooks
//

import Foundation

//* a food an amount can be weighed in
protocol WeighedFood: Decodable {
    var names: [String] { get }
    var gramsPerCup: Double? { get }
    //* by portion word, such as clove or can, with "each" for an item counted without one
    var gramsPerPiece: [String: Double] { get }
}

//* the foods of one data file, found by the food an ingredient line names
final class FoodTable<Food: WeighedFood> {
    struct Match {
        let food: Food
        //* how many words of the line name the food, so the closest of two names wins
        let length: Int
    }

    private struct Contents: Decodable {
        let version: Int
        //* the month the figures are for, in the price file
        let month: String?
        let foods: [Food]
    }

    private struct Entry {
        let words: [String]
        let food: Food
    }

    //* entries by the last word of their name, which the line has to hold
    private let entries: [String: [Entry]]
    let month: String?

    var isEmpty: Bool { entries.isEmpty }

    init(foods: [Food], month: String? = nil) {
        self.month = month
        entries = Dictionary(grouping: foods.flatMap { food in
            food.names.map { Entry(words: IngredientNameKey.words($0), food: food) }
        }, by: { $0.words.last ?? "" })
    }

    convenience init(url: URL?) {
        self.init(data: url.flatMap { try? Data(contentsOf: $0) })
    }

    convenience init(data: Data?) {
        let contents = data.flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }.flatMap { $0.version == 1 ? $0 : nil }
        self.init(foods: contents?.foods ?? [], month: contents?.month)
    }

    //* the closest food, where a variant such as "thigh" counts when it makes the name longer
    func match(for name: String, variant: String, notes: String) -> Match? {
        let match = self.match(for: name, notes: notes)
        guard !variant.isEmpty, let cut = self.match(for: "\(name) \(variant)", notes: notes), cut.length > (match?.length ?? 0) else { return match }
        return cut
    }

    //* the food with the longest name in the line, where words such as "ground" and "cooked" may also come from the notes or the amount
    func match(for name: String, notes: String = "") -> Match? {
        let name = name.replacing(FoodWords.towelled, with: " "), notes = notes.replacing(FoodWords.towelled, with: " ")
        let phrase = IngredientCatalogIndex.mainPhrase(of: name)
        let main = IngredientNameKey.words(phrase)
        let all = Set(main + IngredientNameKey.words("\(name) \(notes)"))
            .reduce(into: Set<String>()) { $0.formUnion([$1, FoodWords.states[$1] ?? $1]) }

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
}

private enum FoodWords {
    //* a wet food dried off, such as chickpeas "drained and patted dry", which isn't a dried food
    static let towelled = #/\b(?:pat|patted|wiped|spun|squeezed|drained|rinsed|washed)(?:[\s,-]+(?:and|then|well|thoroughly))*[\s,-]+(?:dry|dried)\b/#.ignoresCase()

    //* other words for a food that is already cooked, dried or in a can
    static let states = [
        "leftover": "cooked", "steamed": "cooked", "boiled": "cooked", "precooked": "cooked", "can": "canned", "tin": "canned", "tinned": "canned"
    ]

    static let single: Set<String> = ["piece", "pc", "head", "bulb", "fillet", "stalk", "ear"]
}

extension WeighedFood {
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
        guard !written.contains(where: RecipeAmount.portions.contains) || written.contains(where: FoodWords.single.contains) else { return nil }
        return gramsPerPiece["each"].map { count * $0 }
    }
}

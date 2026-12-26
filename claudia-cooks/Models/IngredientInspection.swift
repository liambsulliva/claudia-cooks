//
//  IngredientInspection.swift
//  claudia-cooks
//

import Foundation

//* an inspected name matched to its catalogue item, when it has one
struct IngredientIdentity: Equatable {
    let name: String
    let key: String
    let category: IngredientCategory?
    let catalogueOption: String?
    let variant: String?
}

struct IngredientRecipeLine: Equatable {
    let amount: String?
    let name: String
}

struct IngredientStepMention: Equatable {
    let number: Int
    let text: String
}

struct IngredientPartner: Equatable {
    let category: IngredientCategory
    let option: String
    // saved recipes shared with the inspected ingredient, 0 for a pairing that comes from the classic table alone
    let sharedRecipes: Int
}

//* answers where an ingredient is used, from the catalogue, the open recipe and the saved ones
struct IngredientInspection {
    static let partnerLimit = 8

    private let shelves: [(category: IngredientCategory, options: [String])]
    private let library: IngredientPairings
    private let catalogueWords: [[String]]

    //* the library must be built over the same catalogue, since it folds names into catalogue items
    init(catalogue shelves: [(category: IngredientCategory, options: [String])], library: IngredientPairings) {
        self.shelves = shelves
        self.library = library
        catalogueWords = shelves.flatMap(\.options).map(IngredientNameKey.words).filter { !$0.isEmpty }
    }

    func identity(of name: String, category: IngredientCategory? = nil) -> IngredientIdentity {
        let base = IngredientSelectionLabel.baseOption(from: name).trimmingCharacters(in: .whitespacesAndNewlines)
        let key = library.key(for: base)
        let matches = shelves
            .flatMap { shelf in shelf.options.map { (category: shelf.category, option: $0) } }
            .filter { IngredientNameKey.key($0.option) == key }
        let match = matches.first { $0.category == category } ?? matches.first

        // a typed "chicken thighs" keeps its own name, and only an exact catalogue name takes the item's
        let isExact = match.map { IngredientNameKey.key($0.option) == IngredientNameKey.key(base) } ?? false
        return IngredientIdentity(
            name: isExact ? match?.option ?? base : base,
            key: key,
            category: category ?? match?.category,
            catalogueOption: isExact ? match?.option : nil,
            variant: IngredientSelectionLabel.variantLabel(from: name)
        )
    }

    func entries(for identity: IngredientIdentity, in ingredients: [GeneratedIngredient]) -> [GeneratedIngredient] {
        ingredients.filter { names($0.name, identity) }
    }

    func recipeLines(for identity: IngredientIdentity, in ingredients: [GeneratedIngredient]) -> [IngredientRecipeLine] {
        entries(for: identity, in: ingredients)
            .map { ingredient in
                let amount = ingredient.quantity?.trimmingCharacters(in: .whitespacesAndNewlines)
                return IngredientRecipeLine(
                    amount: amount?.isEmpty == false ? amount : nil,
                    name: ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
    }

    func steps(mentioning identity: IngredientIdentity, in steps: [String]) -> [IngredientStepMention] {
        steps.enumerated().compactMap { index, step in
            mentions(IngredientNameKey.words(step), identity) ? IngredientStepMention(number: index + 1, text: step) : nil
        }
    }

    //* takes each saved recipe's ingredient names, as the ingredient graph lists them
    func recipeIDs(containing identity: IngredientIdentity, namesByRecipe: [UUID: Set<String>]) -> Set<UUID> {
        Set(namesByRecipe.filter { $0.value.contains { names($0, identity) } }.keys)
    }

    //* catalogue items that share saved recipes with the ingredient first, most shared first, then the classic pairings
    func partners(of identity: IngredientIdentity) -> [IngredientPartner] {
        let candidates = shelves.enumerated().flatMap { shelfIndex, shelf in
            shelf.options.enumerated().compactMap { optionIndex, option -> (IngredientPartner, Int, Int)? in
                let key = IngredientNameKey.key(option)
                guard key != identity.key else {
                    return nil
                }

                let shared = library.sharedRecipes(identity.key, key)
                let counted = shared >= IngredientSuggestions.minimumSharedRecipes ? shared : 0
                guard counted > 0 || ClassicIngredientPairings.pairs(identity.key, key) else {
                    return nil
                }
                return (IngredientPartner(category: shelf.category, option: option, sharedRecipes: counted), shelfIndex, optionIndex)
            }
        }

        return candidates
            .sorted { ($1.0.sharedRecipes, $0.1, $0.2) < ($0.0.sharedRecipes, $1.1, $1.2) }
            .prefix(Self.partnerLimit)
            .map(\.0)
    }

    private func names(_ name: String, _ identity: IngredientIdentity) -> Bool {
        guard !identity.key.isEmpty else {
            return false
        }
        if library.key(for: name) == identity.key {
            return true
        }
        // an ingredient outside the catalogue has nothing to fold into, so its own words have to appear
        return identity.catalogueOption == nil && mentions(IngredientNameKey.words(name), identity)
    }

    //* reads the words left to right taking the longest catalogue item each time, so "rice vinegar" is no mention of rice
    private func mentions(_ words: [String], _ identity: IngredientIdentity) -> Bool {
        let target = identity.key.split(separator: " ").map(String.init)
        guard !target.isEmpty else {
            return false
        }

        var index = 0
        while index < words.count {
            let longest = catalogueWords
                .filter { $0.count <= words.count - index && Array(words[index..<(index + $0.count)]) == $0 }
                .max { $0.count < $1.count }
            if let longest {
                if longest == target {
                    return true
                }
                index += longest.count
            } else {
                if words.count - index >= target.count, Array(words[index..<(index + target.count)]) == target {
                    return true
                }
                index += 1
            }
        }
        return false
    }
}

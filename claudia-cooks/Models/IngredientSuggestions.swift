//
//  IngredientSuggestions.swift
//  claudia-cooks
//

import Foundation

struct IngredientSuggestion: Equatable {
    let category: IngredientCategory
    let option: String
}

//* one category's chips as the grid shows them
struct IngredientSuggestionShelf {
    let category: IngredientCategory
    let options: [String]
    // picked chips and typed items, a picked variant under its base name
    let chosen: [String]
    let isAtCap: Bool
}

//* counts the saved recipes each pair of ingredients shares, after folding every name into the catalogue item it names
struct IngredientPairings {
    private var sharedRecipeCounts: [String: [String: Int]] = [:]
    private var catalogueKeys: Set<String> = []
    private var catalogueWords: [[String]] = []

    init() {}

    init(recipes: [Set<String>], catalogue: [String]) {
        catalogueWords = catalogue.map(IngredientNameKey.words).filter { !$0.isEmpty }
        catalogueKeys = Set(catalogueWords.map { $0.joined(separator: " ") })

        for names in recipes {
            let keys = Set(names.map(key(for:))).filter { !$0.isEmpty }.sorted()
            for (index, first) in keys.enumerated() {
                for second in keys[(index + 1)...] {
                    sharedRecipeCounts[first, default: [:]][second, default: 0] += 1
                    sharedRecipeCounts[second, default: [:]][first, default: 0] += 1
                }
            }
        }
    }

    func sharedRecipes(_ firstKey: String, _ secondKey: String) -> Int {
        sharedRecipeCounts[firstKey]?[secondKey] ?? 0
    }

    //* "boneless chicken thighs" gives "chicken" and "rice noodles" gives "noodle", the longest item named and then the last one
    func key(for name: String) -> String {
        let words = IngredientNameKey.words(name)
        let key = words.joined(separator: " ")
        guard !catalogueKeys.contains(key) else {
            return key
        }
        // another name for an item, as green onions are for scallions
        if let item = IngredientCatalogIndex.current.itemNames(for: name).first.map(IngredientNameKey.key), catalogueKeys.contains(item) {
            return item
        }

        var best: (words: [String], end: Int)?
        for item in catalogueWords where item.count < words.count {
            guard let end = Self.lastEnd(of: item, in: words) else {
                continue
            }
            if let current = best, (current.words.count, current.end) >= (item.count, end) {
                continue
            }
            best = (item, end)
        }
        return best?.words.joined(separator: " ") ?? key
    }

    private static func lastEnd(of item: [String], in words: [String]) -> Int? {
        (0...(words.count - item.count)).reversed()
            .first { Array(words[$0..<($0 + item.count)]) == item }
            .map { $0 + item.count }
    }
}

enum IngredientSuggestions {
    static let perCategoryLimit = 2
    static let totalLimit = 6
    // one shared recipe is no habit yet, so a pair counts from its second saved recipe
    static let minimumSharedRecipes = 2

    //* ranks unpicked chips by the saved recipes they share with the picked ones, then by classic pairings, best first
    static func suggestions(
        for shelves: [IngredientSuggestionShelf],
        library: IngredientPairings = IngredientPairings()
    ) -> [IngredientSuggestion] {
        let chosenKeys = Set(shelves.flatMap(\.chosen).map(library.key(for:))).filter { !$0.isEmpty }
        guard !chosenKeys.isEmpty else {
            return []
        }

        let candidates = shelves.enumerated()
            .filter { !$0.element.isAtCap }
            .flatMap { shelfIndex, shelf in
                rankedCandidates(on: shelf, shelfIndex: shelfIndex, chosenKeys: chosenKeys, library: library)
            }
            .sorted { $0.sortKey < $1.sortKey }

        var picked: [IngredientSuggestion] = []
        var pickedPerCategory: [IngredientCategory: Int] = [:]
        for candidate in candidates {
            guard picked.count < totalLimit else {
                break
            }
            guard pickedPerCategory[candidate.category, default: 0] < perCategoryLimit else {
                continue
            }
            pickedPerCategory[candidate.category, default: 0] += 1
            picked.append(IngredientSuggestion(category: candidate.category, option: candidate.option))
        }
        return picked
    }

    private static func rankedCandidates(
        on shelf: IngredientSuggestionShelf,
        shelfIndex: Int,
        chosenKeys: Set<String>,
        library: IngredientPairings
    ) -> [Candidate] {
        shelf.options.enumerated()
            .compactMap { optionIndex, option -> Candidate? in
                let key = IngredientNameKey.key(option)
                guard !chosenKeys.contains(key) else {
                    return nil
                }

                let libraryScore = chosenKeys
                    .map { library.sharedRecipes($0, key) }
                    .filter { $0 >= minimumSharedRecipes }
                    .reduce(0, +)
                let classicScore = chosenKeys.filter { ClassicIngredientPairings.pairs($0, key) }.count
                guard libraryScore > 0 || classicScore > 0 else {
                    return nil
                }

                return Candidate(
                    category: shelf.category,
                    option: option,
                    libraryScore: libraryScore,
                    classicScore: classicScore,
                    chosenOnShelf: shelf.chosen.count,
                    shelfIndex: shelfIndex,
                    optionIndex: optionIndex
                )
            }
            .sorted { $0.sortKey < $1.sortKey }
            .enumerated()
            .map { rank, candidate in
                var ranked = candidate
                ranked.rankOnShelf = rank
                return ranked
            }
    }

    private struct Candidate {
        let category: IngredientCategory
        let option: String
        let libraryScore: Int
        let classicScore: Int
        let chosenOnShelf: Int
        let shelfIndex: Int
        let optionIndex: Int
        var rankOnShelf = 0

        // equal scores go to each category's best chip first, the categories with fewer picks leading, so ties spread
        var sortKey: (Int, Int, Int, Int, Int, Int) {
            (-libraryScore, -classicScore, rankOnShelf, chosenOnShelf, shelfIndex, optionIndex)
        }
    }
}

//
//  IngredientCatalogStore.swift
//  claudia-cooks
//

import Foundation
import Observation

@Observable
final class IngredientCatalogStore {
    static let shared = IngredientCatalogStore()
    static let keptIngredientsKey = "keptIngredients"

    //* custom ingredients the user made permanent, on this Mac only
    private var keptIngredients: [IngredientCategory: [String]] = [:]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.dictionary(forKey: Self.keptIngredientsKey) as? [String: [String]] ?? [:]
        for (key, names) in saved {
            guard let category = IngredientCategory(rawValue: key) else { continue }
            for name in names where canKeep(name, in: category) {
                keptIngredients[category, default: []].append(name)
            }
        }
    }

    func optionGroups(for category: IngredientCategory) -> [IngredientOptionGroup] {
        IngredientCatalog.defaultOptionGroups(for: category)
    }

    func variants(for baseOption: String) -> [String]? {
        IngredientVariantCatalog.defaultVariantsByBase[baseOption]
    }

    func keptItems(for category: IngredientCategory) -> [String] {
        keptIngredients[category, default: []]
    }

    //* false for a blank name, one that is kept already and one the category has built in
    func canKeep(_ name: String, in category: IngredientCategory) -> Bool {
        let key = RecipeSelections.customItemKey(name)
        let taken = optionGroups(for: category).flatMap(\.options) + keptItems(for: category)
        return !key.isEmpty && !taken.contains { RecipeSelections.customItemKey($0) == key }
    }

    func keep(_ name: String, in category: IngredientCategory) {
        guard canKeep(name, in: category) else { return }
        keptIngredients[category, default: []].append(name.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        saveKeptIngredients()
    }

    func removeKept(_ name: String, in category: IngredientCategory) {
        let key = RecipeSelections.customItemKey(name)
        keptIngredients[category]?.removeAll { RecipeSelections.customItemKey($0) == key }
        saveKeptIngredients()
    }

    private func saveKeptIngredients() {
        let saved = keptIngredients.filter { !$0.value.isEmpty }.map { ($0.key.rawValue, $0.value) }
        defaults.set(Dictionary(uniqueKeysWithValues: saved), forKey: Self.keptIngredientsKey)
    }
}

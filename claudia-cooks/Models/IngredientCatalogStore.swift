//
//  IngredientCatalogStore.swift
//  claudia-cooks
//

import Foundation
import Observation

@Observable
final class IngredientCatalogStore {
    static let shared = IngredientCatalogStore()

    func optionGroups(for category: IngredientCategory) -> [IngredientOptionGroup] {
        IngredientCatalog.defaultOptionGroups(for: category)
    }

    func variants(for baseOption: String) -> [String]? {
        IngredientVariantCatalog.defaultVariantsByBase[baseOption]
    }
}

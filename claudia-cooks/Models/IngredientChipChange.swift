//
//  IngredientChipChange.swift
//  claudia-cooks
//

import Foundation

//* what an edit to a recipe's ingredients does to the picked chips
enum IngredientChipChange {
    //* takes out the chips of foods that left the recipe, and picks the ones that joined it if the picker lists them
    static func apply(
        to start: RecipeSelections,
        from old: [GeneratedIngredient],
        to new: [GeneratedIngredient],
        categories: [IngredientCategory],
        kept: (IngredientCategory) -> [String] = { IngredientCatalogStore.shared.keptItems(for: $0) }
    ) -> RecipeSelections {
        guard old != new else { return start }
        let before = foods(in: old), after = foods(in: new)
        let beforeKeys = Set(before.map(\.key)), afterKeys = Set(after.map(\.key))
        var result = start

        for item in start.activeIngredients(for: IngredientCategory.allCases) {
            let base = item.isCustom ? item.rawValue : IngredientSelectionLabel.baseOption(from: item.rawValue)
            let key = key(of: base)
            guard beforeKeys.contains(key) else { continue }
            if !afterKeys.contains(key) {
                result.removeActiveIngredient(item)
                continue
            }

            // the same food as another type, such as chicken breast turned into thighs
            guard !item.isCustom, let type = IngredientSelectionLabel.variantLabel(from: item.rawValue),
                  before.contains(where: { $0.key == key && $0.type == type }),
                  !after.contains(where: { $0.key == key && $0.type == type }) else {
                continue
            }
            let types = after.filter { $0.key == key }.compactMap(\.type)
            result.removeActiveIngredient(item)
            pick(base, type: types.first, in: item.category, of: &result)
        }

        for food in after where !beforeKeys.contains(food.key) {
            if let option = food.option {
                guard let category = categories.first(where: { IngredientCatalog.options(for: $0).contains(option) }) else { continue }
                pick(option, type: food.type, in: category, of: &result)
            } else if let (category, name) = keptItem(food.key, in: categories, kept: kept),
                      !result.hasCustomItem(name, in: category) {
                result.toggleKeptItem(name, in: category)
            }
        }
        return result
    }

    private struct Food {
        let key: String
        //* nil for a food the picker doesn't list
        let option: String?
        let type: String?
    }

    private static func foods(in ingredients: [GeneratedIngredient]) -> [Food] {
        ingredients.flatMap { RecipeMarkdownIngredientsParser.ingredientNames(inLine: $0.displayLine) }.map { name in
            let index = IngredientCatalogIndex.current
            guard let option = index.itemNames(for: name).first ?? index.itemName(ofType: name) else {
                return Food(key: key(of: name), option: nil, type: nil)
            }
            return Food(key: key(of: option), option: option, type: type(of: option, in: name))
        }
    }

    private static func key(of name: String) -> String {
        IngredientCatalogIndex.current.key(for: name)
    }

    //* the listed type a name spells out, such as Thigh in "boneless chicken thighs"
    private static func type(of option: String, in name: String) -> String? {
        var words = IngredientNameKey.words(name)
        for word in IngredientNameKey.words(option) {
            if let index = words.lastIndex(of: word) { words.remove(at: index) }
        }
        let others = Set(words)
        return IngredientVariantCatalog.variants(for: option)?.first { type in
            let label = type.prefix { $0 != "(" }.replacingOccurrences(of: " Only", with: "")
            let wanted = IngredientNameKey.words(label)
            return !wanted.isEmpty && others.isSuperset(of: wanted)
        }
    }

    private static func pick(_ option: String, type: String?, in category: IngredientCategory, of selections: inout RecipeSelections) {
        guard !selections.isOptionActive(option, in: category) else { return }
        if let type {
            selections.toggle(base: option, variant: type, in: category)
        } else {
            selections.toggle(option, in: category)
        }
    }

    private static func keptItem(
        _ key: String, in categories: [IngredientCategory], kept: (IngredientCategory) -> [String]
    ) -> (IngredientCategory, String)? {
        for category in categories {
            if let name = kept(category).first(where: { Self.key(of: $0) == key }) { return (category, name) }
        }
        return nil
    }
}

//
//  IngredientUsage.swift
//  claudia-cooks
//

import Foundation

//* the lookups that read the whole library, worked out once per ingredient and library change
struct IngredientLibraryUsage {
    let inspection: IngredientInspection
    let identity: IngredientIdentity
    let partners: [IngredientPartner]
    //* the other ways the library writes this food, such as garlic powder under Garlic
    let kinds: [IngredientGraphNode.Kind]
    let recipes: [SavedRecipe]

    init(source: IngredientUsageSource) {
        let graph = IngredientGraphBuilder.build(
            recipes: source.recipes, language: RecipeGenerationLanguagePreferenceStore.preferredLanguage
        )
        let inspection = IngredientInspection(
            catalogue: source.shelves.map { (category: $0.category, options: $0.options) },
            library: IngredientPairings(
                recipes: Array(graph.nodeIDsByRecipe.values),
                catalogue: source.shelves.flatMap(\.options)
            )
        )
        let identity = inspection.identity(of: source.inspected.name, category: source.inspected.category)
        let recipeIDs = inspection.recipeIDs(containing: identity, namesByRecipe: graph.nodeIDsByRecipe)
            .union(graph.recipeIDs(writing: identity.name))

        self.inspection = inspection
        self.identity = identity
        partners = inspection.partners(of: identity)
        let node = graph.nodes.first { $0.id == IngredientLineParser.normalizedName(for: identity.name) }
        kinds = node.map { node in node.canSplit ? node.kinds.filter { $0.name != node.name } : [] } ?? []
        recipes = source.recipes.filter { recipeIDs.contains($0.id) }
    }
}

struct IngredientUsageSource: Equatable {
    struct Shelf: Equatable {
        let category: IngredientCategory
        let options: [String]
    }

    let inspected: InspectedIngredient
    let recipes: [SavedRecipe]
    let shelves: [Shelf]
}

extension IngredientUsageSource {
    init(inspected: InspectedIngredient, recipes: [SavedRecipe], catalog: IngredientCatalogStore) {
        self.init(
            inspected: inspected,
            recipes: recipes,
            shelves: IngredientCategory.allCases.map { category in
                Shelf(category: category, options: catalog.optionGroups(for: category).flatMap(\.options))
            }
        )
    }
}

extension RecipeBuilderViewModel {
    //* the tag that opened the details, or the ingredient's first tag when it was opened by name
    func pickedItem(for identity: IngredientIdentity, inspected: InspectedIngredient) -> ActiveIngredientItem? {
        let active = selections.activeIngredients(for: IngredientCategory.allCases)
            .filter { inspected.category == nil || $0.category == inspected.category }

        return active.first { $0.rawValue == inspected.name }
            ?? active.first { IngredientNameKey.key(IngredientSelectionLabel.baseOption(from: $0.rawValue)) == identity.key }
    }
}

extension IngredientFacts {
    //* the lines of an ingredient's details, without the empty ones
    var rows: [(label: String, text: String, source: String?)] {
        var rows: [(String, String, String?)] = [
            ("Flavour", flavour, nil),
            ("Storage", storage, nil),
            ("Prep", prep, nil),
        ]
        if let nutrition = per100g {
            let parts = [
                "\(Self.number(nutrition.kcal)) kcal",
                "\(Self.number(nutrition.protein)) g protein",
                "\(Self.number(nutrition.carbs)) g carbs",
                "\(Self.number(nutrition.fat)) g fat",
            ]
            rows.append(("Per 100 g", parts.joined(separator: ", "), sources?.nutrition))
        }
        if let grams = gramsPerCup {
            rows.append(("1 cup", "\(Self.number(grams)) g", nil))
        }
        if let days = fridgeDays {
            rows.append(("Fridge", IngredientFacts.formattedFridgeDuration(days), sources?.fridgeDays))
        }
        return rows.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

enum IngredientVariantChange {
    //* swaps a picked item for another variant of itself, "" for none, and returns the entry that now stands for it
    @discardableResult
    static func apply(
        to viewModel: RecipeBuilderViewModel,
        selected: ActiveIngredientItem,
        base: String,
        variant: String
    ) -> String {
        let category = selected.category
        let newValue = variant.isEmpty ? base : IngredientSelectionLabel.disambiguated(base: base, variant: variant)
        let options = viewModel.selections.selectedOptions[category, default: []]
        let hasSiblings = options.contains {
            $0 != selected.rawValue && IngredientSelectionLabel.baseOption(from: $0) == base
        }

        viewModel.removeActiveIngredient(selected)
        // toggling a value that is already picked would drop it, and so would no variant beside another one
        if !options.contains(newValue), !(variant.isEmpty && hasSiblings) {
            if variant.isEmpty {
                viewModel.toggle(base, in: category)
            } else {
                viewModel.toggleVariant(variant, for: base, in: category)
            }
        }
        return newValue
    }
}

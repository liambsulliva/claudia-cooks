#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func recipe(_ names: [String], selections: StoredRecipeSelections = StoredRecipeSelections(), blank: Bool = false) -> SavedRecipe {
    SavedRecipe(
        id: UUID(), title: "Recipe", framework: .bowls, createdAt: .now, updatedAt: .now,
        fileName: "recipe.md", isBlank: blank, selections: selections,
        ingredientEntries: names.map { GeneratedIngredient(name: $0) }
    )
}

var picked = RecipeSelections()
picked.toggle("Tofu", in: .protein)
let chicken = recipe(["chicken breast", "jasmine rice", "broccoli", "Garlic Cloves", "garlic cloves"])
let salmon = recipe(["salmon fillets", "jasmine rice", "lemon", "garlic cloves"])
let fallback = recipe([], selections: picked.stored)
let blank = recipe(["paprika"], blank: true)
let graph = MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: [chicken, salmon, fallback, blank]) }

func lit(_ hovered: SavedRecipe? = nil, tag: IngredientCategory? = nil, pin: IngredientCategory? = nil) -> Set<String>? {
    graph.highlightedNodeIDs(hoveredRecipeID: hovered?.id, hoveredCategory: tag, pinnedCategory: pin)
}
func ids(_ names: [String]) -> Set<String> { Set(names.map { IngredientLineParser.normalizedName(for: $0) }) }
func ids(_ category: IngredientCategory) -> Set<String> { Set(graph.nodes.filter { $0.category == category }.map(\.id)) }

precondition(lit(chicken) == ids(["chicken breast", "jasmine rice", "broccoli", "garlic cloves"]))
precondition(lit(salmon) == ids(["salmon fillets", "jasmine rice", "lemon", "garlic cloves"]))
precondition(lit(fallback) == ids(["Tofu"]))
precondition(lit(chicken)!.isSubset(of: Set(graph.nodes.map(\.id))))

let tag = graph.visibleCategories[0], pin = graph.visibleCategories[1]
precondition(lit() == nil)
precondition(lit(tag: tag) == ids(tag) && lit(pin: tag) == ids(tag))
precondition(lit(tag: tag, pin: pin) == ids(tag))
precondition(lit(salmon, tag: tag, pin: pin) == lit(salmon))
precondition(lit(pin: pin) == ids(pin))

// recipes and tags missing from the graph leave the pin showing
precondition(lit(blank) == nil && lit(blank, pin: pin) == ids(pin))
precondition(lit(recipe(["salt"]), pin: pin) == ids(pin))
let absent = IngredientCategory.allCases.first { !graph.visibleCategories.contains($0) }!
precondition(lit(tag: absent) == nil && lit(tag: absent, pin: pin) == ids(pin))

// focusing a name from the modal finds the matching graph node without folding into a different catalogue item
let catalogue = IngredientCategory.allCases.flatMap { IngredientCatalog.defaultOptionGroups(for: $0).flatMap(\.options) }
let focusGraph = MainActor.assumeIsolated {
    IngredientGraphBuilder.build(recipes: [
        recipe(["boneless chicken thighs", "chicken broth", "rice vinegar", "gochujang paste"]),
        recipe(["boneless chicken thighs", "garlic cloves"]),
        recipe(["chicken breast", "garlic cloves"])
    ])
}
precondition(focusGraph.node(matching: "Garlic", catalogue: catalogue)?.id == "garlic cloves")
precondition(focusGraph.node(matching: "Garlic Clove", catalogue: catalogue)?.id == "garlic cloves")
precondition(focusGraph.node(matching: "Chicken", catalogue: catalogue)?.id == "boneless chicken thighs")
precondition(focusGraph.node(matching: "Chicken · Breast", catalogue: catalogue)?.id == "boneless chicken thighs")
precondition(focusGraph.node(matching: "chicken thighs", catalogue: catalogue)?.id == "boneless chicken thighs")
precondition(focusGraph.node(matching: "chicken breast", catalogue: catalogue)?.id == "chicken breast")
precondition(focusGraph.node(matching: "Gochujang", catalogue: catalogue)?.id == "gochujang paste")
precondition(focusGraph.node(matching: "Rice", catalogue: catalogue) == nil, "rice must not match rice vinegar")
precondition(focusGraph.node(matching: "Dragon Fruit", catalogue: catalogue) == nil)
precondition(focusGraph.node(matching: "   ", catalogue: catalogue) == nil)
print("graph highlight checks passed")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test"

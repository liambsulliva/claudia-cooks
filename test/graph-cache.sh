#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func recipe(_ names: [String]) -> SavedRecipe {
    SavedRecipe(
        id: UUID(), title: "Recipe", framework: .bowls, createdAt: .now, updatedAt: .now,
        fileName: "recipe.md", ingredientEntries: names.map { GeneratedIngredient(name: $0) }
    )
}

func build(_ recipes: [SavedRecipe]) -> IngredientGraphData {
    MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: recipes) }
}

let chicken = recipe(["chicken breast", "jasmine rice", "garlic cloves"])
let salmon = recipe(["salmon fillets", "jasmine rice", "lemon"])

// the graph screen and the suggestions ask for the same library, and it is built once
let first = build([chicken, salmon])
precondition(IngredientGraphBuilder.buildCount == 1 && IngredientGraphBuilder.recipeEntryBuildCount == 2)
for _ in 0..<50 {
    precondition(build([chicken, salmon]) == first)
}
precondition(IngredientGraphBuilder.buildCount == 1 && IngredientGraphBuilder.recipeEntryBuildCount == 2, "an unchanged library was built again")

// an added, edited or removed recipe is a new library, and unchanged recipes keep their parsed entries
var edited = salmon
edited.ingredientEntries.append(GeneratedIngredient(name: "dill"))
let grown = build([chicken, salmon, recipe(["tofu", "ginger"])])
precondition(IngredientGraphBuilder.buildCount == 2 && IngredientGraphBuilder.recipeEntryBuildCount == 3 && grown.recipeCount == 3)
let changed = build([chicken, edited])
precondition(IngredientGraphBuilder.buildCount == 3 && IngredientGraphBuilder.recipeEntryBuildCount == 4 && changed.nodes.contains { $0.id == "dill" })
precondition(build([chicken]).recipeCount == 1 && IngredientGraphBuilder.buildCount == 4 && IngredientGraphBuilder.recipeEntryBuildCount == 4)
precondition(build([]) == .empty && build([]) == .empty && IngredientGraphBuilder.buildCount == 5 && IngredientGraphBuilder.recipeEntryBuildCount == 4)

// a library seen before gives the graph it gave the first time
let again = build([chicken, salmon])
precondition(again == first && IngredientGraphBuilder.buildCount == 6 && IngredientGraphBuilder.recipeEntryBuildCount == 6)
print("graph cache: 6 builds and 6 recipe parses for 6 library states over 57 requests")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test"

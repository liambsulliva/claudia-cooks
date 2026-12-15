#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func call(_ name: String, _ index: Int? = nil, to: String? = nil, text: String? = nil, macros: RecipeMacros? = nil) -> RecipeEditToolCall {
    RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(index: index, to: to, text: text, macros: macros))
}

var base = GeneratedRecipe(
    title: "Chicken Bowl", summary: "A quick dinner.",
    macros: RecipeMacros(servings: 2, calories: 500, proteinGrams: 30, carbsGrams: 40, fatGrams: 20),
    ingredients: [],
    steps: ["Heat the oil.", "Cook the chicken.", "Serve over the rice."],
    tips: ["Rest the chicken."]
)
base.applyStructuredIngredientEntries([
    GeneratedIngredient(quantity: "1 lb", name: "chicken"),
    GeneratedIngredient(quantity: "2 cups", name: "rice")
])

// each prompt edits the proposed recipe, as the model sees it
func edit(_ review: inout RecipeEditPendingDiff, _ calls: [RecipeEditToolCall]) {
    let patch = RecipeEditToolCallApplier.apply(calls, to: review.proposedRecipe)
    review.merge(patch.changes)
    precondition(review.proposedRecipe.steps == patch.recipe.steps, "steps drifted from the model's recipe")
    precondition(review.proposedRecipe.tips == patch.recipe.tips && review.proposedRecipe.title == patch.recipe.title)
    precondition(review.proposedRecipe.ingredients == patch.recipe.ingredients, "ingredients drifted from the model's recipe")
    precondition(review.proposedRecipe.macros == patch.recipe.macros)
}

let start = RecipeEditPendingDiff(recipe: base)
precondition(!start.hasChanges && start.changes.isEmpty)
precondition(start.acceptedRecipe == start.proposedRecipe && start.acceptedRecipe.steps == base.steps)

// two prompts on one line leave one change, measured from the accepted recipe
var review = start
edit(&review, [call("replace_step", 2, to: "Sear the chicken.")])
let first = review.changes
edit(&review, [call("replace_step", 2, to: "Grill the chicken.")])
precondition(review.changes.count == 1 && review.changes[0].id == first[0].id)
precondition(review.changes[0].before == "Cook the chicken." && review.changes[0].after == "Grill the chicken.")
precondition(review.acceptedRecipe.steps == base.steps)

// rejecting it puts the accepted line back
var rejected = review
precondition(rejected.reject(first[0].id) && !rejected.hasChanges)
precondition(rejected.proposedRecipe == start.proposedRecipe)
precondition(!rejected.reject(first[0].id) && !rejected.accept(UUID()))

// accepting it moves the accepted recipe forward and leaves nothing pending
var accepted = review
precondition(accepted.accept(first[0].id) && !accepted.hasChanges)
precondition(accepted.acceptedRecipe.steps[1] == "Grill the chicken.")

// a prompt that puts the accepted text back cancels the change
var reverted = review
edit(&reverted, [call("replace_step", 2, to: "Cook the chicken.")])
precondition(!reverted.hasChanges)

// an added line that later prompts change or remove stays an addition, then goes away
var added = start
edit(&added, [call("add_step", 3, text: "Add lime.")])
edit(&added, [call("replace_step", 4, to: "Add lime juice.")])
precondition(added.changes.count == 1 && added.changes[0].before == nil && added.changes[0].after == "Add lime juice.")
precondition(added.proposedRecipe.steps.last == "Add lime juice.")
edit(&added, [call("remove_step", 4)])
precondition(!added.hasChanges && added.steps.count == 3)

// later prompts count lines without the ones already removed
var removed = start
edit(&removed, [call("remove_step", 2)])
edit(&removed, [call("replace_step", 2, to: "Serve over the noodles."), call("add_step", 0, text: "Wash the rice.")])
precondition(removed.changes.map(\.before) == [nil, "Cook the chicken.", "Serve over the rice."])
precondition(removed.changes.map(\.after) == ["Wash the rice.", nil, "Serve over the noodles."])
precondition(removed.proposedRecipe.steps == ["Wash the rice.", "Heat the oil.", "Serve over the noodles."])
let removal = removed.changes[1].id
precondition(removed.reject(removal))
precondition(removed.proposedRecipe.steps == ["Wash the rice.", "Heat the oil.", "Cook the chicken.", "Serve over the noodles."])
precondition(removed.accept(removed.changes[0].id))
precondition(removed.acceptedRecipe.steps == ["Wash the rice.", "Heat the oil.", "Cook the chicken.", "Serve over the rice."])
precondition(removed.changes.count == 1 && removed.changes[0].before == "Serve over the rice.")

// every section merges the same way, and one accept leaves the others pending
var mixed = start
edit(&mixed, [
    call("set_title", to: "Beef Bowl"),
    call("replace_ingredient", 1, to: "1 lb beef"),
    call("add_tip", text: "Use day-old rice."),
    call("set_macros", macros: RecipeMacros(servings: 2, calories: 520, proteinGrams: 30, carbsGrams: 40, fatGrams: 20))
])
edit(&mixed, [
    call("set_title", to: "Spicy Beef Bowl"),
    call("replace_ingredient", 1, to: "2 lb beef"),
    call("set_macros", macros: RecipeMacros(servings: 2, calories: 480, proteinGrams: 30, carbsGrams: 40, fatGrams: 20))
])
precondition(mixed.changes.map(\.section) == [.title, .ingredients, .tips, .macros])
precondition(mixed.changes[0].before == "Chicken Bowl" && mixed.changes[0].after == "Spicy Beef Bowl")
precondition(mixed.changes[1].before == "1 lb chicken" && mixed.changes[1].after == "2 lb beef")
precondition(mixed.changes[3].before?.contains("500") == true && mixed.changes[3].after?.contains("480") == true)
precondition(mixed.proposedRecipe.ingredientEntries.map(\.name) == ["beef", "rice"])
precondition(mixed.accept(mixed.changes[1].id))
precondition(mixed.acceptedRecipe.ingredients == ["2 lb beef", "2 cups rice"] && mixed.acceptedRecipe.title == "Chicken Bowl")
precondition(mixed.changes.map(\.section) == [.title, .tips, .macros])
precondition(mixed.reject(mixed.changes[2].id) && mixed.proposedRecipe.macros == base.macros)
precondition(mixed.proposedRecipe.title == "Spicy Beef Bowl" && mixed.proposedRecipe.tips.count == 2)
print("Merged changes, rejects, accepts and line counting pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

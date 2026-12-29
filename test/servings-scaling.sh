#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

extension Notification.Name {
    static let activeModelSelectionDidChange = Notification.Name("activeModelSelectionDidChange")
}

enum MLXModelCatalog {
    struct Option { let displayName: String }
    static func option(for name: String) -> Option { Option(displayName: name) }
}

final class MLXSetupViewModel {
    var modelAvailability: String?
    var onModelReady: (() -> Void)?
    init(generationService: RecipeGenerationService) {}
    func refreshAvailability() async {}
}

// holds every request open until the test finishes it
final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var generations: [CheckedContinuation<GeneratedRecipe, Error>] = []
    var edits: [CheckedContinuation<[RecipeEditToolCall], Error>] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        try await withCheckedThrowingContinuation { generations.append($0) }
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let calls = try await withCheckedThrowingContinuation { edits.append($0) }
        return RecipeEditToolCallApplier.apply(calls, to: recipe)
    }
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
// each change gets its own turn of the run loop, so each is its own undo step as it is for a click
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

var failures: [String] = []
func line(_ text: String, _ factor: Double, _ expected: String) {
    let scaled = RecipeServingsScaler.scaleLine(text, by: factor)
    if scaled != expected { failures.append("\(text) x\(factor) gave \(scaled), not \(expected)") }
}

// whole counts, with the portion or the food itself made singular or plural to fit
line("2 eggs", 2, "4 eggs")
line("2 large eggs", 0.5, "1 large egg")
line("1 egg", 0.5, "1/2 egg")
line("1 large egg", 3, "3 large eggs")
line("3 eggs", 0.5, "1 1/2 eggs")
line("1 clove garlic", 2, "2 cloves garlic")
line("2 cloves garlic", 0.5, "1 clove garlic")
line("4 garlic cloves, minced", 0.25, "1 garlic clove, minced")
line("2 florets broccoli", 0.5, "1 floret broccoli")
line("1 floret broccoli", 0.5, "1/2 floret broccoli")
line("1 floret broccoli", 4, "4 florets broccoli")
line("1 potato", 4, "4 potatoes")
line("2 tomatoes, chopped", 0.5, "1 tomato, chopped")
line("2 bay leaves", 0.5, "1 bay leaf")
line("1 bunch cilantro", 2, "2 bunches cilantro")
line("1 pinch salt", 2, "2 pinches salt")
line("2 bone-in chicken thighs", 0.5, "1 bone-in chicken thigh")
line("4 egg whites", 0.25, "1 egg white")
line("1 (14 oz) can tomatoes", 2, "2 (14 oz) cans tomatoes")
line("2 cans (14 oz) black beans", 0.5, "1 can (14 oz) black beans")
line("1 14-oz can tomatoes", 2, "2 14-oz cans tomatoes")
line("14-oz can tomatoes", 2, "2 14-oz cans tomatoes")
line("2 1/2-inch pieces ginger", 2, "4 1/2-inch pieces ginger")
line("1 2-inch piece ginger", 2, "2 2-inch pieces ginger")
line("25 shrimp", 0.5, "13 shrimp")
line("Juice of 1 lemon", 2, "Juice of 2 lemons")

// fractions, mixed numbers and decimals
line("1/2 cup sugar", 2, "1 cup sugar")
line("1/2 cup sugar", 3, "1 1/2 cups sugar")
line("1 1/2 cups stock", 2, "3 cups stock")
line("1½ cups stock", 2, "3 cups stock")
line("1-1/2 cups stock", 2, "3 cups stock")
line("1 1/2 cups stock", 0.5, "3/4 cup stock")
line("2 cups rice", 0.5, "1 cup rice")
line("1 cup rice", 2, "2 cups rice")
line("2 cups rice", 1.0 / 3, "2/3 cup rice")
line("1/3 cup oil", 2, "2/3 cup oil")
line("1.5 onions", 2, "3 onions")
line("1/2 onion", 4, "2 onions")
line("1/2cup milk", 3, "1 1/2 cups milk")

// spoons and cups trade places where the fractions run out
line("1/4 cup soy sauce", 0.25, "1 tbsp soy sauce")
line("1/4 cup soy sauce", 0.5, "2 tbsp soy sauce")
line("1 tbsp oil", 0.5, "1 1/2 tsp oil")
line("1 tbsp oil", 0.25, "3/4 tsp oil")
line("2 tbsp oil", 2, "1/4 cup oil")
line("2 tbsp. butter", 2, "1/4 cup butter")
line("2 tbsp. butter", 1.5, "3 tbsp. butter")
line("1 tsp salt", 3, "1 tbsp salt")
line("1 teaspoon salt", 3, "1 tablespoon salt")
line("2 tablespoons oil", 0.5, "1 tablespoon oil")
line("1 tsp salt", 0.25, "1/4 tsp salt")
line("1/4 tsp cayenne", 0.5, "1/8 tsp cayenne")
line("1 cup milk", 0.375, "6 tbsp milk")
line("2 fl oz rum", 2, "4 fl oz rum")
line("8 oz pasta", 2, "1 lb pasta")
line("8 oz pasta", 0.5, "4 oz pasta")
line("1 lb chicken", 0.5, "1/2 lb chicken")
line("2 lbs chicken", 0.5, "1 lb chicken")
line("1 lb chicken", 1.5, "1 1/2 lb chicken")
line("1 pound chicken", 2, "2 pounds chicken")
line("1 quart water", 0.5, "1/2 quart water")

// metric amounts stay decimal and round to what a scale or a jug shows
line("200 g flour", 2, "400 g flour")
line("200g flour", 1.5, "300g flour")
line("125 g butter", 1.5, "190 g butter")
line("250 ml milk", 0.5, "125 ml milk")
line("750 g potatoes", 2, "1.5 kg potatoes")
line("1.5 kg pork", 0.5, "750 g pork")
line("1 l stock", 0.25, "250 ml stock")
line("2.5 ml salt", 2, "5 ml salt")
line("2 g yeast", 0.25, "0.5 g yeast")
line("5 cm piece ginger", 2, "10 cm piece ginger")
line("5 cm piece ginger", 0.5, "2.5 cm piece ginger")
line("2-inch piece ginger", 2, "4-inch piece ginger")
line("1,5 kg patatas", 2, "3 kg patatas")
line("0,5 l caldo", 3, "1,5 l caldo")
line("1,000 g flour", 2, "2 kg flour")

// ranges scale at both ends and share one unit
line("2-3 cloves garlic", 2, "4-6 cloves garlic")
line("2 to 3 tbsp soy sauce", 1.5, "3 to 4 1/2 tbsp soy sauce")
line("2–3 carrots", 0.5, "1–1 1/2 carrots")
line("1-2 cups stock", 0.5, "1/2-1 cup stock")
line("2-3 tbsp oil", 2, "4-6 tbsp oil")
line("100-150 g spinach", 2, "200-300 g spinach")

// amounts written twice stay equal, and sizes stay as they are
line("1 cup (240 ml) milk", 2, "2 cups (480 ml) milk")
line("8 oz / 225 g pasta", 2, "1 lb / 450 g pasta")
line("1 cup plus 2 tbsp flour", 2, "2 cups plus 1/4 cup flour")
line("1 egg plus 1 egg yolk", 2, "2 eggs plus 2 egg yolks")
line("2 chicken breasts (6 oz each)", 2, "4 chicken breasts (6 oz each)")
line("2 chicken breasts (about 1 lb)", 2, "4 chicken breasts (about 2 lb)")
line("1 lb shrimp (21-25 count)", 2, "2 lb shrimp (21-25 count)")
line("about 2 cups spinach", 2, "about 4 cups spinach")
line("1 lb 80/20 ground beef", 2, "2 lb 80/20 ground beef")

for text in [
    "salt to taste", "Salt and pepper", "a pinch of salt", "Olive oil, for frying", "80/20 ground beef", "2% milk", "7up", ""
] {
    line(text, 2, text)
    line(text, 0.5, text)
}
// a factor of 1 changes nothing
for text in ["2 cups flour", "1 1/2 tsp salt", "2 1/2-inch pieces ginger", "350 g rice", "3 eggs", "6 tbsp butter", "1 1/2 lb beef"] {
    line(text, 1, text)
}
// steps and tips scale their weights and volumes, and nothing else
func step(_ text: String, _ factor: Double, _ expected: String) {
    let scaled = RecipeServingsScaler.scaleText(text, by: factor)
    if scaled != expected { failures.append("\(text) x\(factor) gave \(scaled), not \(expected)") }
}
step("Toss 300 g beets with 15 ml oil.", 2, "Toss 600 g beets with 30 ml oil.")
step("Toss 300 g beets with 15 ml oil.", 0.5, "Toss 150 g beets with 7.5 ml oil.")
step("Whisk in 2 tbsp butter, then 1/2 cup stock.", 2, "Whisk in 1/4 cup butter, then 1 cup stock.")
step("Add 2-3 tbsp water and 1 1/2 cups rice.", 2, "Add 4-6 tbsp water and 3 cups rice.")
step("Pour in 400 ml coconut milk (about 1 1/2 cups).", 0.5, "Pour in 200 ml coconut milk (about 3/4 cup).")
step("Add one cup of stock and half a cup of cream.", 2, "Add 2 cups of stock and 1 cup of cream.")
step("Melt 3 T butter with 1 t salt.", 2, "Melt 6 T butter with 2 t salt.")
step("**Season** with 1/2 tsp salt; add 750 g potatoes.", 2, "**Season** with 1 tsp salt; add 1.5 kg potatoes.")
step("Stir in 8 oz cheese.", 2, "Stir in 1 lb cheese.")
for text in [
    "Bake at 220°C for 20 minutes.", "Bake at 220 C for 25-30 minutes.", "Heat the oven to 350 F (175 °C).", "Preheat to 400°F.",
    "Grease a 9-inch pan.", "Use a 9 x 13 inch dish.", "Cut into 2 cm pieces.", "Cut into 1/2-inch cubes.", "Slice 5 mm thick.",
    "Step 2: rest for 1 hour.", "1. Mix well.", "Use 2% milk.", "Brine in 5 % salt.", "Add the 400 g can of tomatoes.",
    "Open 2 x 400 g cans of beans.", "Fill four 6 oz ramekins.", "Serve 100 g per person.", "Add 1 tbsp to each bowl.",
    "Whisk 2 eggs.", "Divide among 4 bowls and top each with 1 egg.", "Cook 2 to 3 minutes.", "Bake at gas mark 4.",
    "Rest 10 min, then 1.25 hours more.", "Use the 21-25 count shrimp.", "A 14-oz can is enough.", "Mix 2 tazas de harina."
] {
    step(text, 2, text)
    step(text, 0.5, text)
}
precondition(failures.isEmpty, "\n" + failures.joined(separator: "\n"))

// structured entries keep their parts, even when the amount was split between the quantity and the name
func recipe(_ entries: [GeneratedIngredient], servings: Int = 4) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: "Pancakes", summary: "A quick breakfast.",
        macros: RecipeMacros(servings: servings, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22),
        ingredients: [], steps: ["Mix the flour and milk.", "Bake at 185°C for 20 minutes.", "Serve warm."], tips: []
    )
    recipe.applyStructuredIngredientEntries(entries)
    return recipe
}
func entry(_ quantity: String?, _ name: String, _ variant: String? = nil) -> GeneratedIngredient {
    GeneratedIngredient(quantity: quantity, name: name, variant: variant)
}
let stepped = RecipeServingsScaler.scale(recipe([entry("300 g", "beets")]), to: 8)
precondition(stepped.steps == ["Mix the flour and milk.", "Bake at 185°C for 20 minutes.", "Serve warm."])
var withAmounts = recipe([entry("300 g", "beets")])
withAmounts.steps = ["Toss 300 g beets with 15 ml oil.", "Bake at 220 C for 30 minutes."]
withAmounts.tips = ["Save 2 tbsp of the oil."]
let doubledSteps = RecipeServingsScaler.scale(withAmounts, to: 8)
precondition(doubledSteps.steps == ["Toss 600 g beets with 30 ml oil.", "Bake at 220 C for 30 minutes."], "\(doubledSteps.steps)")
precondition(doubledSteps.tips == ["Save 1/4 cup of the oil."], "\(doubledSteps.tips)")
let scaledEntries = RecipeServingsScaler.scale(recipe([
    entry("2 cloves", "garlic"), entry("1", "1/2 cups flour"), entry("1", "onion"), entry("1", "cloves garlic"),
    entry(nil, "salt to taste"), entry("1 (14 oz) can", "tomatoes"), entry("4", "chicken", "thigh"), entry(nil, "2 lemons")
]), to: 8)
precondition(scaledEntries.ingredientEntries == [
    entry("4 cloves", "garlic"), entry("3 cups", "flour"), entry("2", "onions"), entry("2", "cloves garlic"),
    entry(nil, "salt to taste"), entry("2 (14 oz) cans", "tomatoes"), entry("8", "chicken", "thigh"), entry(nil, "4 lemons")
], "\(scaledEntries.ingredientEntries)")
precondition(scaledEntries.ingredients == scaledEntries.markdownIngredientLines)

// an amount with no number stays as it is, and out of the name
let toTaste = recipe([entry("to taste", "Salt"), entry("for garnish", "parsley", "fresh"), entry("a pinch of", "nutmeg"), entry("to taste", "2% milk")])
for servings in [2, 8] {
    let scaled = RecipeServingsScaler.scale(toTaste, to: servings)
    precondition(scaled.ingredientEntries == toTaste.ingredientEntries && scaled.ingredients == toTaste.ingredients, "\(scaled.ingredientEntries)")
}

// the macros are per serving, so only the count changes
precondition(scaledEntries.macros == RecipeMacros(servings: 8, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22))
var unknown = recipe([entry("2", "eggs")])
unknown.macros = nil
precondition(RecipeServingsScaler.scale(unknown, to: 4) == unknown)
precondition(RecipeServingsScaler.scale(unknown, to: 8).ingredients == ["4 eggs"] && RecipeServingsScaler.scale(unknown, to: 8).macros == RecipeMacros(servings: 8))

let metric = recipe([entry("125 g", "flour"), entry("250 ml", "milk"), entry("1", "egg"), entry(nil, "salt to taste")])
let service = RecipeGenerationService()
let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
let undo = model.recipeEditUndoManagerForPreview
var saved: [(recipe: GeneratedRecipe, markdown: String)] = []
model.onRecipeGenerated = { saved.append(($0, $1)) }
precondition(model.recipeServings == nil && model.originalRecipeServings == nil)
model.scaleRecipeServings(to: 8)
precondition(model.recipeMarkdown.isEmpty && saved.isEmpty)

// scaling is off while the model writes the recipe
model.submitRecipePrompt("pancakes")
await until("generation") { service.generations.count == 1 && model.isGenerating }
precondition(!model.canScaleRecipeServings)
service.generations[0].resume(returning: metric)
await until("recipe") { !model.isGenerating && saved.count == 1 }
let original = model.recipeMarkdown
precondition(model.canScaleRecipeServings && model.recipeServings == 4 && model.originalRecipeServings == 4)

// one change rewrites the paper, saves its entries and leaves one undo step
model.scaleRecipeServings(to: 8)
await settle()
let doubled = model.recipeMarkdown
for text in ["- 250 g flour", "- 500 ml milk", "- 2 eggs", "- salt to taste", "- Servings: 8", "- Calories: 520 kcal", "- Protein: 38 g", "- Carbs: 42 g", "- Fat: 22 g", "185°C"] {
    precondition(doubled.contains(text), "\(text) is missing from\n\(doubled)")
}
precondition(saved.count == 2 && saved[1].markdown == doubled && model.currentRecipe == saved[1].recipe)
precondition(saved[1].recipe.ingredientEntries.map(\.quantity) == ["250 g", "500 ml", "2", nil])
precondition(model.recipeServings == 8 && model.originalRecipeServings == 4)
model.scaleRecipeServings(to: 8)
model.scaleRecipeServings(to: 0)
await settle()
precondition(saved.count == 2)
undo.undo()
precondition(model.recipeMarkdown == original && saved.last?.markdown == original && !undo.canUndo && model.recipeServings == 4)
undo.redo()
precondition(model.recipeMarkdown == doubled && saved.last?.markdown == doubled && model.originalRecipeServings == 4)

// every count scales from the recipe as written, so a run of changes ends where one change would
for servings in [3, 1, 10, 6, 1, 12] {
    model.scaleRecipeServings(to: servings)
    await settle()
    precondition(model.recipeServings == servings && model.originalRecipeServings == 4)
}
precondition(model.recipeMarkdown.contains("- 375 g flour") && model.recipeMarkdown.contains("- 3 eggs"))
model.scaleRecipeServings(to: 8)
await settle()
precondition(model.recipeMarkdown == doubled)
undo.undo()
undo.undo()
precondition(model.recipeServings == 1 && model.originalRecipeServings == 4, "undo keeps the original")
model.scaleRecipeServings(to: 4)
await settle()
precondition(model.recipeMarkdown == original && model.currentRecipe == metric && saved.last?.markdown == original)

// servings and units change in any order and still come back to the exact text
model.scaleRecipeServings(to: 8)
await settle()
model.switchRecipeUnits(to: .usCustomary)
await settle()
let customaryDoubled = model.recipeMarkdown
precondition(customaryDoubled.contains("- 9 oz flour") && customaryDoubled.contains("- 2 cups milk"), customaryDoubled)
precondition(customaryDoubled.contains("375°F") && customaryDoubled.contains("- Servings: 8"))
precondition(model.recipeMeasurementSystem == .usCustomary && model.recipeServings == 8)
model.scaleRecipeServings(to: 4)
await settle()
let customary = model.recipeMarkdown
precondition(customary.contains("- 1 cup milk") && customary.contains("- 1 egg\n") && customary.contains("- Servings: 4"))
model.switchRecipeUnits(to: .metric)
await settle()
precondition(model.recipeMarkdown == original && model.recipeMeasurementSystem == .metric)
model.switchRecipeUnits(to: .usCustomary)
await settle()
precondition(model.recipeMarkdown == customary)
model.scaleRecipeServings(to: 8)
await settle()
precondition(model.recipeMarkdown == customaryDoubled)
model.switchRecipeUnits(to: .metric)
await settle()
precondition(model.recipeMarkdown == doubled)
model.scaleRecipeServings(to: 4)
await settle()
precondition(model.recipeMarkdown == original)
undo.undo()
precondition(model.recipeMarkdown == doubled)
undo.undo()
precondition(model.recipeMarkdown == customaryDoubled && model.recipeMeasurementSystem == .usCustomary)

// formatting on the paper comes back with the original count, and typed lines are the ones that scale
let bold = original.replacingOccurrences(of: "1 egg", with: "**3 eggs**")
model.updateRecipeMarkdown(bold)
precondition(!undo.canUndo && model.originalRecipeServings == 4)
model.scaleRecipeServings(to: 2)
await settle()
precondition(model.recipeMarkdown.contains("- 1 1/2 eggs") && model.recipeMarkdown.contains("- 125 ml milk"))
model.scaleRecipeServings(to: 4)
await settle()
precondition(model.recipeMarkdown == bold)

// typing on a scaled recipe makes it the new original
model.scaleRecipeServings(to: 8)
await settle()
model.updateRecipeMarkdown(model.recipeMarkdown.replacingOccurrences(of: "6 eggs", with: "5 eggs"))
precondition(model.recipeServings == 8 && model.originalRecipeServings == 8 && !undo.canUndo)
model.scaleRecipeServings(to: 4)
await settle()
precondition(model.recipeMarkdown.contains("- 2 1/2 eggs"))

// scaling is off while a prompt runs and while its changes wait for review
precondition(model.submitRecipeEditPrompt("rename it"))
await until("edit") { service.edits.count == 1 }
precondition(!model.canScaleRecipeServings)
service.edits[0].resume(returning: [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Crepes"))])
await until("review") { model.hasPendingRecipeEdit && !model.isGenerating }
let reviewed = model.recipeMarkdown
model.scaleRecipeServings(to: 8)
precondition(!model.canScaleRecipeServings && model.recipeMarkdown == reviewed)
model.acceptAllPendingRecipeEditChanges()
precondition(model.canScaleRecipeServings && model.recipeServings == 4)

// removing the last ingredient keeps the recipe on the paper, and reset brings the ingredients back
let chips = RecipeBuilderViewModel(framework: .bowls, generationService: service)
var cleared = 0
chips.onRecipeDocumentCleared = { cleared += 1 }
chips.toggle("Chicken", in: .protein)
let chosen = chips.selections
chips.submitRecipePrompt("")
await until("chip generation") { service.generations.count == 2 && chips.isGenerating }
service.generations[1].resume(returning: metric)
await until("chip recipe") { !chips.isGenerating && chips.currentRecipe != nil }
precondition(!chips.hasStaleSelections)
chips.removeActiveIngredient(chips.selections.activeIngredients(for: IngredientCategory.allCases)[0])
precondition(chips.selections.ingredientMakeup.isEmpty && cleared == 0 && chips.recipeMarkdown == original)
precondition(chips.hasStaleSelections)
chips.resetSelectionsToGeneratedRecipe()
precondition(chips.selections == chosen && !chips.hasStaleSelections && chips.recipeMarkdown == original)

print("Amounts, plurals, ranges, rounding, exact restore, undo, unit switches, macros and reset pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

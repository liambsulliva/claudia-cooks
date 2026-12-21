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

func pancakes(_ amounts: [(String, String)], oven: String) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: "Pancakes", summary: "A quick breakfast.", macros: nil,
        ingredients: [],
        steps: ["Mix the flour and milk.", "Bake at \(oven) for 20 minutes.", "Serve warm."], tips: []
    )
    recipe.applyStructuredIngredientEntries(amounts.map { GeneratedIngredient(quantity: $0.0, name: $0.1) })
    return recipe
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
// each switch gets its own turn of the run loop, so each is its own undo step as it is for a click
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

func amount(_ line: String, _ system: CookingMeasurementSystem, _ expected: String) {
    let converted = RecipeUnitConverter.convertAmount(in: line, to: system)
    precondition(converted == expected, "\(line) gave \(converted), not \(expected)")
}
func heat(_ text: String, _ system: CookingMeasurementSystem, _ expected: String) {
    let converted = RecipeUnitConverter.convertTemperatures(in: text, to: system)
    precondition(converted == expected, "\(text) gave \(converted), not \(expected)")
}

// US customary to metric, rounded to what a scale or a jug shows
amount("2 cups flour", .metric, "475 ml flour")
amount("1 cup milk", .metric, "240 ml milk")
amount("1/2 cup sugar", .metric, "120 ml sugar")
amount("1 1/2 cups stock", .metric, "350 ml stock")
amount("1½ cups stock", .metric, "350 ml stock")
amount("1 tbsp olive oil", .metric, "15 ml olive oil")
amount("2 tsp salt", .metric, "10 ml salt")
amount("1/4 tsp pepper", .metric, "1.25 ml pepper")
amount("2 tbsp. butter", .metric, "30 ml butter")
amount("8 fl oz cream", .metric, "240 ml cream")
amount("1 quart water", .metric, "950 ml water")
amount("1 gallon water", .metric, "3.8 l water")
amount("8 oz pasta", .metric, "225 g pasta")
amount("1 lb chicken", .metric, "450 g chicken")
amount("3 pounds pork shoulder", .metric, "1.35 kg pork shoulder")
amount("2-3 tbsp soy sauce", .metric, "30-45 ml soy sauce")
amount("1 to 2 cups stock", .metric, "240 to 475 ml stock")

// metric to US customary, in the fractions on measuring cups and spoons
amount("200 g flour", .usCustomary, "7 oz flour")
amount("200g", .usCustomary, "7 oz")
amount("100 g butter", .usCustomary, "3 1/2 oz butter")
amount("500 grams chicken", .usCustomary, "1 lb chicken")
amount("1 kg potatoes", .usCustomary, "2 1/4 lb potatoes")
amount("1.5 kg pork", .usCustomary, "3 1/4 lb pork")
amount("2.5 ml salt", .usCustomary, "1/2 tsp salt")
amount("5 ml vanilla", .usCustomary, "1 tsp vanilla")
amount("15 ml olive oil", .usCustomary, "1 tbsp olive oil")
amount("75 ml water", .usCustomary, "1/3 cup water")
amount("150 ml cream", .usCustomary, "2/3 cup cream")
amount("250 ml milk", .usCustomary, "1 cup milk")
amount("350 ml stock", .usCustomary, "1 1/2 cups stock")
amount("500 ml stock", .usCustomary, "2 cups stock")
amount("1 l water", .usCustomary, "4 cups water")
amount("2 litres water", .usCustomary, "2 quarts water")
amount("30-45 ml soy sauce", .usCustomary, "2-3 tbsp soy sauce")
amount("250-500 ml stock", .usCustomary, "1-2 cups stock")

// counts, amounts already in the asked units and anything unreadable stay as written
for line in ["2 eggs", "2 large onions", "2 cloves garlic", "1 (14 oz) can tomatoes", "a pinch of salt", "salt to taste", "2 1/2-inch pieces ginger"] {
    amount(line, .metric, line)
    amount(line, .usCustomary, line)
}
amount("200 g flour", .metric, "200 g flour")
amount("2 cups flour", .usCustomary, "2 cups flour")
amount("2 g saffron", .usCustomary, "2 g saffron")

// oven temperatures round to the dial, and lower ones to what a thermometer reads
heat("Bake at 350°F for 20 minutes.", .metric, "Bake at 180°C for 20 minutes.")
heat("Heat the oven to 425 degrees F.", .metric, "Heat the oven to 220 degrees C.")
heat("Preheat to 375 degrees Fahrenheit.", .metric, "Preheat to 190 degrees Celsius.")
heat("Roast at 400-425°F.", .metric, "Roast at 200-220°C.")
heat("Cook until the chicken reaches 165°F.", .metric, "Cook until the chicken reaches 74°C.")
heat("Bake at 180°C for 20 minutes.", .usCustomary, "Bake at 350°F for 20 minutes.")
heat("Roast at 220 °C.", .usCustomary, "Roast at 425 °F.")
heat("Bake at 200 C.", .usCustomary, "Bake at 400 F.")
heat("Cook until the chicken reaches 74°C.", .usCustomary, "Cook until the chicken reaches 165°F.")
heat("Chill to 4°C.", .usCustomary, "Chill to 40°F.")
heat("烤箱预热至180°C，烤20分钟。", .usCustomary, "烤箱预热至350°F，烤20分钟。")
heat("オーブンを180°Cに温める。", .usCustomary, "オーブンを350°Fに温める。")
heat("オーブンを200〜220℃に温める。", .usCustomary, "オーブンを400〜425℉に温める。")
heat("속 온도가 74°C가 되면 꺼낸다.", .usCustomary, "속 온도가 165°F가 되면 꺼낸다.")
heat("烤箱预热至350°F，烤20分钟。", .metric, "烤箱预热至180°C，烤20分钟。")
for text in ["烤箱预热至180°C，烤", "オーブンを180°Cに", "74°C가 되면", "Heat to 180 Celsius."] { precondition(BareTemperature.scale(in: text) == "C", text) }
for text in ["Set the 180°Cx dial", "x180°C"] { precondition(BareTemperature.scale(in: text) == nil, text) }
for text in ["Bake at 350°F (175°C).", "Add 2 C flour and stir for 20 minutes.", "Simmer for 10 minutes.", "Freeze at -18°C."] {
    heat(text, .metric, text)
    heat(text, .usCustomary, text)
}

// a whole recipe converts its amounts and steps, and reports the units it is in
let metric = pancakes([("120 g", "flour"), ("250 ml", "milk"), ("2", "eggs")], oven: "185°C")
let customary = pancakes([("4 oz", "flour"), ("1 cup", "milk"), ("2", "eggs")], oven: "375°F")
precondition(RecipeUnitConverter.convert(metric, to: .usCustomary) == customary)
precondition(RecipeUnitConverter.convert(metric, to: .metric) == metric)
precondition(RecipeUnitConverter.convert(customary, to: .usCustomary) == customary)
precondition(RecipeUnitConverter.system(of: metric) == .metric && RecipeUnitConverter.system(of: customary) == .usCustomary)
precondition(RecipeUnitConverter.system(of: pancakes([("2", "eggs")], oven: "a low heat")) == nil)

let service = RecipeGenerationService()
let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
let undo = model.recipeEditUndoManagerForPreview
var saved: [String] = []
model.onRecipeGenerated = { _, markdown in saved.append(markdown) }

// the switch is off while the model writes the recipe
model.submitRecipePrompt("pancakes")
await until("generation") { service.generations.count == 1 && model.isGenerating }
model.switchRecipeUnits(to: .usCustomary)
precondition(!model.canSwitchRecipeUnits && saved.isEmpty)
service.generations[0].resume(returning: metric)
await until("recipe") { !model.isGenerating && saved.count == 1 }
let original = model.recipeMarkdown
precondition(original.contains("120 g flour") && original.contains("185°C"))
precondition(model.canSwitchRecipeUnits && model.recipeMeasurementSystem == .metric)

// one switch rewrites the markdown, saves it and leaves one undo step
model.switchRecipeUnits(to: .usCustomary)
await settle()
let switched = model.recipeMarkdown
precondition(switched.contains("4 oz flour") && switched.contains("1 cup milk") && switched.contains("2 eggs"))
precondition(switched.contains("375°F") && saved == [original, switched])
precondition(model.recipeMeasurementSystem == .usCustomary && model.currentRecipe == customary)
model.switchRecipeUnits(to: .usCustomary)
await settle()
precondition(saved.count == 2)
undo.undo()
precondition(model.recipeMarkdown == original && saved.last == original && !undo.canUndo)
undo.redo()
precondition(model.recipeMarkdown == switched && saved.last == switched)

// switching straight back restores the text from before, which converting 4 oz and 375°F would not
model.updateRecipeMarkdown("\n" + switched + "\n")
model.switchRecipeUnits(to: .metric)
await settle()
precondition(model.recipeMarkdown == original && saved.last == original && model.currentRecipe == metric)
precondition(model.recipeMeasurementSystem == .metric)
undo.undo()
undo.undo()
precondition(model.recipeMarkdown == original && !undo.canUndo)

// a new generation drops the kept text, so the way back converts the amounts
model.switchRecipeUnits(to: .usCustomary)
await settle()
precondition(model.recipeMarkdown == switched)
model.submitRecipePrompt("again")
await until("second generation") { service.generations.count == 2 && model.isGenerating }
service.generations[1].resume(returning: customary)
await until("second recipe") { !model.isGenerating }
precondition(model.recipeMarkdown == switched && !undo.canUndo)
model.switchRecipeUnits(to: .metric)
await settle()
precondition(model.recipeMarkdown.contains("115 g flour") && model.recipeMarkdown.contains("240 ml milk"))
precondition(model.recipeMarkdown.contains("190°C") && model.recipeMarkdown != original)

// an ingredient line typed on the paper is the one that converts
model.updateRecipeMarkdown(model.recipeMarkdown.replacingOccurrences(of: "2 eggs", with: "3 eggs"))
precondition(!undo.canUndo)
model.switchRecipeUnits(to: .usCustomary)
await settle()
precondition(model.recipeMarkdown.contains("3 eggs") && model.recipeMarkdown.contains("4 oz flour"))

// the switch is off while a prompt runs and while its changes wait for review
precondition(model.submitRecipeEditPrompt("rename it"))
await until("edit") { service.edits.count == 1 }
precondition(!model.canSwitchRecipeUnits)
service.edits[0].resume(returning: [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Crepes"))])
await until("review") { model.hasPendingRecipeEdit && !model.isGenerating }
let reviewed = model.recipeMarkdown
model.switchRecipeUnits(to: .metric)
precondition(!model.canSwitchRecipeUnits && model.recipeMarkdown == reviewed)
model.rejectAllPendingRecipeEditChanges()
precondition(model.canSwitchRecipeUnits)

// a recipe opened from its file has no stored amounts, and typing drops the kept text even when it is typed back
model.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: true)
model.updateRecipeMarkdown(original)
model.switchRecipeUnits(to: .usCustomary)
await settle()
let opened = model.recipeMarkdown
precondition(opened.contains("4 oz flour") && opened.contains("375°F") && undo.canUndo)
model.updateRecipeMarkdown(opened.replacingOccurrences(of: "2 eggs", with: "3 eggs"))
model.updateRecipeMarkdown(opened)
precondition(!undo.canUndo)
model.switchRecipeUnits(to: .metric)
await settle()
precondition(model.recipeMarkdown.contains("115 g flour") && model.recipeMarkdown.contains("2 eggs"))
precondition(model.recipeMarkdown != original)

// a recipe written in both systems converts every amount and temperature each way, and undo brings back what was written
var failures: [String] = []
func expect(_ condition: Bool, _ what: String) { if !condition { failures.append(what) } }
func expectHeat(_ text: String, _ system: CookingMeasurementSystem, _ expected: String) {
    let converted = RecipeUnitConverter.convertTemperatures(in: text, to: system)
    expect(converted == expected, "\(text) gave \(converted)")
}

expectHeat("Fry at 180°C, then bake in a 350°F oven.", .metric, "Fry at 180°C, then bake in a 180°C oven.")
expectHeat("Fry at 180°C, then bake in a 350°F oven.", .usCustomary, "Fry at 350°F, then bake in a 350°F oven.")
expectHeat("Bake at 180°C (350°F), then rest.", .usCustomary, "Bake at 180°C (350°F), then rest.")
expectHeat("Bake at 350°F/180°C.", .metric, "Bake at 350°F/180°C.")
expectHeat("Bake at 180°C (160°C fan) or 350°F.", .metric, "Bake at 180°C (160°C fan) or 350°F.")
let mixedRecipe = pancakes([("200 g", "flour"), ("1 cup", "milk"), ("2 tbsp", "butter"), ("500 ml", "stock")], oven: "350°F")
let allMetric = RecipeUnitConverter.convert(mixedRecipe, to: .metric)
let allCustomary = RecipeUnitConverter.convert(mixedRecipe, to: .usCustomary)
expect(allMetric.markdownIngredientLines == ["200 g flour", "240 ml milk", "30 ml butter", "500 ml stock"], "metric lines \(allMetric.markdownIngredientLines)")
expect(allMetric.steps[1] == "Bake at 180°C for 20 minutes.", "metric oven \(allMetric.steps[1])")
expect(allCustomary.markdownIngredientLines == ["7 oz flour", "1 cup milk", "2 tbsp butter", "2 cups stock"], "US lines \(allCustomary.markdownIngredientLines)")
expect(allCustomary.steps == mixedRecipe.steps, "US steps \(allCustomary.steps)")
expect(RecipeUnitConverter.isMixed(mixedRecipe) && !RecipeUnitConverter.isMixed(allMetric) && !RecipeUnitConverter.isMixed(allCustomary), "isMixed")
expect(!RecipeUnitConverter.isMixed(pancakes([("2 g", "saffron"), ("1 cup", "milk")], oven: "350°F (180°C)")), "a page that can only go one way is not mixed")

let mixed = original.replacingOccurrences(of: "250 ml milk", with: "1 cup milk")
let tied = original.replacingOccurrences(of: "2 eggs", with: "2 tbsp butter").replacingOccurrences(of: "185°C", with: "375°F")
let mixedMetric = original.replacingOccurrences(of: "250 ml milk", with: "240 ml milk")
func page() -> String {
    model.recipeMarkdown.split(separator: "\n").filter { $0.hasPrefix("- ") || $0.hasPrefix("2. ") }.joined(separator: " | ")
}
func openMixed(_ markdown: String) {
    model.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: true)
    model.updateRecipeMarkdown(markdown)
}

// metric leads, so the toggle used to show metric on a page with a cup on it
openMixed(mixed)
expect(model.recipeMeasurementSystem == nil && model.isRecipeInMixedUnits, "a mixed page shows \(String(describing: model.recipeMeasurementSystem))")
model.switchRecipeUnits(to: .metric)
await settle()
expect(model.recipeMarkdown == mixedMetric && model.recipeMeasurementSystem == .metric && !model.isRecipeInMixedUnits, "metric first left \(page())")
model.switchRecipeUnits(to: .usCustomary)
await settle()
expect(model.recipeMarkdown == switched && model.recipeMeasurementSystem == .usCustomary, "US after metric left \(page())")
undo.undo()
undo.undo()
expect(model.recipeMarkdown == mixed, "undo after two switches left \(page())")

// US first, then metric has to convert the cup, not put it back
openMixed(mixed)
model.switchRecipeUnits(to: .usCustomary)
await settle()
expect(model.recipeMarkdown == switched && model.recipeMeasurementSystem == .usCustomary, "US first left \(page())")
model.switchRecipeUnits(to: .metric)
await settle()
expect(model.recipeMarkdown == mixedMetric && model.recipeMeasurementSystem == .metric, "metric after US left \(page())")
model.switchRecipeUnits(to: .metric)
await settle()
expect(model.recipeMarkdown == mixedMetric, "metric twice left \(page())")
model.switchRecipeUnits(to: .usCustomary)
await settle()
expect(model.recipeMarkdown == switched, "US again left \(page())")

// a tie between the systems still switches, and its steps follow
openMixed(tied)
expect(model.recipeMeasurementSystem == nil && model.isRecipeInMixedUnits, "a tied page shows \(String(describing: model.recipeMeasurementSystem))")
model.switchRecipeUnits(to: .metric)
await settle()
expect(model.recipeMarkdown == original.replacingOccurrences(of: "2 eggs", with: "30 ml butter").replacingOccurrences(of: "185°C", with: "190°C"), "tie to metric left \(page())")
model.switchRecipeUnits(to: .usCustomary)
await settle()
expect(model.recipeMarkdown == switched.replacingOccurrences(of: "2 eggs", with: "2 tbsp butter"), "tie to US left \(page())")

// a page in one system still comes back exactly as written
openMixed(original)
model.switchRecipeUnits(to: .usCustomary)
await settle()
model.switchRecipeUnits(to: .metric)
await settle()
expect(model.recipeMarkdown == original && model.recipeMeasurementSystem == .metric && !model.isRecipeInMixedUnits, "a metric page came back as \(page())")

failures.forEach { fputs("FAIL \($0)\n", stderr) }
precondition(failures.isEmpty, "\(failures.count) mixed-unit checks failed")

print("Both directions, rounding, counts, temperatures, undo, exact restore and the off states pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

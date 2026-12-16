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

struct ModelFailure: LocalizedError {
    var errorDescription: String? { "The model gave up." }
}

// holds every request open until the test finishes it
final class RecipeGenerationService: RecipeStreamingEditProviding {
    struct Edit {
        let recipe: GeneratedRecipe
        let prompt: String
        let stream: @Sendable (RecipeEditPatchResult) -> Void
        let finish: CheckedContinuation<[RecipeEditToolCall], Error>
    }
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var generations: [CheckedContinuation<GeneratedRecipe, Error>] = []
    var edits: [Edit] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        try await withCheckedThrowingContinuation { generations.append($0) }
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult {
        let calls = try await withCheckedThrowingContinuation {
            edits.append(Edit(recipe: recipe, prompt: editPrompt, stream: onPartialPatch ?? { _ in }, finish: $0))
        }
        return RecipeEditToolCallApplier.apply(calls, to: recipe)
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        try await editRecipe(recipe, framework: framework, editPrompt: editPrompt, onPartialPatch: nil)
    }
}

func item(_ quantity: String, _ name: String) -> GeneratedIngredient { GeneratedIngredient(quantity: quantity, name: name) }
func recipe(_ items: [GeneratedIngredient]) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: "Chicken Bowl", summary: "A quick dinner.", macros: nil, ingredients: [],
        steps: ["Heat the oil in a pan.", "Cook the meat until it is done.", "Serve over the rice."], tips: []
    )
    recipe.applyStructuredIngredientEntries(items)
    return recipe
}
func add(_ quantity: String, _ name: String) -> RecipeEditToolCall {
    RecipeEditToolCall(name: "add_ingredient", arguments: RecipeEditToolArguments(to: "\(quantity) \(name)"))
}
func remove(_ index: Int) -> RecipeEditToolCall {
    RecipeEditToolCall(name: "remove_ingredient", arguments: RecipeEditToolArguments(index: index))
}
func replace(_ index: Int, _ quantity: String, _ name: String) -> RecipeEditToolCall {
    RecipeEditToolCall(name: "replace_ingredient", arguments: RecipeEditToolArguments(index: index, to: "\(quantity) \(name)"))
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

//* a recipe from picked chicken breast, rice and a typed kimchi, ready for edit prompts
final class Kitchen {
    let service = RecipeGenerationService()
    let model: RecipeBuilderViewModel
    var saved: [RecipeSelections] = []
    var start = RecipeSelections()
    init() { model = RecipeBuilderViewModel(framework: .bowls, generationService: service) }

    func cook() async {
        start.toggle(base: "Chicken", variant: "Breast", in: .protein)
        start.toggle("Rice", in: .carbs)
        start.addCustomItem("Kimchi", in: .produce)
        model.loadRecipeState(selections: start, hadPersistedGeneratedRecipe: false)
        model.submitRecipePrompt("dinner")
        await until("generation") { service.generations.count == 1 }
        service.generations[0].resume(returning: recipe([item("1 lb", "chicken breast"), item("1 cup", "rice"), item("1/2 cup", "kimchi")]))
        await until("the recipe") { !model.isGenerating }
        start = model.selections
        model.onSelectionsChanged = { [unowned self] in saved.append($0) }
        precondition(!model.hasStaleSelections)
    }
    func ask(_ prompt: String) async -> RecipeGenerationService.Edit {
        let count = service.edits.count
        precondition(model.submitRecipeEditPrompt(prompt))
        await until(prompt) { service.edits.count == count + 1 }
        return service.edits[count]
    }
    func edit(_ calls: RecipeEditToolCall...) async {
        await ask("edit").finish.resume(returning: calls)
        await until("the edit ends") { !model.isGenerating }
    }
    var protein: Set<String> { model.selections.selectedOptions[.protein, default: []] }
    var carbs: Set<String> { model.selections.selectedOptions[.carbs, default: []] }
    var isBack: Bool { model.selections.ingredientMakeup == start.ingredientMakeup }
}

// the chips change while the edit is still streaming, and stopping it puts them back
var kitchen = Kitchen()
await kitchen.cook()
var edit = await kitchen.ask("swap the chicken for tofu")
let swap = [replace(1, "14 oz", "firm tofu")]
edit.stream(RecipeEditToolCallApplier.apply(swap, to: edit.recipe))
await until("the chips follow the stream") { kitchen.protein.contains { $0.hasPrefix("Tofu") } }
precondition(!kitchen.protein.contains { $0.hasPrefix("Chicken") } && kitchen.model.isGenerating, "\(kitchen.protein)")
precondition(kitchen.model.acceptedSelections.ingredientMakeup == kitchen.start.ingredientMakeup && kitchen.saved.isEmpty)
kitchen.model.stopGeneration()
precondition(kitchen.isBack && !kitchen.model.hasStaleSelections && kitchen.saved.isEmpty)
edit.finish.resume(returning: swap)
await settle()
precondition(kitchen.isBack)

// a failed edit puts them back too
edit = await kitchen.ask("swap the chicken for tofu")
edit.stream(RecipeEditToolCallApplier.apply(swap, to: edit.recipe))
await until("the chips follow again") { !kitchen.isBack }
edit.finish.resume(throwing: ModelFailure())
await until("the failure") { !kitchen.model.isGenerating }
precondition(kitchen.isBack && !kitchen.model.hasStaleSelections)

// accepting keeps and saves the new chips, and undo brings the old ones back
await kitchen.edit(swap[0])
let swapped = kitchen.model.selections
precondition(!kitchen.isBack && kitchen.saved.isEmpty && kitchen.model.hasPendingRecipeEdit)
await settle()
kitchen.model.acceptAllPendingRecipeEditChanges()
precondition(kitchen.model.selections == swapped && kitchen.saved.last == swapped && !kitchen.model.hasStaleSelections)
await settle()
kitchen.model.recipeEditUndoManagerForPreview.undo()
precondition(kitchen.model.selections == swapped && kitchen.model.hasPendingRecipeEdit)
precondition(kitchen.saved.last?.ingredientMakeup == kitchen.start.ingredientMakeup)
await settle()
kitchen.model.rejectAllPendingRecipeEditChanges()
precondition(kitchen.isBack && !kitchen.model.hasStaleSelections)
await settle()
kitchen.model.recipeEditUndoManagerForPreview.undo()
precondition(kitchen.model.selections == swapped)

// a preset joins, a custom chip leaves, and a food the picker doesn't list changes nothing
kitchen = Kitchen()
await kitchen.cook()
await kitchen.edit(add("2 cups", "baby spinach"), add("1 tsp", "xanthan gum"), remove(3))
let produce = kitchen.model.selections.selectedOptions[.produce, default: []]
precondition(produce.contains { $0.hasPrefix("Spinach") }, "\(produce)")
precondition(kitchen.model.selections.customItems(for: .produce).isEmpty && kitchen.model.selections.totalSelectionCount == 3)
precondition(kitchen.protein == ["Chicken · Breast"] && kitchen.carbs.contains("Rice"), "\(kitchen.protein) \(kitchen.carbs)")

// each change settles its own chips
for change in kitchen.model.pendingRecipeEdit!.changes where change.after?.contains("spinach") == true {
    await settle()
    kitchen.model.denyPendingRecipeEditChange(change.id)
}
precondition(kitchen.model.selections.selectedOptions[.produce, default: []].isEmpty)
precondition(kitchen.model.selections.customItems(for: .produce).isEmpty)

// another type of the same food, and a new amount, which leaves the chips alone
kitchen = Kitchen()
await kitchen.cook()
await kitchen.edit(replace(1, "1 lb", "boneless chicken thighs"))
precondition(kitchen.protein == ["Chicken · Thigh"], "\(kitchen.protein)")
kitchen.model.rejectAllPendingRecipeEditChanges()
await kitchen.edit(replace(1, "2 lb", "chicken breast"))
precondition(kitchen.isBack)

// a chip clicked during the review stays through a reject, and brings Regenerate
kitchen = Kitchen()
await kitchen.cook()
await kitchen.edit(swap[0])
kitchen.model.toggle("Spinach", in: .produce)
precondition(kitchen.saved.last?.isOptionActive("Spinach", in: .produce) == true)
precondition(kitchen.saved.last?.selectedOptions[.protein] == kitchen.start.selectedOptions[.protein], "a pending swap was saved")
kitchen.model.rejectAllPendingRecipeEditChanges()
precondition(kitchen.protein == ["Chicken · Breast"] && kitchen.model.selections.isOptionActive("Spinach", in: .produce))
precondition(kitchen.model.hasStaleSelections)

// a full category takes no more chips
var full = RecipeSelections()
let names = Array(IngredientCatalog.options(for: .protein).prefix(IngredientCategory.protein.maxSelectionCount + 1))
for name in names.dropLast() { full.toggle(name, in: .protein) }
let lines = names.map { item("1 lb", $0.lowercased()) }
let grown = IngredientChipChange.apply(
    to: full, from: Array(lines.dropLast()), to: lines, categories: IngredientCategory.allCases, kept: { _ in [] }
)
precondition(grown == full, "\(grown.ingredientMakeup)")

// a kept ingredient counts as one the picker lists
let kept = IngredientChipChange.apply(
    to: RecipeSelections(), from: [item("1 cup", "rice")], to: [item("1 cup", "rice"), item("1 cup", "nopales")],
    categories: IngredientCategory.allCases, kept: { $0 == .produce ? ["Nopales"] : [] }
)
precondition(kept.customItems(for: .produce) == ["Nopales"] && kept.totalSelectionCount == 1)

// a translation renames every food and keeps the chips
kitchen = Kitchen()
await kitchen.cook()
func call(_ name: String, _ index: Int?, _ text: String) -> RecipeEditToolCall {
    RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(index: index, to: text))
}
let spanish = [
    call("set_title", nil, "Tazón de pollo con arroz"), call("set_summary", nil, "Una cena rápida para toda la familia."),
    replace(1, "1 lb", "pechuga de pollo"), replace(2, "1 taza", "arroz"), replace(3, "1/2 taza", "kimchi picado"),
    call("replace_step", 1, "Calienta el aceite en una sartén."), call("replace_step", 2, "Cocina la carne hasta que esté lista."),
    call("replace_step", 3, "Sirve sobre el arroz.")
]
edit = await kitchen.ask("write it in Spanish")
edit.stream(RecipeEditToolCallApplier.apply(Array(spanish.prefix(5)), to: edit.recipe))
await until("the translation streams") { kitchen.model.hasPendingRecipeEdit }
precondition(kitchen.isBack, "a half translated recipe moved the chips")
edit.finish.resume(returning: spanish)
await until("the translation ends") { !kitchen.model.isGenerating }
precondition(kitchen.model.hasPendingRecipeEdit && kitchen.isBack, "\(kitchen.model.selections.ingredientMakeup)")
print("Edit prompts add, drop and swap chips as they stream, and stop, reject, accept and undo move them with the recipe")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

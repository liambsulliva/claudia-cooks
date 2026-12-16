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
final class RecipeGenerationService {
    struct Edit {
        let recipe: GeneratedRecipe
        let prompt: String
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
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let calls = try await withCheckedThrowingContinuation { edits.append(Edit(recipe: recipe, prompt: editPrompt, finish: $0)) }
        return RecipeEditToolCallApplier.apply(calls, to: recipe)
    }
}

func recipe(_ title: String) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: title, summary: "A quick dinner.", macros: nil,
        ingredients: [],
        steps: ["Heat the oil.", "Cook the chicken.", "Serve over the rice."], tips: []
    )
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 lb", name: "chicken")])
    return recipe
}
func title(_ text: String) -> [RecipeEditToolCall] {
    [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: text))]
}
func step(_ index: Int, _ text: String) -> [RecipeEditToolCall] {
    [RecipeEditToolCall(name: "replace_step", arguments: RecipeEditToolArguments(index: index, to: text))]
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

for explicit in [true, false] {
    let service = RecipeGenerationService()
    service.usesExplicitGenerateTrigger = explicit
    let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
    model.noChangesNoticeDuration = .milliseconds(150)
    var saved: [String] = []
    model.onRecipeGenerated = { recipe, _ in saved.append(recipe.title) }
    func queued() -> [String] { model.editQueue.items.map(\.text) }

    // a prompt sent while the first recipe is still being written waits, then edits that recipe
    precondition(!model.acceptsEditPrompts && !model.submitRecipeEditPrompt("too early"))
    model.submitRecipePrompt("chicken dinner")
    await until("generation") { service.generations.count == 1 && model.isGenerating }
    precondition(model.acceptsEditPrompts && model.submitRecipeEditPrompt("first"))
    precondition(queued() == ["first"] && service.edits.isEmpty)
    service.generations[0].resume(returning: recipe("Bowl"))
    await until("first edit starts") { service.edits.count == 1 }
    precondition(service.edits[0].prompt == "first" && service.edits[0].recipe.title == "Bowl")
    precondition(model.isGenerating && model.activeEditPrompt == "first" && queued().isEmpty && saved == ["Bowl"])

    // the queue holds five prompts, and a sixth leaves its text in the field
    for prompt in ["second", "third", "fourth", "fifth", "sixth"] {
        precondition(model.canSendEditPrompt && model.submitRecipeEditPrompt(prompt))
    }
    precondition(queued() == ["second", "third", "fourth", "fifth", "sixth"] && !model.canSendEditPrompt)
    model.editPromptDraft = "seventh"
    model.submitEditPromptDraft()
    precondition(model.editPromptDraft == "seventh" && queued().count == 5 && !model.submitRecipeEditPrompt("eighth"))

    // the pencil swaps a row with the typed text, or just takes the row when the field is empty
    let fifth = model.editQueue.items[3].id
    model.editQueuedEditPrompt(fifth)
    precondition(model.editPromptDraft == "fifth" && queued() == ["second", "third", "fourth", "seventh", "sixth"])
    precondition(model.editQueue.items[3].id == fifth)
    model.editPromptDraft = ""
    model.editQueuedEditPrompt(model.editQueue.items[4].id)
    precondition(model.editPromptDraft == "sixth" && queued() == ["second", "third", "fourth", "seventh"])
    model.removeQueuedEditPrompt(fifth)
    model.editPromptDraft = ""
    precondition(queued() == ["second", "third", "fourth"] && model.canSendEditPrompt)

    // a finished prompt's changes wait, and no review action works while the queue runs
    service.edits[0].finish.resume(returning: title("Spicy Bowl"))
    await until("second edit starts") { service.edits.count == 2 }
    let change = model.pendingRecipeEdit!.changes[0]
    precondition(model.hasPendingRecipeEdit && !model.canReviewPendingRecipeEdit)
    model.acceptPendingRecipeEditChange(change.id)
    model.denyPendingRecipeEditChange(change.id)
    model.acceptAllPendingRecipeEditChanges()
    model.rejectAllPendingRecipeEditChanges()
    precondition(model.pendingRecipeEdit?.changes == [change] && saved == ["Bowl"] && model.currentRecipe?.title == "Bowl")
    precondition(!model.recipeEditUndoManagerForPreview.canUndo)

    // rows run in order, each against the recipe as proposed so far
    precondition(service.edits[1].prompt == "second" && service.edits[1].recipe.title == "Spicy Bowl")
    precondition(queued() == ["third", "fourth"] && model.activeEditPrompt == "second")

    // a failed prompt returns to the field with its error, and the rows after it keep running
    model.editPromptDraft = "typing"
    service.edits[1].finish.resume(throwing: ModelFailure())
    await until("third edit starts") { service.edits.count == 3 }
    precondition(model.errorMessage == "The model gave up." && model.editPromptDraft == "second\ntyping")
    precondition(service.edits[2].prompt == "third" && service.edits[2].recipe.title == "Spicy Bowl" && model.isGenerating)
    model.editPromptDraft = ""

    // an edit that changes nothing shows the notice for a moment and leaves the review as it was
    service.edits[2].finish.resume(returning: title("Spicy Bowl"))
    await until("fourth edit starts") { service.edits.count == 4 }
    precondition(model.showsNoChangesNotice && model.pendingRecipeEdit?.changes == [change])
    await until("notice hides") { !model.showsNoChangesNotice }

    // a second change to the same line merges into the first one
    service.edits[3].finish.resume(returning: title("Hot Bowl") + step(2, "Sear the chicken."))
    await until("queue drains") { !model.isGenerating }
    let merged = model.pendingRecipeEdit!.changes
    precondition(merged.count == 2 && merged[0].id == change.id)
    precondition(merged[0].before == "Bowl" && merged[0].after == "Hot Bowl" && model.activeEditPrompt == nil)
    precondition(model.canReviewPendingRecipeEdit && model.acceptsEditPrompts && saved == ["Bowl"])

    // a prompt sent during review runs at once, and stop returns it, clears the queue and keeps the changes
    precondition(model.submitRecipeEditPrompt("ninth") && queued().isEmpty && model.isGenerating)
    await until("ninth edit starts") { service.edits.count == 5 }
    precondition(service.edits[4].recipe.title == "Hot Bowl" && service.edits[4].recipe.steps[1] == "Sear the chicken.")
    precondition(model.submitRecipeEditPrompt("tenth") && model.submitRecipeEditPrompt("eleventh") && queued().count == 2)
    precondition(model.stopGeneration() == "ninth" && !model.isGenerating && queued().isEmpty)
    precondition(model.editPromptDraft == "ninth" && model.pendingRecipeEdit?.changes == merged)
    service.edits[4].finish.resume(returning: title("Late Bowl"))
    await settle()
    precondition(model.pendingRecipeEdit?.changes == merged && service.edits.count == 5 && model.canReviewPendingRecipeEdit)
    model.editPromptDraft = ""

    // ingredients can change during a review, which leaves the recipe and its changes alone
    model.toggle("tofu", in: .protein)
    await settle()
    precondition(model.pendingRecipeEdit?.changes == merged && service.generations.count == 1 && model.acceptsEditPrompts)

    // rejecting one change restores its line, and undo brings the change back
    model.denyPendingRecipeEditChange(merged[1].id)
    precondition(model.pendingRecipeEdit?.changes == [merged[0]] && saved == ["Bowl"])
    await settle()
    model.recipeEditUndoManagerForPreview.undo()
    precondition(model.pendingRecipeEdit?.changes == merged)
    await settle()

    // accept all saves the proposed recipe, and undo puts the accepted one back in the file
    model.acceptAllPendingRecipeEditChanges()
    precondition(model.pendingRecipeEdit == nil && saved == ["Bowl", "Hot Bowl"])
    precondition(model.currentRecipe?.title == "Hot Bowl" && model.currentRecipe?.steps[1] == "Sear the chicken.")
    await settle()
    model.recipeEditUndoManagerForPreview.undo()
    precondition(model.pendingRecipeEdit?.changes == merged && saved == ["Bowl", "Hot Bowl", "Bowl"])
    precondition(model.currentRecipe?.title == "Bowl" && model.recipeMarkdown.contains("Cook the chicken."))
    await settle()

    // reject all drops every change, and the stale ingredients then bring Regenerate back
    model.rejectAllPendingRecipeEditChanges()
    precondition(model.pendingRecipeEdit == nil && saved.count == 3 && model.currentRecipe?.title == "Bowl")
    precondition(model.hasStaleSelections && !model.acceptsEditPrompts && !model.isEditSessionActive)
    await settle()
    model.recipeEditUndoManagerForPreview.undo()
    precondition(model.pendingRecipeEdit?.changes == merged && model.acceptsEditPrompts)

    // switching recipes clears the queue and the changes, and a late result stays off the new recipe
    precondition(model.submitRecipeEditPrompt("twelfth") && model.submitRecipeEditPrompt("thirteenth"))
    await until("twelfth edit starts") { service.edits.count == 6 }
    model.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: false)
    precondition(queued().isEmpty && model.pendingRecipeEdit == nil && !model.isGenerating && model.activeEditPrompt == nil)
    precondition(!model.recipeEditUndoManagerForPreview.canUndo)
    service.edits[5].finish.resume(returning: title("Late Bowl"))
    await settle()
    precondition(model.pendingRecipeEdit == nil && service.edits.count == 6 && saved.count == 3)
}
print("Queue order, cap, swap, stop, failure, merge, review lock and undo pass with both triggers")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

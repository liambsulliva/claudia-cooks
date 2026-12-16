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

// ignores cancellation, so every callback after a stop arrives late
final class RecipeGenerationService {
    struct Request {
        let partial: (@Sendable (GeneratedRecipe) -> Void)?
        let finish: CheckedContinuation<GeneratedRecipe, Error>
    }
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var requests: [Request] = []
    var cancelled = 0
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    private func wait(_ partial: (@Sendable (GeneratedRecipe) -> Void)?) async throws -> GeneratedRecipe {
        let recipe = try await withCheckedThrowingContinuation { requests.append(Request(partial: partial, finish: $0)) }
        if Task.isCancelled { cancelled += 1 }
        return recipe
    }
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { try await wait(onPartialResponse) }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let edited = try await wait(nil)
        return RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: edited.title))], to: recipe)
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

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

for explicit in [true, false] {
    let service = RecipeGenerationService()
    service.usesExplicitGenerateTrigger = explicit
    let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
    var saved: [String] = []
    var live = ""
    model.onRecipeGenerated = { recipe, _ in saved.append(recipe.title) }
    model.onRecipeMarkdownChanged = { live = $0 }
    precondition(model.stopGeneration() == nil)

    // stopping the first recipe leaves a blank page, and late results stay off it
    model.submitRecipePrompt("chicken dinner")
    await until("first request") { service.requests.count == 1 }
    service.requests[0].partial?(recipe("Partial"))
    await until("partial shown") { model.recipeMarkdown.contains("Partial") }
    precondition(model.stopGeneration() == nil && !model.isGenerating)
    precondition(model.recipeMarkdown.isEmpty && live.isEmpty && model.currentRecipe == nil)
    service.requests[0].partial?(recipe("Late"))

    // an immediate retry runs while the stopped request is still winding down
    model.submitRecipePrompt("chicken dinner")
    await until("retry") { service.requests.count == 2 }
    service.requests[0].finish.resume(returning: recipe("Late"))
    await settle()
    precondition(model.isGenerating && model.recipeMarkdown.isEmpty && saved.isEmpty && service.cancelled == 1)
    service.requests[1].finish.resume(returning: recipe("First"))
    await until("retry finishes") { !model.isGenerating && saved == ["First"] }
    let first = model.recipeMarkdown
    precondition(first.contains("First"))

    // a new ingredient regenerates, and stopping brings the first recipe back
    model.toggle("tofu", in: .protein)
    if explicit { model.submitRecipePrompt("") }
    await until("regeneration") { service.requests.count == 3 }
    service.requests[2].partial?(recipe("Second"))
    await until("second partial shown") { model.recipeMarkdown.contains("Second") }
    precondition(model.stopGeneration() == nil)
    precondition(model.recipeMarkdown == first && live == first && model.currentRecipe?.title == "First")
    precondition(model.hasStaleSelections && saved == ["First"])
    service.requests[2].finish.resume(throwing: URLError(.cancelled))
    await settle()
    precondition(model.errorMessage == nil && model.recipeMarkdown == first)

    // the same ingredients can be generated again right away
    model.submitRecipePrompt("")
    await until("second retry") { service.requests.count == 4 }
    service.requests[3].finish.resume(returning: recipe("Second"))
    await until("second retry finishes") { !model.isGenerating && saved == ["First", "Second"] }
    let second = model.recipeMarkdown

    // stopping an edit hands its prompt back and leaves no pending change
    model.submitRecipeEditPrompt("rename it")
    await until("edit") { service.requests.count == 5 && model.isGenerating }
    precondition(model.stopGeneration() == "rename it" && model.acceptsEditPrompts && model.editPromptDraft == "rename it")
    service.requests[4].finish.resume(returning: recipe("Late"))
    await settle()
    precondition(model.pendingRecipeEdit == nil && model.recipeMarkdown == second)
    model.submitRecipeEditPrompt("rename it")
    await until("edit retry") { service.requests.count == 6 }
    service.requests[5].finish.resume(returning: recipe("Renamed"))
    await until("edit finishes") { model.hasPendingRecipeEdit && !model.isGenerating }
    let pending = model.pendingRecipeEdit

    // stopping a regeneration keeps an edit that was still waiting for review
    model.submitRecipePrompt("")
    await until("regeneration over an edit") { service.requests.count == 7 && model.isGenerating }
    precondition(model.pendingRecipeEdit == nil)
    model.stopGeneration()
    precondition(model.pendingRecipeEdit?.proposedRecipe.title == pending?.proposedRecipe.title)
    service.requests[6].finish.resume(throwing: CancellationError())
    await settle()
    precondition(service.cancelled == 2 && !model.isGenerating && saved == ["First", "Second"])
}
print("Stop, late results, restore and retry pass with both triggers")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

#!/bin/sh
# checks what the dock is told while a request waits, writes, stops and fails, and that repeated presses send one request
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
    private let service: RecipeGenerationService
    init(generationService: RecipeGenerationService) { service = generationService }
    // slow, as the first check of a session is
    func refreshAvailability() async {
        try? await Task.sleep(for: .milliseconds(80))
        service.lastAvailability = true
        modelAvailability = service.missingModel
    }
}
final class RecipeGenerationService {
    struct Request {
        let firstText: (@Sendable () -> Void)?
        let partial: (@Sendable (GeneratedRecipe) -> Void)?
        let finish: CheckedContinuation<GeneratedRecipe, Error>
    }
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool?
    var missingModel: String?
    var requests: [Request] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    private func wait(_ partial: (@Sendable (GeneratedRecipe) -> Void)? = nil) async throws -> GeneratedRecipe {
        try await withCheckedThrowingContinuation { requests.append(Request(firstText: ModelTextSignal.onFirstText, partial: partial, finish: $0)) }
    }
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { try await wait(onPartialResponse) }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        let edited = try await wait()
        return RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: edited.title))], to: recipe)
    }
}

func recipe(_ title: String) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(title: title, summary: "Quick.", macros: nil, ingredients: [], steps: ["Heat the oil.", "Cook it."], tips: [])
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 lb", name: "chicken")])
    return recipe
}
func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle(_ milliseconds: Int = 150) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

let service = RecipeGenerationService()
let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
await settle()
precondition(!model.isGenerating && !model.isWaitingForText)

// the state changes with the press, before the model has even been checked, and more presses add nothing
service.lastAvailability = nil
for _ in 0..<6 { model.submitRecipePrompt("chicken dinner") }
precondition(model.isGenerating && model.isWaitingForText, "idle right after the press")
try? await Task.sleep(for: .milliseconds(30))
for _ in 0..<6 { model.submitRecipePrompt("chicken dinner") }
await until("the request") { !service.requests.isEmpty }
for _ in 0..<6 { model.submitRecipePrompt("chicken dinner") }
await settle()
precondition(service.requests.count == 1 && model.isWaitingForText, "\(service.requests.count) requests")

// the first text ends the wait, and the result ends the request
service.requests[0].firstText?()
await until("writing") { !model.isWaitingForText }
precondition(model.isGenerating)
service.requests[0].finish.resume(returning: recipe("Bowl"))
await until("done") { !model.isGenerating }
precondition(!model.isWaitingForText && model.currentRecipe?.title == "Bowl")

// each queued edit waits for its own first text
precondition(model.submitRecipeEditPrompt("one") && model.isWaitingForText && model.submitRecipeEditPrompt("two"))
await until("first edit") { service.requests.count == 2 }
service.requests[1].firstText?()
await until("first edit writes") { !model.isWaitingForText }
service.requests[1].finish.resume(returning: recipe("One"))
await until("second edit") { service.requests.count == 3 }
precondition(model.isGenerating && model.isWaitingForText)
service.requests[1].firstText?()
await settle(50)
precondition(model.isWaitingForText, "an old request's text ended the new one's wait")

// a stop during the wait goes back to idle, and late text changes nothing
model.stopGeneration()
precondition(!model.isGenerating && !model.isWaitingForText)
service.requests[2].firstText?()
service.requests[2].finish.resume(throwing: CancellationError())
await settle(50)
precondition(!model.isGenerating && !model.isWaitingForText)
model.rejectAllPendingRecipeEditChanges()

// a failure is idle again too
precondition(model.submitRecipeEditPrompt("three"))
await until("third edit") { service.requests.count == 4 }
service.requests[3].firstText?()
service.requests[3].finish.resume(throwing: URLError(.badServerResponse))
await until("failure") { !model.isGenerating }
precondition(!model.isWaitingForText && model.errorMessage != nil)

// with no model the press ends the wait, says why and keeps the recipe and the request's text
model.editPromptDraft = ""
model.toggle("tofu", in: .protein)
service.lastAvailability = nil
service.missingModel = "Not downloaded"
let page = model.recipeMarkdown
model.submitRecipePrompt("tofu dinner")
precondition(model.isWaitingForText)
await until("no model") { !model.isGenerating }
precondition(model.errorMessage == "Not downloaded" && model.recipeMarkdown == page && model.promptDraft == "tofu dinner")
precondition(service.requests.count == 4)

service.lastAvailability = nil
service.missingModel = nil
model.submitRecipePrompt("tofu dinner")
await until("retry") { service.requests.count == 5 }
service.requests[4].partial?(recipe("Unfinished"))
await until("partial recipe") { model.recipeMarkdown.contains("Unfinished") }
service.requests[4].finish.resume(throwing: URLError(.badServerResponse))
await until("failed generation") { !model.isGenerating }
precondition(model.recipeMarkdown == page && model.errorMessage != nil)

// a double-click or a held key counts once, and a later press counts again
var presses = PressDebounce()
let start = ContinuousClock.now
precondition(presses.allows(at: start))
for step in 1...10 { precondition(!presses.allows(at: start + .milliseconds(90 * step))) }
precondition(presses.allows(at: start + .milliseconds(1400)))
print("One request per press, and waiting, writing, stopped and failed are all reported")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift "$out/main.swift" -o "$out/test"
"$out/test"

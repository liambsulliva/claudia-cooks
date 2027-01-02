#!/bin/sh
# checks that a recipe being written leaves the main thread free between two updates, even when reading or drawing it is slow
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

final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var partial: (@Sendable (GeneratedRecipe) -> Void)?
    private var finish: CheckedContinuation<GeneratedRecipe, Error>?
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        try await withCheckedThrowingContinuation { finish = $0; partial = onPartialResponse }
    }
    func end(with recipe: GeneratedRecipe) { finish?.resume(returning: recipe); finish = nil; partial = nil }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        throw CancellationError()
    }
}

func work(_ milliseconds: Int) {
    let end = ContinuousClock.now + .milliseconds(milliseconds)
    while ContinuousClock.now < end {}
}

// pieces that pile up behind a slow read don't make the next read start at once
var pace = StreamPace(wait: .milliseconds(40))
var reads: [(start: ContinuousClock.Instant, end: ContinuousClock.Instant)] = []
let start = ContinuousClock.now
while ContinuousClock.now - start < .milliseconds(800) {
    pace.read {
        let from = ContinuousClock.now
        work(60)
        reads.append((from, .now))
    }
}
let gaps = zip(reads, reads.dropFirst()).map { $1.start - $0.end }
precondition(reads.count > 3 && gaps.allSatisfy { $0 >= .milliseconds(40) }, "reads ran back to back, \(gaps)")
precondition(StreamPace.takeSpent() >= .milliseconds(60 * reads.count), "the reads weren't timed")
precondition(StreamPace.takeSpent() == .zero, "time was counted twice")

// writes for a second, with other main thread work behind each piece, and gives the time between two page updates
func updates(cost: Int) async -> [Duration] {
    let service = RecipeGenerationService()
    let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
    var shown: [ContinuousClock.Instant] = []
    model.onRecipeMarkdownChanged = { _ in shown.append(.now) }
    model.submitRecipePrompt("chicken dinner")
    for _ in 0..<200 where service.partial == nil { try? await Task.sleep(for: .milliseconds(5)) }
    var recipe = GeneratedRecipe(title: "Chicken", summary: "A quick dinner.", macros: nil, ingredients: [], steps: ["Cook the chicken."], tips: [])
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 lb", name: "chicken")])
    _ = StreamPace.takeSpent()
    let start = ContinuousClock.now
    while ContinuousClock.now - start < .milliseconds(1200) {
        recipe.summary += " More."
        StreamPace.measure { work(cost) }
        service.partial?(recipe)
        try? await Task.sleep(for: .milliseconds(5))
    }
    let count = shown.count
    service.end(with: recipe)
    for _ in 0..<200 where model.isGenerating { try? await Task.sleep(for: .milliseconds(5)) }
    precondition(!model.isGenerating && model.recipeMarkdown.contains(recipe.summary), "the finished recipe lacks its last words")
    return zip(shown[..<count], shown[..<count].dropFirst()).map { $1 - $0 }.dropFirst(1).map { $0 }
}
func median(_ values: [Duration]) -> Duration { values.sorted()[values.count / 2] }
let quick = await updates(cost: 0), slow = await updates(cost: 15)
precondition(median(quick) < .milliseconds(100), "a quick page waited \(median(quick)) for its updates")
precondition(slow.allSatisfy { $0 >= .milliseconds(90) }, "time spent reading and drawing didn't slow the updates, \(slow)")
precondition(median(slow) < .milliseconds(450), "the wait went over its limit, \(slow)")
print("\(reads.count) slow reads, each at least 40 ms after the last, and updates \(median(quick)) apart when quick and \(median(slow)) apart when slow")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

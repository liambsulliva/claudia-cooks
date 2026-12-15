#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/bundled.json" <<'JSON'
{
  "version": 1,
  "ingredients": {
    "chicken": {
      "name": "Chicken",
      "flavour": "Mild and savoury.",
      "storage": "Keep it cold and covered.",
      "prep": "Pat it dry before searing.",
      "per100g": {"kcal": 165, "protein": 31, "carbs": 0, "fat": 3.6},
      "gramsPerCup": 140,
      "fridgeDays": 2,
      "sources": {"nutrition": "Fixture table", "fridgeDays": "Fixture chart"}
    }
  }
}
JSON
cat > "$out/main.swift" <<'SWIFT'
import Foundation

final class StubModel {
    struct Call {
        let request: IdleModelRequest
        let partial: @Sendable (String) -> Void
    }
    var isReady = true
    var calls: [Call] = []
    var open: [Int: CheckedContinuation<String, Error>] = [:]
    var cancelled: [Int] = []

    var backend: IngredientContextBackend {
        IngredientContextBackend(
            isReady: { self.isReady },
            write: { request, partial in
                let index = self.calls.count
                self.calls.append(Call(request: request, partial: partial))
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { self.open[index] = $0 }
                } onCancel: {
                    Task { @MainActor in self.cancelled.append(index) }
                }
            }
        )
    }

    func finish(_ index: Int, _ text: String) { open.removeValue(forKey: index)!.resume(returning: text) }
    func fail(_ index: Int) { open.removeValue(forKey: index)!.resume(throwing: URLError(.timedOut)) }
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(100)) }

// parser reads Flavour/Flavor, Storage and Prep, strips markdown, and leaves all numeric fields nil
let parsed = TypedIngredientFactsText.parse(
    """
    - **Flavor**: Savoury, sweet and mildly spicy chilli paste.
    2. **Storage:** Keep tightly sealed in the refrigerator.
    * Preparation: Whisk into sauces or thin with a splash of water.
    """,
    name: "Gochujang"
)!
precondition(parsed.name == "Gochujang")
precondition(parsed.flavour == "Savoury, sweet and mildly spicy chilli paste.")
precondition(parsed.storage == "Keep tightly sealed in the refrigerator.")
precondition(parsed.prep == "Whisk into sauces or thin with a splash of water.")
precondition(parsed.per100g == nil && parsed.gramsPerCup == nil && parsed.fridgeDays == nil && parsed.sources == nil)
precondition(TypedIngredientFactsText.parse("Flavour: Only two lines.\nStorage: Missing prep.", name: "Gochujang") == nil)
precondition(TypedIngredientFactsText.parse("Flavour: a\nStorage: b\nPrep: c", name: "   ") == nil)

let french = TypedIngredientFactsRequest(ingredient: "Gochujang", languageName: "French")
precondition(french.systemPrompt.contains("French") && french.userPrompt == "Ingredient: Gochujang")

let root = FileManager.default.temporaryDirectory.appendingPathComponent("typed-facts-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }
let archiveURL = root.appendingPathComponent(TypedIngredientFactsArchive.fileName)
let bundled = IngredientFactsFile(url: URL(fileURLWithPath: CommandLine.arguments[1]))

let model = StubModel()
let queue = IngredientContextStore(
    archive: IngredientContextArchive(directory: root.appendingPathComponent("context")),
    backend: model.backend
)
queue.settleDelay = .milliseconds(20)
queue.resumeDelay = .milliseconds(20)
queue.retryDelay = .milliseconds(20)

let library = IngredientFactsLibrary(sources: [bundled])
let store = TypedIngredientFactsStore(
    archive: TypedIngredientFactsArchive(fileURL: archiveURL),
    queue: queue,
    library: library
)
library.addSource(store)

// a bundled catalogue item is never overwritten or sent to the model
store.ensureFacts(for: "Chicken")
store.ensureFacts(for: "Chicken · Thigh")
await settle()
precondition(model.calls.isEmpty && !store.isWriting("Chicken"))
precondition(library.facts(for: "Chicken")?.fridgeDays == 2)

// a typed item shares the idle queue, runs ahead of queued recipe context, and keeps its own exact key
let recipeID = UUID()
let subject = IngredientContextSubject(
    recipeID: recipeID,
    fingerprint: "fp",
    recipeText: "T: Bowl",
    ingredientNames: ["chicken thighs", "jasmine rice"],
    selection: []
)
queue.recipeDidSettle(subject)
store.ensureFacts(for: "chicken thighs")
store.ensureFacts(for: "chicken thighs")
precondition(store.isWriting("chicken thighs"))

await until("typed facts runs ahead of recipe context") { model.calls.count == 1 }
precondition(model.calls[0].request.userPrompt == "Ingredient: chicken thighs")

// a user prompt stops the typed-facts request at once, drops any late reply, and resumes it afterwards
queue.userWorkDidBegin()
await until("typed facts request cancelled") { model.cancelled == [0] }
model.finish(0, "Flavour: Late.\nStorage: Late.\nPrep: Late.")
await settle()
precondition(library.facts(for: "chicken thighs") == nil && store.isWriting("chicken thighs"))

queue.userWorkDidEnd()
await until("typed facts retries after user work") { model.calls.count == 2 }
precondition(model.calls[1].request.userPrompt == "Ingredient: chicken thighs")
model.finish(
    1,
    """
    Flavour: Richer and more succulent than breast meat.
    Storage: Keep cold and covered on the bottom shelf.
    Prep: Trim excess fat and pat dry before searing.
    """
)
await until("typed facts stored") { library.facts(for: "chicken thighs") != nil }

let thighs = library.facts(for: "chicken thighs")!
precondition(thighs.name == "chicken thighs")
precondition(thighs.flavour == "Richer and more succulent than breast meat.")
precondition(thighs.per100g == nil && thighs.gramsPerCup == nil && thighs.fridgeDays == nil && thighs.sources == nil)
precondition(!store.isWriting("chicken thighs"))
precondition(library.facts(for: "Chicken")?.fridgeDays == 2, "the bundled chicken record stays untouched")

// the saved JSON writes explicit nulls for the numeric fields and survives a relaunch without calling the model
let rawDisk = try String(contentsOf: archiveURL, encoding: .utf8)
precondition(rawDisk.contains("\"per100g\" : null") && rawDisk.contains("\"gramsPerCup\" : null") && rawDisk.contains("\"fridgeDays\" : null"))
precondition(IngredientFactsFile(url: archiveURL).count == 1)

let relaunchedModel = StubModel()
let relaunchedQueue = IngredientContextStore(
    archive: IngredientContextArchive(directory: root.appendingPathComponent("context-2")),
    backend: relaunchedModel.backend
)
relaunchedQueue.settleDelay = .milliseconds(20)
let relaunchedLibrary = IngredientFactsLibrary(sources: [bundled])
let relaunchedStore = TypedIngredientFactsStore(
    archive: TypedIngredientFactsArchive(fileURL: archiveURL),
    queue: relaunchedQueue,
    library: relaunchedLibrary
)
relaunchedLibrary.addSource(relaunchedStore)
precondition(relaunchedLibrary.facts(for: "chicken thighs") == thighs)
relaunchedStore.ensureFacts(for: "chicken thighs")
await settle()
precondition(relaunchedModel.calls.isEmpty, "cached typed facts never ask the model again")

// an unusable reply or an offline model clears the writing flag without saving a partial record
relaunchedStore.ensureFacts(for: "Gochujang")
await until("gochujang requested") { relaunchedModel.calls.count == 1 }
relaunchedModel.finish(0, "Not formatted as lines")
await until("unusable reply dropped") { !relaunchedStore.isWriting("Gochujang") }
precondition(relaunchedLibrary.facts(for: "Gochujang") == nil)

relaunchedModel.isReady = false
relaunchedStore.ensureFacts(for: "Gochujang")
await until("offline request dropped") { !relaunchedStore.isWriting("Gochujang") }
precondition(relaunchedModel.calls.count == 1 && relaunchedLibrary.facts(for: "Gochujang") == nil)

print("typed ingredient facts: parse, queue priority, pre-emption, exact key, disk nulls, relaunch and failure checks passed")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientContextArchive.swift Services/IngredientContextStore.swift \
    Services/TypedIngredientFactsStore.swift \
    "$out/main.swift" -o "$out/test"
"$out/test" "$out/bundled.json"

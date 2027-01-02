#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

// stands in for the model, and holds every request open until the test finishes it
final class StubModel {
    struct Call {
        let request: IdleModelRequest
        let partial: @Sendable (String) -> Void
    }
    var isReady = true
    var calls: [Call] = []
    var open: [Int: CheckedContinuation<String, Error>] = [:]
    var cancelled: [Int] = []
    var drains = 0
    var isOnBattery = false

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
            },
            didDrain: { self.drains += 1 },
            holdsBackground: { self.isOnBattery }
        )
    }
    // the ingredient is the prompt's last line, or the one before a swap line
    var asked: [String] {
        calls.map { call in
            let line = call.request.userPrompt.split(separator: "\n").last { $0.hasPrefix("Ingredient: ") } ?? ""
            return String(line.dropFirst("Ingredient: ".count))
        }
    }
    var running: Int { open.count - cancelled.filter { open[$0] != nil }.count }
    func finish(_ index: Int, _ text: String) { open.removeValue(forKey: index)!.resume(returning: text) }
    func fail(_ index: Int) { open.removeValue(forKey: index)!.resume(throwing: URLError(.timedOut)) }
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(120)) }

func makeStore(_ model: StubModel, _ directory: URL, idleGraceDelay: Duration = .milliseconds(30)) -> IngredientContextStore {
    let store = IngredientContextStore(
        archive: IngredientContextArchive(directory: directory),
        backend: model.backend,
        idleGraceDelay: idleGraceDelay
    )
    store.settleDelay = .milliseconds(30)
    store.resumeDelay = .milliseconds(30)
    store.retryDelay = .milliseconds(40)
    return store
}

func markdown(title: String = "Garlic Chicken Rice Bowl", lastStep: String = "Serve the chicken over the rice.") -> (String, [GeneratedIngredient]) {
    var recipe = GeneratedRecipe(
        title: title, summary: "Seared chicken over rice with a garlic glaze.", macros: nil, ingredients: [],
        steps: ["Simmer the rice.", "Sear the chicken in the oil.", "Add the garlic and soy sauce.", lastStep],
        tips: ["Rest the chicken before slicing."]
    )
    let entries = [
        GeneratedIngredient(quantity: "1 tbsp", name: "olive oil"),
        GeneratedIngredient(quantity: "1 lb", name: "boneless chicken thighs", variant: "thigh"),
        GeneratedIngredient(quantity: "1 cup", name: "jasmine rice"),
        GeneratedIngredient(quantity: "4", name: "garlic cloves"),
        GeneratedIngredient(quantity: "3 tbsp", name: "soy sauce")
    ]
    recipe.applyStructuredIngredientEntries(entries)
    return (RecipeMarkdownRenderer.render(recipe: recipe, framework: .bowls), entries)
}

var selections = RecipeSelections()
selections.toggle(base: "chicken", variant: "thigh", in: .protein)
selections.toggle("jasmine rice", in: .carbs)
selections.toggle("garlic", in: .aromatics)
precondition(selections.addCustomItem("tofu", in: .protein))

func subject(_ id: UUID, _ text: (String, [GeneratedIngredient]), language: RecipeGenerationLanguage = .english) -> IngredientContextSubject {
    IngredientContextSubject(
        recipeID: id, markdown: text.0, framework: .bowls, ingredientEntries: text.1,
        selections: selections, language: language
    )!
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("ingredient-context-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }
let folder = root.appendingPathComponent(IngredientContextArchive.folderName)
func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }
func saved(_ id: UUID) -> IngredientContextRecord? {
    (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(IngredientContextRecord.self, from: $0) }
}

// the subject lists the recipe's ingredients, the picked ones first, and leaves tips out of the prompt
let bowl = UUID()
let first = subject(bowl, markdown())
precondition(first.ingredients.map(\.name) == ["boneless chicken thighs", "jasmine rice", "garlic cloves", "olive oil", "soy sauce"])
precondition(first.selection.map(\.name).contains("tofu") && first.selection.contains { $0.name.hasPrefix("chicken") && $0.category == "protein" })
precondition(first.recipeText.contains("Sear the chicken") && !first.recipeText.contains("Rest the chicken"))
precondition(first.fingerprint == subject(bowl, markdown()).fingerprint)
precondition(first.fingerprint != subject(bowl, markdown(lastStep: "Serve hot.")).fingerprint)
precondition(IngredientContextSubject(
    recipeID: bowl, markdown: "", framework: .bowls, ingredientEntries: [], selections: selections, language: .english
) == nil, "a blank page has nothing to write about")

// a tag or a graph node finds the recipe's ingredient by a shorter name, a plural or a name with a variant
precondition(first.key(matching: "chicken") == "boneless chicken thigh")
precondition(first.key(matching: "chicken (thigh)") == "boneless chicken thigh")
precondition(first.key(matching: "Garlic") == "garlic clove" && first.key(matching: "garlic cloves") == "garlic clove")
precondition(first.key(matching: "jasmine rice") == "jasmine rice" && first.key(matching: "rice") == "jasmine rice")
precondition(first.key(matching: "salmon") == nil && first.key(matching: "") == nil)

// every request for one recipe shares the prompt up to the ingredient's name, which comes last
let garlic = first.request(for: "garlic clove")!
let rice = first.request(for: "jasmine rice")!
precondition(garlic.systemPrompt == rice.systemPrompt)
let garlicPrefix = garlic.userPrompt.components(separatedBy: "\nIngredient: ").first!
let ricePrefix = rice.userPrompt.components(separatedBy: "\nIngredient: ").first!
precondition(garlicPrefix == ricePrefix && garlic.userPrompt.contains(first.recipeText))
precondition(garlic.userPrompt.contains("Ingredient: garlic cloves\nSwap with: "))

// swaps put unused picks in the same category first, then fill from same-category built-in catalog items up to the cap
let chicken = first.request(for: "boneless chicken thigh")!
precondition(first.unusedPicks.map(\.name) == ["tofu"])
precondition(chicken.swapCandidates.first == "tofu" && chicken.swapCandidates.count == IngredientContextSubject.maxSwapCandidates)
precondition(chicken.swapCandidates == ["tofu", "Salmon", "Shrimp", "Beef"])
precondition(chicken.userPrompt.hasSuffix("Ingredient: boneless chicken thighs\nSwap with: tofu or Salmon or Shrimp or Beef"))
precondition(rice.swapCandidates == ["Noodles", "Pasta", "Bread", "Quinoa"])
precondition(garlic.swapCandidates == ["Onion", "Shallot", "Scallions", "Leeks"])
let oil = first.request(for: "olive oil")!
precondition(oil.swapCandidates == ["Sesame Oil", "Avocado Oil", "Coconut Oil", "Vegetable Oil"])
precondition(first.request(for: "soy sauce")!.swapCandidates == ["Mustard", "Hot Sauce", "Tahini", "Peanut Butter"])
let uncategorised = IngredientContextSubject(
    recipeID: bowl, fingerprint: "custom", recipeText: first.recipeText,
    ingredientNames: ["dragon fruit"], selection: []
)
precondition(uncategorised.request(for: "dragon fruit")!.swapCandidates.isEmpty && !uncategorised.request(for: "dragon fruit")!.allowsSwap)
precondition(garlic.systemPrompt.contains("Swap:") && !garlic.systemPrompt.contains("Spanish"))
precondition(subject(bowl, markdown(), language: .spanish).request(for: "garlic clove")!.systemPrompt.contains("Spanish"))
precondition(IngredientContextRequest.maxCompletionTokens <= 100, "each text stays short")

// the reply is kept as plain sentences with the swap on its own line
precondition(IngredientContextText.clean("**Garlic** flavours the glaze.\n\n- Swap: tofu would not work.") == "Garlic flavours the glaze.\nSwap: tofu would not work.")
precondition(IngredientContextText.clean("Garlic flavours the glaze. Swap:") == "Garlic flavours the glaze.")
precondition(IngredientContextText.clean("  \n ") == "")
precondition(IngredientContextText.clean("Garlic flavours the glaze. Swap: tofu.", allowsSwap: false) == "Garlic flavours the glaze.")
precondition(IngredientContextText.parts("Role.\nSwap: tofu.").swap == "tofu." && IngredientContextText.parts("Role.").swap == nil)

// a settled recipe queues every ingredient, and one request runs at a time in the recipe's order
let model = StubModel()
let store = makeStore(model, folder)
precondition(store.state(of: "garlic", in: bowl) == .none)
store.recipeDidSettle(first)
precondition(model.calls.isEmpty && store.state(of: "garlic", in: bowl) == .waiting && store.state(of: "salmon", in: bowl) == .none)
await until("first request") { model.calls.count == 1 }
precondition(model.asked == ["boneless chicken thighs"] && store.state(of: "chicken", in: bowl) == .writing(""))
precondition(store.state(of: "garlic", in: bowl) == .waiting)
model.calls[0].partial("The chicken is the **main**")
await until("partial text") { store.state(of: "chicken", in: bowl) == .writing("The chicken is the main") }
await settle()
precondition(model.calls.count == 1, "a second request started while the first was still streaming")
model.finish(0, "The chicken is the main protein. Swap: tofu would make it vegetarian.")
await until("second request") { model.calls.count == 2 }
precondition(store.state(of: "chicken", in: bowl) == .done("The chicken is the main protein.\nSwap: tofu would make it vegetarian."))
precondition(model.asked[1] == "jasmine rice" && saved(bowl)?.fingerprint == first.fingerprint)
precondition(saved(bowl)?.texts == ["boneless chicken thigh": "The chicken is the main protein.\nSwap: tofu would make it vegetarian."])

// an ingredient the user opens is written next, after the request that is already running
store.prioritise("soy sauce", in: bowl)
precondition(model.calls.count == 2 && model.cancelled.isEmpty && store.state(of: "soy sauce", in: bowl) == .waiting)
model.finish(1, "The rice carries the glaze. Swap: quinoa, which was offered.")
await until("third request") { model.calls.count == 3 }
precondition(model.asked[2] == "soy sauce")

// a generation or an edit prompt stops the running request at once, and nothing starts while it has the model
model.calls[2].partial("Soy sauce")
await until("partial text") { store.state(of: "soy sauce", in: bowl) == .writing("Soy sauce") }
store.userWorkDidBegin()
precondition(store.isPaused && store.state(of: "soy sauce", in: bowl) == .waiting, "the stopped text still shows as being written")
await until("the request is cancelled") { model.cancelled == [2] }
store.userWorkDidBegin()
store.userWorkDidEnd()
store.prioritise("garlic", in: bowl)
store.recipeDidSettle(first)
await settle()
precondition(model.calls.count == 3 && store.isPaused, "a request started while the user's work had the model")

// the stopped request's late text is dropped, and the stopped ingredient is asked for again afterwards
model.finish(2, "A late text that must not land.")
await settle()
precondition(store.state(of: "soy sauce", in: bowl) == .waiting && saved(bowl)?.texts.count == 2)
store.userWorkDidEnd()
precondition(!store.isPaused && model.calls.count == 3)
await until("the writer picks up again") { model.calls.count == 4 }
precondition(model.asked[3] == "garlic cloves", "the opened ingredient goes first after the pause")
model.finish(3, "Garlic flavours the glaze.")
await until("the stopped ingredient again") { model.calls.count == 5 }
precondition(store.state(of: "rice", in: bowl) == .done("The rice carries the glaze.\nSwap: quinoa, which was offered."))
precondition(model.asked[4] == "soy sauce" && model.drains == 0)
model.finish(4, "Soy sauce salts the glaze.")
await until("last request") { model.calls.count == 6 }
model.finish(5, "The oil sears the chicken.")
await until("the queue drains") { model.drains == 1 }
precondition(first.ingredients.allSatisfy { ingredient in
    if case .done = store.state(of: ingredient.name, in: bowl) { return true } else { return false }
})
precondition(model.running == 0 && saved(bowl)?.texts.count == 5)

// settling the same text again keeps every text, and a relaunch reads them from disk without the model
store.recipeDidSettle(first)
await settle()
precondition(model.calls.count == 6 && model.drains == 1)
let relaunchedModel = StubModel()
let relaunched = makeStore(relaunchedModel, folder)
precondition(relaunched.state(of: "garlic", in: bowl) == .none)
relaunched.recipeDidSettle(first)
precondition(relaunched.state(of: "garlic", in: bowl) == .done("Garlic flavours the glaze."))
await settle()
precondition(relaunchedModel.calls.isEmpty)

// a changed recipe text drops every text, on disk too, stops the request in flight and writes them all again
let edited = subject(bowl, markdown(lastStep: "Serve the chicken over the rice with lime."))
store.recipeDidSettle(edited)
precondition(store.state(of: "garlic", in: bowl) == .waiting && saved(bowl) == nil)
await until("rewrite starts") { model.calls.count == 7 }
precondition(model.calls[6].request.userPrompt.contains("with lime"))
let editedAgain = subject(bowl, markdown(lastStep: "Serve the chicken over the rice with lime and chilli."))
store.recipeDidSettle(editedAgain)
precondition(store.state(of: "chicken", in: bowl) == .waiting)
await until("the stale request is cancelled") { model.cancelled.contains(6) }
model.finish(6, "A text about the older recipe.")
await until("rewrite restarts") { model.calls.count == 8 }
precondition(model.calls[7].request.userPrompt.contains("and chilli") && model.asked[7] == "boneless chicken thighs")
precondition(store.state(of: "chicken", in: bowl) == .writing("") && saved(bowl) == nil)

// a second recipe that settles goes ahead of the first one's remaining texts
let soup = UUID()
let second = subject(soup, markdown(title: "Garlic Chicken Soup"))
store.recipeDidSettle(second)
model.finish(7, "The chicken is the main protein.")
await until("the newer recipe's text") { model.calls.count == 9 }
precondition(model.calls[8].request.userPrompt.contains("Soup") && saved(bowl)?.fingerprint == editedAgain.fingerprint)

// a failed request is tried once more at the back of its recipe, and an ingredient that fails twice is left with nothing
model.fail(8)
await until("next after a failure") { model.calls.count == 10 }
precondition(model.asked[9] == "jasmine rice" && store.state(of: "chicken", in: soup) == .waiting)
model.finish(9, "   ")
await until("next after an empty reply") { model.calls.count == 11 }
for index in 10..<13 {
    await until("soup request \(index)") { model.calls.count == index + 1 }
    model.finish(index, "Text \(index).")
}
await until("the failed ingredient again") { model.calls.count == 14 }
precondition(model.asked[13] == "boneless chicken thighs")
model.fail(13)
await until("the empty one again") { model.calls.count == 15 }
precondition(model.asked[14] == "jasmine rice" && store.state(of: "chicken", in: soup) == .none)
model.finish(14, "The rice thickens the soup.")
await until("back to the first recipe") { model.calls.count == 16 }
precondition(!model.calls[15].request.userPrompt.contains("Soup") && saved(soup)?.texts.count == 4)

// forgetting a recipe stops its request and removes its file, and pruning does the same for recipes that left the library
store.forget(bowl)
precondition(store.state(of: "garlic", in: bowl) == .none && saved(bowl) == nil)
await until("the forgotten recipe's request is cancelled") { model.cancelled.contains(15) }
store.prune(keeping: [])
precondition(store.state(of: "garlic", in: soup) == .none && saved(soup) == nil)
await settle()
precondition(model.calls.count == 16 && model.running == 0)

// with no model ready nothing is asked and nothing shows as queued, and the next settle starts the writer
let offline = StubModel()
offline.isReady = false
let waiting = makeStore(offline, folder)
waiting.recipeDidSettle(first)
precondition(waiting.state(of: "garlic", in: bowl) == .waiting)
await until("the queue empties without a model") { waiting.state(of: "garlic", in: bowl) == .none }
precondition(offline.calls.isEmpty && saved(bowl) == nil)
offline.isReady = true
waiting.recipeDidSettle(first)
await until("the writer starts once the model is ready") { offline.calls.count == 1 }

// default idle grace window is 15 seconds, holds automatic writes, resets on user activity, and lets modal clicks start at once
let defaultStore = IngredientContextStore(archive: IngredientContextArchive(directory: folder), backend: StubModel().backend)
precondition(defaultStore.idleGraceDelay == .seconds(15))

let graceModel = StubModel()
let graceStore = makeStore(graceModel, root.appendingPathComponent("grace-1"), idleGraceDelay: .milliseconds(320))
graceStore.recipeDidSettle(first)
try? await Task.sleep(for: .milliseconds(160))
precondition(graceModel.calls.isEmpty, "automatic background writes wait for the idle grace window")
graceStore.userWorkDidBegin()
graceStore.userWorkDidEnd()
try? await Task.sleep(for: .milliseconds(200))
precondition(graceModel.calls.isEmpty, "new user inference activity resets the idle grace timer")
await until("background write starts once the reset grace window expires") { graceModel.calls.count == 1 }
precondition(graceModel.asked == ["boneless chicken thighs"])

let clickModel = StubModel()
let clickStore = makeStore(clickModel, root.appendingPathComponent("grace-2"), idleGraceDelay: .seconds(5))
clickStore.recipeDidSettle(first)
try? await Task.sleep(for: .milliseconds(80))
precondition(clickModel.calls.isEmpty)
clickStore.prioritise("garlic", in: bowl)
await until("prioritised modal ingredient starts right away during the grace window") { clickModel.calls.count == 1 }
precondition(clickModel.asked == ["garlic cloves"])
clickModel.finish(0, "Garlic flavours the glaze.")
try? await Task.sleep(for: .milliseconds(160))
precondition(clickModel.calls.count == 1, "non-prioritised ingredients still wait for the grace window after the modal text finishes")

// on battery only what someone asks for is written, and the rest starts on a charger
let batteryModel = StubModel()
batteryModel.isOnBattery = true
let batteryStore = makeStore(batteryModel, root.appendingPathComponent("battery"))
batteryStore.recipeDidSettle(first)
batteryStore.enqueue(IdleModelWork(id: "later", isBackground: true, run: { write in _ = try await write(IdleModelRequest(systemPrompt: "", userPrompt: "Ingredient: later", maxCompletionTokens: 8, temperature: 0)) { _ in } }))
await settle()
precondition(batteryModel.calls.isEmpty, "background writing started on battery")
batteryStore.prioritise("garlic", in: bowl)
await until("an opened ingredient is written on battery") { batteryModel.calls.count == 1 }
precondition(batteryModel.asked == ["garlic cloves"])
batteryModel.finish(0, "Garlic flavours the glaze.")
await settle()
precondition(batteryModel.calls.count == 1 && batteryModel.drains == 1, "the rest was written on battery")
batteryStore.enqueue(IdleModelWork(id: "now", run: { write in _ = try await write(IdleModelRequest(systemPrompt: "", userPrompt: "Ingredient: now", maxCompletionTokens: 8, temperature: 0)) { _ in } }))
await until("asked for work is written on battery") { batteryModel.calls.count == 2 }
precondition(batteryModel.asked.last == "now")
batteryModel.finish(1, "done")
await settle()
precondition(batteryModel.calls.count == 2)
batteryModel.isOnBattery = false
batteryStore.powerDidChange()
await until("the charger starts the rest") { batteryModel.calls.count == 3 }
precondition(batteryModel.asked.last == "boneless chicken thighs", batteryModel.asked.last!)

let written = (try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? []
precondition(written.allSatisfy { !$0.hasSuffix(".md") }, "the texts never go into a markdown file")
print("ingredient context:", model.calls.count, "requests,", model.cancelled.count, "stopped, catalog swaps, grace window, queue order, priority, pre-emption, rewrite, retry, disk and offline pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientContextArchive.swift Services/IngredientContextStore.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

#!/bin/sh
# checks that a recipe or an edit waits for the warm-up that is reading its prompt, with a made-up helper and replies
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

cat > "$out/main.swift" <<'SWIFT'
import Foundation

enum MLXAvailability: Sendable, Equatable {
    case ready
    case modelNotDownloaded(missingModel: String)
}

nonisolated enum TurboFieldfareError: LocalizedError, Sendable {
    case unsupportedHardware
    case helperBinaryMissing
    case modelNotInstalled
    case serverStartFailed(String)
    case httpError(statusCode: Int, message: String)
    case invalidRecipePayload
    case invalidRecipeEditPayload
}

actor MLXModelCache {
    static let shared = MLXModelCache()
    func unload() {}
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ text: String) async throws -> String { text }
}

nonisolated enum TurboFieldfareModelStore {
    static let modelIdentifier = "gemma-4-26b-a4b-gturbo"
    static let serverModelID = "gemma-4-26b-a4b-gturbo"
    static let isHardwareSupported = true
    static let recommendedMaxContext = 8192
    static let modelDirectoryURL = URL(fileURLWithPath: "/tmp/claudia-cooks-fake-model")
    static let pidFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("claudia-warm-ups-\(getpid()).pid")
    static func isInstalled(at url: URL = modelDirectoryURL) -> Bool { true }
}

struct Sent: Sendable {
    let messages: [[String: String]]
    let isWarmUp: Bool
    var isFinished = false
    var isStopped = false
    var text: String { messages.map { $0["content"] ?? "" }.joined(separator: "\n") }
}

let reply = """
T: Chicken Bowl
S: A quick bowl.
I:
1. 1 lb | chicken | diced
2. 1 cup | rice
P:
1. Cook the rice until tender.
2. Brown the chicken and serve it over the rice.
N: 4 servings
"""

// answers every request the backend sends, a warm-up after a set wait
nonisolated final class FakeServer: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var sent: [Sent] = []
    nonisolated(unsafe) static var warmUpDelay = 0.6
    nonisolated(unsafe) static var editReply = "set T: Spicy Chicken Bowl\n"
    nonisolated(unsafe) static var leftoverReply = "keep"
    private var index: Int?

    static var requests: [Sent] { lock.withLock { sent } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "127.0.0.1" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard request.url!.path.hasSuffix("completions") else { return answer("ok") }
        let body = try! JSONSerialization.jsonObject(with: Self.body(of: request)) as! [String: Any]
        let messages = body["messages"] as! [[String: String]]
        let isWarmUp = body["max_completion_tokens"] as! Int == 1
        let isEdit = messages.last!["content"]!.contains("Edit request:")
        let text = isWarmUp ? "x" : isEdit ? Self.lock.withLock { Self.editReply } : messages.last!["content"]!.contains("still name it:") ? Self.lock.withLock { Self.leftoverReply } : reply
        let position = Self.lock.withLock {
            Self.sent.append(Sent(messages: messages, isWarmUp: isWarmUp))
            return Self.sent.count - 1
        }
        index = position
        DispatchQueue.global().asyncAfter(deadline: .now() + (isWarmUp ? Self.warmUpDelay : 0.05)) { [self] in
            guard !Self.lock.withLock({ Self.sent[position].isStopped }) else { return }
            Self.lock.withLock { Self.sent[position].isFinished = true }
            let chunk = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": text], "finish_reason": "stop"]]])
            answer("data: \(String(decoding: chunk, as: UTF8.self))\n\ndata: [DONE]\n\n")
        }
    }

    override func stopLoading() {
        guard let index else { return }
        Self.lock.withLock { if !Self.sent[index].isFinished { Self.sent[index].isStopped = true } }
    }

    private func answer(_ text: String) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        let stream = request.httpBodyStream!
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return data
    }
}
URLProtocol.registerClass(FakeServer.self)

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}

func warmUps(_ count: Int, _ what: String) async {
    await until(what) { FakeServer.requests.filter(\.isWarmUp).count == count }
}

func select(_ foods: [String]) -> RecipeSelections {
    var selections = RecipeSelections()
    for food in foods { selections.toggle(food, in: .protein) }
    return selections
}

// on its charger, whatever the Mac running this test is on
TurboFieldfareBackend.readsUnasked = { true }
let controller = TurboFieldfareServerController()
let backend = TurboFieldfareBackend(serverController: controller)
let chicken = select(["Chicken"]), beef = select(["Beef"])

// the same ingredients: the recipe waits, and the server never loses what it read
backend.prewarmGenerationPrefix(for: .bowls, selections: chicken)
await warmUps(1, "the ingredients were read early")
backend.prewarmGenerationPrefix(for: .bowls, selections: chicken)
let recipe = try await backend.generateRecipe(framework: .bowls, selections: chicken, onPartialResponse: nil)
precondition(recipe.title == "Chicken Bowl")
precondition(FakeServer.requests.count == 2, "asking again for a prompt being read sent \(FakeServer.requests.count) requests")
precondition(FakeServer.requests[0].isFinished && !FakeServer.requests[0].isStopped, "the recipe stopped its own warm-up")

// the edit prompt is read once the recipe is there, and an edit waits for it
await warmUps(2, "the edit prompt was read early")
let warmEdit = FakeServer.requests[2]
precondition(warmEdit.text.contains("T: Chicken Bowl") && warmEdit.text.hasSuffix("Edit request: "))
backend.prewarmGenerationPrefix(for: .bowls, selections: chicken)
let patch = try await backend.editRecipe(recipe, framework: .bowls, editPrompt: "make it spicy")
precondition(patch.recipe.title == "Spicy Chicken Bowl")
precondition(FakeServer.requests.count == 4 && FakeServer.requests[2].isFinished, "the edit stopped its own warm-up")
precondition(FakeServer.requests[3].text == warmEdit.text + "make it spicy", "the early prompt isn't the start of the edit")

// a page that words the recipe a little differently still counts as the same one
_ = try await backend.generateRecipe(framework: .bowls, selections: chicken, onPartialResponse: nil)
await warmUps(3, "the second edit prompt was read early")
var reworded = recipe
reworded.steps[1] = "Brown the chicken, then serve it over the rice."
_ = try await backend.editRecipe(reworded, framework: .bowls, editPrompt: "make it spicy")
precondition(!FakeServer.requests.contains(where: \.isStopped), "a small difference stopped the warm-up")

// an edit that leaves a food behind is asked about it once, in the same conversation, and the next edit goes on from there
backend.invalidateContinuation()
FakeServer.editReply = "set T: Tofu Bowl\nreplace I1: 1 lb | tofu | diced\n"
for (answer, step) in [
    ("replace P2: Brown the tofu and serve it over the rice.\nreplace P1: Burn the rice.", "Brown the tofu and serve it over the rice."),
    ("keep", "Brown the chicken and serve it over the rice."), ("replace P2: Brown the chicken well and serve it.", "Brown the chicken well and serve it.")
] {
    backend.invalidateContinuation()
    FakeServer.leftoverReply = answer
    let sent = FakeServer.requests.count
    let swapped = try await backend.editRecipe(recipe, framework: .bowls, editPrompt: "tofu instead of chicken")
    let requests = FakeServer.requests[sent...].filter { !$0.isWarmUp }
    precondition(requests.count == 2 && requests[1].messages.count == requests[0].messages.count + 2, "the leftovers took \(requests.count) requests")
    precondition(requests[1].messages.last!["content"]!.contains("P2: Brown the chicken and serve it over the rice."))
    precondition(swapped.recipe.steps == [recipe.steps[0], step] && swapped.recipe.title == "Tofu Bowl", "\(swapped.recipe.steps)")
    _ = try await backend.editRecipe(swapped.recipe, framework: .bowls, editPrompt: "make it spicy")
    precondition(FakeServer.requests.last { $0.messages.last!["content"]!.contains("make it spicy") }!.messages.count == requests[1].messages.count + 2, "the next edit started over")
}
FakeServer.editReply = "set T: Spicy Chicken Bowl\n"

// other ingredients: nothing to wait for
backend.invalidateContinuation()
backend.prewarmGenerationPrefix(for: .soups, selections: chicken)
await warmUps(4, "the soup was read early")
FakeServer.warmUpDelay = 30
backend.prewarmGenerationPrefix(for: .soups, selections: beef)
await warmUps(5, "the new ingredients were read early")
_ = try await backend.generateRecipe(framework: .soups, selections: chicken, onPartialResponse: nil)
precondition(FakeServer.requests.last { $0.isWarmUp }?.isStopped == true, "the recipe waited for other ingredients")

// stopping while it waits gives up at once
await warmUps(6, "the soup's edit prompt was read early")
let edit = Task { try await backend.editRecipe(recipe, framework: .soups, editPrompt: "less salt") }
try await Task.sleep(for: .milliseconds(200))
let count = FakeServer.requests.count
edit.cancel()
let stopped = ContinuousClock.now
do {
    _ = try await edit.value
    preconditionFailure("a stopped edit finished")
} catch is CancellationError {}
precondition(ContinuousClock.now - stopped < .seconds(2), "stopping waited for the warm-up")
precondition(FakeServer.requests.count == count, "a stopped edit was sent anyway")

// background text takes the server, and the open recipe's edit prompt goes back afterwards
let soup = try await backend.generateRecipe(framework: .soups, selections: chicken, onPartialResponse: nil)
_ = try await backend.writeIdleText(
    IdleModelRequest(systemPrompt: "Notes.", userPrompt: "chicken", maxCompletionTokens: 32, temperature: 0.2), onPartialText: nil
)
let before = FakeServer.requests.count
backend.restoreWarmPrefix()
await until("the edit prompt went back") { FakeServer.requests.count == before + 1 }
precondition(FakeServer.requests.last!.text.hasSuffix("Edit request: ") && FakeServer.requests.last!.text.contains("T: \(soup.title)"))

// on a phone a prompt being read finishes first, since the next one starts with the same words
backend.cancelPendingPrewarm()
TurboFieldfareBackend.letsReadsFinish = true
FakeServer.warmUpDelay = 1.5
let phoneStart = FakeServer.requests.count
backend.prewarmGenerationPrefix(for: .braises, selections: chicken)
await until("the braise was read early") { FakeServer.requests.count == phoneStart + 1 }
backend.prewarmGenerationPrefix(for: .braises, selections: beef)
try await Task.sleep(for: .milliseconds(700))
precondition(FakeServer.requests.count == phoneStart + 1, "the second prompt didn't wait for the first")
await until("the second braise was read") { FakeServer.requests.count == phoneStart + 2 }
_ = try await backend.generateRecipe(framework: .braises, selections: select(["Pork"]), onPartialResponse: nil)
precondition(FakeServer.requests[phoneStart...].prefix(3).allSatisfy { $0.isFinished && !$0.isStopped }, "a phone dropped a prompt it had read")
precondition(!FakeServer.requests[phoneStart + 2].isWarmUp, "the recipe didn't follow the prompt being read")

// on battery nothing is read until someone taps the prompt field
backend.cancelPendingPrewarm()
backend.invalidateContinuation()
TurboFieldfareBackend.readsUnasked = { false }
FakeServer.warmUpDelay = 0.1
var sent = FakeServer.requests.count
func expect(_ more: Int, _ what: String) async {
    await until(what) { FakeServer.requests.count >= sent + more }
    try? await Task.sleep(for: .milliseconds(800))
    precondition(FakeServer.requests.count == sent + more, "\(what): \(FakeServer.requests.count - sent) requests")
    sent += more
}
backend.prewarmGenerationPrefix(for: .bowls, selections: chicken)
await expect(0, "a page that was only opened is not read")
backend.isPromptActive = true
backend.prewarmGenerationPrefix(for: .bowls, selections: chicken)
await expect(1, "tapping the field reads the prompt")
backend.isPromptActive = false
let quiet = try await backend.generateRecipe(framework: .bowls, selections: chicken, onPartialResponse: nil)
await expect(1, "nothing is read after the recipe")
backend.restoreWarmPrefix()
await expect(0, "nothing goes back after background writing")

// the edit prompt is read on the first tap, and not again until the recipe changes
backend.isPromptActive = true
backend.prewarmEditPrompt(for: quiet, framework: .bowls, selections: chicken)
await expect(1, "tapping the field reads the edit prompt")
precondition(FakeServer.requests.last!.text.hasSuffix("Edit request: "))
backend.prewarmEditPrompt(for: quiet, framework: .bowls, selections: chicken)
await expect(0, "a second tap reads nothing")
let changed = try await backend.editRecipe(quiet, framework: .bowls, editPrompt: "make it spicy")
precondition(FakeServer.requests.last!.text.hasSuffix("make it spicy"))
await expect(1, "the edit is sent")
backend.prewarmEditPrompt(for: changed.recipe, framework: .bowls, selections: chicken)
await expect(0, "the next edit goes on from the last one")
var saved = quiet
saved.title = "Saved Bowl"
saved.steps = ["Roast the squash until it is soft.", "Stir in the barley and serve it warm."]
saved.ingredientEntries = [GeneratedIngredient.fromIngredientLine("2 cups barley"), .fromIngredientLine("1 squash")]
saved.syncIngredientsFromEntries()
backend.prewarmEditPrompt(for: saved, framework: .bowls, selections: chicken)
await expect(1, "another recipe's edit prompt is read")
precondition(FakeServer.requests.last!.text.contains("T: Saved Bowl"))

backend.cancelPendingPrewarm()
await controller.stop()
print("Warm-up checks passed")
exit(0)
SWIFT

# the helper only has to stay alive, since the replies come from the test
printf '#!/bin/sh\nexec sleep 120\n' > "$out/TurboFieldfareServer"
chmod +x "$out/TurboFieldfareServer"

cd "$root/claudia-cooks"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift \
    Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift \
    Utilities/RecipeWordDiff.swift \
    Services/CookingMeasurementPreferenceStore.swift \
    Services/MacroCalculationsPreferenceStore.swift \
    Services/RecipeGenerationLanguagePreferenceStore.swift \
    Services/RecipePreferenceCache.swift \
    Services/RecipeMarkdownRenderer.swift \
    Services/Inference/RecipeInferenceBackend.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/TurboFieldfare/FastReadingPreferenceStore.swift \
    Services/TurboFieldfare/TurboFieldfareServerController.swift \
    Services/TurboFieldfare/TurboFieldfareBackend.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

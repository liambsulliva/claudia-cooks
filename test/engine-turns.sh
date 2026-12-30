#!/bin/sh
# checks that the engine takes one request at a time and drops a stopped prompt, with a made-up model
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
kit="$root/Packages/TurboFieldfareKit/Sources"
session="$kit/TurboFieldfareServer/Core/ServerInference.swift"

# the real queue, and the session's own generate with everything it keeps between requests
{
    printf 'import Foundation\nimport Synchronization\n'
    awk '/^public actor ServerCoordinator/,/^}/' "$session"
    awk '/^public struct ServerPreparedRequest/,/^}/' "$session" | sed 's/fileprivate //'
    echo 'actor ServerModelSession {'
    awk '/^    private var promptCache = /,/^    public nonisolated let visionCapability/' "$session" | sed '$d'
    awk '/^    public func generate\($/ { getline next_line; if (next_line ~ /ServerPreparedRequest/) { print; print next_line; on = 1; next } }
         /^    private func renderPrompt/ { on = 0 }
         on' "$session"
    echo '}'
} > "$out/session.swift"

# the start of the loop that reads a prompt layer by layer, up to its first step
{
    echo 'func readLayers(cfg: Layers, model: Layers) throws {'
    awk '/^        for L in 0\.\.<cfg\.numLayers \{/ { kept = "" }
         { kept = kept $0 "\n" }
         /^            model\.beginOpeningRoutedExpertStreamer\(layer: L\)/ { printf "%s", kept; exit }' \
        "$kit/TurboFieldfare/Runtime/Inference/RealForwardRunner.swift"
    echo '        }'
    echo '}'
} > "$out/layers.swift"

cat > "$out/stand-ins.swift" <<'SWIFT'
import Foundation

enum ServerRequestError: Error { case queueFull, invalid(message: String, param: String, code: String) }
struct GenerationConfig: Sendable { var maxNewTokens = 8, stopStrings: [String] = [] }
struct ParsedToolCall: Sendable {}
struct Tool: Sendable { let name: String }
public struct ValidatedChatRequest: Sendable {
    let name: Int32
    var fails = false
    var tools: [Tool] = [], multimodalMessages: [String]?, generationConfig = GenerationConfig(), maximumCompletionTokens = 8
}
enum ServerInferenceEvent: Sendable { case content(String), toolCall(ParsedToolCall) }
struct OpenAIUsage: Sendable { let promptTokens, completionTokens, totalTokens, cachedTokens: Int }
struct ServerCompletion: Sendable {
    let content: String, toolCalls: [ParsedToolCall], finishReason: String, usage: OpenAIUsage, prefillSeconds, decodeSeconds: Double
}

enum ServerPromptCacheMode { case singlePrefix }
enum CacheMissReason { case none, continuationBridgeUnavailable }
enum ServerPromptCacheMatch { case hit([Int32], Int), renderThenResume(Int), miss(CacheMissReason); static let miss = Self.miss(.none) }
protocol ContinuableLogitProducer { func canRewind(to position: Int) -> Bool }
struct ServerPromptCache {
    var inputMessageCount: Int?, kvBackedTokenIDs: [Int32]?
    mutating func invalidate() {}
    func match(domain: Int, request: ValidatedChatRequest, renderedPromptIDs: [Int32]?, tokenizer: Tokenizer, canRewind: (Int) -> Bool) -> ServerPromptCacheMatch { .miss }
    func publish(domain: Int, request: ValidatedChatRequest, content: String, calls: [ParsedToolCall], result: Written, stopStringFiltered: Bool) {}
}
enum ServerLog {
    static func promptCacheMiss(reason: CacheMissReason) {}
    static func promptCachePublication(_ result: Void) {}
}
struct Tokenizer: Sendable { let toolCallStartID: Int32 = 0, toolCallEndID: Int32 = 0, toolResponseID: Int32 = 0, toolResponseEndID: Int32 = 0 }
enum StructuredAssistantEvent { case content(String), toolCall(ParsedToolCall) }
struct StructuredAssistantDecoder {
    init(tokenizer: Tokenizer, allowedTools: Set<String>) {}
    func consume(tokenID: Int32, delta: String) throws -> [StructuredAssistantEvent] { [] }
    func consumeTail(_ text: String) throws -> [StructuredAssistantEvent] { [] }
    func finish() throws {}
}
struct StreamingStopMatcher {
    let isStopped = false
    init(stops: [String]) {}
    func push(_ text: String) -> String { text }
    func finish() -> String { "" }
}
enum StructuredOutputFailureKind { case decoderConsume, decoderFinish, orphanToolResponse }
enum StructuredOutputFailureCause { case none; static func classify(_ error: Error) -> Self { .none } }
struct StructuredOutputFailureDiagnostics {
    init(renderedPromptIDs: [Int32], effectivePromptIDs: [Int32], result: Written, maxCompletionTokens: Int, decodedCalls: Int, visibleBytes: Int,
         stopStringMatched: Bool, toolStartID: Int32, toolEndID: Int32, toolResponseID: Int32, toolResponseEndID: Int32) {}
}
struct StructuredOutputFailure: Error {
    init(kind: StructuredOutputFailureKind, cause: StructuredOutputFailureCause, diagnostics: StructuredOutputFailureDiagnostics) {}
}
struct MultimodalPrefillInput: Sendable { let effectiveTokenIDs: [Int32] }

enum RawCompletionStart { case reset, resume(cachedPromptTokens: Int) }
enum StopReason { case endOfTurn, maxTokens, toolCalls }
enum Progress { case prefill, token(Int, Int32, String), tail(String) }
struct Written { let reason = StopReason.endOfTurn, prefillTokens = 8, newTokens = 1, cachedPromptTokens = 0, prefillSeconds = 0.0, decodeSeconds = 0.0 }
struct BrokenPrompt: Error {}

//* one KV cache for every request, like the real runner
final class Runner: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [Int32] = []
    private var started: [Int32] = []
    var requests: [Int32] { lock.withLock { started } }
    func begin(_ name: Int32) { lock.withLock { rows = []; started.append(name) } }
    func write(_ row: Int32) { lock.withLock { rows.append(row) } }
    func reset() { lock.withLock { rows = [] } }
    var text: String { lock.withLock { rows.map(String.init).joined() } }
}

func runRawCompletion(
    producer: Runner, tokenizer: Tokenizer, promptIds: [Int32], multimodalInput: MultimodalPrefillInput?, config: GenerationConfig, context: Int, scratch: Int,
    prefillConfig: Int, start: RawCompletionStart, shouldStop: () -> Bool, onProgress: (Progress) -> Void
) async throws -> Written {
    producer.begin(promptIds[0])
    for id in promptIds {
        try await Task.sleep(for: .milliseconds(20))
        if id < 0 { throw BrokenPrompt() }
        producer.write(id)
    }
    onProgress(.token(0, 1, producer.text))
    return Written()
}

extension ServerModelSession {
    nonisolated var runner: Runner { sharedRunner }
    var tokenizer: Tokenizer { Tokenizer() }
    var context: Int { 0 }
    var scratch: Int { 0 }
    var prefillConfig: Int { 0 }
    var maxContext: Int { 4096 }
    var promptCacheMode: ServerPromptCacheMode { .singlePrefix }
    var promptCacheDomain: Int { 0 }
    var visionRuntime: Int? { nil }
    func usesToolTemplate(_ request: ValidatedChatRequest) -> Bool { false }
    func renderPrompt(_ request: ValidatedChatRequest) throws -> [Int32] { Array(repeating: request.name, count: 8) + (request.fails ? [-1] : []) }
    func renderMultimodal(_ request: ValidatedChatRequest) async throws -> MultimodalPrefillInput { throw BrokenPrompt() }
    func multimodalContinuation(request: ValidatedChatRequest, cachedMessageCount: Int) async throws -> MultimodalPrefillInput { throw BrokenPrompt() }
}

final class Layers: @unchecked Sendable {
    let numLayers = 30
    private(set) var opened = 0
    func beginOpeningRoutedExpertStreamer(layer: Int) {
        opened += 1
        usleep(10_000)
    }
}
SWIFT

cat > "$out/main.swift" <<'SWIFT'
import Foundation

let sharedRunner = Runner()
let session = ServerModelSession()

func ask(_ name: Int32, fails: Bool = false) -> Task<String, Error> {
    Task.detached { try await session.generate(ServerPreparedRequest(request: ValidatedChatRequest(name: name, fails: fails))) { _ in }.content }
}
func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
func expectStopped(_ task: Task<String, Error>, _ what: String) async {
    do {
        _ = try await task.value
        preconditionFailure(what)
    } catch { precondition(error is CancellationError, "\(what): \(error)") }
}

// two requests at once: the second waits, and each gets its own text
let first = ask(1)
await pause(50)
let second = ask(2)
let texts = (try await first.value, try await second.value)
precondition(texts == ("11111111", "22222222"), "two requests wrote into each other: \(texts)")

// a recipe sent right behind a stopped warm-up
let warmUp = ask(3)
await pause(50)
warmUp.cancel()
let recipe = ask(4)
await expectStopped(warmUp, "a stopped warm-up finished")
let recipeText = try await recipe.value
precondition(recipeText == "44444444", "the warm-up wrote into the recipe: \(recipeText)")

// a request stopped while it waits gives up at once, and the one behind it still gets its turn
let long = ask(5)
await pause(30)
let stopped = ask(6)
await pause(20)
let last = ask(7)
await pause(20)
stopped.cancel()
await expectStopped(stopped, "a stopped request got its turn")
precondition(sharedRunner.requests.last == 5, "the stopped request held on until its turn")
let rest = (try await long.value, try await last.value)
precondition(rest == ("55555555", "77777777"), "\(rest)")
precondition(!sharedRunner.requests.contains(6))

// a request that fails passes its turn on
let failing = ask(8, fails: true)
await pause(30)
let next = ask(9)
let failure = await failing.result
precondition((try? failure.get()) == nil)
let nextText = try await next.value
precondition(nextText == "99999999", "\(nextText)")

// a stopped prompt ends with the layer it is on, since the next request waits for it
let layers = Layers()
let reading = Task.detached { try readLayers(cfg: layers, model: layers) }
await pause(50)
reading.cancel()
_ = await reading.result
precondition(layers.opened > 0 && layers.opened < layers.numLayers, "a stopped prompt read \(layers.opened) of \(layers.numLayers) layers")
print("Engine turn checks passed")
SWIFT

swiftc -suppress-warnings -swift-version 5 "$out/session.swift" "$out/layers.swift" "$out/stand-ins.swift" "$out/main.swift" -o "$out/test"
"$out/test"

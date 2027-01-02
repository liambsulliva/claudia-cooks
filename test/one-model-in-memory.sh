#!/bin/sh
# checks that Gemma and a custom model are never in memory together, and that a download or a switch leaves a recipe being written alone
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^import HuggingFace/d;/^import MLX/d' Services/MLX/MLXModelCache.swift > "$out/cache.swift"
{
    echo 'import Foundation'
    sed -n '/^final class ModelTurnQueue {/,/^}/p' Services/RecipeGenerationService.swift
    awk '/^actor InferenceActivityTracker/,/^}/' Services/Inference/RecipeInferenceBackend.swift
    echo 'extension MLXClient {'
    awk '/^    func (downloadModel|loadModel)\(/,/^    }/' Services/MLX/MLXClient.swift
    echo '}'
} > "$out/extracted.swift"
cat > "$out/main.swift" <<'SWIFT'
import Foundation

nonisolated enum ToolCallFormat { case json, llama3 }
nonisolated struct ModelConfiguration { var toolCallFormat: ToolCallFormat? = .llama3 }
nonisolated final class ModelContainer: Sendable {
    var configuration: ModelConfiguration { get async { ModelConfiguration() } }
}
nonisolated enum Memory {
    nonisolated(unsafe) static var cacheLimit = Int.max, clears = 0
    static func clearCache() { clears += 1 }
}
nonisolated struct TransformersTokenizerLoader {}
nonisolated struct MLXConfiguration: Sendable {
    static let shared = MLXConfiguration()
    let downloadPatterns: [String] = []
    func repoID(for name: String) throws -> String { name }
}
struct MLXModelOption: Equatable {
    let modelName: String, displayName = "", detail = "", isCustom = true
    var id: String { modelName }
}
enum MLXModelCatalog { static let allOptions = ["gemma", "a/b"].map { MLXModelOption(modelName: $0) } }
enum MLXModelPreferenceStore {
    static var preferredModelName: String?
    static func normalizedModelName(_ name: String?) -> String? { name }
    static func addCustomModelName(_ name: String) {}
    static func removeCustomModelName(_ name: String) {}
}
nonisolated enum TurboFieldfareModelStore {
    static let modelIdentifier = "gemma", allowsCellularDownloads = true
    static func isTurboFieldfareModel(_ name: String) -> Bool { name == modelIdentifier }
    static func isInstalled() -> Bool { true }
    static func hasResumableDownload() -> Bool { false }
    static func installModel(progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)?) async throws {}
    static func removeModel() throws -> Bool { true }
}
final class TurboFieldfareBackend {
    static let shared = TurboFieldfareBackend()
    func invalidateContinuation() {}
}
struct MLXClient {
    let configuration = MLXConfiguration.shared, modelCache = MLXModelCache.shared
    var activeModel: String { MLXModelPreferenceStore.preferredModelName ?? "gemma" }
    func downloadedModels(in names: [String]) async -> Set<String> { [] }
    func removeDownloadedModel(_ name: String) async throws -> Bool { true }
}

nonisolated struct Missing: Error {}
//* what the made-up models are doing
actor Kitchen {
    static let shared = Kitchen()
    private weak var mlx: ModelContainer?
    private(set) var downloads = 0, loads = 0
    private(set) var isInstalled = false
    //* true once both models were in memory at the same moment, however short
    private(set) var sawBoth = false
    //* true once a custom model was loaded while another one was still there
    private(set) var sawTwo = false
    private var isLoadingMLX = false
    var isMLXLoaded: Bool { mlx != nil }
    func downloadBegan() { downloads += 1 }
    func downloadEnded() { isInstalled = true }
    func loadBegan() { if mlx != nil { sawTwo = true }; loads += 1; isLoadingMLX = true }
    func loadEnded(_ container: ModelContainer) { isLoadingMLX = false; mlx = container }
    func look(isGemmaLoaded: Bool) { if isGemmaLoaded, mlx != nil || isLoadingMLX { sawBoth = true } }
    func startAgain() { isInstalled = false; sawBoth = false }
}
nonisolated struct HubClient: Sendable {
    static let `default` = HubClient()
    init(session: URLSession = .shared) {}
    func downloadSnapshot(of: String, revision: String, matching: [String], progressHandler: @escaping @MainActor (Progress) -> Void) async throws -> URL {
        await Kitchen.shared.downloadBegan()
        try await Task.sleep(for: .milliseconds(300))
        await Kitchen.shared.downloadEnded()
        return URL(fileURLWithPath: "/tmp")
    }
    func downloadSnapshot(of: String, revision: String, matching: [String], localFilesOnly: Bool, maxConcurrentDownloads: Int) async throws -> URL {
        guard await Kitchen.shared.isInstalled else { throw Missing() }
        return URL(fileURLWithPath: "/tmp")
    }
}
nonisolated final class LLMModelFactory: Sendable {
    static let shared = LLMModelFactory()
    func loadContainer(from: URL, using: TransformersTokenizerLoader) async throws -> ModelContainer {
        await Kitchen.shared.loadBegan()
        await Kitchen.shared.look(isGemmaLoaded: TurboFieldfareServerController.shared.isLoaded)
        try? await Task.sleep(for: .milliseconds(300))
        let container = ModelContainer()
        await Kitchen.shared.loadEnded(container)
        await Kitchen.shared.look(isGemmaLoaded: TurboFieldfareServerController.shared.isLoaded)
        return container
    }
}
//* loads and lets go in the same order as both apps' controllers
actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()
    private(set) var isLoaded = false, wasInterrupted = false
    private var isWriting = false
    //* holds a stop and the next start alike, like a session that is still leaving memory on the phone
    private var leaving: Gate?
    private var goesOnLast = Caller.none
    private(set) var waitingStops = 0
    enum Caller { case none, stop, start }
    func leave(through gate: Gate?, last: Caller) { leaving = gate; goesOnLast = last; waitingStops = 0 }
    private func waitToLeave(_ caller: Caller) async {
        guard let leaving else { return }
        if caller == .stop { waitingStops += 1 }
        while await !leaving.isOpen { try? await Task.sleep(for: .milliseconds(5)) }
        if caller == goesOnLast { try? await Task.sleep(for: .milliseconds(100)) }
    }
    func ensureRunning() async {
        if isLoaded { return }
        await waitToLeave(.start)
        await MLXModelCache.shared.unload()
        isLoaded = true
        await Kitchen.shared.look(isGemmaLoaded: true)
    }
    func stop() async {
        if isWriting { wasInterrupted = true }
        isLoaded = false
        await waitToLeave(.stop)
    }
    func write(until gate: Gate) async {
        await ensureRunning()
        isWriting = true
        while await !gate.isOpen { try? await Task.sleep(for: .milliseconds(10)) }
        isWriting = false
    }
    func forget() { wasInterrupted = false }
}
actor Gate {
    private(set) var isOpen = false
    func open() { isOpen = true }
}

var failures = 0
func check(_ what: String, _ isRight: Bool) {
    if !isRight { failures += 1 }
    print(isRight ? "ok   \(what)" : "FAIL \(what)")
}
func until(_ what: String, _ condition: () async -> Bool) async {
    for _ in 0..<300 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    check(what, false)
}
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

let gemma = TurboFieldfareServerController.shared, kitchen = Kitchen.shared
let downloads = ModelInstallCoordinator.shared, settings = MLXModelSettingsViewModel.shared
func startAgain() async {
    await wait(50)
    await MLXModelCache.shared.unload()
    await gemma.stop()
    await gemma.forget()
    await kitchen.startAgain()
    MLXModelPreferenceStore.preferredModelName = nil
}
func recipe(until gate: Gate) -> Task<Void, Error> {
    Task { try await ModelTurnQueue.shared.run { await gemma.write(until: gate) } }
}

// a download that starts and ends while Gemma writes
let first = Gate()
let written = recipe(until: first)
await until("the recipe starts") { await gemma.isLoaded }
settings.downloadModel(named: "a/b")
await until("the files arrive") { await kitchen.isInstalled }
await wait(500)
check("a download doesn't stop the recipe being written", await !gemma.wasInterrupted)
check("a download doesn't load its model next to a recipe being written", await !kitchen.sawBoth)
await first.open()
try await written.value
await until("the download ends") { !downloads.isDownloading && settings.selectedModelName == "a/b" }
await wait(50)
let isMLXLoaded = await kitchen.isMLXLoaded, isGemmaGone = await !gemma.isLoaded
check("the downloaded model is picked and loaded once the recipe is done", isMLXLoaded && isGemmaGone && downloads.downloadError == nil)

// a warm-up that loads Gemma while the files arrive
await startAgain()
let earlierDownloads = await kitchen.downloads
settings.downloadModel(named: "a/b")
await until("the download starts") { await kitchen.downloads > earlierDownloads }
await gemma.ensureRunning()
await until("the download ends") { !downloads.isDownloading }
await wait(50)
check("Gemma loaded during a download is let go before the new model loads", await !kitchen.sawBoth)

// Gemma is asked for while the custom model loads
await startAgain()
let earlierLoads = await kitchen.loads
settings.downloadModel(named: "a/b")
await until("the load starts") { await kitchen.loads > earlierLoads }
await gemma.ensureRunning()
await until("the download ends") { !downloads.isDownloading }
await wait(50)
check("Gemma waits for a load it replaces, which keeps nothing", await !kitchen.sawBoth)

// Gemma is asked for again while the custom model still waits for it to leave, and either can go on first
for last in [TurboFieldfareServerController.Caller.stop, .start] {
    await startAgain()
    let gate = Gate()
    await gemma.leave(through: gate, last: last)
    settings.downloadModel(named: "a/b")
    await until("the load waits for Gemma") { await gemma.waitingStops == 1 }
    let again = Task { await gemma.ensureRunning() }
    await wait(50)
    await gate.open()
    await again.value
    await until("the download ends") { !downloads.isDownloading }
    await wait(50)
    let order = last == .stop ? "Gemma goes on first" : "the custom model goes on first"
    check("one model is loaded when \(order)", await !kitchen.sawBoth)
    let isMLXGone = await !kitchen.isMLXLoaded, isGemmaLoaded = await gemma.isLoaded
    check("Gemma is the one that stays when \(order)", isMLXGone && isGemmaLoaded)
    await gemma.leave(through: nil, last: .none)
}

// a request for Gemma that was stopped leaves the load alone
await startAgain()
let moreLoads = await kitchen.loads
settings.downloadModel(named: "a/b")
await until("the load starts") { await kitchen.loads > moreLoads }
let stopped = Task { await wait(20); await MLXModelCache.shared.unload() }
stopped.cancel()
await stopped.value
await until("the download ends") { !downloads.isDownloading }
await wait(50)
check("a stopped request for Gemma leaves the other model loaded", await kitchen.isMLXLoaded)

// one custom model takes the place of another
let clears = Memory.clears
settings.selectModel(named: "c/d")
_ = try await MLXModelCache.shared.container(modelName: "c/d", configuration: .shared)
check("a custom model goes before another one loads", await !kitchen.sawTwo)
check("MLX gives back what it frees", Memory.cacheLimit < 1 << 30 && Memory.clears > clears)
let edits = await MLXModelCache.shared.toolCallFormat
check("an edit can still read the model's tool calls", edits == .llama3)

// another model is picked while Gemma writes
await startAgain()
let second = Gate()
let writing = recipe(until: second)
await until("the recipe starts") { await gemma.isLoaded }
settings.selectModel(named: "a/b")
await wait(200)
check("picking a model doesn't stop the recipe being written", await !gemma.wasInterrupted)
await second.open()
try await writing.value
await until("Gemma is let go after the recipe") { await !gemma.isLoaded }
exit(failures == 0 ? 0 : 1)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    "$out/cache.swift" "$out/extracted.swift" Services/ModelInstallCoordinator.swift Services/MLX/MLXModelDownloadProgress.swift \
    ViewModels/MLXModelSettingsViewModel.swift "$out/main.swift" -o "$out/test"
"$out/test"

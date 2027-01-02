#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

mkdir -p "$out/app" "$out/receipt"

cat > "$out/app/main.swift" <<'SWIFT'
import Foundation

extension Notification.Name {
    static let activeModelSelectionDidChange = Notification.Name("activeModelSelectionDidChange")
}

enum MLXModelCatalog {
    struct Option { let displayName: String }
    static func option(for name: String) -> Option { Option(displayName: name) }
}

enum MLXAvailability: Sendable, Equatable {
    case ready
    case modelNotDownloaded(missingModel: String)
}

enum MLXClientError: LocalizedError {
    case invalidModelIdentifier(String)
    case modelNotFound(String)
    case invalidRecipePayload
    case invalidRecipeEditPayload
    case invalidCategoryPayload
}

nonisolated enum TurboFieldfareError: LocalizedError, Sendable {
    case unsupportedHardware
    case insufficientDiskSpace(availableBytes: UInt64, requiredBytes: UInt64)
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

nonisolated enum TurboFieldfareModelStore {
    static let modelIdentifier = "gemma-4-26b-a4b-gturbo"
    static let serverModelID = "gemma-4-26b-a4b-gturbo"
    static let isHardwareSupported = true
    static let recommendedMaxContext = 4096
    static let modelDirectoryURL = URL(fileURLWithPath: "/tmp/claudia-cooks-fake-model")
    static let pidFileURL = URL(fileURLWithPath: "/tmp/claudia-cooks-fake.pid")
    static func isInstalled(at url: URL = modelDirectoryURL) -> Bool { true }
}

final class MLXSetupViewModel {
    var modelAvailability: String?
    var onModelReady: (() -> Void)?
    init(generationService: RecipeGenerationService) {}
    func refreshAvailability() async {}
}

final class RecipeGenerationService: RecipeStreamingEditProviding, RecipeIngredientPrewarmProviding {
    struct EditRequest {
        let recipe: GeneratedRecipe
        let onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
        let finish: CheckedContinuation<RecipeEditPatchResult, Error>
    }

    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var prewarmCalls: [(RecipeFramework, RecipeSelections?)] = []
    var editRequests: [EditRequest] = []
    var isPromptActive = false
    var editPrewarms: [String] = []

    func prewarmEditIfNeeded(of recipe: GeneratedRecipe, framework: RecipeFramework, selections: RecipeSelections) {
        editPrewarms.append(recipe.title)
    }

    static func summarizePreferenceCache(_ text: String) async throws -> String {
        text
    }

    func prewarmIfNeeded(for framework: RecipeFramework) {
        prewarmCalls.append((framework, nil))
    }

    func prewarmIfNeeded(for framework: RecipeFramework, selections: RecipeSelections) {
        prewarmCalls.append((framework, selections))
    }

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        makeRecipe("Chicken Bowl")
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        try await editRecipe(recipe, framework: framework, editPrompt: editPrompt, onPartialPatch: nil)
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult {
        try await withCheckedThrowingContinuation { continuation in
            editRequests.append(EditRequest(recipe: recipe, onPartialPatch: onPartialPatch, finish: continuation))
        }
    }
}

func makeRecipe(_ title: String) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: title,
        summary: "A quick bowl.",
        macros: nil,
        ingredients: [],
        steps: ["Heat the oil.", "Cook the chicken.", "Serve over rice."],
        tips: []
    )
    recipe.applyStructuredIngredientEntries([
        GeneratedIngredient(quantity: "1 lb", name: "chicken"),
        GeneratedIngredient(quantity: "1 cup", name: "rice")
    ])
    return recipe
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
    precondition(condition(), what)
}

// helper launch flags keep 8 GB Macs at safe defaults and turn on larger caches at 16 GB+
let floorArgs = TurboFieldfareServerController.serverArguments(
    modelPath: "/models/gemma4.gturbo",
    port: 18080,
    maxContext: 4096,
    physicalMemoryBytes: 8 * 1024 * 1024 * 1024
)
precondition(floorArgs.contains("--prefill-chunk-tokens") && floorArgs.contains("256"))
precondition(floorArgs.contains("--rdadvise") && floorArgs.contains("bounded"))
precondition(!floorArgs.contains("--expert-cache-slots"))
precondition(!floorArgs.contains("--early-expert-read"))

let expandedArgs = TurboFieldfareServerController.serverArguments(
    modelPath: "/models/gemma4.gturbo",
    port: 18080,
    maxContext: 4096,
    physicalMemoryBytes: 16 * 1024 * 1024 * 1024
)
precondition(expandedArgs.contains("--prefill-chunk-tokens") && expandedArgs.contains("256"))
precondition(expandedArgs.contains("--rdadvise") && expandedArgs.contains("bounded"))
precondition(expandedArgs.contains("--expert-cache-slots") && expandedArgs.contains("32"))
precondition(expandedArgs.contains("--early-expert-read") && expandedArgs.contains("router"))

// fast reading is the same on every Mac, in large chunks with few slots
for gigabytes: UInt64 in [8, 16] {
    let fastArgs = TurboFieldfareServerController.serverArguments(
        modelPath: "/models/gemma4.gturbo",
        port: 18080,
        maxContext: 4096,
        physicalMemoryBytes: gigabytes * 1024 * 1024 * 1024,
        readsFast: true
    )
    for (flag, value) in [("--fast-prefill", "on"), ("--prefill-chunk-tokens", "1024"), ("--expert-cache-slots", "16")] {
        let index = fastArgs.firstIndex(of: flag)!
        precondition(fastArgs[index + 1] == value, flag)
    }
    precondition(!fastArgs.contains("--early-expert-read"))
}

// generation prompt places ingredients and variants before the typed request, and prewarm matches the exact prefix
var selections = RecipeSelections()
selections.toggle("Chicken", in: .protein)
selections.toggle("White Rice", in: .carbs)
selections.customPrompt = "make it spicy and bright"

let emptySelections = RecipeSelections()
precondition(TurboFieldfareBackend.prewarmIngredientPrefix(framework: .bowls, selections: emptySelections, language: .english) == nil)

let prewarmPrefix = TurboFieldfareBackend.prewarmIngredientPrefix(framework: .bowls, selections: selections, language: .english)!
let promptWithRequest = TurboFieldfareBackend.generationUserPrompt(framework: .bowls, selections: selections, language: .english)
precondition(promptWithRequest.hasPrefix(prewarmPrefix))

let ingredientsRange = promptWithRequest.range(of: "Chicken")!
let requestRange = promptWithRequest.range(of: "Request: make it spicy and bright")!
precondition(ingredientsRange.lowerBound < requestRange.lowerBound)

var sameIngredientsOtherRequest = selections
sameIngredientsOtherRequest.customPrompt = "serve chilled with sesame"
let secondPrompt = TurboFieldfareBackend.generationUserPrompt(framework: .bowls, selections: sameIngredientsOtherRequest, language: .english)
precondition(secondPrompt.hasPrefix(prewarmPrefix))

var noRequestSelections = selections
noRequestSelections.customPrompt = ""
let promptWithoutRequest = TurboFieldfareBackend.generationUserPrompt(framework: .bowls, selections: noRequestSelections, language: .english)
precondition(promptWithoutRequest == prewarmPrefix)

// streaming edit line splitter holds back incomplete lines until a newline arrives
let base = makeRecipe("Chicken Bowl")
precondition(TurboFieldfareBackend.completeEditLinesPrefix(from: "set T: Spicy Chick") == nil)
let oneCompleteLine = TurboFieldfareBackend.completeEditLinesPrefix(from: "set T: Spicy Chicken Bowl\nreplace I1: 1 lb | to")!
precondition(oneCompleteLine == "set T: Spicy Chicken Bowl")
let partialPatch1 = TurboFieldfareBackend.partialEditPatch(fromCompleteLines: oneCompleteLine, applyingTo: base)!
precondition(partialPatch1.recipe.title == "Spicy Chicken Bowl")
precondition(partialPatch1.changes.count == 1)

let fenced = "```text\nset T: Spicy Tofu Bowl\nreplace I1: 1 lb | tofu\npartial"
let twoCompleteLines = TurboFieldfareBackend.completeEditLinesPrefix(from: fenced)!
precondition(twoCompleteLines == "```text\nset T: Spicy Tofu Bowl\nreplace I1: 1 lb | tofu")
let partialPatch2 = TurboFieldfareBackend.partialEditPatch(fromCompleteLines: twoCompleteLines, applyingTo: base)!
precondition(partialPatch2.recipe.title == "Spicy Tofu Bowl")
precondition(partialPatch2.changes.count == 2)

// recipe paper HTML exposes in-place DOM update hooks without external assets
func withoutInlineAssets(_ html: String) -> String {
    html.replacingOccurrences(of: "url(\"data:", with: "").replacingOccurrences(of: "url(&quot;data:", with: "")
}
let markdown = RecipeMarkdownRenderer.render(recipe: base, framework: .bowls)
let pageHTML = RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, isInteractive: false, scroll: .top, scene: .hidden)
precondition(pageHTML.contains("<main id=\"claudia-content\">"))
precondition(pageHTML.contains("window.claudiaUpdateBody = function"))
precondition(pageHTML.contains("window.claudiaInitScene = function"))
precondition(pageHTML.contains(".diff-list"))
for outside in ["http", "src=", "href=", "url(", "@import"] {
    precondition(!withoutInlineAssets(pageHTML).contains(outside), "page HTML reached outside with \(outside)")
}

let diffPreview = RecipeEditPendingDiff(recipe: base)
let diffBody = RecipeMarkdownDiffRenderer.body(pendingDiff: diffPreview, framework: .bowls, isReviewEnabled: false)
let diffPage = RecipeMarkdownDocument.diffHTML(body: diffBody, framework: .bowls, scroll: .firstChange)
precondition(diffPage.contains("<main id=\"claudia-content\">"))
precondition(diffPage.contains("window.claudiaUpdateBody = function"))
for outside in ["http", "src=", "href=", "url(", "@import"] {
    precondition(!withoutInlineAssets(diffPage).contains(outside), "diff HTML reached outside with \(outside)")
}

let trickyBody = "<p>O'Brien \"quote\" \\ </script>\nline\u{2028}sep\u{2029}end</p>"
let updateJS = RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: trickyBody, isInteractive: true, scroll: .firstChange)!
precondition(updateJS.contains("window.claudiaUpdateBody("))
precondition(updateJS.contains(", true, \"change\", false, null)"))
precondition(!updateJS.contains("\u{2028}") && !updateJS.contains("\u{2029}"))
precondition(updateJS.contains("\\u2028") && updateJS.contains("\\u2029"))
precondition(!updateJS.contains("</script>"))

// view model prewarms selected ingredients on changes and streams edit diffs progressively
let service = RecipeGenerationService()
let viewModel = RecipeBuilderViewModel(framework: .bowls, generationService: service)
let prewarmCountAfterInit = service.prewarmCalls.count
viewModel.toggle("Chicken", in: .protein)
precondition(service.prewarmCalls.count == prewarmCountAfterInit + 1)
precondition(service.prewarmCalls.last?.1?.selectedItems(for: .protein).contains("Chicken") == true)

viewModel.submitRecipePrompt("start")
await until("initial recipe generated") { !viewModel.isGenerating && viewModel.currentRecipe?.title == "Chicken Bowl" }

// tapping the field reads the open recipe's edit prompt, and a changed ingredient reads the next recipe's again
let recipePrewarms = service.prewarmCalls.count
viewModel.promptFieldDidChange(isActive: true)
precondition(service.isPromptActive && service.editPrewarms == ["Chicken Bowl"] && service.prewarmCalls.count == recipePrewarms)
viewModel.toggle("Tofu", in: .protein)
precondition(service.editPrewarms.count == 1 && service.prewarmCalls.count == recipePrewarms + 1)
viewModel.toggle("Tofu", in: .protein)
viewModel.promptFieldDidChange(isActive: false)
precondition(!service.isPromptActive && service.editPrewarms.count == 2)

// streaming edit shows progressive diff while locked for review, and stopping restores clean state
precondition(viewModel.submitRecipeEditPrompt("make it spicy"))
await until("first edit started") { service.editRequests.count == 1 }
let edit1 = service.editRequests[0]
edit1.onPartialPatch?(partialPatch1)
await until("progressive edit diff shown") {
    viewModel.pendingRecipeEdit?.proposedRecipe.title == "Spicy Chicken Bowl"
        && viewModel.isGenerating
        && !viewModel.canReviewPendingRecipeEdit
}
let restoredPrompt = viewModel.stopGeneration()
precondition(restoredPrompt == "make it spicy")
precondition(!viewModel.isGenerating && viewModel.pendingRecipeEdit == nil)
edit1.finish.resume(throwing: CancellationError())

// completed streaming edit keeps merged changes and unlocks review controls
precondition(viewModel.submitRecipeEditPrompt("swap to tofu"))
await until("second edit started") { service.editRequests.count == 2 }
let edit2 = service.editRequests[1]
edit2.onPartialPatch?(partialPatch1)
await until("second progressive diff shown") {
    viewModel.pendingRecipeEdit?.proposedRecipe.title == "Spicy Chicken Bowl"
}
edit2.finish.resume(returning: partialPatch2)
await until("second edit completed") {
    !viewModel.isGenerating
        && viewModel.canReviewPendingRecipeEdit
        && viewModel.pendingRecipeEdit?.proposedRecipe.title == "Spicy Tofu Bowl"
        && viewModel.pendingRecipeEdit?.changes.count == 2
}

// stopping a follow-up edit restores the previously pending diff
precondition(viewModel.submitRecipeEditPrompt("add chili crisp"))
await until("third edit started") { service.editRequests.count == 3 }
let edit3 = service.editRequests[2]
let patch3 = RecipeEditToolCallApplier.apply(
    [RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Chili Crisp Bowl"))],
    to: edit3.recipe
)
edit3.onPartialPatch?(patch3)
await until("third progressive diff shown") {
    viewModel.pendingRecipeEdit?.proposedRecipe.title == "Chili Crisp Bowl"
}
_ = viewModel.stopGeneration()
precondition(viewModel.pendingRecipeEdit?.proposedRecipe.title == "Spicy Tofu Bowl")
precondition(viewModel.canReviewPendingRecipeEdit)
edit3.finish.resume(throwing: CancellationError())

// writeIdleText cancels and clears any in-flight prewarm, and cancelled generations cannot commit warmedPrefixKey
TurboFieldfareBackend.readsUnasked = { true }
let backend = TurboFieldfareBackend(serverController: TurboFieldfareServerController())
backend.prewarmGenerationPrefix(for: .bowls, selections: selections)
precondition(backend.hasPendingPrewarm)
let gen1 = backend.currentPrewarmGeneration
precondition(backend.shouldCommitPrewarm(generation: gen1, isCancelled: false))
precondition(!backend.shouldCommitPrewarm(generation: gen1, isCancelled: true))

let idleRequest = IdleModelRequest(
    systemPrompt: "Summarize ingredient notes.",
    userPrompt: "chicken",
    maxCompletionTokens: 32,
    temperature: 0.2
)
_ = try? await backend.writeIdleText(idleRequest, onPartialText: nil)
precondition(!backend.hasPendingPrewarm)
precondition(!backend.hasWarmedPrefix)
precondition(backend.currentPrewarmGeneration > gen1)
precondition(!backend.shouldCommitPrewarm(generation: gen1, isCancelled: false))

backend.restoreWarmPrefix()
precondition(backend.hasPendingPrewarm)
let gen2 = backend.currentPrewarmGeneration
precondition(gen2 > gen1)
backend.cancelPendingPrewarm()
precondition(!backend.hasPendingPrewarm)
precondition(!backend.shouldCommitPrewarm(generation: gen2, isCancelled: false))

print("App latency fix checks passed")
SWIFT

cd "$root/claudia-cooks"
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources \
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
    ViewModels/RecipeBuilderViewModel.swift \
    "$out/app/main.swift" -o "$out/app_test"
"$out/app_test"

# compile TurboFieldfareFormat + ModelIO + Streaming + Model to verify receipt trust and fallback behavior
cat > "$out/receipt/main.swift" <<'SWIFT'
import Foundation
import Metal
import TurboFieldfareFormat

public struct RequestCompletionFailure: Error {
    public let primary: any Error
    public let drain: any Error
}

guard let device = MTLCreateSystemDefaultDevice() else {
    print("Skipped Metal receipt test: no Metal device")
    exit(0)
}

let tinyArch = ArchConfig(
    hiddenSize: 64,
    intermediateSize: 128,
    moeIntermediateSize: 64,
    numHeads: 2,
    numKVHeads: 2,
    numFullKVHeads: 2,
    headDim: 32,
    fullHeadDim: 32,
    vocabSize: 64,
    slidingWindow: 32,
    finalLogitSoftcap: 30.0,
    ropeTheta: 10_000.0,
    fullRopeTheta: 1_000_000.0,
    partialRotaryFactor: 0.25,
    numLayers: 1,
    numExperts: 1,
    topKExperts: 1,
    tieWordEmbeddings: true,
    attentionKEqV: true,
    fullAttentionLayerMask: [1],
    hiddenActivation: "gelu_pytorch_tanh"
)

func makeFixture(
    at root: URL,
    weightsBytes: Data,
    manifestWeightsSha: String,
    layerBytes: Data,
    includeReceipt: Bool = true,
    receiptDirectoryPath: String? = nil,
    overrideReceiptWeightsSha: String? = nil
) throws {
    let fm = FileManager.default
    let packedDir = root.appendingPathComponent("packed_experts", isDirectory: true)
    try fm.createDirectory(at: packedDir, withIntermediateDirectories: true)

    let stride = GTurboFormatV1.alignmentBytes
    let layoutWire = GTurboPackedExpertsLayoutV1(
        expertStride: stride,
        numLayers: 1,
        expertsPerLayer: 1,
        layers: [
            GTurboLayerV1(
                layer: 0,
                file: "layer_00.bin",
                experts: [
                    GTurboExpertV1(expert: 0, physicalRank: 0, offset: 0, size: stride, tensors: [:])
                ]
            )
        ]
    )
    let layoutData = try GTurboPackedExpertsLayoutCodec.encode(layoutWire)
    let layoutSha = Sha256Verifier.hashData(layoutData)
    let layerSha = Sha256Verifier.hashData(layerBytes)

    try weightsBytes.write(to: root.appendingPathComponent("model_weights.bin"))
    try layoutData.write(to: packedDir.appendingPathComponent("layout.json"))
    try layerBytes.write(to: packedDir.appendingPathComponent("layer_00.bin"))

    let archWire = GTurboManifestArchV1(
        hiddenSize: tinyArch.hiddenSize,
        ffnIntermediate: tinyArch.intermediateSize,
        moeIntermediateSize: tinyArch.moeIntermediateSize,
        numHeads: tinyArch.numHeads,
        numKVHeads: tinyArch.numKVHeads,
        numFullKVHeads: tinyArch.numFullKVHeads,
        headDim: tinyArch.headDim,
        fullHeadDim: tinyArch.fullHeadDim,
        vocabSize: tinyArch.vocabSize,
        slidingWindow: tinyArch.slidingWindow,
        finalLogitSoftcap: tinyArch.finalLogitSoftcap,
        ropeTheta: tinyArch.ropeTheta,
        fullRopeTheta: tinyArch.fullRopeTheta,
        partialRotaryFactor: tinyArch.partialRotaryFactor,
        numLayers: tinyArch.numLayers,
        numExperts: tinyArch.numExperts,
        topKExperts: tinyArch.topKExperts,
        tieWordEmbeddings: tinyArch.tieWordEmbeddings,
        attentionKEqV: tinyArch.attentionKEqV,
        hiddenActivation: tinyArch.hiddenActivation,
        fullAttentionLayerMask: tinyArch.fullAttentionLayerMask.map(Int.init)
    )
    let files: [String: GTurboManifestFileV1] = [
        "model_weights.bin": GTurboManifestFileV1(size: UInt64(weightsBytes.count), sha256: manifestWeightsSha),
        "packed_experts/layout.json": GTurboManifestFileV1(size: UInt64(layoutData.count), sha256: layoutSha),
        "packed_experts/layer_00.bin": GTurboManifestFileV1(size: UInt64(layerBytes.count), sha256: layerSha),
    ]
    let manifestWire = GTurboManifestV1(
        flags: [:],
        modelID: "tiny-test",
        sourceSnapshotHash: nil,
        arch: archWire,
        quant: nil,
        files: files,
        expertsPerLayer: 1,
        numLayers: 1,
        expertStride: stride,
        bitWidthOverridesHonored: nil
    )
    let manifestData = try GTurboManifestCodec.encode(manifestWire)
    let manifestSha = Sha256Verifier.hashData(manifestData)
    try manifestData.write(to: root.appendingPathComponent("manifest.json"))

    if includeReceipt {
        var receiptFiles: [String: VerifiedInstallReceipt.FileEntry] = [
            "manifest.json": .init(size: UInt64(manifestData.count), sha256: manifestSha),
            "model_weights.bin": .init(size: UInt64(weightsBytes.count), sha256: overrideReceiptWeightsSha ?? manifestWeightsSha),
            "packed_experts/layout.json": .init(size: UInt64(layoutData.count), sha256: layoutSha),
            "packed_experts/layer_00.bin": .init(size: UInt64(layerBytes.count), sha256: layerSha),
        ]
        let receipt = VerifiedInstallReceipt(
            manifestSha256: manifestSha,
            modelDirectoryPath: receiptDirectoryPath ?? root.standardizedFileURL.path,
            verificationTimestamp: "2026-12-15T00:00:00Z",
            toolVersion: "test",
            files: receiptFiles
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(receipt).write(to: root.appendingPathComponent(VerifiedInstallReceiptReader.fileName))
    }
}

let tempRoot = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let expertStrideBytes = Int(GTurboFormatV1.alignmentBytes)
let dummyWeights = Data(repeating: 0x00, count: 64)
let mismatchedWeightsSha = Sha256Verifier.hashData(Data(repeating: 0xFF, count: 64))
let validLayer = Data(repeating: 0x00, count: expertStrideBytes)

// valid receipt skips model_weights.bin SHA-256 and advances to ResidentIndexReader.load (indexCorrupt on dummy header)
let trustedDir = tempRoot.appendingPathComponent("trusted", isDirectory: true)
try makeFixture(at: trustedDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer)

do {
    _ = try Model.load(directoryURL: trustedDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected indexCorrupt on dummy weights")
} catch ModelError.indexCorrupt {
    // passed receipt, layout SHA, weights size, and layer size without hashing model_weights.bin
}

// fullSha256 hashes model_weights.bin eagerly and catches the SHA mismatch before ResidentIndexReader
do {
    _ = try Model.load(directoryURL: trustedDir, device: device, expecting: tinyArch, integrityPolicy: .fullSha256)
    preconditionFailure("expected checksumMismatch under fullSha256")
} catch ModelError.checksumMismatch(let file) {
    precondition(file == "model_weights.bin")
}

// missing receipt throws trustedReceiptInvalid, allowing fallback to fullSha256 which catches tampering
let missingReceiptDir = tempRoot.appendingPathComponent("missing-receipt", isDirectory: true)
try makeFixture(at: missingReceiptDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer, includeReceipt: false)
var fellBack = false
do {
    _ = try Model.load(directoryURL: missingReceiptDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected trustedReceiptInvalid")
} catch ModelError.trustedReceiptInvalid {
    fellBack = true
    do {
        _ = try Model.load(directoryURL: missingReceiptDir, device: device, expecting: tinyArch, integrityPolicy: .fullSha256)
        preconditionFailure("expected checksumMismatch on fallback")
    } catch ModelError.checksumMismatch(let file) {
        precondition(file == "model_weights.bin")
    }
}
precondition(fellBack)

// moved directory fails receipt binding with trustedReceiptInvalid
let movedDir = tempRoot.appendingPathComponent("moved", isDirectory: true)
try makeFixture(at: movedDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer, receiptDirectoryPath: "/some/other/path")
do {
    _ = try Model.load(directoryURL: movedDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected trustedReceiptInvalid for moved path")
} catch ModelError.trustedReceiptInvalid {}

// tampered receipt entry fails with trustedReceiptInvalid
let tamperedReceiptDir = tempRoot.appendingPathComponent("tampered-receipt", isDirectory: true)
try makeFixture(at: tamperedReceiptDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer, overrideReceiptWeightsSha: Sha256Verifier.hashData(dummyWeights))
do {
    _ = try Model.load(directoryURL: tamperedReceiptDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected trustedReceiptInvalid for tampered receipt")
} catch ModelError.trustedReceiptInvalid {}

// truncated model_weights.bin fails immediately with tensorSizeMismatch even with a receipt
let truncatedWeightsDir = tempRoot.appendingPathComponent("truncated-weights", isDirectory: true)
try makeFixture(at: truncatedWeightsDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer)
try Data(repeating: 0x00, count: 16).write(to: truncatedWeightsDir.appendingPathComponent("model_weights.bin"))
do {
    _ = try Model.load(directoryURL: truncatedWeightsDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected tensorSizeMismatch for truncated weights")
} catch ModelError.tensorSizeMismatch(let name, _, _) {
    precondition(name == "model_weights.bin")
}

// truncated packed expert layer fails receipt validation
let truncatedLayerDir = tempRoot.appendingPathComponent("truncated-layer", isDirectory: true)
try makeFixture(at: truncatedLayerDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer)
try Data(repeating: 0x00, count: 16).write(to: truncatedLayerDir.appendingPathComponent("packed_experts/layer_00.bin"))
do {
    _ = try Model.load(directoryURL: truncatedLayerDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected trustedReceiptInvalid for truncated layer")
} catch ModelError.trustedReceiptInvalid {}

// missing packed expert layer fails immediately with missingFile
let missingLayerDir = tempRoot.appendingPathComponent("missing-layer", isDirectory: true)
try makeFixture(at: missingLayerDir, weightsBytes: dummyWeights, manifestWeightsSha: mismatchedWeightsSha, layerBytes: validLayer)
try FileManager.default.removeItem(at: missingLayerDir.appendingPathComponent("packed_experts/layer_00.bin"))
do {
    _ = try Model.load(directoryURL: missingLayerDir, device: device, expecting: tinyArch, integrityPolicy: .sizeCheckTrustedReceipt)
    preconditionFailure("expected missingFile for missing layer")
} catch ModelError.missingFile(let name) {
    precondition(name == "packed_experts/layer_00.bin")
}

print("Receipt trust and fallback checks passed")
SWIFT

cd "$root/Packages/TurboFieldfareKit"
swiftc -suppress-warnings -swift-version 6 -package-name TurboFieldfareKit \
    -module-name TurboFieldfareFormat -emit-module -emit-library \
    -emit-module-path "$out/TurboFieldfareFormat.swiftmodule" \
    -o "$out/libTurboFieldfareFormat.dylib" \
    Sources/TurboFieldfareFormat/*.swift

swiftc -suppress-warnings -swift-version 6 -package-name TurboFieldfareKit \
    -I "$out" -L "$out" -lTurboFieldfareFormat -Xlinker -rpath -Xlinker "$out" \
    Sources/TurboFieldfare/Infrastructure/ModelIO/*.swift \
    Sources/TurboFieldfare/Infrastructure/Streaming/*.swift \
    Sources/TurboFieldfare/Runtime/Vision/VisionResidencyPolicy.swift \
    Sources/TurboFieldfare/Runtime/Inference/Model.swift \
    "$out/receipt/main.swift" -o "$out/receipt_test"
"$out/receipt_test" "$out/fixtures"

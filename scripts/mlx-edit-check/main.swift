import Foundation

// MARK: - What the MLX client needs from the rest of the app

nonisolated enum TurboFieldfareModelStore {
    static let allowsCellularDownloads = true
    static let modelIdentifier = "turbofieldfare/gemma-4-26b-a4b-it"
    static let displayName = "Gemma 4 26B"
    static func isTurboFieldfareModel(_ modelName: String) -> Bool { modelName == modelIdentifier }
}

actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()
    func stop() {}
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ text: String) async throws -> String { text }
}

//! the model shares the Mac with its owner, so a run stops before memory gets short
func stopIfMemoryIsShort() {
    let check = Process()
    let pipe = Pipe()
    check.executableURL = URL(fileURLWithPath: "/usr/bin/memory_pressure")
    check.standardOutput = pipe
    try! check.run()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let free = text.range(of: #"\d+(?=%\s*$)"#, options: .regularExpression).flatMap { Int(text[$0]) } ?? 0
    guard free < 15 else { return }
    print("stopped, since the Mac has \(free)% of its memory free")
    exit(4)
}

// MARK: - The recipe to write

struct Prompts: Decodable {
    struct Recipe: Decodable {
        var name: String
        var framework: RecipeFramework
        var language: RecipeGenerationLanguage?
        var units: CookingMeasurementSystem?
        var pick: [String: [String]]?
        var request: String?

        var selections: RecipeSelections {
            var selections = RecipeSelections(customPrompt: request ?? "")
            for (key, options) in pick ?? [:] {
                selections.selectedOptions[IngredientCategory(rawValue: key)!] = Set(options)
            }
            return selections
        }
    }

    var recipes: [Recipe]
}

struct EditRun: Encodable {
    var request: String
    var seconds: Double
    var outcome: String
    var changes: [String]
    var before: String
    var after: String
}

let arguments = CommandLine.arguments
let root = URL(fileURLWithPath: arguments[1])
let modelName = arguments[2]
let baseName = arguments[3]
let editsFile = URL(fileURLWithPath: arguments[4])
let reportFile = URL(fileURLWithPath: arguments[5])
let isFresh = ProcessInfo.processInfo.environment["FRESH"] == "1"

let prompts = try JSONDecoder().decode(
    Prompts.self,
    from: Data(contentsOf: root.appendingPathComponent("test/fixtures/model-output/prompts.json"))
)
guard let prompt = prompts.recipes.first(where: { $0.name == baseName }) else {
    print("no recipe named \(baseName) in prompts.json")
    exit(2)
}
let requests = try String(contentsOf: editsFile, encoding: .utf8)
    .components(separatedBy: "\n")
    .map { $0.trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty && !$0.hasPrefix("#") }

var settings = ["preferredRecipeGenerationLanguage": (prompt.language ?? .english).rawValue]
settings["preferredCookingMeasurementSystem"] = prompt.units?.rawValue
UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
MLXModelPreferenceStore.addCustomModelName(modelName)
MLXModelPreferenceStore.preferredModelName = modelName

func elapsed(since start: ContinuousClock.Instant) -> Double {
    let duration = ContinuousClock.now - start
    return (Double(duration.components.seconds) * 10 + Double(duration.components.attoseconds) / 1e17).rounded() / 10
}

func describe(_ change: RecipeEditAppliedChange) -> String {
    let place = change.index.map { "\(change.section) \($0)" } ?? "\(change.section)"
    if change.macros != nil, change.before == nil, change.after == nil { return "\(place): nutrition" }
    return "\(place): \(change.before ?? "∅") → \(change.after ?? "∅")"
}

// MARK: - Run

stopIfMemoryIsShort()
let client = MLXClient()
if await !client.isModelDownloaded(modelName) {
    print("downloading \(modelName)")
    let lastTenth = LockedTenth()
    try await client.downloadModel(modelName) { progress in
        guard let fraction = progress.fraction, lastTenth.advance(to: Int(fraction * 10)) else { return }
        print("  \(Int(fraction * 100))%")
    }
}

stopIfMemoryIsShort()
let generationStart = ContinuousClock.now
let generated = try await client.generateRecipe(
    framework: prompt.framework,
    selections: prompt.selections,
    onPartialResponse: nil
)
print("wrote \(baseName) with \(modelName) in \(elapsed(since: generationStart)) s\n")
print(RecipeLineFormatParser.formatRecipe(generated))

// the app sends each edit the recipe as its pending edits left it, and merges the reply into that review
var review = RecipeEditPendingDiff(recipe: generated)
var runs: [EditRun] = []
for request in requests {
    stopIfMemoryIsShort()
    if isFresh { review = RecipeEditPendingDiff(recipe: generated) }
    let sent = review.proposedRecipe
    let start = ContinuousClock.now
    var run = EditRun(
        request: request, seconds: 0, outcome: "", changes: [],
        before: RecipeLineFormatParser.formatRecipe(sent), after: ""
    )
    do {
        let patch = try await client.editRecipe(sent, framework: prompt.framework, editPrompt: request)
        run.changes = (patch.changes + patch.fixes).map(describe)
        if patch.changes.isEmpty {
            run.outcome = "no changes"
        } else {
            review.merge(patch.changes)
            review.merge(patch.fixes)
            run.outcome = review.proposedRecipe == sent ? "merged to nothing" : "applied"
        }
    } catch {
        run.outcome = "failed: \(error.localizedDescription)"
    }
    run.seconds = elapsed(since: start)
    run.after = RecipeLineFormatParser.formatRecipe(review.proposedRecipe)
    runs.append(run)

    print("\n== \"\(request)\": \(run.outcome), \(run.seconds) s")
    run.changes.forEach { print("  \($0)") }
    if run.outcome == "applied" { print("\n\(run.after)") }
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try encoder.encode(runs).write(to: reportFile)

print("\nsummary")
runs.forEach { print("  \($0.outcome == "applied" ? "ok  " : "FAIL") \($0.request): \($0.outcome), \($0.changes.count) changes") }
exit(runs.allSatisfy { $0.outcome == "applied" } ? 0 : 1)

nonisolated final class LockedTenth: @unchecked Sendable {
    private let lock = NSLock()
    private var tenth = -1

    func advance(to next: Int) -> Bool {
        lock.withLock {
            guard next > tenth else { return false }
            tenth = next
            return true
        }
    }
}

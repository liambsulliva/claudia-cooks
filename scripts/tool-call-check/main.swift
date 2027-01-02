import Foundation
import MLX
import MLXLMCommon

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
    guard free < 12 else { return }
    print("stopped, since the Mac has \(free)% of its memory free")
    exit(4)
}

// MARK: - Jobs

struct Cases: Decodable {
    struct Case: Decodable {
        var id: String
        var request: String
    }
    var base: String
    var framework: RecipeFramework
    var cases: [Case]
}

struct EditLines: Decodable {
    var base: String
    var request: String
    var before: String
    var reply: String
}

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
            for (key, options) in pick ?? [:] { selections.selectedOptions[IngredientCategory(rawValue: key)!] = Set(options) }
            return selections
        }
    }
    var recipes: [Recipe]
}

struct Change: Encodable {
    var section: String
    var index: Int?
    var before: String?
    var after: String?
    var isScaled: Bool
}

struct Record: Encodable {
    var kind: String
    var id: String
    var request: String
    var round: Int
    var outcome = ""
    var seconds = 0.0
    var before = ""
    var after = ""
    var changes: [Change] = []
    var replies: [Probe.Reply] = []
    var peakMemory = 0
}

let arguments = CommandLine.arguments
let fixtures = URL(fileURLWithPath: arguments[1]).appendingPathComponent("test/fixtures/model-output")
let casesFile = URL(fileURLWithPath: arguments[1]).appendingPathComponent("scripts/tool-call-check/cases.json")
let modelName = arguments[2]
let report = URL(fileURLWithPath: arguments[3])
//* what to run, as in "cases:5" for five rounds of cases.json, "sets:3" and "recipes:1"
let jobs = arguments[4...].map { $0.split(separator: ":") }
let environment = ProcessInfo.processInfo.environment
let shard = Int(environment["SHARD"] ?? "0")!
let shards = Int(environment["SHARDS"] ?? "1")!

func decode<Value: Decodable>(_ type: Value.Type, _ url: URL) throws -> Value { try JSONDecoder().decode(type, from: Data(contentsOf: url)) }
let cases = try decode(Cases.self, casesFile)
let prompts = try decode(Prompts.self, fixtures.appendingPathComponent("prompts.json")).recipes
// the first 24 are the requests of scripts/sample-model/edit-sets.json, with the recipe Gemma was shown for each
let sets = try decode([EditLines].self, fixtures.appendingPathComponent("edit-lines.json")).prefix(24)

func use(_ prompt: Prompts.Recipe?) {
    var settings = ["preferredRecipeGenerationLanguage": (prompt?.language ?? .english).rawValue]
    settings["preferredCookingMeasurementSystem"] = prompt?.units?.rawValue
    UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
}

FileManager.default.createFile(atPath: report.path, contents: nil)
let output = try FileHandle(forWritingTo: report)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

func save(_ record: Record) throws {
    try output.write(contentsOf: encoder.encode(record) + Data("\n".utf8))
    print("\(record.kind) \(record.id) #\(record.round): \(record.outcome), \(record.replies.map(\.replyTokens).reduce(0, +)) tokens, \(String(format: "%.1f", record.seconds)) s")
}

let client = MLXClient()

func run(_ record: Record, _ work: (inout Record) async throws -> Void) async throws {
    stopIfMemoryIsShort()
    var record = record
    Probe.replies = []
    if Probe.server == nil { Memory.peakMemory = 0 }
    let start = Date()
    do { try await work(&record) } catch { record.outcome = "failed: \(error.localizedDescription)" }
    record.seconds = Date().timeIntervalSince(start)
    record.replies = Probe.replies
    if Probe.server == nil { record.peakMemory = Memory.peakMemory }
    try save(record)
}

func edit(_ recipe: GeneratedRecipe, framework: RecipeFramework, _ record: inout Record) async throws {
    record.before = RecipeLineFormatParser.formatRecipe(recipe)
    let patch = try await client.editRecipe(recipe, framework: framework, editPrompt: record.request)
    record.changes = (patch.changes + patch.fixes).map { Change(section: $0.section.rawValue, index: $0.index, before: $0.before, after: $0.after, isScaled: $0.isScaled) }
    record.after = RecipeLineFormatParser.formatRecipe(patch.recipe)
    record.outcome = patch.changes.isEmpty ? "no changes" : "applied"
}

use(nil)
if Probe.server == nil {
    MLXModelPreferenceStore.addCustomModelName(modelName)
    MLXModelPreferenceStore.preferredModelName = modelName
    let start = Date()
    try await client.downloadModel(modelName)
    try await client.loadModel(modelName)
    print("loaded in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
}

for job in jobs {
    let rounds = job.count > 1 ? Int(job[1])! : 1
    var place = 0
    func isMine() -> Bool {
        defer { place += 1 }
        return place % shards == shard
    }
    for round in 1...rounds {
        switch job[0] {
        case "cases":
            use(nil)
            for item in cases.cases where isMine() {
                try await run(Record(kind: "cases", id: item.id, request: item.request, round: round)) {
                    try await edit(RecipeResponseParser.recipe(from: cases.base)!, framework: cases.framework, &$0)
                }
            }
        case "sets":
            for item in sets where isMine() {
                let prompt = prompts.first { $0.name == item.base }!
                use(prompt)
                try await run(Record(kind: "sets", id: item.base, request: item.request, round: round)) {
                    try await edit(RecipeResponseParser.recipe(from: item.before)!, framework: prompt.framework, &$0)
                }
            }
        case "recipes":
            for prompt in prompts where isMine() {
                use(prompt)
                try await run(Record(kind: "recipes", id: prompt.name, request: prompt.request ?? "", round: round)) {
                    let recipe = try await client.generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil)
                    $0.after = RecipeLineFormatParser.formatRecipe(recipe)
                    $0.outcome = "parsed"
                }
            }
        case "gemma":
            //* the replies saved from the built-in model, read by today's parser with no model running
            for item in sets where isMine() {
                let before = RecipeResponseParser.recipe(from: item.before)!
                try await run(Record(kind: "sets", id: item.base, request: item.request, round: round)) {
                    let patch = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: item.reply, to: before), to: before)
                    $0.before = RecipeLineFormatParser.formatRecipe(before)
                    $0.after = RecipeLineFormatParser.formatRecipe(patch.recipe)
                    $0.outcome = patch.changes.isEmpty ? "no changes" : "applied"
                }
            }
        default:
            print("unknown job \(job[0])")
            exit(2)
        }
    }
}

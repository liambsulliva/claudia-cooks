import Foundation

enum MLXAvailability: Sendable, Equatable {
    case ready
    case modelNotDownloaded(missingModel: String)
}

nonisolated enum TurboFieldfareError: Error {
    case httpError(statusCode: Int, message: String)
    case invalidRecipePayload
    case invalidRecipeEditPayload
}

nonisolated enum TurboFieldfareModelStore {
    static let modelIdentifier = "turbofieldfare/gemma-4-26b-a4b-it"
    static let serverModelID = ProcessInfo.processInfo.environment["MODEL_ID"] ?? "gemma-4-26b-a4b-it"
    static let isHardwareSupported = true
    static let recommendedMaxContext = 8192
    static func isInstalled() -> Bool { true }
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ text: String) async throws -> String { text }
}

actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()
    func ensureRunning() async throws -> URL { URL(string: "http://sample.invalid")! }
    func markHealthy() {}
}

// MARK: - Between the app and the server

nonisolated struct Run: Codable {
    var finish: String
    var promptTokens: Int
    var cachedTokens: Int?
    var completionTokens: Int
    var firstTokenSeconds: Double?
    var seconds: Double?
}

//* sends each request the app makes to the server and keeps the reply, or answers with a saved reply
nonisolated final class Exchange: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var savedReply: String? { didSet { hasAnswered = false } }
    nonisolated(unsafe) private static var hasAnswered = false
    nonisolated(unsafe) static var body: [String: Any] = [:]
    //* one edit can take two requests, the second about the lines the first left behind
    nonisolated(unsafe) static var sent: [(text: String, run: Run)] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "sample.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        Self.body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        if let reply = Self.savedReply {
            // a saved reply answers the first request, and keep leaves the recipe alone
            defer { Self.hasAnswered = true }
            return answer(Self.hasAnswered ? "keep" : reply, finish: "stop", usage: [:])
        }
        let sent = data
        Task {
            do {
                let (text, run) = try await Self.send(sent)
                Self.sent.append((text, run))
                answer(text, finish: run.finish, usage: ["prompt_tokens": run.promptTokens, "completion_tokens": run.completionTokens])
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    private func answer(_ text: String, finish: String, usage: [String: Any]) {
        let chunk = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": text], "finish_reason": finish]], "usage": usage])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("data: ".utf8) + chunk + Data("\n\ndata: [DONE]\n\n".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func send(_ body: Data) async throws -> (String, Run) {
        let address = ProcessInfo.processInfo.environment["MODEL_URL"] ?? "http://127.0.0.1:8080"
        var request = URLRequest(url: URL(string: "\(address)/v1/chat/completions")!, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let started = Date()
        let (bytes, response) = try await URLSession(configuration: .ephemeral).bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var text = ""
        var run = Run(finish: "", promptTokens: 0, completionTokens: 0)
        for try await line in bytes.lines where line.hasPrefix("data:") && !line.hasSuffix("[DONE]") {
            guard let chunk = try JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
            let choice = (chunk["choices"] as? [[String: Any]])?.first
            if let content = (choice?["delta"] as? [String: Any])?["content"] as? String, !content.isEmpty {
                if run.firstTokenSeconds == nil { run.firstTokenSeconds = rounded(Date().timeIntervalSince(started)) }
                text += content
            }
            run.finish = choice?["finish_reason"] as? String ?? run.finish
            if let usage = chunk["usage"] as? [String: Any] {
                run.promptTokens = usage["prompt_tokens"] as? Int ?? 0
                run.completionTokens = usage["completion_tokens"] as? Int ?? 0
                run.cachedTokens = (usage["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int
            }
        }
        run.seconds = rounded(Date().timeIntervalSince(started))
        guard !run.finish.isEmpty else { throw URLError(.networkConnectionLost) }
        return (text, run)
    }

    private static func rounded(_ seconds: Double) -> Double { (seconds * 10).rounded() / 10 }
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

// MARK: - Prompts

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
            precondition((request ?? "").count <= RecipeSelections.maxGenerationPromptLength, "\(name) is longer than the app allows")
            for (key, options) in pick ?? [:] {
                let category = IngredientCategory(rawValue: key)!
                let known = IngredientCatalog.defaultOptionGroups(for: category).flatMap(\.options)
                for option in options {
                    precondition(known.contains(IngredientSelectionLabel.baseOption(from: option)), "\(name) picks \(option), which the app does not list")
                }
                selections.selectedOptions[category] = Set(options)
            }
            return selections
        }
    }

    struct Edit: Decodable {
        var name: String
        var base: String
        var after: [String]?
        var units: CookingMeasurementSystem?
        var isFresh: Bool?
        var request: String
    }

    var recipes: [Recipe]
    var edits: [Edit]
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = root.appendingPathComponent("test/fixtures/model-output")
let mode = CommandLine.arguments.dropFirst(2).first ?? "fixtures"
let prompts = try JSONDecoder().decode(Prompts.self, from: Data(contentsOf: folder.appendingPathComponent("prompts.json")))
URLProtocol.registerClass(Exchange.self)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

func saved(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent("\(name).txt"), encoding: .utf8) }
func prefer(_ recipe: Prompts.Recipe, units: CookingMeasurementSystem?) {
    var settings = ["preferredRecipeGenerationLanguage": (recipe.language ?? .english).rawValue]
    settings["preferredCookingMeasurementSystem"] = units?.rawValue
    UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
}

//* a backend that has just written the recipe, from its saved reply
func generated(_ prompt: Prompts.Recipe, _ reply: String) async throws -> (backend: TurboFieldfareBackend, recipe: GeneratedRecipe) {
    let backend = TurboFieldfareBackend()
    prefer(prompt, units: prompt.units)
    Exchange.savedReply = reply
    defer { Exchange.savedReply = nil }
    return (backend, try await backend.generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil))
}

// MARK: - Fixtures

func sampleFixtures() async throws {
    let runsFile = folder.appendingPathComponent("runs.json")
    var runs = (try? JSONDecoder().decode([String: Run].self, from: Data(contentsOf: runsFile))) ?? [:]
    func keep(_ name: String) throws {
        guard let (text, run) = Exchange.sent.first else { return print("\(name) got no reply") }
        try text.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        runs[name] = Run(finish: run.finish, promptTokens: run.promptTokens, completionTokens: run.completionTokens)
        try (encoder.encode(runs) + Data("\n".utf8)).write(to: runsFile)
        print("\(name): \(run.completionTokens) tokens in \(run.seconds ?? 0) s, \(run.finish)")
    }
    for prompt in prompts.recipes where saved(prompt.name) == nil {
        stopIfMemoryIsShort()
        prefer(prompt, units: prompt.units)
        Exchange.sent = []
        // the app may refuse the reply, which is still worth keeping
        _ = try? await TurboFieldfareBackend().generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil)
        try keep(prompt.name)
    }
    for edit in prompts.edits where saved(edit.name) == nil {
        stopIfMemoryIsShort()
        let prompt = prompts.recipes.first { $0.name == edit.base }!
        var (backend, recipe) = try await generated(prompt, saved(edit.base)!)
        for name in edit.after ?? [] {
            Exchange.savedReply = saved(name)!
            recipe = try await backend.editRecipe(recipe, framework: prompt.framework, editPrompt: prompts.edits.first { $0.name == name }!.request).recipe
            Exchange.savedReply = nil
        }
        if edit.isFresh == true { backend.invalidateContinuation() }
        prefer(prompt, units: edit.units ?? prompt.units)
        Exchange.sent = []
        _ = try? await backend.editRecipe(recipe, framework: prompt.framework, editPrompt: edit.request)
        try keep(edit.name)
    }
}

// MARK: - Recipes from another model

struct TimedRecipe: Codable {
    var name: String
    var isAccepted: Bool
    var run: Run?
    var reply: String
    var recipe: String?
}

func timeRecipes(label: String) async throws {
    let file = root.appendingPathComponent("build/recipes-\(label).json")
    var timed: [TimedRecipe] = []
    for prompt in prompts.recipes {
        stopIfMemoryIsShort()
        prefer(prompt, units: prompt.units)
        Exchange.sent = []
        if ProcessInfo.processInfo.environment["SAVED"] == "1" { Exchange.savedReply = saved(prompt.name) }
        let recipe = try? await TurboFieldfareBackend().generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil)
        timed.append(TimedRecipe(
            name: prompt.name, isAccepted: recipe != nil, run: Exchange.sent.last?.run, reply: Exchange.savedReply ?? Exchange.sent.last?.text ?? "",
            recipe: recipe.map(RecipeLineFormatParser.formatRecipe)
        ))
        try encoder.encode(timed).write(to: file)
        print("\(prompt.name): \(recipe == nil ? "REFUSED" : "accepted"), \(Exchange.sent.last?.run.completionTokens ?? 0) tokens, \(Exchange.sent.last?.run.seconds ?? 0) s")
    }
}

// MARK: - Timed edits

struct EditSet: Decodable {
    var base: String
    var requests: [String]
}

struct TimedEdit: Codable {
    var base: String
    var request: String
    var isRewrite: Bool
    var run: Run
    var reply: String
    var before: String
    var after: String?
    //* the request about leftover lines, whose tokens and time are in run too, and the recipe without it
    var secondReply: String?
    var secondRun: Run?
    var afterFirst: String?
}

//* a reply's edits as the backend applies them
func applied(_ reply: String, to recipe: GeneratedRecipe, for request: String) -> RecipeEditPatchResult {
    let language = RecipeGenerationLanguagePreferenceStore.language(forEditing: recipe, request: request)
    return RecipeEditToolCallApplier.apply(
        RecipeResponseParser.edits(from: reply, to: recipe), to: recipe, in: language, asksForLanguage: language.requested(in: request) != nil
    )
}

func timeEdits(label: String, bases: [String]) async throws {
    let file = root.appendingPathComponent("build/edits-\(label).json")
    var timed = (try? JSONDecoder().decode([TimedEdit].self, from: Data(contentsOf: file))) ?? []
    let sets = try JSONDecoder().decode([EditSet].self, from: Data(contentsOf: root.appendingPathComponent("scripts/sample-model/edit-sets.json")))
    for set in sets where bases.isEmpty || bases.contains(set.base) {
        timed.removeAll { $0.base == set.base }
        let prompt = prompts.recipes.first { $0.name == set.base }!
        // the server only reuses a conversation it wrote itself, and at temperature 0 it writes the same recipe each time
        _ = try await generated(prompt, saved(set.base)!)
        var body = Exchange.body
        body["temperature"] = 0
        let startsSaved = ProcessInfo.processInfo.environment["BASES"] == "saved"
        let written = startsSaved ? saved(set.base)! : try await Exchange.send(JSONSerialization.data(withJSONObject: body)).0
        var (backend, recipe) = try await generated(prompt, written)

        for request in set.requests {
            stopIfMemoryIsShort()
            let before = RecipeLineFormatParser.formatRecipe(recipe)
            Exchange.sent = []
            if ProcessInfo.processInfo.environment["FRESH"] == "1" { backend.invalidateContinuation() }
            let patch = try? await backend.editRecipe(recipe, framework: prompt.framework, editPrompt: request)
            guard let (text, first) = Exchange.sent.first else { print("\(set.base): \"\(request)\" got no reply"); break }
            let second = Exchange.sent.dropFirst().first
            var run = first
            if let second {
                run.completionTokens += second.run.completionTokens
                run.seconds = (first.seconds ?? 0) + (second.run.seconds ?? 0)
                if second.run.finish != "stop" { run.finish = second.run.finish }
            }
            let firstPatch = second == nil ? nil : applied(text, to: recipe, for: request)
            // an edit line names its verb, so a numbered row means the recipe came back
            let rows = text.components(separatedBy: "\n").filter { $0.range(of: #"^\d+\. "#, options: .regularExpression) != nil }
            recipe = patch?.recipe ?? recipe
            timed.append(TimedEdit(
                base: set.base, request: request, isRewrite: rows.count > 2, run: run, reply: text, before: before,
                after: patch.map { RecipeLineFormatParser.formatRecipe($0.recipe) },
                secondReply: second?.text, secondRun: second?.run, afterFirst: firstPatch.map { RecipeLineFormatParser.formatRecipe($0.recipe) }
            ))
            try encoder.encode(timed).write(to: file)
            print("\(set.base): \"\(request)\" \(rows.count > 2 ? "REWRITE" : "lines"), \(run.completionTokens) tokens, \(run.seconds!) s, first after \(run.firstTokenSeconds ?? 0) s, prompt \(run.promptTokens), cached \(run.cachedTokens ?? 0), \(run.finish)\(second == nil ? "" : ", asked again, \(patch?.fixes.count ?? 0) fixed")\(patch == nil ? ", FAILED" : "")")
        }
    }
}

//* reads the replies of an earlier run again with the parsers as they are now, each on the recipe it was written for
func replayEdits(label: String) throws {
    let timed = try JSONDecoder().decode([TimedEdit].self, from: Data(contentsOf: root.appendingPathComponent("build/edits-\(label).json")))
    let replayed = timed.map { edit in
        var before = RecipeResponseParser.recipe(from: edit.before)!
        // the run printed no serving count for a recipe without calories, so it comes from the saved recipe of the same prompt
        if before.macros?.servings == nil, let servings = RecipeResponseParser.recipe(from: saved(edit.base)!)?.macros?.servings {
            before.macros = RecipeMacros(servings: servings)
        }
        var patch = applied(edit.reply, to: before, for: edit.request)
        var edit = edit
        if let reply = edit.secondReply, let leftovers = RecipeEditLeftovers(before: before, after: patch.recipe) {
            edit.afterFirst = RecipeLineFormatParser.formatRecipe(patch.recipe)
            patch = patch.fixing(leftovers, with: RecipeResponseParser.edits(from: reply, to: patch.recipe))
        }
        edit.before = RecipeLineFormatParser.formatRecipe(before)
        edit.after = patch.changes.isEmpty ? nil : RecipeLineFormatParser.formatRecipe(patch.recipe)
        return edit
    }
    try encoder.encode(replayed).write(to: root.appendingPathComponent("build/edits-\(label)-replayed.json"))
}

if mode == "replay" {
    try replayEdits(label: CommandLine.arguments[3])
} else if mode == "recipes" {
    try await timeRecipes(label: CommandLine.arguments[3])
} else if mode == "edits" {
    try await timeEdits(label: CommandLine.arguments[3], bases: Array(CommandLine.arguments.dropFirst(4)))
} else {
    try await sampleFixtures()
}

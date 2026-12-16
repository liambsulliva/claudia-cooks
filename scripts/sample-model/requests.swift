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
    static let serverModelID = "gemma-4-26b-a4b-it"
    static let isHardwareSupported = true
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

//* stands in for the model's server, keeps each request and answers with a saved reply
nonisolated final class Recorder: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply = ""
    nonisolated(unsafe) static var requests: [Any] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "sample.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        Self.requests.append(try! JSONSerialization.jsonObject(with: request.httpBody ?? body))
        let chunk = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": Self.reply]]]])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("data: ".utf8) + chunk + Data("\n\ndata: [DONE]\n\n".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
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

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let prompts = try JSONDecoder().decode(Prompts.self, from: Data(contentsOf: folder.appendingPathComponent("prompts.json")))
URLProtocol.registerClass(Recorder.self)

func saved(_ name: String) -> String? {
    try? String(contentsOf: folder.appendingPathComponent("\(name).txt"), encoding: .utf8)
}
func prefer(_ recipe: Prompts.Recipe, units: CookingMeasurementSystem?) {
    var settings = ["preferredRecipeGenerationLanguage": (recipe.language ?? .english).rawValue]
    settings["preferredCookingMeasurementSystem"] = units?.rawValue
    UserDefaults.standard.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
}

var written: [[String: Any]] = []
func keep(_ name: String) { written.append(["name": name, "body": Recorder.requests.last!]) }

for prompt in prompts.recipes {
    prefer(prompt, units: prompt.units)
    Recorder.reply = "T: Rice\nI:\n1. 1 cup | rice\nP:\n1. Cook the rice."
    _ = try await TurboFieldfareBackend().generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil)
    keep(prompt.name)
}

edits: for edit in prompts.edits {
    let prompt = prompts.recipes.first { $0.name == edit.base }!
    precondition(edit.request.count <= RecipeSelections.maxEditPromptLength)
    // an edit needs the replies before it, so it waits for a later run when they are not sampled yet
    guard let base = saved(edit.base) else { continue }
    let backend = TurboFieldfareBackend()
    prefer(prompt, units: prompt.units)
    do {
        Recorder.reply = base
        var recipe = try await backend.generateRecipe(framework: prompt.framework, selections: prompt.selections, onPartialResponse: nil)
        for name in edit.after ?? [] {
            guard let reply = saved(name), let request = prompts.edits.first(where: { $0.name == name })?.request else { continue edits }
            Recorder.reply = reply
            recipe = try await backend.editRecipe(recipe, framework: prompt.framework, editPrompt: request).recipe
        }
        if edit.isFresh == true { backend.invalidateContinuation() }
        prefer(prompt, units: edit.units ?? prompt.units)
        Recorder.reply = "set T: Sample"
        _ = try await backend.editRecipe(recipe, framework: prompt.framework, editPrompt: edit.request)
        keep(edit.name)
    } catch {
        print("\(edit.name) has no request, since the app rejects a reply it builds on: \(error)")
    }
}

try JSONSerialization.data(withJSONObject: written, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print("\(written.count) requests written")

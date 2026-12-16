#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# the MLX client needs its package to compile, so only count the prompts that name the language at both ends
for name in promptOpening jsonReminder; do
    found=$(awk "/anguage.$name/ { count++ } END { print count + 0 }" Services/MLX/MLXClient.swift)
    [ "$found" -eq 4 ] || { echo "expected 4 MLX prompts with $name, found $found"; exit 1; }
done

cat > "$out/main.swift" <<'SWIFT'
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

// stands in for the model's server and keeps every request
nonisolated final class Recorder: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [[[String: String]]] = []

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
        let json = try! JSONSerialization.jsonObject(with: request.httpBody ?? body) as! [String: Any]
        Self.requests.append(json["messages"] as! [[String: String]])
        let reply = "T: Reis\nI:\n1. 200 g | Reis\nP:\n1. Den Reis kochen."
        let chunk = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": reply]]]])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("data: ".utf8) + chunk + Data("\n\ndata: [DONE]\n\n".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

typealias Language = RecipeGenerationLanguage
typealias Store = RecipeGenerationLanguagePreferenceStore

func save(_ raw: String?) {
    UserDefaults.standard.setVolatileDomain(raw.map { [Store.userDefaultsKey: $0] } ?? [:], forName: UserDefaults.argumentDomain)
}

// the ten choices that earlier versions saved still load, and anything unknown falls back to English
for raw in ["english", "spanish", "french", "german", "italian", "portuguese", "japanese", "korean", "simplifiedChinese", "dutch"] {
    save(raw)
    precondition(Store.preferredLanguage.rawValue == raw, raw)
    precondition(Store.choice.rawValue == raw, raw)
}
for raw in [nil, "", "klingon"] {
    save(raw)
    precondition(Store.choice == .language(.english))
}
save("mac")
precondition(Store.choice == .mac && Store.preferredLanguage == Language.following())
for language in Language.allCases {
    precondition(RecipeLanguageChoice(rawValue: RecipeLanguageChoice.language(language).rawValue) == .language(language))
}

// the Mac's own list decides, past the languages the app doesn't offer
let locales: [(String, Language)] = [
    ("en-US", .english), ("de-AT", .german), ("pt-BR", .portuguese), ("pt-PT", .portuguese), ("zh-Hans-CN", .simplifiedChinese),
    ("zh-CN", .simplifiedChinese), ("zh-TW", .traditionalChinese), ("zh-Hant-HK", .traditionalChinese), ("zh-HK", .traditionalChinese),
    ("yue-Hant-HK", .traditionalChinese), ("nb-NO", .norwegian), ("nn-NO", .norwegian), ("no", .norwegian), ("uk-UA", .ukrainian), ("hi-IN", .hindi)
]
for (identifier, language) in locales {
    precondition(Language.following([identifier]) == language, "\(identifier) gives \(Language.following([identifier]))")
}
precondition(Language.following(["ca-ES", "es-ES", "en-US"]) == .spanish)
precondition(Language.following(["ca-ES"]) == .english && Language.following([]) == .english)

// the picker lists each language once and finds it by either name, with or without accents
precondition(Language.allCases.count >= 25 && Set(Language.allCases.map(\.nativeName)).count == Language.allCases.count)
precondition(Set(Language.menuOrder) == Set(Language.allCases))
precondition(Language.menuOrder.first == .indonesian, "\(Language.menuOrder.map(\.nativeName))")
func found(_ query: String) -> Set<Language> { Set(Language.allCases.filter { $0.matches(query) }) }
for language in Language.allCases {
    precondition(found(language.nativeName).contains(language) && found(language.promptLanguageName.lowercased()).contains(language))
}
precondition(found("francais") == [.french] && found("ESPANOL") == [.spanish] && found("turkce") == [.turkish] && found("日本") == [.japanese])
precondition(found("chinese") == [.simplifiedChinese, .traditionalChinese] && found(" de ").contains(.german) && found("xyz").isEmpty)
precondition(found("") == Set(Language.allCases))

// every language's example parses, and the first ten kept theirs
for language in Language.allCases {
    for system in [CookingMeasurementSystem.metric, .usCustomary, nil] {
        let json = try JSONSerialization.jsonObject(with: Data(language.ingredientJSONExample(measurementSystem: system).utf8)) as! [String: [[String: String]]]
        precondition(json["ingredients"]!.count == 3 && json["ingredients"]!.allSatisfy { $0.values.allSatisfy { !$0.isEmpty } })
    }
}
precondition(Language.french.ingredientJSONExample(measurementSystem: nil)
    == #"{"ingredients":[{"quantity":"2","name":"poulet","variant":"blanc"},{"quantity":"2","name":"ail","variant":"gousse"},{"quantity":"1 c. à soupe","name":"huile d'olive"}]}"#)
precondition(Language.english.ingredientJSONExample(measurementSystem: .metric)
    == #"{"ingredients":[{"quantity":"400 g","name":"chicken","variant":"breast"},{"quantity":"2","name":"garlic","variant":"clove"},{"quantity":"15 ml","name":"olive oil"}]}"#)

// the system prompt names the language first and last, English included, and adds little to it
for language in Language.allCases {
    let prompt = TurboFieldfareBackend.generationSystemPrompt(
        framework: .bowls, language: language, measurementSystem: .metric, macroPromptMode: .full, preferences: nil
    )
    let lines = prompt.components(separatedBy: "\n")
    precondition(lines.first == language.promptOpening && lines.last == language.lineFormatReminder, language.rawValue)
    precondition(language.promptOpening.contains(language.promptLanguageName) && language.lineFormatReminder.contains(language.promptLanguageName))
    for marker in ["\nT: ", "\nS: ", "\nI:", "\nP:", "\nK:", "\nN: "] { precondition(prompt.contains(marker), marker) }
    precondition((language.promptOpening + language.lineFormatReminder).count < 240)
}

// a request can name the language to write in, and one that only names a cuisine does not
let asked: [(Language, String, Language?)] = [
    (.german, "lentil soup, write it in French", .french), (.english, "shrimp tacos filling, in Spanish please", .spanish),
    (.english, "write this in Italian with short steps", .italian), (.english, "Linsensuppe auf Deutsch", .german),
    (.german, "Suppe, bitte auf Französisch", .french), (.english, "sopa de lentejas en español", .spanish), (.english, "soupe en français", .french),
    (.japanese, "レンズ豆のスープ、フランス語で", .french), (.korean, "프랑스어로 써줘, 수프", .french), (.simplifiedChinese, "用法语写一个汤", .french),
    (.english, "dumplings in Chinese", .simplifiedChinese), (.traditionalChinese, "dumplings in Chinese", .traditionalChinese),
    (.traditionalChinese, "dumplings in Simplified Chinese", .simplifiedChinese), (.english, "fish soup in Norwegian", .norwegian),
    (.english, "French onion soup", nil), (.english, "chicken in Italian tomato sauce", nil), (.english, "beef stew in Dutch oven", nil),
    (.german, "Spanish omelette", nil), (.english, "Swedish meatballs in gravy", nil), (.english, "something Thai", nil), (.english, "", nil)
]
for (language, request, wanted) in asked {
    precondition(language.requested(in: request) == wanted, "\(request) asks for \(String(describing: language.requested(in: request)))")
}

// warming up and the real request build the same prompt in every language
URLProtocol.registerClass(Recorder.self)
var selections = RecipeSelections()
selections.toggle(base: "chicken", variant: "thigh", in: .protein)
selections.toggle("garlic", in: .aromatics)
for language in [Language.english, .german, .japanese, .hindi] {
    save(language.rawValue)
    Recorder.requests = []
    let backend = TurboFieldfareBackend()
    var drafted = selections
    drafted.customPrompt = "a"
    backend.prewarmGenerationPrefix(for: .bowls, selections: drafted)
    for _ in 0..<400 where !backend.hasWarmedPrefix { try await Task.sleep(for: .milliseconds(10)) }
    precondition(backend.hasWarmedPrefix, "the prompt never warmed")
    var typed = selections
    typed.customPrompt = "algo picante"
    _ = try await backend.generateRecipe(framework: .bowls, selections: typed, onPartialResponse: nil)
    precondition(Recorder.requests.count == 2)
    let (warm, real) = (Recorder.requests[0], Recorder.requests[1])
    precondition(warm[0] == real[0], "the system prompts differ in \(language)")
    precondition(real[1]["content"]!.hasPrefix(warm[1]["content"]!) && real[1]["content"]!.hasSuffix("algo picante"))
}

// an ingredient's text names the language at both ends too
for name in ["English", "Thai"] {
    let prompt = IngredientContextRequest(recipeText: "T: Rice", swapCandidates: [], ingredient: "rice", languageName: name).systemPrompt
    let lines = prompt.components(separatedBy: "\n")
    precondition(lines.first!.contains(name) && lines.last!.contains(name) && lines.last!.contains("Swap:"))
}

print("Recipe language checks passed for \(Language.allCases.count) languages")
SWIFT

swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Services/CookingMeasurementPreferenceStore.swift \
    Services/MacroCalculationsPreferenceStore.swift Services/RecipeGenerationLanguagePreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/Inference/*.swift Services/RecipeMarkdownRenderer.swift \
    Services/TurboFieldfare/TurboFieldfareBackend.swift "$out/main.swift" -o "$out/test"
cp Resources/IngredientFacts.json "$out/"
mkdir "$out/home"
CFFIXED_USER_HOME="$out/home" HOME="$out/home" "$out/test"

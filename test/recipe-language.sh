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
        let json = try JSONSerialization.jsonObject(with: Data(language.ingredientJSONExample(measurementSystem: system).utf8)) as! [String: Any]
        let ingredients = json["ingredients"] as! [[String: String]]
        precondition(json["servings"] as? Int == 4 && ingredients.count == 3 && ingredients.allSatisfy { $0.values.allSatisfy { !$0.isEmpty } })
    }
}
precondition(Language.french.ingredientJSONExample(measurementSystem: nil)
    == #"{"servings":4,"ingredients":[{"quantity":"2","name":"poulet","variant":"blanc"},{"quantity":"2","name":"ail","variant":"gousse"},{"quantity":"1 c. à soupe","name":"huile d'olive"}]}"#)
precondition(Language.english.ingredientJSONExample(measurementSystem: .metric)
    == #"{"servings":4,"ingredients":[{"quantity":"400 g","name":"chicken","variant":"breast"},{"quantity":"2","name":"garlic","variant":"clove"},{"quantity":"15 ml","name":"olive oil"}]}"#)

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
    precondition(prompt.contains(RecipeFramework.oilRule) && !prompt.contains("pepper, oil"), "the pantry staples name an oil")
    precondition(prompt.contains("\nI:\n1. amount | ingredient | cut or type\n2. amount | ingredient\nP:"), "the ingredient example names a food")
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

// an edit can ask for a translation
for (request, wanted) in [
    ("translate it to Spanish", .spanish), ("Translate this recipe into French.", .french), ("translate the Spanish title to English", .english), ("Change it to German", .german),
    ("übersetze das Rezept ins Spanische", .spanish), ("bitte ins Französische übersetzen", .french), ("traduce la receta al inglés", .english), ("traduis la recette en allemand", .german),
    ("переведи на испанский", .spanish), ("スペイン語に翻訳して", .spanish), ("스페인어로 번역해줘", .spanish), ("翻译成英语", .english), ("翻譯成英文", .english), ("przetłumacz na angielski", .english),
    ("change it to Italian sausage", nil), ("swap the beef for Polish sausage", nil), ("make it more Thai", nil), ("turn it into a French toast", nil), ("change the bread to French bread", nil)
] as [(String, Language?)] {
    precondition(Language.german.requested(in: request) == wanted, "\(request) asks for \(String(describing: Language.german.requested(in: request)))")
}

// an edit keeps the recipe's own language, whatever the settings say
func written(_ title: String, _ summary: String, _ steps: [String], ingredients: [String] = []) -> GeneratedRecipe {
    GeneratedRecipe(title: title, summary: summary, macros: nil, ingredients: ingredients, steps: steps, tips: [])
}
let recipes: [(Language, GeneratedRecipe)] = [
    (.english, written("Garlic rice", "A quick side.", ["Cook the rice.", "Stir in the garlic."])),
    (.english, written("Pad kra pao with nam pla", "Thai basil chicken with jasmine rice.", ["Fry the garlic and chiles.", "Add the kecap manis and serve over rice."])),
    (.english, written("Boeuf bourguignon", "Coq au vin's cousin, with lardons and a bouquet garni.", ["Brown the lardons in the cocotte.", "Deglaze with Pinot Noir, then braise sous vide."])),
    (.english, written("Spaghetti aglio e olio", "Pasta al dente with peperoncino and Parmigiano Reggiano.", ["Boil the spaghetti until al dente.", "Toss with the olive oil and prezzemolo."])),
    (.english, written("Tacos al pastor", "Carne asada tacos with salsa verde, pico de gallo and queso fresco.", ["Char the tortillas on the comal.", "Top with the cilantro and cebolla."])),
    (.english, written("Smørrebrød", "Danish rugbrød with gravlax and remoulade.", ["Butter the rugbrød.", "Top it with the gravlax and dill."])),
    (.english, written("Pho bo", "Bánh phở with nước mắm, hoisin and rau thơm.", ["Simmer the bones with the star anise.", "Ladle over the bánh phở."])),
    (.english, written("Okonomiyaki", "Osaka-style with katsuobushi, aonori and beni shoga.", ["Whisk the dashi into the flour.", "Fry until crisp, then top with tonkatsu sauce."])),
    (.english, written("Käsespätzle", "Swabian Spätzle with Bergkäse and Röstzwiebeln.", ["Press the Spätzle into the water.", "Layer with Bergkäse."])),
    (.german, written("Pulled Pork Burger", "Low and slow BBQ mit Coleslaw und Brioche Buns.", ["Das Pulled Pork mit BBQ Rub einreiben.", "Auf den Buns mit Coleslaw servieren."])),
    (.french, written("Cheeseburger smash", "Burgers façon diner avec cheddar et pickles.", ["Écraser les steaks sur le grill.", "Servir dans les buns avec la sauce burger."])),
    (.spanish, written("Arroz con ajo", "Una guarnición rápida.", ["Cocina el arroz.", "Añade el ajo y mezcla."])), (.french, written("Riz à l'ail", "Un accompagnement rapide.", ["Cuire le riz.", "Ajouter l'ail et mélanger."])),
    (.german, written("Knoblauchreis", "Eine schnelle Beilage.", ["Den Reis kochen.", "Den Knoblauch unterrühren."])), (.italian, written("Riso all'aglio", "Un contorno veloce.", ["Cuoci il riso.", "Aggiungi l'aglio e mescola."])),
    (.portuguese, written("Arroz com alho", "Um acompanhamento rápido.", ["Cozinhe o arroz.", "Junte o alho e misture."])), (.dutch, written("Knoflookrijst", "Een snel bijgerecht.", ["Kook de rijst.", "Roer de knoflook erdoor."])),
    (.japanese, written("ガーリックライス", "手早く作れる副菜。", ["ご飯を炊く。", "にんにくを加えて混ぜる。"])), (.korean, written("마늘밥", "빠르게 만드는 반찬.", ["밥을 짓는다.", "마늘을 넣고 섞는다."])),
    (.simplifiedChinese, written("蒜香米饭", "简单快手的配菜。", ["将米饭煮熟。", "加入大蒜，搅拌均匀。"])), (.traditionalChinese, written("蒜香米飯", "簡單快手的配菜。", ["將米飯煮熟。", "加入大蒜，攪拌均勻。"])),
    (.polish, written("Ryż z czosnkiem", "Szybki dodatek.", ["Ugotuj ryż.", "Dodaj czosnek i wymieszaj."])), (.swedish, written("Vitlöksris", "Ett snabbt tillbehör.", ["Koka riset.", "Rör ner vitlöken."])),
    (.danish, written("Hvidløgsris", "Et hurtigt tilbehør til aftensmaden.", ["Kog risene, og lad dem hvile.", "Rør hvidløget i, og smag til med salt."])),
    (.norwegian, written("Hvitløksris", "Et raskt tilbehør til middagen.", ["Kok risen, og la den hvile.", "Rør inn hvitløken, og smak til med salt."])),
    (.finnish, written("Valkosipuliriisi", "Nopea lisuke.", ["Keitä riisi.", "Sekoita valkosipuli joukkoon."])), (.czech, written("Česneková rýže", "Rychlá příloha.", ["Uvařte rýži.", "Přidejte česnek a promíchejte."])),
    (.romanian, written("Orez cu usturoi", "O garnitură rapidă.", ["Fierbeți orezul.", "Adăugați usturoiul și amestecați."])), (.turkish, written("Sarımsaklı pilav", "Hızlı bir garnitür.", ["Pirinci pişirin.", "Sarımsağı ekleyip karıştırın."])),
    (.russian, written("Рис с чесноком", "Быстрый гарнир.", ["Сварите рис.", "Добавьте чеснок и перемешайте."])), (.ukrainian, written("Рис із часником", "Швидкий гарнір.", ["Зваріть рис.", "Додайте часник і перемішайте."])),
    (.indonesian, written("Nasi bawang putih", "Lauk yang cepat dibuat.", ["Masak nasi sampai matang.", "Tambahkan bawang putih dan aduk."])), (.vietnamese, written("Cơm tỏi", "Món ăn kèm nhanh gọn.", ["Nấu cơm.", "Thêm tỏi và trộn đều."])),
    (.thai, written("ข้าวกระเทียม", "เครื่องเคียงทำง่าย", ["หุงข้าว", "ใส่กระเทียมแล้วคนให้เข้ากัน"])), (.hindi, written("लहसुन चावल", "झटपट बनने वाली डिश।", ["चावल पकाएं।", "लहसुन डालकर मिलाएं।"]))
]
precondition(Set(recipes.map(\.0)) == Set(Language.allCases))
var misread: [String] = []
for settings in [Language.english, .spanish, .traditionalChinese] {
    save(settings.rawValue)
    for (language, recipe) in recipes {
        let found = Store.language(forEditing: recipe, request: "add more garlic")
        if found != language { misread.append("\(recipe.title) reads as \(found) with \(settings) in the settings") }
        // a language the request names still wins
        precondition(Store.language(forEditing: recipe, request: "translate it to Korean") == .korean, recipe.title)
    }
}
precondition(misread.isEmpty, "\n" + misread.joined(separator: "\n"))
// a recipe with too little to go on is left to the settings
for settings in [Language.english, .spanish, .danish, .simplifiedChinese] {
    save(settings.rawValue)
    for recipe in [written("", "", []), written("Pho", "", []), written("123", "", ["4"])] {
        let found = Store.language(forEditing: recipe, request: "add more garlic")
        precondition(found == settings, "\(recipe.title) reads as \(found) with \(settings) in the settings")
    }
}

// the edit sent to the model names the recipe's language and not the one in the settings
URLProtocol.registerClass(Recorder.self)
save("english")
for (request, language) in [("ajoute du thym", Language.french), ("translate it to Spanish", .spanish)] {
    Recorder.requests = []
    let recipe = recipes.first { $0.0 == .french }!.1
    _ = try? await TurboFieldfareBackend().editRecipe(recipe, framework: .bowls, editPrompt: request)
    precondition(Recorder.requests[0][0]["content"]!.hasPrefix(language.promptOpening), Recorder.requests[0][0]["content"]!)
}

// warming up and the real request build the same prompt in every language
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

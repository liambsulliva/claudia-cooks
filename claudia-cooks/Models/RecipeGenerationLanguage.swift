//
//  RecipeGenerationLanguage.swift
//  claudia-cooks
//

import Foundation
import NaturalLanguage

//! raw values are saved in the settings, so a renamed case loses the user's choice
enum RecipeGenerationLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english, spanish, french, german, italian, portuguese, japanese, korean, simplifiedChinese, dutch
    case traditionalChinese, polish, swedish, danish, norwegian, finnish, czech, romanian, turkish
    case russian, ukrainian, indonesian, vietnamese, thai, hindi

    var id: String { rawValue }

    static let `default` = RecipeGenerationLanguage.english

    private struct Details {
        let code: String
        let nativeName: String
        let englishName: String
        //* the words of the example in each prompt
        let chicken: String, breast: String, garlic: String, clove: String, oil: String, spoonful: String
    }

    private var details: Details {
        func details(
            _ code: String, _ nativeName: String, _ englishName: String,
            _ chicken: String, _ breast: String, _ garlic: String, _ clove: String, _ oil: String, _ spoonful: String
        ) -> Details {
            Details(
                code: code, nativeName: nativeName, englishName: englishName,
                chicken: chicken, breast: breast, garlic: garlic, clove: clove, oil: oil, spoonful: spoonful
            )
        }

        return switch self {
        case .english: details("en", "English", "English", "chicken", "breast", "garlic", "clove", "olive oil", "1 tbsp")
        case .spanish: details("es", "Español", "Spanish", "pollo", "pechuga", "ajo", "diente", "aceite de oliva", "1 cucharada")
        case .french: details("fr", "Français", "French", "poulet", "blanc", "ail", "gousse", "huile d'olive", "1 c. à soupe")
        case .german: details("de", "Deutsch", "German", "Hähnchen", "Brust", "Knoblauch", "Zehe", "Olivenöl", "1 EL")
        case .italian: details("it", "Italiano", "Italian", "pollo", "petto", "aglio", "spicchio", "olio d'oliva", "1 cucchiaio")
        case .portuguese: details("pt", "Português", "Portuguese", "frango", "peito", "alho", "dente", "azeite", "1 colher de sopa")
        case .japanese: details("ja", "日本語", "Japanese", "鶏肉", "胸肉", "にんにく", "片", "オリーブオイル", "大さじ1")
        case .korean: details("ko", "한국어", "Korean", "닭고기", "가슴살", "마늘", "쪽", "올리브 오일", "1큰술")
        case .simplifiedChinese: details("zh-Hans", "简体中文", "Simplified Chinese", "鸡肉", "鸡胸肉", "大蒜", "瓣", "橄榄油", "1汤匙")
        case .traditionalChinese: details("zh-Hant", "繁體中文", "Traditional Chinese", "雞肉", "雞胸肉", "大蒜", "瓣", "橄欖油", "1大匙")
        case .dutch: details("nl", "Nederlands", "Dutch", "kip", "borst", "knoflook", "teen", "olijfolie", "1 el")
        case .polish: details("pl", "Polski", "Polish", "kurczak", "pierś", "czosnek", "ząbek", "oliwa z oliwek", "1 łyżka")
        case .swedish: details("sv", "Svenska", "Swedish", "kyckling", "bröst", "vitlök", "klyfta", "olivolja", "1 msk")
        case .danish: details("da", "Dansk", "Danish", "kylling", "bryst", "hvidløg", "fed", "olivenolie", "1 spsk")
        case .norwegian: details("nb", "Norsk", "Norwegian", "kylling", "bryst", "hvitløk", "fedd", "olivenolje", "1 ss")
        case .finnish: details("fi", "Suomi", "Finnish", "kana", "rintafilee", "valkosipuli", "kynsi", "oliiviöljy", "1 rkl")
        case .czech: details("cs", "Čeština", "Czech", "kuře", "prsa", "česnek", "stroužek", "olivový olej", "1 lžíce")
        case .romanian: details("ro", "Română", "Romanian", "pui", "piept", "usturoi", "cățel", "ulei de măsline", "1 lingură")
        case .turkish: details("tr", "Türkçe", "Turkish", "tavuk", "göğüs", "sarımsak", "diş", "zeytinyağı", "1 yemek kaşığı")
        case .russian: details("ru", "Русский", "Russian", "курица", "грудка", "чеснок", "зубчик", "оливковое масло", "1 ст. л.")
        case .ukrainian: details("uk", "Українська", "Ukrainian", "курка", "грудка", "часник", "зубчик", "оливкова олія", "1 ст. л.")
        case .indonesian: details("id", "Bahasa Indonesia", "Indonesian", "ayam", "dada", "bawang putih", "siung", "minyak zaitun", "1 sdm")
        case .vietnamese: details("vi", "Tiếng Việt", "Vietnamese", "thịt gà", "ức", "tỏi", "tép", "dầu ô liu", "1 muỗng canh")
        case .thai: details("th", "ไทย", "Thai", "ไก่", "อก", "กระเทียม", "กลีบ", "น้ำมันมะกอก", "1 ช้อนโต๊ะ")
        case .hindi: details("hi", "हिन्दी", "Hindi", "चिकन", "ब्रेस्ट", "लहसुन", "कली", "जैतून का तेल", "1 बड़ा चम्मच")
        }
    }

    var nativeName: String { details.nativeName }
    var promptLanguageName: String { details.englishName }
    var recognizerLanguage: NLLanguage { NLLanguage(rawValue: details.code) }
    var locale: Locale { Locale(identifier: details.code) }

    // MARK: - Settings

    //* every language, ordered by its own name
    static let menuOrder = allCases.sorted {
        $0.nativeName.compare($1.nativeName, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")) == .orderedAscending
    }

    //* finds a language by its own name, its English name or its code, with or without accents
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [nativeName, promptLanguageName].contains {
            $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
        } || details.code.caseInsensitiveCompare(query) == .orderedSame
    }

    //* the first of the Mac's languages that recipes can be written in
    static func following(_ preferredLanguages: [String] = Locale.preferredLanguages) -> RecipeGenerationLanguage {
        preferredLanguages.lazy.compactMap(Self.init(localeIdentifier:)).first ?? .default
    }

    init?(localeIdentifier: String) {
        // the full form names the script that zh-TW and zh-HK leave out
        let parts = Locale.Language(identifier: localeIdentifier).maximalIdentifier.split(separator: "-").map(String.init)
        guard let code = parts.first else { return nil }
        let wanted = switch code {
        case "zh", "yue": "zh-" + (parts.dropFirst().first ?? "Hans")
        case "no", "nn": "nb"
        default: code
        }
        guard let language = Self.allCases.first(where: { $0.details.code == wanted }) else { return nil }
        self = language
    }

    // MARK: - Requests

    //* the language a request asks to be answered in, as in "lentil soup, write it in French"
    //! the model ignores such a request or mixes two languages, so the prompt has to name the language itself
    func requested(in request: String) -> RecipeGenerationLanguage? {
        let found = Self.requestPatterns.lazy.compactMap { $0.groups(in: request)?.last ?? nil }.first
        guard let name = found?.lowercased(), let language = Self.namesInAllLanguages[name] else { return nil }
        // plain "Chinese" leaves the script to the settings
        return language == .simplifiedChinese && self == .traditionalChinese && !name.contains("simplified") && !name.contains("简体") ? self : language
    }

    //* each language's name as every other one writes it
    private static let namesInAllLanguages: [String: RecipeGenerationLanguage] = {
        var names: [String: RecipeGenerationLanguage] = [:]
        for language in allCases {
            names[language.promptLanguageName.lowercased()] = language
            names[language.nativeName.lowercased()] = language
        }
        for speaker in allCases {
            let locale = Locale(identifier: speaker.details.code)
            for language in allCases {
                let code = language == .norwegian ? "no" : String(language.details.code.prefix(2))
                guard let name = locale.localizedString(forLanguageCode: code)?.lowercased(), names[name] == nil else { continue }
                names[name] = language
            }
        }
        return names
    }()

    private static let requestPatterns: [ModelPattern] = {
        let names = namesInAllLanguages.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let asked = "(?:in|en|em|auf|op|in het|på|pe|dalam|bằng)\\s+(\(names))(?!\\p{L})"
        return [
            // "in French" ends its clause, where "in French butter" goes on
            "(?<!\\p{L})\(asked)(?=\\s*(?:$|[.,;:!?)]|please|bitte|por favor|s'il|per favore|and\\s|und\\s))",
            "(?<!\\p{L})(?:writ|schreib|escrib|escrev|écri|scriv|skriv|schrijf)\\p{L}*\\s[^.\\n]{0,24}?\(asked)",
            "(\(names))(?:で(?!す)|으로|로)",
            "用\\s?(\(names))",
            // "translate it to Spanish", where an ending can follow the name as in "ins Spanische"
            "(?<!\\p{L})(?:translat|übersetz|tradu[czi]|vertaal|przetłumacz|översätt|oversæt|oversett|käännä|přelož|tradu|перевед|переклад|terjemah|dịch)\\p{L}*\\s[^.\\n]{0,48}?"
                + "(?<!\\p{L})(?:to|into|in|al|a|en|em|para|au|ins|na|do|till|til|naar het|naar|în|на|ke|ke bahasa|ke dalam|sang)\\s+(?:l['’]|o\\s)?(\(names))\\p{L}{0,3}(?!\\p{L})",
            "(?<!\\p{L})(?:ins|in das|al|naar het|naar)\\s+(\(names))\\p{L}{0,3}\\s+(?:übersetz|vertal|tradu)",
            "(?<!\\p{L})(?:change|switch|convert|turn)\\s(?:it|this|everything|the\\s(?:whole\\s)?(?:recipe|language)|the\\stext)\\s(?:in)?to\\s(\(names))(?=\\s*(?:$|[.,;:!?)]))",
            "(\(names))(?:に|へ)\\s?(?:翻訳|訳)",
            "(?:翻译|翻譯|译|譯|改)(?:成|为|為)\\s?(\(names))"
        ].map { ModelPattern($0) }
    }()

    // MARK: - Prompts

    //* the first line of every system prompt that writes a recipe
    var promptOpening: String {
        "Write in \(promptLanguageName), whatever language the request is typed in, unless it names another language to write in."
    }

    //* goes last in a prompt that asks for marker lines
    var lineFormatReminder: String {
        "Write everything after a marker in \(promptLanguageName). Keep the markers in English."
    }

    //* goes last in a prompt that asks for edit lines
    var editLineReminder: String {
        "Write all new text in \(promptLanguageName). Keep the edit verbs and line markers in English."
    }

    //* goes beside the format in a prompt that asks for JSON or for tool calls
    var jsonReminder: String {
        "Write every text value in \(promptLanguageName). Keep JSON keys and tool names in English exactly as given."
    }

    //* the app lists its ingredients in English whatever the recipe's language is
    var ingredientTranslationNote: String? {
        self == .english
            ? nil
            : "Selected ingredients are listed in English. Write each \"name\" and \"variant\" in natural \(promptLanguageName) cooking terms."
    }

    // MARK: - Prompt examples

    //* one optional section, whose heading the model copies in whatever language it stands here
    var sectionExample: String {
        switch self {
        case .english: "Storage: Chill overnight"
        case .spanish: "Conservación: Refrigerar toda la noche"
        case .french: "Conservation: Réfrigérer une nuit"
        case .german: "Aufbewahrung: Über Nacht kalt stellen"
        case .italian: "Conservazione: In frigo per una notte"
        case .portuguese: "Conservação: Refrigerar durante a noite"
        case .japanese: "保存方法: 冷蔵庫で一晩置く"
        case .korean: "보관: 하룻밤 냉장 보관"
        case .simplifiedChinese: "保存: 冷藏过夜"
        case .traditionalChinese: "保存: 冷藏過夜"
        case .dutch: "Bewaren: Een nacht in de koelkast"
        case .polish: "Przechowywanie: Na noc do lodówki"
        case .swedish: "Förvaring: Kyl över natten"
        case .danish: "Opbevaring: På køl natten over"
        case .norwegian: "Oppbevaring: Kjøles over natten"
        case .finnish: "Säilytys: Jääkaapissa yön yli"
        case .czech: "Uchovávání: Přes noc v lednici"
        case .romanian: "Păstrare: La frigider peste noapte"
        case .turkish: "Saklama: Bir gece buzdolabında"
        case .russian: "Хранение: Ночь в холодильнике"
        case .ukrainian: "Зберігання: Ніч у холодильнику"
        case .indonesian: "Penyimpanan: Dinginkan semalaman"
        case .vietnamese: "Bảo quản: Để tủ lạnh qua đêm"
        case .thai: "การเก็บรักษา: แช่เย็นข้ามคืน"
        case .hindi: "भंडारण: रात भर फ्रिज में रखें"
        }
    }

    var ingredientNameFieldExample: String { details.chicken }
    var ingredientVariantFieldExample: String { details.breast }

    //! the model copies a main ingredient from here into recipes that never asked for it
    func ingredientLinesExample(measurementSystem: CookingMeasurementSystem?) -> String {
        let words = details
        let isMetric = measurementSystem == .metric
        return """
        1. \(isMetric ? "30 ml" : words.spoonful) | \(words.oil)
        2. \(isMetric ? "10 g" : words.spoonful) | \(words.garlic) | \(words.clove)
        """
    }

    func ingredientJSONExample(measurementSystem: CookingMeasurementSystem?) -> String {
        let words = details
        let isMetric = measurementSystem == .metric
        return #"{"servings":4,"ingredients":[{"quantity":"\#(isMetric ? "400 g" : "2")","name":"\#(words.chicken)","variant":"\#(words.breast)"},"#
            + #"{"quantity":"2","name":"\#(words.garlic)","variant":"\#(words.clove)"},"#
            + #"{"quantity":"\#(isMetric ? "15 ml" : words.spoonful)","name":"\#(words.oil)"}]}"#
    }
}

//* what the settings save, a language or whichever one the Mac is set to
enum RecipeLanguageChoice: Hashable, RawRepresentable, Sendable {
    case mac
    case language(RecipeGenerationLanguage)

    init?(rawValue: String) {
        if rawValue == "mac" {
            self = .mac
        } else if let language = RecipeGenerationLanguage(rawValue: rawValue) {
            self = .language(language)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .mac: "mac"
        case .language(let language): language.rawValue
        }
    }

    var language: RecipeGenerationLanguage {
        switch self {
        case .mac: .following()
        case .language(let language): language
        }
    }
}

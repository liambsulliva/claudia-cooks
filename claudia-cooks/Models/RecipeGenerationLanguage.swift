//
//  RecipeGenerationLanguage.swift
//  claudia-cooks
//

import Foundation

//! raw values are saved in the settings, so a renamed case loses the user's choice
enum RecipeGenerationLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english, spanish, french, german, italian, portuguese, japanese, korean, simplifiedChinese, dutch
    case traditionalChinese, polish, swedish, danish, norwegian, finnish, czech, hungarian, romanian, greek, turkish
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
        case .hungarian: details("hu", "Magyar", "Hungarian", "csirke", "mell", "fokhagyma", "gerezd", "olívaolaj", "1 evőkanál")
        case .romanian: details("ro", "Română", "Romanian", "pui", "piept", "usturoi", "cățel", "ulei de măsline", "1 lingură")
        case .greek: details("el", "Ελληνικά", "Greek", "κοτόπουλο", "στήθος", "σκόρδο", "σκελίδα", "ελαιόλαδο", "1 κ.σ.")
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

    var ingredientNameFieldExample: String { details.chicken }
    var ingredientVariantFieldExample: String { details.breast }

    func ingredientLinesExample(measurementSystem: CookingMeasurementSystem?) -> String {
        let words = details
        let isMetric = measurementSystem == .metric
        return """
        1. \(isMetric ? "450 g" : "1 lb") | \(words.chicken) | \(words.breast)
        2. \(isMetric ? "30 ml" : words.spoonful) | \(words.oil)
        """
    }

    func ingredientJSONExample(measurementSystem: CookingMeasurementSystem?) -> String {
        let words = details
        let isMetric = measurementSystem == .metric
        return #"{"ingredients":[{"quantity":"\#(isMetric ? "400 g" : "2")","name":"\#(words.chicken)","variant":"\#(words.breast)"},"#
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

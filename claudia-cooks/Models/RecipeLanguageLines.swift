//
//  RecipeLanguageLines.swift
//  claudia-cooks
//

import Foundation

//* puts the lines a model wrote into the recipe's language where the model leaves English behind
enum RecipeLanguageLines {
    // MARK: - Edits

    //* asksForLanguage says that the request named the language, and isComplete is false while the reply streams in
    static func edits(
        _ calls: [RecipeEditToolCall], of recipe: GeneratedRecipe, in language: RecipeGenerationLanguage,
        asksForLanguage: Bool, isComplete: Bool
    ) -> [RecipeEditToolCall] {
        guard language != .english || asksForLanguage else { return calls }
        var calls = calls.map { call in
            guard isIngredient(call), let entry = call.arguments.ingredientEntry ?? call.arguments.to.map(GeneratedIngredient.fromIngredientLine) else {
                return call
            }
            return replacing(call, with: entry.written(in: language))
        }
        // "add a wine tip in Spanish" names a language too, but only a translation writes the steps again
        let stepCount = calls.count { $0.name.hasSuffix("_step") }
        guard asksForLanguage, stepCount > 0, stepCount * 2 >= recipe.steps.count else { return calls }

        for index in calls.indices where ["_step", "_tip", "_section"].contains(where: calls[index].name.hasSuffix) {
            calls[index].arguments.to = calls[index].arguments.to.map { text($0, in: language) }
        }
        pairSections(in: &calls, of: recipe, isComplete: isComplete)

        // a line that reads the same in both languages but for its unit gets no edit from the model
        let edited = Set(calls.filter { $0.name.hasSuffix("_ingredient") && !$0.name.hasPrefix("add") }.compactMap(\.arguments.index))
        for (index, entry) in recipe.ingredientEntries.enumerated() where !edited.contains(index + 1) {
            let written = entry.written(in: language)
            guard written.displayLine != entry.displayLine else { continue }
            let call = RecipeEditToolCall(name: "replace_ingredient", arguments: RecipeEditToolArguments(index: index + 1))
            calls.append(replacing(call, with: written))
        }
        return calls
    }

    private static func isIngredient(_ call: RecipeEditToolCall) -> Bool {
        call.name.hasSuffix("_ingredient") && !call.name.hasPrefix("remove") && !call.name.hasPrefix("delete")
    }

    private static func replacing(_ call: RecipeEditToolCall, with entry: GeneratedIngredient) -> RecipeEditToolCall {
        var call = call
        call.arguments.ingredientEntry = entry
        call.arguments.to = entry.displayLine
        return call
    }

    //* a translated heading matches no old one, so the sections go by their order when there are as many of them
    //! with fewer new sections there is no telling which old one is missing, so all of them stay
    private static func pairSections(in calls: inout [RecipeEditToolCall], of recipe: GeneratedRecipe, isComplete: Bool) {
        let old = recipe.figureLines.filter { !RecipeSection(line: $0).body.isEmpty }
        let new = calls.indices.filter {
            calls[$0].name.hasSuffix("_section") && !calls[$0].name.hasPrefix("remove") && !calls[$0].name.hasPrefix("delete")
        }
        guard isComplete ? new.count == old.count : new.count <= old.count else { return }
        for (index, line) in zip(new, old) {
            calls[index].name = "replace_section"
            calls[index].arguments.index = nil
            calls[index].arguments.from = line
        }
    }

    // MARK: - Units

    //* an amount with its English unit in the recipe's language, as in 2 tazas for 2 cups
    static func amount(_ quantity: String, in language: RecipeGenerationLanguage) -> String {
        let start = RecipeAmount.afterLead(quantity[...])
        guard let amount = RecipeAmount.leading(start), let unit = written(amount, from: start.startIndex, in: quantity, language: language) else { return quantity }
        return quantity[..<start.startIndex] + unit.text + quantity[unit.end...]
    }

    //* the same for each amount in a sentence
    static func text(_ text: String, in language: RecipeGenerationLanguage) -> String {
        guard language != .english else { return text }
        var result = ""
        var cursor = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            guard RecipeServingsScaler.opensAmount(at: index, in: text), let amount = RecipeAmount.leading(text[index...]) else {
                index = text.index(after: index)
                continue
            }
            if let unit = written(amount, from: index, in: text, language: language) {
                result += text[cursor..<index] + unit.text
                cursor = unit.end
                index = unit.end
            } else {
                index = max(amount.numberEnd, text.index(after: index))
            }
        }
        return result + text[cursor...]
    }

    private static let clove = ModelPattern(#"^\s*cloves?(?!\p{L})"#)

    private static func written(
        _ amount: RecipeAmount, from start: String.Index, in text: String, language: RecipeGenerationLanguage
    ) -> (text: String, end: String.Index)? {
        let number = String(text[start..<amount.numberEnd])
        let value = amount.high?.value ?? amount.low.value
        let words = language.chipWords
        if let unit = amount.unit {
            //! a single letter such as c or t can be a word of the other language
            guard !unit.isLocal, !unit.isHyphenated, unit.word.count > 1, let chipUnit = unit.unit.chipUnit, let name = words.name(of: chipUnit, value: value),
                  name.replacing("#", with: "").lowercased() != unit.word.lowercased() else { return nil }
            // every language written in Latin letters shares g and ml
            guard !unit.unit.isMetric || words.name(of: .gram, value: 1) != "g" else { return nil }
            return (joined(number, name), unit.word.count < 5 && unit.endWithStop < text.endIndex ? unit.endWithStop : unit.end)
        }
        guard let forms = cloves[language], let word = clove.groups(in: String(text[amount.numberEnd...].prefix(12)))?[0] else { return nil }
        return (joined(number, words.form(of: forms.components(separatedBy: "/"), value: value)), text.index(amount.numberEnd, offsetBy: word.count))
    }

    private static func joined(_ number: String, _ name: String) -> String {
        name.contains("#") ? name.replacing("#", with: number) : number + " " + name
    }

    //* the one counted part the model leaves in English, in the forms that ChipWords uses for units
    private static let cloves: [RecipeGenerationLanguage: String] = [
        .spanish: "diente/dientes", .french: "gousse/gousses", .german: "Zehe/Zehen", .italian: "spicchio/spicchi", .portuguese: "dente/dentes",
        .japanese: "#片", .korean: "#쪽", .simplifiedChinese: "#瓣", .traditionalChinese: "#瓣", .dutch: "teentje/teentjes",
        .polish: "ząbek/ząbki/ząbków/ząbka", .swedish: "klyfta/klyftor", .danish: "fed", .norwegian: "fedd", .finnish: "kynsi/kynttä",
        .czech: "stroužek/stroužky/stroužků/stroužku", .romanian: "cățel/căței", .turkish: "diş", .russian: "зубчик/зубчика/зубчиков/зубчика",
        .ukrainian: "зубчик/зубчики/зубчиків/зубчика", .indonesian: "siung", .vietnamese: "tép", .thai: "กลีบ", .hindi: "कली/कलियाँ"
    ]

    // MARK: - Lines

    private static let linkWords: [RecipeGenerationLanguage: String] = [.spanish: "de", .french: "de", .italian: "di", .portuguese: "de"]

    //* a line in a language that says "2 dientes de ajo, picado" where English says "2 minced garlic cloves", or nil in any other
    static func line(quantity: String, name: String, variant: String, in language: RecipeGenerationLanguage) -> String? {
        guard let link = linkWords[language] else { return nil }
        let isNamed = Set(words(variant)).isSubset(of: words(name))
        let food = isNamed ? name : "\(name), \(variant)"
        guard !quantity.isEmpty else { return food }
        if trailingAmounts.contains(quantity.lowercased()) { return "\(food), \(quantity.lowercased())" }
        guard !endsInLink(quantity), !opensWithLink(name), isMeasured(quantity) else { return joined(quantity, before: food) }
        return isElided(name, in: language) ? "\(quantity) d'\(food)" : "\(quantity) \(link) \(food)"
    }

    //* an amount and its food, which "2 gousses d'" joins without a space
    static func joined(_ quantity: String, before food: String) -> String {
        quantity.hasSuffix("d'") || quantity.hasSuffix("d’") ? quantity + food : quantity + " " + food
    }

    private static let trailingAmounts: Set<String> = [
        "al gusto", "a gusto", "opcional", "para servir", "para decorar", "au goût", "à votre goût", "selon le goût", "facultatif", "pour servir",
        "pour décorer", "quanto basta", "q.b.", "q.b", "qb", "facoltativo", "per servire", "per guarnire", "a gosto", "para polvilhar"
    ]

    private static let opening = ModelPattern(#"^(?:d['’]|(?:de|du|des|del|di|dei|degli|della|delle|dello|do|da|dos|das)\s|dell['’])"#)
    private static let ending = ModelPattern(#"(?:^|\s)(?:de|di|d['’]|of)$"#)

    private static func opensWithLink(_ name: String) -> Bool { opening.matches(name) }
    private static func endsInLink(_ quantity: String) -> Bool { ending.matches(quantity) }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    //* whether an amount measures or portions its food, where a plain count such as 2 or 2 grandes takes no "de"
    private static func isMeasured(_ quantity: String) -> Bool {
        if RecipeAmount.leading(RecipeAmount.afterLead(quantity[...]))?.unit != nil { return true }
        let words = words(quantity)
        return words.contains { RecipeAmount.portions.contains($0) || portions.contains($0) || RecipeUnit.leading($0[...]).map { $0.isLocal } == true }
    }

    //* portions past the ones every line reader knows, since words such as pot and costa are also food names
    private static let portions: Set<String> = Set("""
    rebanada rebanadas rodaja rodajas loncha lonchas ramita ramitas rama ramas hoja hojas puñado puñados trozo trozos tallo tallos paquete paquetes \
    cabeza cabezas chorrito chorro gota gotas bote botes tarro tarros vaso vasos docena sobre sobres \
    tranche tranches rondelle rondelles botte bottes bouquet bouquets branche branches feuille feuilles poignée poignées morceau morceaux tige tiges \
    paquet paquets tête têtes filet noix goutte gouttes pot pots verre verres sachet sachets douzaine conserve conserves \
    fetta fette mazzo mazzi mazzetto mazzetti rametto rametti foglia foglie manciata manciate gambo gambi costa coste pezzo pezzi confezione confezioni \
    scatola scatole filo goccia gocce vasetto vasetti bicchiere bicchieri bustina bustine testa dozzina pizzichi lattine barattolo barattoli \
    fatia fatias ramo ramos raminho raminhos folha folhas maço maços punhado punhados pedaço pedaços talo talos pacote pacotes cabeça cabeças \
    fio copo copos dúzia pitadas
    """.split(separator: " ").map(String.init))

    //* the h of huile is silent and the one of haricot isn't
    private static let silentH = ["huil", "herb", "huitre", "hibiscus", "hysope", "hydromel"]

    //* Italian writes di before most vowels, but d'aglio, d'acqua and d'olio
    private static let italianElided: Set<String> = ["aglio", "acqua", "olio"]

    private static func isElided(_ name: String, in language: RecipeGenerationLanguage) -> Bool {
        if language == .italian { return words(name).first.map(italianElided.contains) ?? false }
        guard language == .french else { return false }
        let name = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
        guard let first = name.first else { return false }
        return "aeiouœæ".contains(first) || silentH.contains(where: name.hasPrefix)
    }
}

extension GeneratedIngredient {
    //* the ingredient as a line of a recipe in that language, with its unit in the language too
    func written(in language: RecipeGenerationLanguage) -> GeneratedIngredient {
        var written = self
        written.language = language == .english ? nil : language
        if language != .english { written.quantity = quantity.map { RecipeLanguageLines.amount($0, in: language) } }
        return written
    }
}

extension GeneratedRecipe {
    //* marks a recipe the model has just written as one in that language
    mutating func write(in language: RecipeGenerationLanguage) {
        self.language = language
        guard language != .english, !ingredientEntries.isEmpty else { return }
        applyStructuredIngredientEntries(ingredientEntries.map { $0.written(in: language) })
    }
}

private extension RecipeUnit {
    var chipUnit: ChipMeasure.Unit? {
        switch self {
        case .gram: .gram
        case .kilogram: .kilogram
        case .milliliter: .milliliter
        case .liter: .liter
        case .centimeter: .centimeter
        case .millimeter: .millimeter
        case .ounce: .ounce
        case .pound: .pound
        case .teaspoon: .teaspoon
        case .tablespoon: .tablespoon
        case .fluidOunce: .fluidOunce
        case .cup: .cup
        case .pint: .pint
        case .quart: .quart
        case .gallon: .gallon
        case .inch: .inch
        case .centiliter, .deciliter, .metricPound: nil
        }
    }
}

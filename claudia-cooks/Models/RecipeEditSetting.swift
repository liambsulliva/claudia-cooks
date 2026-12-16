//
//  RecipeEditSetting.swift
//  claudia-cooks
//

import Foundation

//* reads the edits that name a serving count or a unit system and leave the arithmetic to the app, such as "set servings: 8"
enum RecipeEditSetting {
    static let names: Set<String> = ["scale_servings", "set_units"]

    private static let filler = #"(?:(?:the|this|all|whole|recipe|number|of|to|it|everything|unit|measurement|ingredients?|amounts?)\s+)*"#
    private static let named = ModelPattern(
        #"^(\p{L}+)\s+"# + filler + #"?(\p{L}{2,24})(?:\s+(?:count|systems?|units?))?\s*([:：︰=]|->|→|=>|\b(?:to|as|for|from|into|in)\b|(?=\d))\s*[:：]?\s*(.+)$"#
    )
    private static let scaled = ModelPattern(#"^(?:scale|resize)\s+(?:up\s+|down\s+)?"# + filler + #"?(?:recipe\s*)?(?:(?:[:：=]|->|→|\b(?:to|for)\b)\s*|(?=from\b))(.+)$"#)
    private static let converted = ModelPattern(#"^(?:convert|switch|use|change|set|make)\s+"# + filler + #"(?:(?:units|measurements|temperatures)\s+)?(?:(?:to|into|in|from)\s+)?(.+)$"#)
    private static let verbs: Set<String> = ["scale", "resize", "convert", "switch", "use"]

    //* the call in a line with no list mark, where a marked line names the setting and then its value, as "set units: US" does
    static func call(in line: String, isMarked: Bool = false) -> RecipeEditToolCall? {
        let line = ModelText.withoutEmphasis(line)
        if let groups = named.groups(in: line), let verb = groups[1], let label = groups[2], let last = groups[4],
           verbs.contains(verb.lowercased()) || [.replace, .add].contains(RecipeEditLineReader.Verb(word: verb)) {
            // "from 4 to 8" is no range
            let value = groups[3]?.lowercased() == "from" ? "from " + last : last
            if RecipeFieldLabel.field(named: label) == .servings { return servingsCall(value) }
            if unitLabels.contains(ModelText.squashed(label)) { return unitsCall(value) }
        }
        guard !isMarked else { return nil }
        if let value = scaled.groups(in: line)?[1] { return servingsCall(value) }
        if let value = converted.groups(in: line)?[1], strongSystem(in: value) { return unitsCall(value) }
        return nil
    }

    private static func servingsCall(_ value: String) -> RecipeEditToolCall? {
        servings(in: value).map { RecipeEditToolCall(name: "scale_servings", arguments: RecipeEditToolArguments(servings: $0)) }
    }

    private static func unitsCall(_ value: String) -> RecipeEditToolCall? {
        system(in: value).map { RecipeEditToolCall(name: "set_units", arguments: RecipeEditToolArguments(system: $0)) }
    }

    // MARK: - Tool names

    private static let servingWords: Set<String> = ["servings", "serving", "serves", "portions", "portion", "yield", "yields"]
    private static let scaleWords: Set<String> = ["scale", "resize", "multiply"]
    private static let unitLabels: Set<String> = ["units", "unit", "measurements", "measurement", "measures", "unitsystem", "measurementsystem"]
    private static let convertWords: Set<String> = ["convert", "switch", "use"]
    private static let nameFillers: Set<String> = [
        "recipe", "count", "number", "of", "to", "the", "size", "system", "ingredients", "ingredient", "amounts", "amount", "by"
    ]

    //* one name for each setting, so "setServings" and "scale_recipe" are both scale_servings
    static func canonicalName(words: [String]) -> String? {
        let words = words.map { $0.lowercased() }
        func isOnly(_ known: Set<String>) -> Bool {
            words.allSatisfy { known.contains($0) || nameFillers.contains($0) || RecipeEditLineReader.Verb(word: $0) == .replace }
        }
        let hasVerb = words.contains { RecipeEditLineReader.Verb(word: $0) == .replace }
        if words.contains(where: scaleWords.contains) || hasVerb && words.contains(where: servingWords.contains),
           isOnly(servingWords.union(scaleWords)) {
            return "scale_servings"
        }
        if hasVerb || words.contains(where: convertWords.contains), words.contains(where: unitLabels.contains),
           isOnly(unitLabels.union(convertWords)) {
            return "set_units"
        }
        return nil
    }

    // MARK: - Values

    private static let change = ModelPattern(#"^(?:.*(?:->|→|=>)|from\b.*\b(?:to|into)\b|(?:to|for|about|into|in|as)\b)\s*(.+)$"#)
    private static let count = ModelPattern(#"^(\d{1,3})(?:\s*(?:-|–|—|~|to|or)\s*\d{1,3})?\s*(\p{L}[\p{L} .]{0,24}?)?\s*(?:[(\[].*)?[.!。]?$"#)

    //* a whole count with nothing after it but a word for servings, so "4 cups" is none
    static func servings(in raw: String) -> Int? {
        let text = newValue(raw)
        guard let groups = count.groups(in: text), let number = groups[1].flatMap({ Int($0) }), (1...500).contains(number) else { return nil }
        if let unit = groups[2], !unit.isEmpty, RecipeFieldLabel.field(named: unit) != .servings,
           RecipeNutritionReader.read("\(number) \(unit)", countsBareNumber: false)?.servings != number {
            return nil
        }
        return number
    }

    private static let systemNames: Set<String> = [
        "metric", "metrique", "metrico", "metrica", "metricas", "metricos", "metrisch", "metrische", "metriche", "metriques", "si",
        "us", "usa", "american", "imperial", "customary", "uscustomary", "英制", "美制", "公制", "メートル法", "ヤードポンド法", "미터법", "야드파운드법"
    ]
    private static let customaryWords: Set<String> = [
        "us", "usa", "american", "imperial", "customary", "uscustomary", "英制", "美制", "ヤードポンド法", "야드파운드법",
        "cup", "cups", "ounce", "ounces", "oz", "pound", "pounds", "lb", "lbs", "fahrenheit", "f", "tablespoons", "teaspoons", "tbsp", "tsp"
    ]
    private static let metricWords: Set<String> = systemNames.subtracting(customaryWords).union([
        "gram", "grams", "g", "kilograms", "kg", "milliliters", "millilitres", "ml", "liters", "litres", "l", "celsius", "c"
    ])
    private static let systemFillers: Set<String> = [
        "units", "unit", "measurements", "measurement", "measures", "system", "and", "the", "only", "instead", "please"
    ]

    private static func words(_ text: String) -> [String] {
        text.replacingOccurrences(of: "U.S.", with: "US", options: .caseInsensitive)
            .split { $0.isWhitespace || ",/&+-_()[]".contains($0) }.map { ModelText.squashed(String($0)) }.filter { !$0.isEmpty }
    }

    //* the system every word of the text agrees on, which can name units of it in place of the system
    static func system(in raw: String) -> CookingMeasurementSystem? {
        let words = words(newValue(raw))
        // "US to metric" names the old system first
        if let place = words.lastIndex(where: { $0 == "to" || $0 == "into" }), place > 0 {
            return system(of: words[..<place]) == nil ? nil : system(of: words[(place + 1)...])
        }
        return system(of: words[...])
    }

    private static func system(of words: ArraySlice<String>) -> CookingMeasurementSystem? {
        let words = words.filter { !systemFillers.contains($0) }
        guard !words.isEmpty else { return nil }
        if words.allSatisfy(customaryWords.contains) { return .usCustomary }
        return words.allSatisfy(metricWords.contains) ? .metric : nil
    }

    private static func strongSystem(in text: String) -> Bool { words(text).contains(where: systemNames.contains) }

    private static func newValue(_ raw: String) -> String {
        var text = ModelText.withoutQuotes(ModelText.withoutEmphasis(raw)).trimmingCharacters(in: .whitespacesAndNewlines)
        while let next = change.groups(in: text)?[1], next != text { text = next.trimmingCharacters(in: .whitespaces) }
        return text
    }
}

extension RecipeEditToolArguments {
    //* leaves the serving count or the unit system of a setting call, whatever key it came under
    init(readingSetting value: ModelValue, for name: String) {
        self.init()
        let shared = ["to", "value", "new", "newvalue", "target", "amount", "text"]
        func texts(_ keys: [String]) -> [String] {
            value.members == nil ? [value.text].compactMap { $0 } : (keys + shared).compactMap { value[$0]?.text }
        }
        if name == "scale_servings" {
            servings = texts(["servings", "serving", "serves", "portions", "yield", "servingcount", "numberofservings", "count", "number"])
                .lazy.compactMap(RecipeEditSetting.servings(in:)).first
        } else {
            system = texts(["system", "units", "unit", "unitsystem", "measurementsystem", "measurements", "measurement"])
                .lazy.compactMap(RecipeEditSetting.system(in:)).first
        }
    }
}

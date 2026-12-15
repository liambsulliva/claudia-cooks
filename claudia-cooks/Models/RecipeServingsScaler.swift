//
//  RecipeServingsScaler.swift
//  claudia-cooks
//

import Foundation

//* multiplies a recipe's ingredient amounts for another number of servings, and leaves its per-serving macros alone
enum RecipeServingsScaler {
    static func scale(_ recipe: GeneratedRecipe, to servings: Int) -> GeneratedRecipe {
        guard let base = recipe.macros?.servings, base > 0, servings > 0, base != servings else {
            return recipe
        }

        let factor = Double(servings) / Double(base)
        var scaled = recipe
        if GeneratedIngredient.sanitized(recipe.ingredientEntries).isEmpty {
            scaled.ingredients = recipe.ingredients.map { scaleLine($0, by: factor) }
        } else {
            scaled.applyStructuredIngredientEntries(recipe.ingredientEntries.map { scale($0, by: factor) })
        }
        scaled.macros?.servings = servings
        return scaled
    }

    //* scales the amount a line starts with, and any equal amount written beside it, as in 1 cup (240 ml) milk
    static func scaleLine(_ line: String, by factor: Double) -> String {
        apply(edits(in: line[...], by: factor), to: line[...])
    }

    private static func scale(_ ingredient: GeneratedIngredient, by factor: Double) -> GeneratedIngredient {
        var scaled = ingredient
        // the variant is worded apart from the name, so a counted name with one keeps its form
        let changesNoun = (ingredient.variant ?? "").isEmpty
        let quantity = ingredient.quantity?.trimmingCharacters(in: .whitespaces) ?? ""
        let line = quantity.isEmpty ? ingredient.name : quantity + " " + ingredient.name
        let edits = edits(in: line[...], by: factor, changesNoun: changesNoun)
        guard !quantity.isEmpty, let amount = edits.first else {
            scaled.name = apply(edits, to: line[...])
            return scaled
        }

        // an amount the parser cut short, as in 1 and 1/2 cups flour, is put back together in the quantity
        var split = line.index(line.startIndex, offsetBy: quantity.count)
        if amount.range.lowerBound < split {
            split = max(split, amount.range.upperBound)
        }
        scaled.quantity = apply(edits.filter { $0.range.lowerBound < split }, to: line[..<split])
        scaled.name = apply(edits.filter { $0.range.lowerBound >= split }, to: line[split...])
            .trimmingCharacters(in: .whitespaces)
        return scaled
    }

    // MARK: - Finding amounts

    private struct Edit {
        var range: Range<String.Index>
        var text: String
    }

    private struct Number {
        var value: Double
        var end: String.Index
        var usesComma = false
    }

    //* the 2 in 2 1/2-inch pieces, or nil when the number has no fraction after a space
    private static func wholePart(of text: Substring) -> Number? {
        text.prefixMatch(of: #/(\d+)\s+\d+[\/⁄]\d+/#).flatMap { match in
            Double(match.output.1).map { Number(value: $0, end: match.output.1.endIndex) }
        }
    }

    private static func apply(_ edits: [Edit], to text: Substring) -> String {
        var result = ""
        var cursor = text.startIndex
        for edit in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            result += text[cursor..<edit.range.lowerBound] + edit.text
            cursor = edit.range.upperBound
        }
        return result + text[cursor...]
    }

    private static func edits(in text: Substring, by factor: Double, changesNoun: Bool = true) -> [Edit] {
        let lead = try? leadWords.prefixMatch(in: text)
        let start = lead?.range.upperBound ?? text.startIndex
        guard let first = number(in: text[start...]), first.value > 0 else { return [] }

        var low = first
        var high: Number?
        var separator = ""
        if let dash = try? rangeSeparator.prefixMatch(in: text[low.end...]),
           let second = number(in: text[dash.range.upperBound...]), second.value > low.value {
            high = second
            separator = String(dash.output)
        }

        var end = high?.end ?? low.end
        var unit = unit(in: text[end...])

        // a size that counts as one item, as in 14-oz can, and a size after a count, as in 2 1/2-inch pieces
        if let size = unit, size.isHyphenated || size.unit.isLength {
            let sizedNoun = words(in: text[size.end...]).first
            let isPlural = sizedNoun.map { isPlural(text[$0]) } ?? false
            if let whole = wholePart(of: text[start...]), isPlural, high == nil {
                low = whole
                end = whole.end
                unit = nil
            } else if size.unit.isLength {
                guard !isPlural else { return [] }
            } else {
                let count = countText(factor)
                return [Edit(range: start..<start, text: count + " ")]
                    + nounEdits(in: text[size.end...], isPlural: factor > 1, changesNoun: changesNoun)
            }
        }

        var found: [Edit] = []
        let rest: Substring
        if let unit {
            let gap = String(text[end..<unit.start])
            let amount = amountText(
                low: low.value * factor, high: high.map { $0.value * factor }, separator: separator, gap: gap, unit: unit,
                usesComma: low.usesComma
            )
            found.append(Edit(range: start..<(amount.keepsWord ? unit.end : unit.endWithStop), text: amount.text))
            rest = text[unit.endWithStop...]
        } else {
            guard text[end...].first.map({ $0.isWhitespace || "(,;)".contains($0) }) ?? true else { return [] }
            let lowText = countText(low.value * factor)
            let highText = high.map { countText($0.value * factor) } ?? lowText
            found.append(Edit(range: start..<end, text: lowText == highText ? lowText : lowText + separator + highText))
            rest = text[end...]
        }

        if unit != nil, let slash = try? slash.prefixMatch(in: rest) {
            return found + edits(in: rest[slash.range.upperBound...], by: factor)
        }
        let added = rest.firstMatch(of: addedAmount)
        let own = rest[..<(added?.range.lowerBound ?? rest.endIndex)]
        if unit == nil {
            let isPlural = (high?.value ?? low.value) * factor > 1.001
            found += nounEdits(in: own, isPlural: isPlural, changesNoun: changesNoun)
        }
        let isContainer = unit == nil && words(in: own).prefix(4).contains { containers.contains(key(own[$0])) }
        for note in own.matches(of: parenthesized) {
            let isSize = unit?.unit.isLength != true && note.output.1.contains(sizeWords)
            let isTotal = unit != nil || (!isContainer && note.output.1.contains(totalWords))
            if isTotal, !isSize {
                found += edits(in: note.output.1, by: factor)
            }
        }
        if let added {
            found += edits(in: rest[added.range.upperBound...], by: factor)
        }
        return found
    }

    private static var leadWords: Regex<Substring> {
        #/\s*(?:(?i:about|approximately|approx\.?|around|roughly|up to|(?:zest and )?juice of|(?:juice and )?zest of)\s+|~\s*)?/#
    }
    private static var rangeSeparator: Regex<Substring> { #/\s*[-–—]\s*|\s+(?:to|or)\s+/# }
    private static var slash: Regex<Substring> { #/\s*\/\s*/# }
    private static var addedAmount: Regex<Substring> { #/\s(?:plus|and|\+|&)\s+(?=[\d½¼¾⅓⅔⅛⅜⅝⅞])/# }
    private static var parenthesized: Regex<(Substring, Substring)> { #/\(([^()]*)\)/# }
    private static var sizeWords: Regex<Substring> { #/\b(?i:each|count|per|inch|inches|cm|mm|size)\b|[%°"″]/# }
    private static var totalWords: Regex<Substring> { #/\b(?i:about|total|approximately|approx|roughly)\b|~/# }

    private static let fractionCharacters: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875
    ]

    private static func number(in text: Substring) -> Number? {
        guard let number = unguardedNumber(in: text) else { return nil }
        let next = text[number.end...].first
        return next == "%" || next == "°" || next?.isNumber == true ? nil : number
    }

    private static func unguardedNumber(in text: Substring) -> Number? {
        if let match = text.prefixMatch(of: #/(\d+)(?:\s+|-)(\d{1,2})[\/⁄](\d{1,2})(?![\d\/])/#),
           let whole = Double(match.output.1), let top = Double(match.output.2), let bottom = Double(match.output.3),
           top < bottom {
            return Number(value: whole + top / bottom, end: match.range.upperBound)
        }
        if let match = text.prefixMatch(of: #/(\d{1,2})[\/⁄](\d{1,2})(?![\d\/])/#),
           let top = Double(match.output.1), let bottom = Double(match.output.2) {
            // a ratio such as 80/20 is a kind of beef, not an amount
            return (1...16).contains(bottom) ? Number(value: top / bottom, end: match.range.upperBound) : nil
        }
        if let match = text.prefixMatch(of: #/(\d*)\s?([½¼¾⅓⅔⅛⅜⅝⅞])/#),
           let part = match.output.2.first.flatMap({ fractionCharacters[$0] }) {
            return Number(value: (Double(match.output.1) ?? 0) + part, end: match.range.upperBound)
        }
        if let match = text.prefixMatch(of: #/\d{1,3}(?:,\d{3})+(?![\d,])/#) {
            return Double(match.output.filter { $0 != "," }).map { Number(value: $0, end: match.range.upperBound) }
        }
        if let match = text.prefixMatch(of: #/\d+(?:[.,]\d+)?/#) {
            let usesComma = match.output.contains(",")
            return Double(match.output.replacing(",", with: ".")).map {
                Number(value: $0, end: match.range.upperBound, usesComma: usesComma)
            }
        }
        return nil
    }

    // MARK: - Units

    private enum Unit: CaseIterable {
        case gram, kilogram, milliliter, centiliter, deciliter, liter, centimeter, millimeter
        case ounce, pound, teaspoon, tablespoon, fluidOunce, cup, pint, quart, gallon, inch

        //* the short name, then the full one, then other spellings
        var names: [String] {
            switch self {
            case .gram: ["g", "gram"]
            case .kilogram: ["kg", "kilogram", "kilo"]
            case .milliliter: ["ml", "milliliter", "millilitre"]
            case .centiliter: ["cl", "centiliter", "centilitre"]
            case .deciliter: ["dl", "deciliter", "decilitre"]
            case .liter: ["l", "liter", "litre"]
            case .centimeter: ["cm", "centimeter", "centimetre"]
            case .millimeter: ["mm", "millimeter", "millimetre"]
            case .ounce: ["oz", "ounce"]
            case .pound: ["lb", "pound"]
            case .teaspoon: ["tsp", "teaspoon"]
            case .tablespoon: ["tbsp", "tablespoon", "tbs"]
            case .fluidOunce: ["fl oz", "fluid ounce", "fl ounce"]
            case .cup: ["cup", "cup", "c"]
            case .pint: ["pt", "pint"]
            case .quart: ["qt", "quart"]
            case .gallon: ["gal", "gallon"]
            case .inch: ["inch", "inch"]
            }
        }

        var isLength: Bool {
            switch self {
            case .centimeter, .millimeter, .inch: true
            default: false
            }
        }

        //* teaspoons in one unit, or nil for anything but a US volume
        var teaspoons: Double? {
            switch self {
            case .teaspoon: 1
            case .tablespoon: 3
            case .cup: 48
            case .pint: 96
            case .quart: 192
            case .gallon: 768
            default: nil
            }
        }
    }

    private struct WrittenUnit {
        var unit: Unit
        var word: String
        var isHyphenated: Bool
        var start: String.Index
        var end: String.Index
        var endWithStop: String.Index
    }

    private static let unitsByName: [String: Unit] = {
        let pairs = Unit.allCases.flatMap { unit in unit.names.flatMap { [($0, unit), ($0 + "s", unit)] } }
        return Dictionary(pairs + [("inches", .inch)], uniquingKeysWith: { first, _ in first })
    }()

    private static func unit(in text: Substring) -> WrittenUnit? {
        guard let match = text.prefixMatch(of: #/(\s*-?)((?i:fl\.?|fluid)\s+[A-Za-z]+|[A-Za-z]+)(\.(?=\s|\)|$))?/#) else {
            return nil
        }
        let name = match.output.2.lowercased()
            .replacing(".", with: "")
            .split(separator: " ")
            .joined(separator: " ")
        return unitsByName[name].map {
            WrittenUnit(
                unit: $0,
                word: String(match.output.2),
                isHyphenated: match.output.1.contains("-"),
                start: match.output.2.startIndex,
                end: match.output.2.endIndex,
                endWithStop: match.range.upperBound
            )
        }
    }

    // MARK: - Writing amounts

    private static let cupParts = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75]
    private static let fractionNames: [(value: Double, name: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (1.0 / 3, "1/3"), (0.5, "1/2"), (2.0 / 3, "2/3"), (0.75, "3/4")
    ]

    private struct Measure {
        var value: Double
        var text: String
        var unit: Unit
    }

    private static func amountText(
        low: Double, high: Double?, separator: String, gap: String, unit written: WrittenUnit, usesComma: Bool
    ) -> (text: String, keepsWord: Bool) {
        var first = measure(low, written.unit)
        var last = high.map { measure($0, written.unit) } ?? first
        if first.unit != last.unit {
            // both ends of a range stay in the unit it was written in
            first = Measure(value: low, text: plainText(low, written.unit), unit: written.unit)
            last = Measure(value: high ?? low, text: plainText(high ?? low, written.unit), unit: written.unit)
        }

        var number = first.text == last.text ? last.text : first.text + separator + last.text
        if usesComma {
            number = number.replacing(".", with: ",")
        }
        let isKept = last.unit == written.unit
        let isPlural = last.value > 1.001
        let word: String
        if isKept {
            word = written.unit == .inch && !isInches(written.word) ? written.word : unitWord(written.word, isPlural: isPlural)
        } else {
            let isSpelledOut = written.unit != .cup && written.word.count > 4 && written.unit != .fluidOunce
            word = unitWord(last.unit.names[isSpelledOut ? 1 : 0], isPlural: isPlural)
        }
        let isFractionBesideUnit = gap.isEmpty && number.contains("/")
        return (number + (isFractionBesideUnit ? " " : gap) + word, isKept)
    }

    private static func isInches(_ word: String) -> Bool {
        word.lowercased() == "inches"
    }

    //* cup or cups to fit the amount, while short names such as tbsp and lb stay as written
    private static func unitWord(_ word: String, isPlural: Bool) -> String {
        let name = word.lowercased()
        if name.hasSuffix("s"), name != "tbs" {
            return isPlural ? word : String(word.dropLast(name == "inches" ? 2 : 1))
        }
        let isShort = Unit.allCases.contains { $0 != .cup && $0.names[0] == name } || ["c", "tbs", "fl. oz"].contains(name)
        return isPlural && !isShort ? word + "s" : word
    }

    private static func measure(_ value: Double, _ unit: Unit) -> Measure {
        switch unit {
        case .gram, .milliliter:
            let rounded = metricRounded(value, isWeight: unit == .gram)
            return rounded >= 1000
                ? Measure(value: rounded / 1000, text: decimal(rounded / 1000), unit: unit == .gram ? .kilogram : .liter)
                : Measure(value: rounded, text: decimal(rounded), unit: unit)
        case .kilogram, .liter:
            let rounded = metricRounded(value * 1000, isWeight: unit == .kilogram)
            return rounded < 1000
                ? Measure(value: rounded, text: decimal(rounded), unit: unit == .kilogram ? .gram : .milliliter)
                : Measure(value: rounded / 1000, text: decimal(rounded / 1000), unit: unit)
        case .ounce where value >= 16 && isMultiple(value / 16, of: 0.25):
            return Measure(value: value / 16, text: mixedNumber(value / 16, parts: cupParts), unit: .pound)
        case .pound where value < 1 && !isCupPart(value):
            return Measure(value: value * 16, text: plainText(value * 16, .ounce), unit: .ounce)
        case .teaspoon, .tablespoon, .cup, .pint, .quart, .gallon:
            return volume(value, unit)
        default:
            return Measure(value: value, text: plainText(value, unit), unit: unit)
        }
    }

    //* keeps the written spoon or cup where its fractions allow, and moves to the next size where they don't
    private static func volume(_ value: Double, _ unit: Unit) -> Measure {
        let teaspoons = value * (unit.teaspoons ?? 1)
        func measure(_ unit: Unit) -> Measure {
            let value = teaspoons / (unit.teaspoons ?? 1)
            return Measure(value: value, text: plainText(value, unit), unit: unit)
        }

        if [.pint, .quart, .gallon].contains(unit), value >= 1 || (value >= 0.5 && isMultiple(value, of: 0.25)) {
            return measure(unit)
        }
        if unit == .gallon, teaspoons >= 192 {
            return measure(.quart)
        }

        let cups = teaspoons / 48
        let isSpoon = unit == .teaspoon || unit == .tablespoon
        let fitsCups = isMultiple(cups, of: 0.25) || isMultiple(cups, of: 1.0 / 3)
        if cups > 0.249, fitsCups || (cups >= 1 && !isSpoon) {
            return measure(.cup)
        }
        if teaspoons > 2.99, isMultiple(teaspoons / 3, of: 0.5) || teaspoons > 12 {
            return measure(.tablespoon)
        }
        return measure(.teaspoon)
    }

    private static func plainText(_ value: Double, _ unit: Unit) -> String {
        switch unit {
        case .gram, .milliliter: decimal(metricRounded(value, isWeight: unit == .gram))
        case .kilogram, .liter: decimal(metricRounded(value * 1000, isWeight: unit == .kilogram) / 1000)
        case .centimeter, .centiliter: decimal(max((value * 2).rounded() / 2, 0.5))
        case .deciliter: decimal(max((value * 4).rounded() / 4, 0.25))
        case .millimeter: decimal(max(value.rounded(), 1))
        case .teaspoon, .inch: mixedNumber(value, parts: [0.25, 0.5, 0.75])
        case .tablespoon, .fluidOunce: mixedNumber(value, parts: value < 1 ? [0.25, 0.5, 0.75] : [0.5])
        case .ounce: mixedNumber(value, parts: value < 4 ? [0.25, 0.5, 0.75] : [0.5])
        case .pound, .cup, .pint, .quart, .gallon: mixedNumber(value, parts: cupParts)
        }
    }

    //* rounds to the steps a scale or a jug shows, and keeps amounts that come out whole
    private static func metricRounded(_ value: Double, isWeight: Bool) -> Double {
        if value < 1000, value >= 1, isMultiple(value, of: 1) {
            return value.rounded()
        }
        if value >= 1000, isMultiple(value, of: 10) {
            return (value / 10).rounded() * 10
        }
        let steps: [(under: Double, step: Double)] = isWeight
            ? [(0.5, 0.1), (5, 0.5), (10, 1), (250, 5), (1000, 25)]
            : [(5, 0.25), (15, 2.5), (100, 5), (250, 10), (1000, 25)]
        let step = steps.first { value < $0.under }?.step ?? 50
        return max((value / step).rounded() * step, step)
    }

    private static func countText(_ value: Double) -> String {
        mixedNumber(value, parts: value < 10 ? cupParts : [])
    }

    private static func isMultiple(_ value: Double, of step: Double) -> Bool {
        abs(value / step - (value / step).rounded()) * step < 0.004
    }

    private static func isCupPart(_ value: Double) -> Bool {
        cupParts.contains { abs($0 - value) < 0.004 }
    }

    private static func decimal(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    //* the nearest whole number and fraction, never less than 1/8
    private static func mixedNumber(_ value: Double, parts: [Double]) -> String {
        let whole = (value + 0.0001).rounded(.down)
        let rest = value - whole
        let choices = [1, 0] + parts + (whole == 0 ? [0.125] : [])
        let part = choices.min { abs($0 - rest) < abs($1 - rest) } ?? 0
        let total = Int(whole) + (part == 1 ? 1 : 0)
        let name = fractionNames.first { abs($0.value - part) < 0.001 }?.name
        guard let name else {
            return total == 0 ? "1/8" : String(total)
        }
        return total == 0 ? name : "\(total) \(name)"
    }

    // MARK: - Counted nouns

    private static let containers: Set<String> = [
        "bag", "block", "bottle", "box", "can", "carton", "container", "jar", "pack", "package", "packet", "tin", "tub"
    ]
    private static let portions: Set<String> = [
        "ball", "bulb", "bunch", "clove", "cube", "dash", "drop", "ear", "fillet", "handful", "head", "knob", "leaf", "loaf",
        "piece", "pinch", "rib", "scoop", "sheet", "slice", "sprig", "stalk", "stick", "strip", "wedge"
    ]
    private static let countedFoods: Set<String> = [
        "anchovy", "apple", "apricot", "avocado", "bagel", "banana", "beet", "breast", "bun", "burger", "carrot", "chicken",
        "chile", "chop", "crust", "cucumber", "date", "drumstick", "egg", "eggplant", "fig", "habanero", "jalapeno", "leek",
        "leg", "lemon", "lime", "mango", "muffin", "mushroom", "olive", "onion", "orange", "parsnip", "patty", "peach",
        "pear", "pepper", "pickle", "pita", "plum", "poblano", "potato", "radish", "roll", "sausage", "scallion", "serrano",
        "shallot", "shell", "steak", "strawberry", "thigh", "tomato", "tortilla", "turnip", "waffle", "white", "wing",
        "wrap", "yolk", "zucchini"
    ]
    private static let phraseBreaks: Set<String> = [
        "and", "at", "for", "from", "in", "of", "or", "plus", "to", "with"
    ]

    private static func key(_ word: Substring) -> String {
        switch word.lowercased() {
        case "loaves": "loaf"
        default: IngredientNameKey.key(String(word))
        }
    }

    private static func isPlural(_ word: Substring) -> Bool {
        word.lowercased().folding(options: .diacriticInsensitive, locale: nil) != key(word)
    }

    //* the words up to the end of the counted phrase, skipping anything in parentheses
    private static func words(in text: Substring) -> [Range<String.Index>] {
        var depth = 0
        var found: [Range<String.Index>] = []
        for match in text.matches(of: #/\p{L}[\p{L}\p{M}'’-]*|[(),;]/#) {
            switch match.output {
            case "(": depth += 1
            case ")": depth -= 1
            case ",", ";":
                if depth == 0 { return found }
            default:
                guard depth == 0 else { continue }
                if phraseBreaks.contains(match.output.lowercased()) { return found }
                found.append(match.range)
            }
        }
        return found
    }

    private static func nounEdits(in text: Substring, isPlural: Bool, changesNoun: Bool) -> [Edit] {
        let words = words(in: text)
        let portion = words.prefix(4).first { containers.union(portions).contains(key(text[$0])) }
        let food = changesNoun ? words.last.flatMap { countedFoods.contains(key(text[$0])) ? $0 : nil } : nil
        guard let range = portion ?? food, Self.isPlural(text[range]) != isPlural else {
            return []
        }
        let word = String(text[range])
        return [Edit(range: range, text: isPlural ? plural(word) : singular(word))]
    }

    private static func singular(_ word: String) -> String {
        let name = word.lowercased()
        if name == "leaves" || name == "loaves" { return word.dropLast(3) + "f" }
        if name.hasSuffix("ies") { return word.dropLast(3) + "y" }
        let isLong = ["oes", "ches", "shes", "sses", "xes"].contains(where: name.hasSuffix)
        return String(word.dropLast(isLong ? 2 : 1))
    }

    private static func plural(_ word: String) -> String {
        let name = word.lowercased()
        if name == "leaf" || name == "loaf" { return word.dropLast() + "ves" }
        if name.hasSuffix("y"), let before = name.dropLast().last, !"aeiou".contains(before) { return word.dropLast() + "ies" }
        let isLong = ["ch", "sh", "ss", "x", "tomato", "potato", "mango"].contains(where: name.hasSuffix)
        return word + (isLong ? "es" : "s")
    }
}

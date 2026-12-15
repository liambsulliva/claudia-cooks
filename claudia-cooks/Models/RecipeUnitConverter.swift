//
//  RecipeUnitConverter.swift
//  claudia-cooks
//

import Foundation

//* switches ingredient amounts and oven temperatures between metric and US customary, and leaves counts alone
enum RecipeUnitConverter {
    static func convert(_ recipe: GeneratedRecipe, to system: CookingMeasurementSystem) -> GeneratedRecipe {
        var converted = recipe
        if GeneratedIngredient.sanitized(recipe.ingredientEntries).isEmpty {
            converted.ingredients = recipe.ingredients.map { convertAmount(in: $0, to: system) }
        } else {
            let entries = recipe.ingredientEntries.map { convert($0, to: system) }
            if entries != recipe.ingredientEntries {
                converted.applyStructuredIngredientEntries(entries)
            }
        }
        converted.steps = recipe.steps.map { convertTemperatures(in: $0, to: system) }
        converted.tips = recipe.tips.map { convertTemperatures(in: $0, to: system) }
        return converted
    }

    //* the units most of the recipe's amounts and temperatures are in, or nil when neither system leads
    static func system(of recipe: GeneratedRecipe) -> CookingMeasurementSystem? {
        let amounts = recipe.markdownIngredientLines.compactMap { amount(in: $0)?.unit.isMetric }
        let temperatures = (recipe.steps + recipe.tips).flatMap { temperatures(in: $0).map(\.isCelsius) }
        let metricCount = (amounts + temperatures).filter { $0 }.count
        let customaryCount = amounts.count + temperatures.count - metricCount
        guard metricCount != customaryCount else { return nil }
        return metricCount > customaryCount ? .metric : .usCustomary
    }

    //* converts the amount a line starts with, as in 200 g flour or 1 1/2 cups
    static func convertAmount(in line: String, to system: CookingMeasurementSystem) -> String {
        guard let amount = amount(in: line),
              amount.unit.isMetric != (system == .metric),
              let low = measure(amount.low * amount.unit.base, isWeight: amount.unit.isWeight, in: system) else {
            return line
        }

        var text = low.text
        if let highValue = amount.high {
            guard let high = measure(highValue * amount.unit.base, isWeight: amount.unit.isWeight, in: system) else {
                return line
            }
            if high.kind != low.kind {
                text = low.text + amount.separator + high.text
            } else if high.value != low.value {
                text = low.value + amount.separator + high.text
            }
        }
        return String(line[..<amount.start]) + text + line[amount.end...]
    }

    static func convertTemperatures(in text: String, to system: CookingMeasurementSystem) -> String {
        let found = temperatures(in: text)
        let wantsCelsius = system == .metric
        // text that gives a temperature both ways already shows the one asked for
        guard !found.isEmpty, found.allSatisfy({ $0.isCelsius != wantsCelsius }) else {
            return text
        }

        var converted = ""
        var cursor = text.startIndex
        for temperature in found {
            for number in temperature.numbers {
                guard let degrees = Double(text[number]) else { continue }
                let value = wantsCelsius ? celsius(fromFahrenheit: degrees) : fahrenheit(fromCelsius: degrees)
                converted += text[cursor..<number.lowerBound]
                converted += String(value)
                cursor = number.upperBound
            }
            converted += text[cursor..<temperature.unit.lowerBound]
            converted += unitNames[String(text[temperature.unit])] ?? ""
            cursor = temperature.unit.upperBound
        }
        return converted + text[cursor...]
    }

    private static func convert(
        _ ingredient: GeneratedIngredient,
        to system: CookingMeasurementSystem
    ) -> GeneratedIngredient {
        var converted = ingredient
        if let quantity = ingredient.quantity, !quantity.trimmingCharacters(in: .whitespaces).isEmpty {
            converted.quantity = convertAmount(in: quantity, to: system)
        } else {
            converted.name = convertAmount(in: ingredient.name, to: system)
        }
        return converted
    }

    // MARK: - Amounts

    private enum Unit: CaseIterable {
        case gram, kilogram, ounce, pound
        case milliliter, centiliter, deciliter, liter
        case teaspoon, tablespoon, fluidOunce, cup, pint, quart, gallon

        var names: [String] {
            switch self {
            case .gram: ["g", "gram", "grams"]
            case .kilogram: ["kg", "kilo", "kilos", "kilogram", "kilograms"]
            case .ounce: ["oz", "ounce", "ounces"]
            case .pound: ["lb", "lbs", "pound", "pounds"]
            case .milliliter: ["ml", "milliliter", "milliliters", "millilitre", "millilitres"]
            case .centiliter: ["cl", "centiliter", "centiliters", "centilitre", "centilitres"]
            case .deciliter: ["dl", "deciliter", "deciliters", "decilitre", "decilitres"]
            case .liter: ["l", "liter", "liters", "litre", "litres"]
            case .teaspoon: ["tsp", "tsps", "teaspoon", "teaspoons"]
            case .tablespoon: ["tbsp", "tbsps", "tbs", "tablespoon", "tablespoons"]
            case .fluidOunce: ["floz"]
            case .cup: ["c", "cup", "cups"]
            case .pint: ["pt", "pint", "pints"]
            case .quart: ["qt", "qts", "quart", "quarts"]
            case .gallon: ["gal", "gallon", "gallons"]
            }
        }

        var isMetric: Bool {
            switch self {
            case .gram, .kilogram, .milliliter, .centiliter, .deciliter, .liter: true
            default: false
            }
        }

        var isWeight: Bool {
            switch self {
            case .gram, .kilogram, .ounce, .pound: true
            default: false
            }
        }

        //* grams in one unit of weight, milliliters in one unit of volume
        var base: Double {
            switch self {
            case .gram, .milliliter: 1
            case .kilogram, .liter: 1000
            case .ounce: 28.3495
            case .pound: 453.592
            case .centiliter: 10
            case .deciliter: 100
            case .teaspoon: 4.92892
            case .tablespoon: 14.7868
            case .fluidOunce: 29.5735
            case .cup: 236.588
            case .pint: 473.176
            case .quart: 946.353
            case .gallon: 3785.41
            }
        }
    }

    private struct Amount {
        var low: Double
        var high: Double?
        var separator: String
        var unit: Unit
        var start: String.Index
        var end: String.Index
    }

    private struct Measure {
        var value: String
        var unit: String
        var text: String { value + " " + unit }
        var kind: String { unit.hasSuffix("s") ? String(unit.dropLast()) : unit }
    }

    private static let unitsByName: [String: Unit] = Dictionary(
        uniqueKeysWithValues: Unit.allCases.flatMap { unit in unit.names.map { ($0, unit) } }
    )

    private static let fractionCharacters: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875
    ]

    private static let fractionNames: [(value: Double, name: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (1.0 / 3, "1/3"), (0.5, "1/2"), (2.0 / 3, "2/3"), (0.75, "3/4")
    ]

    private static func amount(in line: String) -> Amount? {
        let start = line.firstIndex { $0 != " " } ?? line.endIndex
        guard let low = number(in: line[start...]) else { return nil }

        var rest = low.rest
        var high: Double?
        var separator = ""
        let afterSpaces = rest.drop { $0 == " " }
        let afterDash = afterSpaces.hasPrefix("to ") ? afterSpaces.dropFirst(2) : afterSpaces.dropFirst()
        if afterSpaces.hasPrefix("to ") || afterSpaces.first == "-" || afterSpaces.first == "–",
           let second = number(in: afterDash.drop { $0 == " " }) {
            high = second.value
            separator = String(line[rest.startIndex..<second.start])
            rest = second.rest
        }

        guard let unit = unit(in: rest.drop { $0 == " " }) else { return nil }
        return Amount(low: low.value, high: high, separator: separator, unit: unit.unit, start: start, end: unit.end)
    }

    private static func number(in text: Substring) -> (value: Double, start: String.Index, rest: Substring)? {
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else {
            return fraction(in: text).map { ($0.value, text.startIndex, $0.rest) }
        }

        var rest = text.dropFirst(digits.count)
        if let fraction = fraction(in: text) {
            return (fraction.value, text.startIndex, fraction.rest)
        }

        var written = String(digits)
        let decimals = rest.dropFirst().prefix { $0.isASCII && $0.isNumber }
        if rest.first == ".", !decimals.isEmpty {
            written += "." + decimals
            rest = rest.dropFirst(1 + decimals.count)
        } else if let fraction = fraction(in: rest.first == " " ? rest.dropFirst() : rest) {
            // a whole number with a fraction after it, as in 1 1/2 or 1½
            return (Double(written).map { $0 + fraction.value } ?? fraction.value, text.startIndex, fraction.rest)
        }

        return Double(written).map { ($0, text.startIndex, rest) }
    }

    private static func fraction(in text: Substring) -> (value: Double, rest: Substring)? {
        if let first = text.first, let value = fractionCharacters[first] {
            return (value, text.dropFirst())
        }

        let numerator = text.prefix { $0.isASCII && $0.isNumber }
        let afterSlash = text.dropFirst(numerator.count + 1)
        let denominator = afterSlash.prefix { $0.isASCII && $0.isNumber }
        guard !numerator.isEmpty, text.dropFirst(numerator.count).first == "/",
              let top = Double(numerator), let bottom = Double(denominator), bottom > 0 else {
            return nil
        }
        return (top / bottom, afterSlash.dropFirst(denominator.count))
    }

    private static func unit(in text: Substring) -> (unit: Unit, end: String.Index)? {
        let word = text.prefix(while: \.isLetter)
        var name = word.lowercased()
        var rest = text.dropFirst(word.count)

        if name == "fl" || name == "fluid" {
            let second = rest.drop { $0 == " " || $0 == "." }.prefix(while: \.isLetter)
            guard ["oz", "ounce", "ounces"].contains(second.lowercased()) else { return nil }
            name = "floz"
            rest = text[second.endIndex...]
        }

        guard let unit = unitsByName[name] else { return nil }
        // an abbreviation's full stop goes with the unit
        if rest.first == ".", rest.dropFirst().first.map({ $0 == " " }) ?? true {
            rest = rest.dropFirst()
        }
        return (unit, rest.startIndex)
    }

    private static func measure(_ base: Double, isWeight: Bool, in system: CookingMeasurementSystem) -> Measure? {
        switch (system, isWeight) {
        case (.metric, _): metricMeasure(base, isWeight: isWeight)
        case (.usCustomary, true): customaryWeight(grams: base)
        case (.usCustomary, false): customaryVolume(milliliters: base)
        }
    }

    private static func metricMeasure(_ base: Double, isWeight: Bool) -> Measure {
        let steps: [(under: Double, step: Double)] = isWeight
            ? [(10, 1), (250, 5), (1000, 25)]
            : [(5, 0.25), (15, 2.5), (100, 5), (250, 10), (1000, 25)]
        let step = steps.first { base < $0.under }?.step ?? 50
        let rounded = max((base / step).rounded() * step, step)
        if rounded >= 1000 {
            return Measure(value: decimal(rounded / 1000), unit: isWeight ? "kg" : "l")
        }
        return Measure(value: decimal(rounded), unit: isWeight ? "g" : "ml")
    }

    private static func customaryWeight(grams: Double) -> Measure? {
        let ounces = grams / Unit.ounce.base
        // too little to weigh in ounces
        guard ounces >= 0.125 else { return nil }

        let step = ounces < 4 ? 0.25 : 0.5
        let rounded = max((ounces / step).rounded() * step, step)
        if rounded < 16 {
            return Measure(value: mixedNumber(rounded), unit: "oz")
        }
        return Measure(value: mixedNumber((grams / Unit.pound.base * 4).rounded() / 4), unit: "lb")
    }

    private static func customaryVolume(milliliters: Double) -> Measure {
        if milliliters < 14 {
            let teaspoons = (milliliters / Unit.teaspoon.base * 4).rounded() / 4
            return Measure(value: mixedNumber(max(teaspoons, 0.125)), unit: "tsp")
        }
        if milliliters < 52 {
            return Measure(value: mixedNumber((milliliters / Unit.tablespoon.base * 2).rounded() / 2), unit: "tbsp")
        }

        let cups = milliliters / Unit.cup.base
        if cups < 3.9 {
            let whole = cups.rounded(.down)
            let parts = [0, 0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75, 1]
            let part = parts.min { abs($0 - (cups - whole)) < abs($1 - (cups - whole)) } ?? 0
            return Measure(value: mixedNumber(whole + part), unit: whole + part > 1 ? "cups" : "cup")
        }
        if cups < 7.75 {
            return Measure(value: mixedNumber((cups * 2).rounded() / 2), unit: "cups")
        }

        let quarts = (milliliters / Unit.quart.base * 4).rounded() / 4
        return Measure(value: mixedNumber(quarts), unit: "quarts")
    }

    private static func decimal(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private static func mixedNumber(_ value: Double) -> String {
        let whole = Int(value + 0.01)
        let rest = value - Double(whole)
        guard let part = fractionNames.first(where: { abs($0.value - rest) < 0.02 })?.name else {
            return String(whole)
        }
        return whole > 0 ? "\(whole) \(part)" : part
    }

    // MARK: - Temperatures

    private struct Temperature {
        var numbers: [Range<String.Index>]
        var unit: Range<String.Index>
        var isCelsius: Bool
    }

    private static let unitNames = [
        "F": "C", "C": "F", "℉": "℃", "℃": "℉",
        "Fahrenheit": "Celsius", "Celsius": "Fahrenheit", "fahrenheit": "celsius", "celsius": "fahrenheit"
    ]

    //* one or two numbers, an optional degree mark, then the scale, as in 350°F, 180 degrees C or 350-375 F
    private static let temperaturePattern = try? NSRegularExpression(
        pattern: #"(?<![\w.,/])(\d{1,3})(?:\s*(?:-|–|to)\s*(\d{1,3}))?(\s*(?:°|º|degrees|deg\.?)?\s*)"#
            + #"(Fahrenheit|Celsius|fahrenheit|celsius|F|C|℉|℃)(?![A-Za-z])"#
    )

    private static func temperatures(in text: String) -> [Temperature] {
        guard let temperaturePattern else { return [] }
        let matches = temperaturePattern.matches(in: text, range: NSRange(text.startIndex..., in: text))

        return matches.compactMap { match in
            guard let low = Range(match.range(at: 1), in: text),
                  let mark = Range(match.range(at: 3), in: text),
                  let unit = Range(match.range(at: 4), in: text) else {
                return nil
            }
            // without a degree mark, a short number is more likely an amount, as in 2 C flour
            let hasMark = !text[mark].trimmingCharacters(in: .whitespaces).isEmpty
            if !hasMark, text[low].count < (text[unit] == "C" ? 3 : 2) {
                return nil
            }
            // a temperature below zero stays as written
            let before = text[..<low.lowerBound]
            if let sign = before.last, "-−".contains(sign), before.dropLast().last?.isWhitespace ?? true {
                return nil
            }

            let high = Range(match.range(at: 2), in: text)
            return Temperature(
                numbers: [low] + (high.map { [$0] } ?? []),
                unit: unit,
                isCelsius: ["C", "℃", "Celsius", "celsius"].contains(String(text[unit]))
            )
        }
    }

    private static func celsius(fromFahrenheit degrees: Double) -> Int {
        let celsius = (degrees - 32) * 5 / 9
        // ovens are set in tens, and lower temperatures are read off a thermometer
        return Int(celsius < 100 ? celsius.rounded() : (celsius / 10).rounded() * 10)
    }

    private static func fahrenheit(fromCelsius degrees: Double) -> Int {
        let fahrenheit = degrees * 9 / 5 + 32
        let step: Double = fahrenheit < 250 ? 5 : 25
        return Int((fahrenheit / step).rounded() * step)
    }
}

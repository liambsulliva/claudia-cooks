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
        let scale = BareTemperature.scale(in: (recipe.steps + recipe.tips).joined(separator: "\n"))
        converted.steps = recipe.steps.map { convertTemperatures(in: $0, to: system, scale: scale) }
        converted.tips = recipe.tips.map { convertTemperatures(in: $0, to: system, scale: scale) }
        return converted
    }

    //* true when switching either way would change the recipe, because it has amounts or temperatures in both systems
    static func isMixed(_ recipe: GeneratedRecipe) -> Bool {
        convert(recipe, to: .metric) != recipe && convert(recipe, to: .usCustomary) != recipe
    }

    //* the units most of the recipe's amounts and temperatures are in, or nil when neither system leads
    static func system(of recipe: GeneratedRecipe) -> CookingMeasurementSystem? {
        let amounts = recipe.markdownIngredientLines.compactMap { amount(in: $0)?.unit.isMetric }
        let texts = recipe.steps + recipe.tips
        let scale = BareTemperature.scale(in: texts.joined(separator: "\n"))
        let temperatures = texts.flatMap { temperatures(in: $0, scale: scale).map(\.isCelsius) }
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
        // 1,5 kg and 0,5 l keep their decimal comma
        if amount.usesComma { text = text.replacingOccurrences(of: ".", with: ",") }
        return String(line[..<amount.start]) + text + line[amount.end...]
    }

    //* scale is the C or F the rest of the recipe uses, for a temperature written without one
    static func convertTemperatures(in text: String, to system: CookingMeasurementSystem, scale: String? = nil) -> String {
        let wantsCelsius = system == .metric
        let all = temperatures(in: text, scale: scale)
        // a temperature given both ways already shows the one asked for, and the others in the text still convert
        let found = all.filter { temperature in
            guard temperature.isCelsius != wantsCelsius, let degrees = temperature.numbers.first.flatMap({ Double(text[$0]) }) else { return false }
            let value = Double(wantsCelsius ? celsius(fromFahrenheit: degrees) : fahrenheit(fromCelsius: degrees))
            return !all.contains { other in
                guard other.isCelsius == wantsCelsius, let shown = other.numbers.first.flatMap({ Double(text[$0]) }),
                      abs(shown - value) <= (wantsCelsius ? 8 : 15) else { return false }
                let (first, second) = other.unit.upperBound <= temperature.numbers[0].lowerBound ? (other, temperature) : (temperature, other)
                return isBothWays(text[first.unit.upperBound..<max(first.unit.upperBound, second.numbers[0].lowerBound)])
            }
        }
        guard !found.isEmpty else {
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
            converted += temperature.isBare ? (wantsCelsius ? "°C" : "°F") : unitNames[String(text[temperature.unit])] ?? ""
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
            if let language = ingredient.language, converted.quantity != quantity {
                converted.quantity = converted.quantity.map { RecipeLanguageLines.amount($0, in: language) }
            }
        } else {
            converted.name = convertAmount(in: ingredient.name, to: system)
        }
        return converted
    }

    // MARK: - Amounts

    private typealias Unit = RecipeUnit

    private struct Amount {
        var low: Double
        var high: Double?
        var separator: String
        var usesComma: Bool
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

    private static let fractionNames: [(value: Double, name: String)] = [
        (0.125, "1/8"), (0.25, "1/4"), (1.0 / 3, "1/3"), (0.5, "1/2"), (2.0 / 3, "2/3"), (0.75, "3/4")
    ]

    private static func amount(in line: String) -> Amount? {
        let text = RecipeAmount.afterLead(line[...])
        guard let found = RecipeAmount.leading(text), let unit = found.unit, !unit.isHyphenated, !unit.unit.isLength else { return nil }
        return Amount(
            low: found.low.value, high: found.high?.value, separator: found.separator, usesComma: found.low.usesComma,
            unit: unit.unit, start: text.startIndex, end: unit.endWithStop
        )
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
        //* written without a scale, so a converted one gains it
        var isBare = false
    }

    private static let unitNames = [
        "F": "C", "C": "F", "℉": "℃", "℃": "℉",
        "Fahrenheit": "Celsius", "Celsius": "Fahrenheit", "fahrenheit": "celsius", "celsius": "fahrenheit"
    ]

    //* one or two numbers, an optional degree mark, then the scale, as in 350°F, 180 degrees C or 350-375 F
    private static let temperaturePattern = try? NSRegularExpression(
        pattern: #"(?<![.,])(?<!\#(BareTemperature.letter))(?!(?<=\d/)\d{1,2}(?!\d))(\d{1,3})(?:\s*(?:[-–—~〜～到至]|to)\s*(\d{1,3}))?(\s*(?:°|º|degrees|deg\.?)?\s*)"#
            + #"(Fahrenheit|Celsius|fahrenheit|celsius|F|C|℉|℃)(?![A-Za-z])"#
    )

    //* words that can sit between a temperature and the same one in the other scale, as in 180°C (160°C fan) or 350°F
    private static let bothWaysWords: Set<String> = ["or", "fan", "forced", "convection", "conventional", "c", "f", "deg", "degrees", "celsius", "fahrenheit"]

    //! a different step at the same heat, as in fry at 180°C, then bake at 350°F, still converts
    private static func isBothWays(_ gap: Substring) -> Bool {
        gap.split { !$0.isLetter }.allSatisfy { bothWaysWords.contains($0.lowercased()) }
    }

    private static func temperatures(in text: String, scale: String? = nil) -> [Temperature] {
        let marked = markedTemperatures(in: text)
        let bare = BareTemperature.found(in: text, scale: { scale ?? BareTemperature.scale(in: text) }).compactMap { found -> Temperature? in
            let numbers = found.numbers.compactMap { Range($0, in: text) }
            guard let whole = Range(found.range, in: text), let last = numbers.last,
                  !marked.contains(where: { $0.numbers[0].lowerBound < whole.upperBound && whole.lowerBound < $0.unit.upperBound }) else { return nil }
            return Temperature(numbers: numbers, unit: last.upperBound..<whole.upperBound, isCelsius: found.isCelsius, isBare: true)
        }
        return bare.isEmpty ? marked : (marked + bare).sorted { $0.numbers[0].lowerBound < $1.numbers[0].lowerBound }
    }

    private static func markedTemperatures(in text: String) -> [Temperature] {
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

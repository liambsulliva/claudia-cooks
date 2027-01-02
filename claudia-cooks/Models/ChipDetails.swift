//
//  ChipDetails.swift
//  claudia-cooks
//

import Foundation
import Observation

struct ChipRow: Equatable {
    var label: String
    var value: String
}

//* what the chip modal shows for one chip, worked out from its text and the line around it
struct ChipDetails: Equatable {
    //* nil when the line is a step rather than an ingredient
    var ingredient: String?
    var rows: [ChipRow] = []
    var duration: ChipDuration?

    init(chip: InspectedChip, gramsPerCup: (String) -> Double? = { _ in nil }) {
        let words = chip.language.chipWords
        switch chip.kind {
        case .measure:
            ingredient = Self.ingredientName(in: chip.line)
            rows = ChipMeasure.rows(for: chip.text, gramsPerCup: ingredient.flatMap(gramsPerCup), words: words)
        case .temp:
            rows = ChipTemperature.rows(for: chip.text, line: chip.line, pageScale: chip.scale, words: words)
        case .time:
            duration = ChipDuration(chip.text)
            rows = (duration?.otherForm(in: words)).map { [ChipRow(label: words.sameAs, value: $0)] } ?? []
        }
    }

    //* the food an ingredient line names, as in garlic for 2 cloves garlic, minced
    static func ingredientName(in line: String) -> String? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = text.last, !".。।".contains(last) else { return nil }
        if let name = localName(in: text) { return name }
        guard text.prefixMatch(of: #/(?i:about\s+)?[\d.½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚]/#) != nil else { return nil }

        var rest = text.replacing(#/\([^()]*\)/#, with: " ")[...]
        let amount = #/\s*(?i:about|approximately|plus|and|to|or|x|of)?\s*[\-‐‑–—\/+,×]?\s*(?:\d[\d.,\/⁄]*|[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚])+/#
        while let match = rest.prefixMatch(of: amount) {
            rest = rest[match.range.upperBound...]
            if let unit = rest.prefixMatch(of: #/[\s\-‐‑]*(\p{L}+)\.?/#), unitWords.contains(unit.output.1.lowercased()) {
                rest = rest[unit.range.upperBound...]
            }
        }
        // a package or a cut can follow its size, as in 1 (14 oz) can or 2-inch piece
        while let word = rest.prefixMatch(of: #/[\s\-]*(\p{L}+)\.?(?=\s)/#), unitWords.contains(word.output.1.lowercased()) {
            rest = rest[word.range.upperBound...]
        }

        let name = rest.prefix { !",;(".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstWord = name.prefix { !$0.isWhitespace }.lowercased()
        return name.isEmpty || ["at", "before", "after", "into", "in", "from", "for", "per", "with"].contains(firstWord)
            ? nil : name
    }

    //* aceite for 2 cucharadas de aceite, or nil when the line's unit is an English one
    private static func localName(in line: String) -> String? {
        let start = RecipeAmount.afterLead(line[...])
        guard let amount = RecipeAmount.leading(start) else { return nil }
        let word = line[amount.numberEnd...].drop { $0 == " " }.prefix(while: \.isLetter).lowercased()
        let isPortion = RecipeAmount.portions.contains(word) && !unitWords.contains(word)
        guard amount.unit?.isLocal == true || start.startIndex > line.startIndex && line.prefixMatch(of: #/大さじ|小さじ|カップ/#) != nil || isPortion else { return nil }
        let name = IngredientLineParser.parse(line).name.replacing(#/^(?i:de\s|di\s|d['’]|del\s|av\s)\s*/#, with: "")
        return name.prefix { !",;(、，（".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let unitWords: Set<String> = ChipMeasure.countWords.union(ChipMeasure.Unit.byName.keys)
        .union(["of", "fl", "fluid", "t", "doz", "dozen", "dozens"])
}

// MARK: - Numbers

//* the numbers in a chip and the words between them, as in 1 and 2 around "to" in 1 to 2 cups
private struct ChipNumbers {
    struct Item {
        var value: Double
        var following: String
    }

    var items: [Item] = []

    init(_ text: String) {
        let pattern = #/(\d+)(?:\s+and)?\s+(\d{1,2})[\/⁄](\d{1,2})|(\d{1,2})[\/⁄](\d{1,2})|(\d*)\s?([½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚])|[1-9]\d{0,2}(?:,\d{3})+(?!\d)(?:\.\d+)?|\d+,\d{1,3}(?!\d)|\d+(?:\.\d+)?|\.\d+/#
        let matches = text.matches(of: pattern)
        for (index, match) in matches.enumerated() {
            func number(_ part: Substring??) -> Double? { part.flatMap { $0 }.flatMap { Double($0) } }
            let output = match.output
            let value: Double?
            if let whole = number(output.1), let top = number(output.2), let bottom = number(output.3), bottom > 0 {
                value = whole + top / bottom
            } else if let top = number(output.4), let bottom = number(output.5), bottom > 0 {
                value = top / bottom
            } else if let character = output.7?.first, let part = Self.fractions[character] {
                value = (number(output.6) ?? 0) + part
            } else {
                // 1,5 is one and a half, and 1,000 a thousand
                let isDecimal = output.0.wholeMatch(of: #/(?:\d+,\d{1,2}|0+,\d{3})/#) != nil
                let digits = output.0.replacing(",", with: isDecimal ? "." : "")
                value = Double(digits.hasPrefix(".") ? "0" + digits : String(digits))
            }
            let end = index + 1 < matches.count ? matches[index + 1].range.lowerBound : text.endIndex
            let following = text[match.range.upperBound..<end].lowercased()
            guard let value else { continue }

            // 1-1/2 cups is one and a half, not a range
            if let last = items.last, Self.isDash(last.following), value < 1, last.value >= 1, last.value.rounded() == last.value {
                items[items.count - 1] = Item(value: last.value + value, following: following)
            } else {
                items.append(Item(value: value, following: following))
            }
        }
    }

    static func isDash(_ text: String) -> Bool {
        ["-", "‐", "‑", "–", "—"].contains(text.trimmingCharacters(in: .whitespaces))
    }

    static func joinsRange(_ text: String) -> Bool {
        let word = text.trimmingCharacters(in: .whitespaces)
        return isDash(text) || ["to", "or", "a", "o"].contains(word) || RecipeTimeWords.ranges.contains(word)
    }

    static func multiplies(_ text: String) -> Bool {
        ["x", "×"].contains(text.trimmingCharacters(in: .whitespaces))
    }

    private static let fractions: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
        "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8, "⅙": 1.0 / 6, "⅚": 5.0 / 6
    ]
}

// MARK: - Measurements

enum ChipMeasure {
    enum Dimension { case weight, volume, length }

    enum Unit: CaseIterable {
        case ounce, pound, milligram, gram, kilogram
        case teaspoon, tablespoon, fluidOunce, cup, pint, quart, gallon
        case milliliter, centiliter, deciliter, liter
        case inch, millimeter, centimeter

        var names: [String] {
            switch self {
            case .ounce: ["oz", "ounce"]
            case .pound: ["lb", "pound"]
            case .milligram: ["mg"]
            case .gram: ["g", "gram"]
            case .kilogram: ["kg", "kilo", "kilogram"]
            case .teaspoon: ["tsp", "teaspoon"]
            case .tablespoon: ["tbsp", "tbs", "tablespoon"]
            case .fluidOunce: ["fl oz", "fl ounce", "fluid oz", "fluid ounce", "floz"]
            case .cup: ["cup", "c"]
            case .pint: ["pint", "pt"]
            case .quart: ["quart", "qt"]
            case .gallon: ["gallon", "gal"]
            case .milliliter: ["ml", "milliliter", "millilitre"]
            case .centiliter: ["cl", "centiliter", "centilitre"]
            case .deciliter: ["dl", "deciliter", "decilitre"]
            case .liter: ["l", "liter", "litre"]
            case .inch: ["inch", "in"]
            case .millimeter: ["mm", "millimeter", "millimetre"]
            case .centimeter: ["cm", "centimeter", "centimetre"]
            }
        }

        static let byName: [String: Unit] = Dictionary(
            allCases.flatMap { unit in unit.names.flatMap { [($0, unit), ($0 + "s", unit)] } } + [("inches", .inch)],
            uniquingKeysWith: { first, _ in first }
        )

        var dimension: Dimension {
            switch self {
            case .ounce, .pound, .milligram, .gram, .kilogram: .weight
            case .inch, .millimeter, .centimeter: .length
            default: .volume
            }
        }

        var isMetric: Bool {
            switch self {
            case .milligram, .gram, .kilogram, .milliliter, .centiliter, .deciliter, .liter, .millimeter, .centimeter: true
            default: false
            }
        }

        //* grams, milliliters or millimeters in one unit
        var base: Double {
            switch self {
            case .milligram: 0.001
            case .gram, .milliliter, .millimeter: 1
            case .kilogram, .liter: 1000
            case .ounce: 28.3495
            case .pound: 453.592
            case .teaspoon: 4.92892
            case .tablespoon: 14.7868
            case .fluidOunce: 29.5735
            case .cup: 236.588
            case .pint: 473.176
            case .quart: 946.353
            case .gallon: 3785.41
            case .centiliter, .centimeter: 10
            case .deciliter: 100
            case .inch: 25.4
            }
        }

        //* the sizes a cook would still use this unit for
        var range: ClosedRange<Double> {
            switch self {
            case .ounce: 0.25...64
            case .pound: 0.25...100
            case .teaspoon: 0.125...12
            case .tablespoon: 0.5...16
            case .fluidOunce: 0.5...64
            case .cup: 0.25...16
            case .pint: 1...8
            case .quart, .gallon: 1...100
            case .gram, .milliliter: 1...1999
            case .kilogram, .liter: 0.5...100
            case .inch: 0.125...48
            case .millimeter: 1...100
            case .centimeter: 0.5...150
            case .milligram, .centiliter, .deciliter: 0...0
            }
        }

        //* the fractions printed on its spoon, cup or ruler, empty for units written as decimals
        var fractions: [Int] {
            switch self {
            case .teaspoon: [2, 4, 8]
            case .tablespoon, .fluidOunce: [2]
            case .cup: [2, 3, 4]
            case .ounce, .pound, .pint, .quart, .gallon: [2, 4]
            case .inch: [2, 4, 8]
            default: []
            }
        }
    }

    static let countWords: Set<String> = Set([
        "clove", "can", "tin", "jar", "bottle", "package", "packet", "pkg", "bag", "bunch", "head", "stalk", "rib", "sprig",
        "stem", "ear", "knob", "stick", "slice", "strip", "piece", "sheet", "wedge", "fillet", "pinch", "dash", "drop",
        "splash", "handful", "scoop"
    ].flatMap { [$0, $0 + "s", $0 + "es"] } + ["box", "boxes"])

    private struct Amount {
        var low: Double
        var high: Double?
        var unit: Unit

        var ends: [Double] { [low] + (high.map { [$0] } ?? []) }
    }

    private static let spoons = [
        (pattern: ModelPattern(#"(?<!\p{L})T$"#, options: []), name: " tbsp"), (pattern: ModelPattern(#"(?<!\p{L})t$"#, options: []), name: " tsp")
    ]

    static func rows(for text: String, gramsPerCup: Double?, words: ChipWords = .english) -> [ChipRow] {
        // T is a tablespoon and t a teaspoon, which lowercasing would lose
        let text = spoons.reduce(Self.unitLast(text)) { $1.pattern.replacing(in: $0, with: $1.name) }
        let numbers = inGrams(ChipNumbers(text).items)
        guard let last = numbers.last, let unit = unit(named: last.following) else {
            if numbers.last?.following.trimmingCharacters(in: .whitespaces).hasPrefix("doz") == true {
                let counts = numbers.map { ($0.value * 12).formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(words.locale)) }
                return [ChipRow(label: words.count, value: counts.joined(separator: words.to))]
            }
            return countRows(text, words: words)
        }
        if unit.dimension == .length {
            return lengthRows(numbers.map(\.value), joiner: numbers[0].following, unit: unit, words: words)
        }

        guard let amount = amount(numbers, unit: unit) else { return [] }
        var rows = [false, true].compactMap { isMetric in
            row(isMetric ? words.metric : words.us, equals(of: amount, isMetric: isMetric, words: words))
        }
        if let gramsPerCup, gramsPerCup > 0 {
            let gramsPerMilliliter = gramsPerCup / Unit.cup.base
            let isWeight = unit.dimension == .weight
            let factor = unit.base * (isWeight ? 1 / gramsPerMilliliter : gramsPerMilliliter)
            let other = Amount(
                low: amount.low * factor, high: amount.high.map { $0 * factor }, unit: isWeight ? .milliliter : .gram
            )
            let units: [Unit] = isWeight ? [.cup, .tablespoon, .teaspoon] : [.gram]
            let best = units.lazy.compactMap { written(other, as: $0, tolerance: 0.15, words: words) }.first
            let second = written(other, as: isWeight ? .milliliter : .ounce, tolerance: 0.15, words: words)
            if let row = row(isWeight ? words.volume : words.weight, [best, second].compactMap { $0 }) {
                rows.append(row)
            }
        }
        return rows
    }

    //* 1 and 1/2 大さじ for 大さじ1と1/2, the one amount written with its unit first
    private static func unitLast(_ text: String) -> String {
        let text = RecipeTimeWords.folded(text)
        guard let match = text.wholeMatch(of: #/\s*(大さじ|小さじ|カップ)\s*(\d.*|[½¼¾⅓⅔])/#) else { return text }
        return match.output.2.replacing("と", with: " and ") + " " + match.output.1
    }

    private static func row(_ label: String, _ values: [String]) -> ChipRow? {
        values.isEmpty ? nil : ChipRow(label: label, value: values.joined(separator: " · "))
    }

    private static func unit(named text: String) -> Unit? {
        let name = text.replacing(".", with: " ")
            .split { $0.isWhitespace || "-‐‑,".contains($0) }
            .filter { $0 != "and" }
            .joined(separator: " ")
        return Unit.byName[name] ?? localUnit(named: text.trimmingCharacters(in: .whitespaces))
    }

    //* 2 Pfund as 1000 g, since a German, Dutch or Danish pound is half a kilogram and no US unit
    private static func inGrams(_ numbers: [ChipNumbers.Item]) -> [ChipNumbers.Item] {
        guard let last = numbers.last, RecipeUnit.leading(last.following[...])?.unit == .metricPound else { return numbers }
        let isProduct = numbers.dropLast().contains { ChipNumbers.multiplies($0.following) }
        return numbers.enumerated().map { index, item in
            let isLast = index == numbers.count - 1
            return ChipNumbers.Item(
                value: isLast || !isProduct ? item.value * RecipeUnit.metricPound.base : item.value, following: isLast ? " g" : item.following
            )
        }
    }

    private static func localUnit(named text: String) -> Unit? {
        guard let written = RecipeUnit.leading(text[...]), written.endWithStop == text.endIndex else { return nil }
        return written.unit.names.lazy.compactMap { Unit.byName[$0] }.first
    }

    private static func amount(_ numbers: [ChipNumbers.Item], unit: Unit) -> Amount? {
        switch numbers.count {
        case 1:
            return Amount(low: numbers[0].value, unit: unit)
        case 2 where ChipNumbers.joinsRange(numbers[0].following):
            return numbers[1].value > numbers[0].value
                ? Amount(low: numbers[0].value, high: numbers[1].value, unit: unit) : nil
        case 2... where numbers.dropLast().allSatisfy({ ChipNumbers.multiplies($0.following) }):
            return Amount(low: numbers.map(\.value).reduce(1, *), unit: unit)
        case 2:
            // 1 lb 4 oz is one weight in two units
            guard let first = Self.unit(named: numbers[0].following), first.dimension == unit.dimension else { return nil }
            return Amount(low: numbers[0].value * first.base / unit.base + numbers[1].value, unit: unit)
        default:
            return nil
        }
    }

    private static func equals(of amount: Amount, isMetric: Bool, words: ChipWords) -> [String] {
        let units = Unit.allCases.filter { $0.isMetric == isMetric && $0.dimension == amount.unit.dimension }
        guard amount.unit.isMetric != isMetric else {
            return Array(units.filter { $0 != amount.unit }.compactMap { written(amount, as: $0, tolerance: 0.04, words: words) }.prefix(3))
        }

        // the same rounding as the Metric and US toggle, so the modal and the paper agree
        let text = amount.ends.map { String(format: "%.4f", $0) }.joined(separator: "-") + " " + amount.unit.names[0]
        let converted = RecipeUnitConverter.convertAmount(in: text, to: isMetric ? .metric : .usCustomary)
        let numbers = ChipNumbers(converted).items
        guard converted != text, let last = numbers.last, let unit = Self.unit(named: last.following),
              let shown = Self.amount(numbers, unit: unit) else {
            return converted == text ? [] : [words.number(converted)]
        }
        let written = words.amount(String(converted.dropLast(last.following.count)), unit, value: last.value)
        // a loosely rounded amount stands alone, since more units beside it would look exact
        let isClose = shown.ends.count == amount.ends.count && zip(shown.ends, amount.ends).allSatisfy {
            abs($0 * unit.base / ($1 * amount.unit.base) - 1) < 0.04
        }
        let others = isClose ? units.filter { $0 != unit }.compactMap { Self.written(shown, as: $0, tolerance: 0.02, words: words) } : []
        return Array(([written] + others).prefix(3))
    }

    //* the amount in another unit, or nil when that unit doesn't suit it or rounds it too far
    private static func written(_ amount: Amount, as unit: Unit, tolerance: Double, words: ChipWords) -> String? {
        let values = amount.ends.map { $0 * amount.unit.base / unit.base }
        guard values.allSatisfy({ unit.range.contains($0 + 0.0001) }) else { return nil }
        let rounded = values.map { round($0, to: unit) }
        guard zip(values, rounded).allSatisfy({ abs($0 - $1.value) <= $0 * tolerance }) else { return nil }
        let texts = rounded.map(\.text)
        let number = texts.first == texts.last ? texts[0] : texts.joined(separator: "-")
        return words.amount(number, unit, value: rounded.last?.value ?? 0)
    }

    private static func round(_ value: Double, to unit: Unit) -> (value: Double, text: String) {
        guard unit.fractions.isEmpty else { return fraction(value, denominators: unit.fractions) }
        let step: Double = switch unit {
        case .kilogram, .liter: 0.05
        case .centimeter: value < 10 ? 0.5 : 1
        case .gram, .milliliter: value < 10 ? 0.5 : value < 100 ? 1 : 5
        default: 1
        }
        let rounded = (value / step).rounded() * step
        return (rounded, rounded.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US"))))
    }

    private static func fraction(_ value: Double, denominators: [Int]) -> (value: Double, text: String) {
        let whole = value.rounded(.down)
        var best = (top: 0, bottom: 1)
        for bottom in denominators {
            let top = Int(((value - whole) * Double(bottom)).rounded())
            let error = abs(Double(top) / Double(bottom) - (value - whole))
            if error < abs(Double(best.top) / Double(best.bottom) - (value - whole)) - 0.0001 {
                best = (top, bottom)
            }
        }
        let total = Int(whole) + best.top / best.bottom
        let top = best.top % best.bottom
        let rounded = Double(total) + Double(top) / Double(best.bottom)
        if top == 0 { return (rounded, String(total)) }
        return (rounded, (total > 0 ? "\(total) " : "") + "\(top)/\(best.bottom)")
    }

    private static func lengthRows(_ values: [Double], joiner: String, unit: Unit, words: ChipWords) -> [ChipRow] {
        let separator = values.count > 1 && ChipNumbers.multiplies(joiner) ? " x " : "-"
        let units: [Unit] = [.inch, .centimeter, .millimeter].filter { $0 != unit }
        func text(_ target: Unit) -> String? {
            let sizes = values.map { $0 * unit.base / target.base }
            let rounded = sizes.map { round($0, to: target) }
            guard sizes.allSatisfy({ target.range.contains($0 + 0.0001) }),
                  zip(sizes, rounded).allSatisfy({ abs($0 - $1.value) <= $0 * 0.1 }) else { return nil }
            return words.amount(rounded.map(\.text).joined(separator: separator), target, value: rounded.map(\.value).max() ?? 0)
        }
        return [false, true].compactMap { isMetric in
            row(isMetric ? words.metric : words.us, units.filter { $0.isMetric == isMetric }.compactMap(text))
        }
    }

    //* a count such as 2 cloves has no other unit, so it shows what half and twice as much come to
    private static func countRows(_ text: String, words: ChipWords) -> [ChipRow] {
        let rows = [(words.half, 0.5), (words.double, 2.0)].map { label, factor in
            ChipRow(label: label, value: RecipeServingsScaler.scaleLine(text, by: factor))
        }
        return rows.allSatisfy { $0.value != text } ? rows : []
    }
}

// MARK: - Temperatures

enum ChipTemperature {
    static func namesScale(_ text: String) -> Bool {
        text.lowercased().contains { "fc℉℃".contains($0) }
    }

    static func rows(for raw: String, line: String, pageScale: String? = nil, words: ChipWords = .english) -> [ChipRow] {
        let text = RecipeHeatWords.inEnglish(raw, pageScale: pageScale) ?? raw
        var lowercased = text.lowercased()
        if let mark = lowercased.prefixMatch(of: #/gas(?:\s*mark)?/#) {
            return gasRows(for: String(text[mark.range.upperBound...]), words: words)
        }
        if !namesScale(text) {
            let degrees = text.matches(of: #/\d+/#).compactMap { Int($0.output) }
            guard let low = degrees.min(), let scale = low > BareTemperature.highestCelsius ? "F" : pageScale else { return [] }
            lowercased += scale.lowercased()
        }
        guard let scale = lowercased.last(where: { "fc℉℃".contains($0) }) else { return [] }
        let isCelsius = lowercased.contains("celsius") || (!lowercased.contains("fahrenheit") && "c℃".contains(scale))
        let isNegative = text.first.map { "-−".contains($0) } ?? false
        let degrees = text.matches(of: #/\d+/#).prefix(2).compactMap { Int($0.output) }
        guard let first = degrees.first else { return [] }
        let values = [isNegative ? -first : first] + degrees.dropFirst()

        let others = values.map { converted($0, fromCelsius: isCelsius) }
        let fahrenheit = isCelsius ? others : values
        let celsius = isCelsius ? values : others
        var rows = [
            ChipRow(label: words.fahrenheit, value: joined(fahrenheit.map(String.init)) + "°F"),
            ChipRow(label: words.celsius, value: joined(celsius.map(String.init)) + "°C")
        ]

        guard isOven(line, around: raw) else { return rows }
        let exact = isCelsius ? values.map(Double.init) : values.map { Double($0 - 32) * 5 / 9 }
        let marks = exact.compactMap { gasMark(celsius: $0) }
        if marks.count == values.count {
            rows.append(ChipRow(label: words.gasMark, value: joined(marks)))
            rows.append(heatRow(celsius: exact, words: words))
        }
        return rows
    }

    private static let gasMarks: [(mark: String, value: Double, fahrenheit: Int, celsius: Int)] = [
        ("1/4", 0.25, 225, 110), ("1/2", 0.5, 250, 130), ("1", 1, 275, 140), ("2", 2, 300, 150), ("3", 3, 325, 170), ("4", 4, 350, 180),
        ("5", 5, 375, 190), ("6", 6, 400, 200), ("7", 7, 425, 220), ("8", 8, 450, 230), ("9", 9, 475, 240), ("10", 10, 500, 260)
    ]

    private static func gasRows(for text: String, words: ChipWords) -> [ChipRow] {
        let found = ChipNumbers(text).items.compactMap { item in gasMarks.first { $0.value == item.value } }
        guard !found.isEmpty else { return [] }
        return [
            ChipRow(label: words.fahrenheit, value: joined(found.map { String($0.fahrenheit) }) + "°F"),
            ChipRow(label: words.celsius, value: joined(found.map { String($0.celsius) }) + "°C"),
            heatRow(celsius: found.map { Double($0.celsius) }, words: words)
        ]
    }

    private static func heatRow(celsius: [Double], words: ChipWords) -> ChipRow {
        let heats = celsius.map { heatName(celsius: $0, words: words) }
        return ChipRow(
            label: words.ovenHeat,
            value: heats.first == heats.last ? heats[0] : heats[0] + words.spacedTo + heats[heats.count - 1].lowercased(with: words.locale)
        )
    }

    private static func joined(_ values: [String]) -> String {
        values.first == values.last ? values[0] : values.joined(separator: "-")
    }

    private static func converted(_ degrees: Int, fromCelsius: Bool) -> Int {
        // the same rounding as the Metric and US toggle, which leaves temperatures below zero alone
        let text = "\(degrees)°" + (fromCelsius ? "C" : "F")
        let result = RecipeUnitConverter.convertTemperatures(in: text, to: fromCelsius ? .usCustomary : .metric)
        if degrees >= 0, result != text, let value = Int(result.prefix { $0 != "°" }) {
            return value
        }
        let value = Double(degrees)
        return Int((fromCelsius ? value * 9 / 5 + 32 : (value - 32) * 5 / 9).rounded())
    }

    //* false for frying oil, syrup and the inside of meat, where a gas mark means nothing
    private static func isOven(_ line: String, around chip: String) -> Bool {
        let text = line.lowercased()
        let start = text.range(of: chip.lowercased())?.lowerBound ?? text.endIndex
        let oven = #/\b(?:oven(?![ -]?(?:safe|proof))|bake|baking(?!\s+(?:powder|soda))|roast(?:ing)?|broil(?:er|ing)?)\b/#
        let other = #/\b(?:air[ -]?fry(?:er|ing)?|(?:deep[ -])?(?:fry(?:er|ing)?|fried)|grill(?:ing)?|barbecue|smoker|griddle|internal(?:ly)?|reach(?:es)?|registers?|reads|thermometer|(?:pre)?heat(?:(?!oven|bak|roast)[^.;,]){0,40}?\b(?:oil|fat|lard|butter|syrup|sugar|caramel|milk|cream|water)|(?:oil|syrup|sugar|caramel|milk|water)\s+(?:to|reaches|is)|candy)\b/#
        // the last cue before the temperature decides, as in "heat the oven to 400°F, then fry at 350°F"
        let before = text[..<start]
        let ovenEnd = before.matches(of: oven).last?.range.upperBound
        let otherEnd = before.matches(of: other).last?.range.upperBound
        if ovenEnd != nil || otherEnd != nil {
            return (ovenEnd ?? text.startIndex) > (otherEnd ?? text.startIndex)
        }
        let after = text[start...]
        return after.contains(oven) || !after.contains(other) && RecipeHeatWords.isOven(line) != false
    }

    private static func gasMark(celsius: Double) -> String? {
        guard (105...265).contains(celsius) else { return nil }
        let marks: [(under: Double, mark: String)] = [
            (115, "1/4"), (135, "1/2"), (145, "1"), (155, "2"), (175, "3"), (185, "4"), (195, "5"), (215, "6"), (225, "7"),
            (235, "8"), (250, "9")
        ]
        return marks.first { celsius < $0.under }?.mark ?? "10"
    }

    private static func heatName(celsius: Double, words: ChipWords) -> String {
        switch celsius {
        case ..<145: words.veryLow
        case ..<175: words.low
        case ..<195: words.moderate
        case ..<235: words.hot
        default: words.veryHot
        }
    }
}

// MARK: - Times

struct ChipDuration: Equatable {
    //* seconds, where a range counts down to its lower end
    var low: TimeInterval
    var high: TimeInterval?
    //* the same time written another way, each end as counts of units
    private var other: [[Part]]?

    //* a count of one unit, where the unit is an index into units
    private struct Part: Equatable {
        var value: Double
        var unit: Int
    }

    private static let units: [(name: String, seconds: Double)] = [
        ("month", 2_592_000), ("week", 604_800), ("day", 86_400), ("hour", 3600), ("minute", 60), ("second", 1)
    ]
    private static let formatUnits: [Duration.UnitsFormatStyle.Unit] = [.weeks, .weeks, .days, .hours, .minutes, .seconds]

    private static let names = [
        ["mo", "mos", "month", "months"], ["w", "wk", "wks", "week", "weeks"], ["d", "day", "days"], ["h", "hr", "hrs", "hour", "hours"],
        ["m", "min", "mins", "minute", "minutes"], ["s", "sec", "secs", "second", "seconds"]
    ]

    //* the first word that names a unit, past words such as "more" and "full"
    private static func unit(in text: String) -> Int? {
        text.lowercased().split { !$0.isLetter }.lazy.compactMap { word in
            names.firstIndex { $0.contains(String(word)) }
        }.first
    }

    private static let words: [(name: String, value: Int)] = [
        ("twenty[-\\s]five", 25), ("thirty[-\\s]five", 35), ("forty[-\\s]five", 45), ("fifty[-\\s]five", 55), ("one", 1), ("two", 2), ("three", 3),
        ("four", 4), ("five", 5), ("six", 6), ("seven", 7), ("eight", 8), ("nine", 9), ("ten", 10), ("eleven", 11), ("twelve", 12),
        ("fifteen", 15), ("eighteen", 18), ("twenty", 20), ("thirty", 30), ("forty", 40), ("fifty", 50), ("sixty", 60), ("ninety", 90)
    ]
    private static let rewrites: [(pattern: ModelPattern, text: String)] = [
        (ModelPattern(#"\bthree[-\s]quarters\s+of\s+an[-\s]"#), "3/4 "),
        (ModelPattern(#"\b(?:a\s+)?quarter\s+(?:of\s+)?an[-\s]"#), "1/4 "),
        (ModelPattern(#"^(?:half\s+an?|a\s+half|half)[-\s]"#), "1/2 "),
        (ModelPattern(#"^an?\s"#), "1 ")
    ] + words.map { (ModelPattern("\\b\($0.name)\\b"), String($0.value)) } + [
        (ModelPattern(#"^(\d+)\s+and\s+(?:an?\s+)?half\s+(\p{L}+)$"#), "$1 1/2 $2"),
        (ModelPattern(#"^(\d+)\s+and\s+(?:an?\s+)?quarter\s+(\p{L}+)$"#), "$1 1/4 $2"),
        (ModelPattern(#"^(\d+)\s+(\p{L}+)\s+and\s+(?:an?\s+)?half$"#), "$1 1/2 $2"),
        (ModelPattern(#"^(\d+)\s+(\p{L}+)\s+and\s+(?:an?\s+)?quarter$"#), "$1 1/4 $2"),
        (ModelPattern(#"^(\d+)\s?h\s?(\d+)(?:\s?m\p{L}*)?$"#), "$1 hours $2 minutes")
    ]

    //* half an hour, ten minutes and 1h30 in numbers and units
    private static func inDigits(_ text: String) -> String {
        rewrites.reduce(text.trimmingCharacters(in: .whitespaces)) { $1.pattern.replacing(in: $0, with: $1.text) }
    }

    init?(_ raw: String) {
        // English first, so a word two languages share keeps its English meaning
        guard let read = Self(english: raw) ?? RecipeTimeWords.inEnglish(raw).flatMap({ Self(english: $0) }) else { return nil }
        self = read
    }

    private init?(english raw: String) {
        let text = Self.inDigits(raw)
        var total = 0.0
        var held: [Double] = []
        var parts: [Part] = []
        var range: (low: Double, high: Double)?
        for item in ChipNumbers(text).items {
            if ChipNumbers.joinsRange(item.following) {
                held.append(item.value)
                continue
            }
            guard let unit = Self.unit(in: item.following) else {
                return nil
            }
            // the first unit of a range covers both its ends, and a smaller unit after it belongs to the upper one
            let seconds = Self.units[unit].seconds
            if let lower = held.last {
                range = (total + lower * seconds, total + item.value * seconds)
                held = []
            } else if let current = range {
                range = (current.low, current.high + item.value * seconds)
            }
            total += item.value * seconds
            parts.append(Part(value: item.value, unit: unit))
        }
        guard total > 0, let unit = parts.first?.unit else { return nil }

        low = range?.low ?? total
        high = range.flatMap { $0.high > $0.low ? $0.high : nil }
        guard unit > 0 else { return }

        let ends = [low] + (high.map { [$0] } ?? [])
        let written = ends.map { end in
            parts.count == 1 ? [Part(value: (end / Self.units[unit].seconds * 100).rounded() / 100, unit: unit)] : Self.parts(end)
        }
        let split = ends.map { Self.parts($0) }
        if split != written {
            other = split
        } else if let smaller = ends.map({ Self.single($0) }) as? [Part] {
            other = smaller.map { [$0] }
        }
    }

    //* the same time written another way, as in 1 hour 30 minutes for 90 minutes
    var otherForm: String? { otherForm(in: .english) }

    func otherForm(in words: ChipWords) -> String? {
        other.map { Self.joined($0, words: words) }
    }

    //* a countdown only runs while the app is open, so one longer than a day isn't offered
    var canCountDown: Bool {
        low <= 86_400
    }

    static func split(_ seconds: Double, words: ChipWords = .english) -> String {
        text(of: parts(seconds), words: words)
    }

    //* whole weeks, days, hours, minutes and seconds
    private static func parts(_ seconds: Double) -> [Part] {
        var rest = seconds.rounded()
        var parts: [Part] = []
        for (index, unit) in units.enumerated().dropFirst() where rest >= unit.seconds {
            let value = (rest / unit.seconds).rounded(.down)
            parts.append(Part(value: value, unit: index))
            rest -= value * unit.seconds
        }
        return parts
    }

    //* the whole duration in one smaller unit, as in 90 minutes, or nil below an hour
    private static func single(_ seconds: Double) -> Part? {
        let unit = seconds >= 604_800 ? 2 : seconds >= 86_400 ? 3 : seconds >= 3600 ? 4 : 5
        guard unit < 5 || seconds > 60 && seconds.truncatingRemainder(dividingBy: 60) != 0 else { return nil }
        return Part(value: seconds / units[unit].seconds, unit: unit)
    }

    private static func text(of parts: [Part], words: ChipWords) -> String {
        parts.map { words.time($0.value, formatUnits[$0.unit]) }.joined(separator: words.timeGap)
    }

    //* 60 to 90 minutes when both ends are one count of one unit, and both in full otherwise
    private static func joined(_ ends: [[Part]], words: ChipWords) -> String {
        let texts = ends.map { text(of: $0, words: words) }
        guard ends.count == 2 else { return texts.joined() }
        if ends.allSatisfy({ $0.count == 1 }), ends[0][0].unit == ends[1][0].unit {
            let numbers = ends.map { $0[0].value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(words.locale)) }
            if let range = texts[1].range(of: numbers[1]) {
                return texts[1].replacingCharacters(in: range, with: numbers[0] + words.to + numbers[1])
            }
        }
        return texts.joined(separator: words.spacedTo)
    }

    //* the clock time some seconds from now, with the day once it's another one
    static func endText(
        after seconds: [TimeInterval], from now: Date, calendar: Calendar = .current, locale: Locale = .current, joiner: String = " to "
    ) -> String {
        let texts = seconds.map { seconds in
            let end = now.addingTimeInterval(seconds)
            var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            if !calendar.isDate(end, inSameDayAs: now) {
                style = seconds < 518_400 ? style.weekday(.abbreviated) : style.month(.abbreviated).day()
            }
            return end.formatted(style.hour().minute())
        }
        return texts.first == texts.last ? texts.first ?? "" : texts.joined(separator: joiner)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let tail = String(format: "%02d", total % 60)
        return total >= 3600
            ? String(format: "%d:%02d:", total / 3600, total / 60 % 60) + tail
            : "\(total / 60):" + tail
    }
}

// MARK: - Countdowns

struct ChipCountdown: Equatable {
    enum State: Equatable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    var duration: TimeInterval
    var state = State.idle

    func remaining(at now: Date) -> TimeInterval {
        switch state {
        case .idle: duration
        case .running(let end): min(max(end.timeIntervalSince(now), 0), duration)
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    var isRunning: Bool { end != nil }

    var end: Date? {
        if case .running(let end) = state { end } else { nil }
    }

    mutating func start(at now: Date) {
        guard !isRunning else { return }
        state = .running(end: now.addingTimeInterval(state == .finished ? duration : remaining(at: now)))
    }

    mutating func pause(at now: Date) {
        guard isRunning else { return }
        state = .paused(remaining: remaining(at: now))
    }
}

//* the countdowns started from time chips, which go on after the modal closes and ring when they reach zero
@Observable
final class ChipTimers {
    struct Key: Hashable {
        var recipeID: UUID?
        var text: String
        var line: String
        //* what the tag and the modal speak, which a renamed heading may change without making another timer
        var language: RecipeGenerationLanguage

        init(_ chip: InspectedChip, recipeID: UUID?) {
            self.recipeID = chip.recipeID ?? recipeID
            text = chip.text
            line = chip.line
            language = chip.language
        }

        var chip: InspectedChip {
            InspectedChip(kind: .time, text: text, line: line, recipeID: recipeID, language: language)
        }

        static func == (first: Key, second: Key) -> Bool {
            first.recipeID == second.recipeID && first.text == second.text && first.line == second.line
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(recipeID)
            hasher.combine(text)
            hasher.combine(line)
        }
    }

    private var countdowns: [Key: ChipCountdown] = [:]
    @ObservationIgnored private var tasks: [Key: Task<Void, Never>] = [:]
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    @ObservationIgnored private let ring: () -> Void

    init(ring: @escaping () -> Void) {
        self.ring = ring
    }

    func countdown(for key: Key, duration: TimeInterval) -> ChipCountdown {
        countdowns[key] ?? ChipCountdown(duration: duration)
    }

    //* every countdown that isn't idle, the finished ones first, then the next to end, then the paused ones
    var started: [Key] {
        func rank(_ countdown: ChipCountdown) -> (Int, TimeInterval) {
            switch countdown.state {
            case .finished: (0, countdown.duration)
            case .running(let end): (1, end.timeIntervalSinceReferenceDate)
            case .paused(let remaining): (2, remaining)
            case .idle: (3, 0)
            }
        }
        return countdowns.filter { $0.value.state != .idle }
            .sorted { first, second in
                let ranks = (rank(first.value), rank(second.value))
                return ranks.0 == ranks.1 ? first.key.line < second.key.line : ranks.0 < ranks.1
            }
            .map(\.key)
    }

    //* the same timers in an order seen earlier, so pausing one doesn't move it out from under the pointer
    func started(keeping order: [Key]) -> [Key] {
        let started = started
        return order.filter(started.contains) + started.filter { !order.contains($0) }
    }

    func start(_ key: Key, duration: TimeInterval) {
        var countdown = countdown(for: key, duration: duration)
        guard !countdown.isRunning else { return }
        countdown.start(at: .now)
        countdowns[key] = countdown

        let remaining = countdown.remaining(at: .now)
        tasks[key] = Task { [weak self] in
            // the continuous clock keeps counting while the Mac sleeps
            try? await Task.sleep(for: .seconds(remaining), tolerance: .milliseconds(100), clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.finish(key)
        }
        updateActivity()
    }

    func pause(_ key: Key) {
        stopTask(key)
        countdowns[key]?.pause(at: .now)
        updateActivity()
    }

    func reset(_ key: Key) {
        stopTask(key)
        countdowns[key] = nil
        updateActivity()
    }

    private func finish(_ key: Key) {
        tasks[key] = nil
        countdowns[key]?.state = .finished
        updateActivity()
        ring()
    }

    private func stopTask(_ key: Key) {
        tasks.removeValue(forKey: key)?.cancel()
    }

    //! App Nap and idle sleep would both hold the alert back, so neither may start while a countdown runs
    private func updateActivity() {
        if tasks.isEmpty {
            activity.map(ProcessInfo.processInfo.endActivity)
            activity = nil
        } else if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recipe timer"
            )
        }
    }
}

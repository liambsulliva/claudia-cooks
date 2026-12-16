//
//  RecipeMarkdownLanguageChips.swift
//  claudia-cooks
//

import Foundation

//* finds the times, temperatures and amounts that are written with words from a language other than English
enum RecipeMarkdownLanguageChips {
    enum Kind { case time, temp, measure }

    static func matches(in text: String) -> [(kind: Kind, range: NSRange)] {
        // the folded text keeps every UTF-16 unit in its place
        let folded = RecipeTimeWords.folded(text) as NSString
        var found: [(kind: Kind, range: NSRange)] = []
        var end = 0
        let units = Array((folded as String).utf16)
        for start in units.indices where start >= end && canStart(at: start, in: units) {
            // a string bridged from NSString is slow to step through, so this copies the part a chip could cover
            var near = folded.substring(with: NSRange(location: start, length: min(64, folded.length - start)))
            near.makeContiguousUTF8()
            let slice = near[...]
            let before = folded.substring(with: NSRange(location: max(0, start - 24), length: min(24, start)))
            let isNumber = slice.first?.isASCII == true && slice.first?.isNumber == true || slice.first.map { RecipeNumber.fractions[$0] != nil } == true

            var best: (kind: Kind, length: Int)?
            if let length = time(slice, before: before, isNumber: isNumber) { best = (.time, length) }
            if let length = temperature(String(slice), before: before), length > best?.length ?? 0 { best = (.temp, length) }
            if best == nil, isNumber || slice.hasPrefix("大") || slice.hasPrefix("小") || slice.hasPrefix("カ"), let length = measure(slice) { best = (.measure, length) }
            guard let best else { continue }
            found.append((best.kind, NSRange(location: start, length: best.length)))
            end = start + best.length
        }
        return found
    }

    // MARK: - Where a chip can start

    private static let unspaced = #"\p{Script=Hangul}\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー"#
    private static func anyOf(_ words: [String]) -> String {
        "(?:" + words.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
    }

    //* the first two UTF-16 units of each word a chip can open with
    private static let openings: Set<UInt32> = {
        let words = RecipeTimeWords.openingWords + RecipeHeatWords.leadingScales + ["大さじ", "小さじ", "カップ"]
        return Set(words.flatMap { word in
            [word, word.prefix(1).uppercased() + word.dropFirst()].map { word in
                let units = Array(word.utf16)
                return pair(units[0], units.count > 1 ? units[1] : 0x20)
            }
        })
    }()

    private static func pair(_ first: UInt16, _ second: UInt16) -> UInt32 { UInt32(first) << 16 | UInt32(second) }

    //! this runs at every letter of a recipe that streams in, so it only looks at a few units
    private static func canStart(at index: Int, in units: [UInt16]) -> Bool {
        let unit = units[index]
        let before = index > 0 ? units[index - 1] : 0x20
        if isDigit(unit) || (0xBC...0xBE).contains(unit) || (0x2153...0x215E).contains(unit) {
            guard !isSpacedLetter(before), !isDigit(before) else { return false }
            let isMark = [0x2E, 0x2C, 0x2F, 0x2044].contains(before)
            return !(isMark && index > 1 && isDigit(units[index - 2]))
        }
        let next = index + 1 < units.count ? units[index + 1] : 0x20
        guard openings.contains(pair(unit, next)) || openings.contains(pair(unit, 0x20)) && !isSpacedLetter(next) else { return false }
        // 한 at the end of 충분한 is no number, and neither is 二 in 第二天
        if (0xAC00...0xD7AF).contains(unit) { return !(0xAC00...0xD7AF).contains(before) && !isDigit(before) }
        if unit > 0x2E80 { return before != 0x7B2C && before != 0x6BCF && !isDigit(before) }
        return (0x0E00...0x0E7F).contains(unit) ? !isDigit(before) : !isSpacedLetter(before) && !isDigit(before)
    }

    private static func isDigit(_ unit: UInt16) -> Bool { (0x30...0x39).contains(unit) }

    //* a letter of a script that puts spaces between words
    private static func isSpacedLetter(_ unit: UInt16) -> Bool {
        if unit < 0x80 { return (0x61...0x7A).contains(unit | 0x20) || unit == 0x5F }
        guard unit < 0x2E80 || (0xA000...0xABFF).contains(unit) || unit > 0xFF00, let scalar = Unicode.Scalar(unit) else { return false }
        if (0xFF66...0xFF9F).contains(unit) { return false }
        return scalar.properties.isAlphabetic || [.nonspacingMark, .spacingMark].contains(scalar.properties.generalCategory)
    }

    // MARK: - Times

    private static func time(_ slice: Substring, before: String, isNumber: Bool) -> Int? {
        guard let found = RecipeTimeWords.leading(slice), found.isLocal else { return nil }
        let text = slice.prefix(found.count)
        let after = slice.dropFirst(found.count)
        let lowered = text.lowercased()
        guard let unit = lowered.split(whereSeparator: { !$0.isLetter }).last.map(String.init) else { return nil }

        // words that are also English, or that mean something else, need a neighbour from their own language
        switch unit {
        case "time", "timer":
            let isPlural = unit == "timer" && isNumber && !lowered.hasPrefix("1 ")
            guard isPlural || lowered.contains(scandinavian) || before.lowercased().contains(beforeTime) else { return nil }
        case "jam":
            guard isNumber || lowered.contains("setengah") || lowered.hasPrefix("satu"), !after.lowercased().starts(with: jamFood) else { return nil }
        // a Russian teaspoon
        case "ч":
            guard !after.lowercased().starts(with: #/\.?\s*л/#) else { return nil }
        case "den":
            guard after.starts(with: ending) || before.lowercased().contains(beforeDay) else { return nil }
        default:
            break
        }
        if let last = text.last, let next = after.first, notAfter[last]?.contains(next) == true { return nil }
        // the third of the month, and the second day
        if before.hasSuffix("第") || before.hasSuffix("月") && lowered.contains("日") { return nil }
        return String(text).utf16.count
    }

    private static let scandinavian = #/halv|og|minut|\d[.,]\d|½|¼|¾/#
    private static let beforeTime = #/(?:^|[^\p{L}])(?:i|ca\.?|cirka|omkring|omtrent|etter|efter|minst|mindst|hver|til|på|om|ytterligere|yderligere)\s+$/#
    private static let jamFood = #/\s+(?:jars?|tarts?|doughnuts?|donuts?|sandwich(?:es)?|rolls?|cookies?|packets?|sugar)\b/#
    private static let beforeDay = #/(?:^|[^\p{L}])(?:po|na|přes|až|max\.?|maximálně|alespoň|aspoň|za)\s+$/#
    private static let ending = #/\s*(?:$|[.,;:)]|předem|v\s)/#
    //* 달걀 is an egg, 주먹 a fist, 초콜릿 chocolate and 日本 Japan
    private static let notAfter: [Character: Set<Character>] = [
        "달": ["걀", "콤"], "주": ["먹", "걱", "스"], "초": ["콜", "록"], "일": ["품", "반"], "日": ["本"], "天": ["麻", "妇", "婦"], "周": ["打"]
    ]

    // MARK: - Temperatures

    private static let temperatures: ModelPattern = {
        let to = #"(?:\s*[-‐‑–—~〜～]\s*|\s*(?:到|至|から)\s*|\s+\#(anyOf(RecipeTimeWords.ranges + ["a", "to"]))\s+)"#
        let degrees = anyOf(RecipeHeatWords.degrees)
        let scales = anyOf(RecipeHeatWords.celsius + RecipeHeatWords.fahrenheit)
        let numbers = #"\d{1,3}(?:\s*(?:°|\#(degrees)))?(?:\#(to)\d{1,3})?"#
        let end = #"(?![[\p{L}\p{M}\p{N}_]--[\#(unspaced)]])"#
        return ModelPattern(
            #"^(?:\#(anyOf(RecipeHeatWords.leadingScales))\s*\#(numbers)(?:\s*(?:度|도|°C?))?"#
                + #"|\#(numbers)\s*(?:(?:°\s*|\#(degrees)\s*)(?:по\s+)?\#(scales)|\#(scales)|\#(degrees)(?:\s*[CF](?!\p{L}))?))\#(end)"#
        )
    }()

    private static func temperature(_ slice: String, before: String) -> Int? {
        guard let text = temperatures.groups(in: slice)?[0], RecipeHeatWords.inEnglish(text) != nil else { return nil }
        // 2度 is twice and 12 grade a school year, so a low number needs its scale
        let low = text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }.min() ?? 0
        let isLoose = ["度", "도", "grade", "grad"].contains { text.lowercased().hasSuffix($0) }
        return isLoose && low < 30 && !RecipeHeatWords.leadingScales.contains(where: text.hasPrefix) ? nil : text.utf16.count
    }

    // MARK: - Amounts

    private static let spoonFirst = #/(?:大さじ|小さじ|カップ)\s*(?:\d+と\d\/\d|\d+(?:[.,\/]\d+)?[½¼¾⅓⅔]?|[½¼¾⅓⅔])(?:\s*[〜～~-]\s*\d+(?:[.,\/]\d+)?)?/#

    private static func measure(_ slice: Substring) -> Int? {
        if let match = slice.prefixMatch(of: spoonFirst) { return String(match.output).utf16.count }
        guard let amount = RecipeAmount.leading(slice) else { return nil }
        let hasLocalNumber = (amount.low.usesComma || amount.high?.usesComma == true) && amount.unit?.unit.isMetric == true
            || !amount.separator.isEmpty && !["-", "‐", "‑", "–", "—", "to", "or"].contains(amount.separator.trimmingCharacters(in: .whitespaces))
        if let unit = amount.unit {
            guard unit.isLocal || hasLocalNumber else { return nil }
            // the full stop in ст. л. is part of the unit, and the one after см ends a sentence
            return String(slice[..<(unit.word.contains(".") ? unit.endWithStop : unit.end)]).utf16.count
        }

        let rest = slice[amount.numberEnd...]
        let word = rest.drop { $0 == " " }.prefix(while: \.isLetter)
        // a word with no spaces around it can run on into the next, as in 2個の卵
        let portion = isUnspaced(word.first) ? localPortions.first { isUnspaced($0.first) && word.hasPrefix($0) } : word.lowercased()
        guard let portion, localPortionSet.contains(portion) else { return nil }
        let end = slice.index(word.startIndex, offsetBy: portion.count)
        let next = slice[end...].drop { $0 == " " }.prefix(while: \.isLetter).lowercased()
        guard RecipeLanguageWords.foodsAfterPortion[portion]?.contains(next) != true, !slice[..<end].contains("\n") else { return nil }
        return String(slice[..<end]).utf16.count
    }

    private static func isUnspaced(_ character: Character?) -> Bool { (character?.unicodeScalars.first?.value ?? 0) > 0x2E80 }

    private static let localPortions = RecipeAmount.portions.subtracting(englishPortions).sorted { $0.count > $1.count }
    private static let localPortionSet = Set(localPortions)
    private static let englishPortions = ChipMeasure.countWords.union([
        "pkgs", "pack", "packs", "carton", "cartons", "container", "containers", "block", "blocks", "tub", "tubs", "sachet", "sachets", "dose",
        "bulb", "bulbs", "pc", "pcs", "drizzle", "dozen", "couple", "few", "cube", "cubes", "squeeze", "touch", "bit", "dollop", "dollops", "doz",
        "plaster", "fed", "bund", "teen", "lon", "block"
    ])
}

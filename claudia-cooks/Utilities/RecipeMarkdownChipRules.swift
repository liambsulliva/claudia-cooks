//
//  RecipeMarkdownChipRules.swift
//  claudia-cooks
//

import Foundation

//* decides from the words around it whether text shaped like an amount, a time or a temperature is one
enum RecipeMarkdownChipRules {
    enum Verdict { case keep, temperature, reject }

    struct Candidate {
        var text: String
        //* the rest of the sentence on each side
        var before: String
        var after: String

        init(text full: NSString, range: NSRange) {
            let end = range.location + range.length
            text = full.substring(with: range)
            let start = max(0, range.location - 160)
            before = full.substring(with: NSRange(location: start, length: range.location - start))
            after = full.substring(with: NSRange(location: end, length: min(160, full.length - end)))
            if let stop = sentenceEnd.ranges(in: before).last { before = String(before[stop.upperBound...]) }
            if let stop = sentenceEnd.ranges(in: after).first {
                // a line break ends the text, where a mark is still part of it
                let isBreak = "\n\u{FFFC}".contains(after[stop.lowerBound])
                after = String(after[..<(isBreak ? stop.lowerBound : stop.upperBound)])
            }
        }
    }

    private static let sentenceEnd = ModelPattern(#"[!?;\n\x{FFFC}]|\.(?=\s+\p{Lu})"#, options: [])

    // MARK: - Amounts and times

    static func measure(_ candidate: Candidate) -> Verdict {
        let (text, before, after) = (candidate.text, candidate.before, candidate.after)
        if enumerator.matches(before) || insideNutrition(candidate) { return .reject }
        if text.hasSuffix("C"), bareCelsius.matches(text), chilled.matches(before), preposition.matches(before), ending.matches(after) {
            return .temperature
        }
        if text.lowercased().hasSuffix("in"), hyphenatedNumber.matches(after) { return .reject }

        let unit = String(text.lowercased().reversed().prefix(while: \.isLetter).reversed())
        if compounds[unit]?.matches(after) == true { return .reject }
        // a line can open with "2 clove garlic", but "use 2 can" in a sentence is no amount
        if countNouns.contains(unit), !before.allSatisfy(\.isWhitespace), !single.matches(text), !hyphenatedUnit.matches(text) {
            return .reject
        }
        return .keep
    }

    static func time(_ candidate: Candidate) -> Verdict {
        if enumerator.matches(candidate.before) { return .reject }
        if idiom.matches(candidate.text) || dayOld.matches(candidate.after), !hyphenatedUnit.matches(candidate.text) { return .reject }
        return vague.matches(candidate.after) && article.matches(candidate.text) ? .reject : .keep
    }

    //* "layer" is left out, since "layer 2 sheets of pasta" counts the sheets
    private static let enumerator = ModelPattern(
        #"(?:\b(?:steps?|batch|part|no\.?|number|option|stage|phase|version|method)|#)\s*$"#
    )
    private static let countNouns: Set<String> = [
        "clove", "can", "tin", "jar", "bottle", "package", "packet", "pkg", "bag", "box", "bunch", "head", "stalk", "rib", "sprig", "stem",
        "leaf", "ear", "knob", "stick", "slice", "strip", "piece", "sheet", "wedge", "fillet", "pinch", "dash", "drop", "splash", "handful",
        "scoop"
    ]
    private static let single = ModelPattern(
        #"^(?:.*?(?:\bto\b|\bor\b|[-‐‑–—])\s*)?(?:1|0?\.\d+|\d{1,2}[/⁄]\d{1,2}|[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚])\s*\p{L}+$"#
    )
    private static let hyphenatedUnit = ModelPattern(#"[-‐‑]\p{L}+$"#)
    private static let hyphenatedNumber = ModelPattern(#"^\s*[-‐‑]\s*\d"#)
    private static let compounds: [String: ModelPattern] = [
        "can": #"\s+(?:be|also|not|only|then|opener)\b"#, "pound": #"[-\s]+cakes?\b(?!\s+flour)"#, "sheet": #"[-\s]+(?:pans?|trays?|cakes?)\b"#,
        "stick": #"[-\s]+blenders?\b"#, "box": #"[-\s]+graters?\b"#, "head": #"(?:[-‐‑]on\b|\s+(?:chef|start)\b)"#,
        "rib": #"[-‐‑\s]+(?:eyes?|roasts?|steaks?)\b"#, "strip": #"[-\s]+(?:steaks?|loins?)\b"#, "bottle": #"[-\s]+(?:gourds?|openers?)\b"#,
        "pint": #"[-\s]+glass(?:es)?\b"#, "t": #"[-‐‑'’]\p{L}"#
    ].mapValues { ModelPattern("^" + $0) }
    private static let dayOld = ModelPattern(#"^[-‐‑]old\b"#)
    private static let idiom = ModelPattern(#"^one\s+(?:day|second)$"#)
    private static let article = ModelPattern(#"^an?\s+hour$"#)
    private static let vague = ModelPattern(#"^\s+or\s+(?:two|three|more)\b"#)

    // MARK: - Temperatures

    static func temperature(_ candidate: Candidate) -> Verdict {
        guard bareScale.matches(candidate.text) else { return .keep }
        if insideNutrition(candidate) { return .reject }
        let degrees = numbers(in: candidate.text)
        // 165 F is hot enough to be nothing else, and 40 F needs a word such as "chill" in its sentence
        guard candidate.text.hasSuffix("F"), (degrees.max() ?? 0) < 100 else { return .keep }
        return warmth.matches(candidate.before) || warmth.matches(candidate.after) ? .keep : .reject
    }

    //* 40 C, too few digits to be a temperature without help and too many to be cups
    static func lowCelsius(_ candidate: Candidate) -> Verdict {
        warmth.matches(candidate.before) && preposition.matches(candidate.before) && ending.matches(candidate.after)
            && !insideNutrition(candidate) ? .keep : .reject
    }

    //* 350 in "bake at 350", where the scale is the one the rest of the recipe uses
    static func bareDegrees(_ candidate: Candidate, scale: () -> String?) -> Verdict {
        let degrees = numbers(in: candidate.text)
        guard let low = degrees.min(), let high = degrees.max(), low >= 100, high <= 550, degrees.allSatisfy({ $0 % 5 == 0 }),
              oven.matches(candidate.before), ovenPreposition.matches(candidate.before), ending.matches(candidate.after) else {
            return .reject
        }
        return low > highestCelsius || scale() != nil ? .keep : .reject
    }

    //* no oven goes past this in Celsius, so a higher number is Fahrenheit
    private static let highestCelsius = ChipTemperature.highestCelsius

    //* C or F when every marked temperature in the text agrees, and nil when they differ or there are none
    static func scale(in text: String) -> String? {
        let letters = Set(marked.allGroups(in: text).compactMap { groups in
            groups.texts.dropFirst().compactMap { $0 }.first.map { "cC℃".contains($0.prefix(1)) ? "C" : "F" }
        })
        return letters.count == 1 ? letters.first : nil
    }

    private static let marked = ModelPattern(
        #"(?<![\w#.])\d{1,3}(?:\s*(?:°|º|˚|&deg;|degrees?\b|deg\b)\s*([CF])(?:elsius|ahrenheit)?\b|\s*([℃℉])|\s*(Celsius|Fahrenheit)\b)"#
            + #"|(?<![\w#.])\d{3}\s?((?-i:[CF]))\b"#
    )
    private static let bareScale = ModelPattern(#"^[-−]?[\d\s]+(?:[FC]?\s*(?:to|or|[-‐‑–—])\s*[\d\s]+)?\s*[FC]$"#, options: [])
    private static let bareCelsius = ModelPattern(#"^\d(?:\s*(?:to|or|[-‐‑–—])\s*\d)?\s?C$"#, options: [])
    private static let chilled = ModelPattern(#"\b(?:chill\w*|stor(?:e|ed|es|ing|age)|refrigerat\w*|fridge|freez\w*|cool\w*|cold|keep|kept)\b"#)
    private static let warmth = ModelPattern(
        #"\b(?:chill\w*|stor(?:e|ed|es|ing|age)|refrigerat\w*|fridge|freez\w*|cool\w*|cold|keep|kept|warm\w*|lukewarm|heat\w*|hot|temp|temps|"#
            + #"temperatures?|thermometer|proof\w*|prov(?:e|ing)|internal\w*|oven|bak(?:e|ing)(?!\s+(?:powder|soda))|roast|smok(?:e|er|ing)|"#
            + #"sous[-\s]vide|poach\w*|reach\w*|incubat\w*|ferment\w*)\b"#
    )
    private static let preposition = ModelPattern(
        #"(?:\b(?:at|to|below|under|above|over|around|about|near|is|reaches|reach|hits|until|than|between)|[≤<=~(])\s*$"#
    )
    private static let oven = ModelPattern(
        #"\b(?:bak(?:e|ed|ing)(?!\s+(?:powder|soda))|roast(?:ed|ing)?|(?:pre)?heat(?:ed|ing)?|oven|broil\w*|air[-\s]?fr\w+|(?:deep[-\s])?fry\w*|"#
            + #"grill\w*|smok(?:e|er|ing)|temperature|thermometer|internal)\b"#
    )
    private static let ovenPreposition = ModelPattern(
        #"\b(?:at|to|of|reaches|reads|hits|oven|bake|roast|preheat)\s+(?:(?:about|around|roughly)\s+)?$"#
    )
    private static let ending = ModelPattern(
        #"^\s*(?:$|[.,;:)(!—–/]|(?:for|until|and|or|then|on|in|with|while|if|before|overnight|within|right|when|as|during|through|fan|convection)\b)"#
    )
    private static let nutrition = ModelPattern(#"(?:\d+\s*g?\s*[PCFK]\b[\s/,|·•+–-]*){2,}"#, options: [])

    //* 30 P / 45 C / 22 F is protein, carbs and fat
    private static func insideNutrition(_ candidate: Candidate) -> Bool {
        guard let last = candidate.text.last, "CFcf".contains(last) else { return false }
        let before = String(candidate.before.suffix(40))
        let text = before + candidate.text + candidate.after.prefix(40)
        let start = text.index(text.startIndex, offsetBy: before.count)
        return nutrition.ranges(in: text).contains { $0.contains(start) && text[$0].contains("P") }
    }

    private static func numbers(in text: String) -> [Int] {
        text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
    }
}

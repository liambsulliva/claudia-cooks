//
//  BareTemperature.swift
//  claudia-cooks
//

import Foundation

//* a temperature written without its scale, such as the 350 in "bake at 350", for the chips and the unit converter
enum BareTemperature {
    //* no oven goes past this in Celsius, so a higher number is Fahrenheit
    static let highestCelsius = 260

    //* a letter that can't stand right beside a temperature, since Chinese, Japanese and Korean leave no space there
    static let letter = #"[[\p{L}\p{N}_]--[\p{Script=Hangul}\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]]"#

    struct Found {
        var range: NSRange
        var numbers: [NSRange]
        var isCelsius: Bool
    }

    static func found(in text: String, scale: () -> String?) -> [Found] {
        guard let pattern else { return [] }
        let source = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            let (before, after) = sentence(around: match.range, in: source)
            guard isTemperature(source.substring(with: match.range), before: before, after: after, scale: scale) else { return nil }
            let numbers = [match.range(at: 1), match.range(at: 2)].filter { $0.location != NSNotFound }
            let isFahrenheit = numbers.allSatisfy { (Int(source.substring(with: $0)) ?? 0) > highestCelsius }
            return Found(range: match.range, numbers: numbers, isCelsius: !isFahrenheit && scale() == "C")
        }
    }

    static func isTemperature(_ text: String, before: String, after: String, scale: () -> String?) -> Bool {
        let degrees = text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
        guard let low = degrees.min(), let high = degrees.max(), low >= 100, high <= 550, degrees.allSatisfy({ $0 % 5 == 0 }),
              oven.matches(before), ovenPreposition.matches(before), ending.matches(after) else {
            return false
        }
        return low > highestCelsius || scale() != nil
    }

    //* C or F when every marked temperature in the text agrees, and nil when they differ or there are none
    static func scale(in text: String) -> String? {
        let letters = Set(marked.allGroups(in: text).compactMap { groups in
            groups.texts.dropFirst().compactMap { $0 }.first.map { "cC℃".contains($0.prefix(1)) ? "C" : "F" }
        })
        return letters.count == 1 ? letters.first : nil
    }

    //* the rest of the sentence on each side of a match
    static func sentence(around range: NSRange, in full: NSString) -> (before: String, after: String) {
        let end = range.location + range.length
        let start = max(0, range.location - 160)
        var before = full.substring(with: NSRange(location: start, length: range.location - start))
        var after = full.substring(with: NSRange(location: end, length: min(160, full.length - end)))
        if let stop = sentenceEnd.ranges(in: before).last { before = String(before[stop.upperBound...]) }
        if let stop = sentenceEnd.ranges(in: after).first { after = String(after[..<stop.upperBound]) }
        return (before, after)
    }

    private static let pattern = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_.,/])(\d{3})(?:(?:\s*[-‐‑–—]\s*|\s+(?:to|or)\s+)(\d{3}))?(?:\s*(?:degrees?\b|[°º˚]))?(?![\p{L}\p{N}_])"#
    )
    private static let sentenceEnd = ModelPattern(#"[!?;\n\x{FFFC}]|\.(?=\s+\p{Lu})"#, options: [])
    private static let marked = ModelPattern(
        #"(?<![#.])(?<!\#(letter))\d{1,3}(?:\s*(?:°|º|˚|&deg;|degrees?\b|deg\b)\s*([CF])(?:elsius|ahrenheit)?(?!\#(letter))|\s*([℃℉])|\s*(Celsius|Fahrenheit)(?!\#(letter)))"#
            + #"|(?<![#.])(?<!\#(letter))\d{3}\s?((?-i:[CF]))(?!\#(letter))"#
    )
    private static let oven = ModelPattern(
        #"\b(?:bak(?:e|ed|ing)(?!\s+(?:powder|soda))|roast(?:ed|ing)?|(?:pre)?heat(?:ed|ing)?|oven|broil\w*|air[-\s]?fr\w+|(?:deep[-\s])?fry\w*|"#
            + #"grill\w*|smok(?:e|er|ing)|temperature|thermometer|internal)\b"#
    )
    private static let ovenPreposition = ModelPattern(
        #"\b(?:at|to|of|reaches|reads|hits|oven|bake|roast|preheat)\s+(?:(?:about|around|roughly)\s+)?$"#
    )
    static let ending = ModelPattern(
        #"^\s*(?:$|[.,;:)(!—–/]|(?:for|until|and|or|then|on|in|with|while|if|before|overnight|within|right|when|as|during|through|fan|convection)\b)"#
    )
}

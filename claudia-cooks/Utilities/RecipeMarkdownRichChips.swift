//
//  RecipeMarkdownRichChips.swift
//  claudia-cooks
//

import Foundation

//* wraps the times, temperatures and amounts in a recipe's rendered paragraphs and lists in styled spans
enum RecipeMarkdownRichChips {
    static func annotate(_ html: String) -> String { annotate(html, until: .infinity)! }

    //* gives nil once the time is up, with the chips found so far remembered for the next try
    static func annotate(_ html: String, until deadline: CFAbsoluteTime) -> String? {
        foundNew = false
        let source = Array(html.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(source.count + source.count / 4)
        var copied = 0
        var cursor = 0
        var textStart = 0
        var open: [Element] = []
        var run = TextRun()
        var foundScale: String??
        func scale() -> String? {
            if let foundScale { return foundScale }
            let scale = RecipeMarkdownChipRules.scale(in: html)
            foundScale = .some(scale)
            return scale
        }

        func flushRun() {
            for chip in run.chips(scale: scale) {
                output += source[copied..<chip.start]
                let kind = chip.kind.rawValue
                output += "<span class=\"rich-chip rich-chip--\(kind)\" data-chip-kind=\"\(kind)\">".utf8
                output += source[chip.start..<chip.end]
                output += "</span>".utf8
                copied = chip.end
            }
            run = TextRun()
        }

        func collectText(upTo end: Int) {
            if textStart < end, let element = open.last, element.isProse, !element.isSkipped {
                run.append(source[textStart..<end], at: textStart)
            }
        }

        while cursor < source.count {
            if foundNew {
                foundNew = false
                if CFAbsoluteTimeGetCurrent() > deadline { return nil }
            }
            guard source[cursor] == UInt8(ascii: "<"), let markup = markup(in: source, at: cursor) else {
                cursor += 1
                continue
            }

            collectText(upTo: cursor)
            cursor = markup.end
            if let tag = markup.tag {
                if tag.isClosing {
                    if !inlineTags.contains(tag.name) || open.last?.isSkipped == true { flushRun() }
                    if let index = open.lastIndex(where: { $0.name == tag.name }) {
                        open.removeSubrange(index...)
                    }
                } else {
                    let isSkipped = open.last?.isSkipped == true || tag.isSkipped
                    if !inlineTags.contains(tag.name) || isSkipped { flushRun() }
                    if !tag.isSelfClosing, !voidTags.contains(tag.name) {
                        let isProse = open.last?.isProse == true || ["p", "li"].contains(tag.name)
                        open.append(Element(name: tag.name, isProse: isProse, isSkipped: isSkipped))
                        if rawTextTags.contains(tag.name) {
                            cursor = endOfRawText(tag.name, in: source, from: cursor)
                        }
                    }
                }
            }
            textStart = cursor
        }

        collectText(upTo: source.count)
        flushRun()
        output += source[copied...]
        return String(decoding: output, as: UTF8.self)
    }

    //* the chips in one run of plain text, in UTF-16 offsets, for text typed on the paper
    static func chips(in text: String, page: String? = nil) -> [(kind: String, start: Int, end: Int)] {
        matches(in: text, scale: { RecipeMarkdownChipRules.scale(in: page ?? text) }).map { ($0.kind.rawValue, $0.range.location, $0.range.location + $0.range.length) }
    }

    //* the scale is kept for a text whose chips depend on it
    private static var known: [String: (chips: [(kind: Kind, range: NSRange)], scale: String??)] = [:]
    private static var foundNew = false

    private static func matches(in text: String, scale: () -> String?) -> [(kind: Kind, range: NSRange)] {
        if let known = known[text] {
            guard let used = known.scale, used != scale() else { return known.chips }
        }
        var used: String??
        let chips = findMatches(in: text) {
            let scale = scale()
            used = .some(scale)
            return scale
        }
        if known.count >= 4000 { known = [:] }
        known[text] = (chips, used)
        foundNew = true
        return chips
    }

    private static func findMatches(in text: String, scale: () -> String?) -> [(kind: Kind, range: NSRange)] {
        guard let pattern else { return [] }
        let source = text as NSString
        var found: [(kind: Kind, range: NSRange)] = []
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let candidate = RecipeMarkdownChipRules.Candidate(text: source, range: match.range)
            func has(_ group: String) -> Bool { match.range(withName: group).location != NSNotFound }
            let (kind, verdict): (Kind, RecipeMarkdownChipRules.Verdict) = if has("temp") {
                (.temp, RecipeMarkdownChipRules.temperature(candidate))
            } else if has("time") {
                (.time, RecipeMarkdownChipRules.time(candidate))
            } else if has("measure") {
                (.measure, RecipeMarkdownChipRules.measure(candidate))
            } else if has("low") {
                (.temp, RecipeMarkdownChipRules.lowCelsius(candidate))
            } else {
                (.temp, RecipeMarkdownChipRules.bareDegrees(candidate, scale: scale))
            }
            switch verdict {
            case .keep: found.append((kind, match.range))
            case .temperature: found.append((.temp, match.range))
            case .reject: break
            }
        }
        return withLanguageChips(found, in: text)
    }

    //* adds the chips in other languages, where 1 ora e 30 min takes the place of the 30 min inside it
    private static func withLanguageChips(_ english: [(kind: Kind, range: NSRange)], in text: String) -> [(kind: Kind, range: NSRange)] {
        var found = english
        for match in RecipeMarkdownLanguageChips.matches(in: text) {
            let inside = found.filter { NSIntersectionRange($0.range, match.range).length > 0 }
            guard inside.allSatisfy({ NSUnionRange($0.range, match.range) == match.range && $0.range != match.range }) else { continue }
            let candidate = RecipeMarkdownChipRules.Candidate(text: text as NSString, range: match.range)
            let (kind, verdict): (Kind, RecipeMarkdownChipRules.Verdict) = switch match.kind {
            case .time: (.time, RecipeMarkdownChipRules.time(candidate))
            case .temp: (.temp, .keep)
            case .measure: (.measure, RecipeMarkdownChipRules.measure(candidate))
            }
            guard verdict == .keep else { continue }
            found.removeAll { chip in inside.contains { $0.range == chip.range } }
            found.append((kind, match.range))
        }
        return found.sorted { $0.range.location < $1.range.location }
    }

    // MARK: - Markup

    private static let inlineTags: Set<String> = [
        "a", "abbr", "b", "code", "del", "em", "i", "ins", "mark", "q", "s", "small", "span", "strong", "sub", "sup", "u"
    ]
    private static let voidTags: Set<String> = ["br", "col", "hr", "img", "input", "link", "meta", "source", "wbr"]
    private static let rawTextTags: Set<String> = ["script", "style", "textarea"]
    private static let skippedTags: Set<String> = [
        "h1", "h2", "h3", "h4", "h5", "h6", "script", "style", "textarea", "button", "figure", "svg"
    ]
    private static let skippedClasses: Set<String> = [
        "scene", "macro-chart", "framework-label", "diff-marker", "diff-actions", "rich-chip"
    ]

    private struct Element {
        var name: String
        var isProse: Bool
        var isSkipped: Bool
    }

    private struct Tag {
        var name: String
        var isClosing: Bool
        var isSelfClosing = false
        var isSkipped = false
    }

    //* reads the tag or comment at a "<", or returns nil when the "<" is plain text or is never closed
    private static func markup(in source: [UInt8], at start: Int) -> (tag: Tag?, end: Int)? {
        var index = start + 1
        guard index < source.count else { return nil }

        if source[index...].starts(with: "!--".utf8) {
            index += 3
            while index < source.count, !source[index...].starts(with: "-->".utf8) { index += 1 }
            return (nil, min(index + 3, source.count))
        }
        if source[index] == UInt8(ascii: "!") || source[index] == UInt8(ascii: "?") {
            return source[index...].firstIndex(of: UInt8(ascii: ">")).map { (nil, $0 + 1) }
        }

        let isClosing = source[index] == UInt8(ascii: "/")
        if isClosing { index += 1 }
        guard index < source.count, isLetter(source[index]) else { return nil }

        let name = word(in: source, from: &index)
        var tag = Tag(name: name, isClosing: isClosing, isSkipped: skippedTags.contains(name))
        while index < source.count {
            let byte = source[index]
            if byte == UInt8(ascii: ">") { return (tag, index + 1) }
            if isSpace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: "=") {
                tag.isSelfClosing = byte == UInt8(ascii: "/")
                index += 1
                continue
            }

            tag.isSelfClosing = false
            let attribute = word(in: source, from: &index)
            guard let value = attributeValue(in: source, from: &index) else { return nil }
            if attribute == "class" {
                let classes = value.split(whereSeparator: isSpace).map { String(decoding: $0, as: UTF8.self) }
                tag.isSkipped = tag.isSkipped || !skippedClasses.isDisjoint(with: classes)
            }
        }
        return nil
    }

    private static func word(in source: [UInt8], from index: inout Int) -> String {
        let start = index
        index += 1
        while index < source.count, !isSpace(source[index]), !"=/>".utf8.contains(source[index]) { index += 1 }
        return String(decoding: source[start..<index], as: UTF8.self).lowercased()
    }

    //* returns an empty value for a bare attribute, and nil when a quote is never closed
    private static func attributeValue(in source: [UInt8], from index: inout Int) -> ArraySlice<UInt8>? {
        var next = index
        while next < source.count, isSpace(source[next]) { next += 1 }
        guard next < source.count, source[next] == UInt8(ascii: "=") else { return [] }
        next += 1
        while next < source.count, isSpace(source[next]) { next += 1 }
        guard next < source.count else { return nil }

        let quote = source[next]
        if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            guard let end = source[(next + 1)...].firstIndex(of: quote) else { return nil }
            index = end + 1
            return source[(next + 1)..<end]
        }
        let end = source[next...].firstIndex { isSpace($0) || $0 == UInt8(ascii: ">") } ?? source.count
        index = end
        return source[next..<end]
    }

    private static func endOfRawText(_ name: String, in source: [UInt8], from start: Int) -> Int {
        let closing = Array("</\(name)".utf8)
        var index = start
        while index + closing.count <= source.count {
            if source[index] == closing[0],
               zip(source[index...], closing).allSatisfy({ $0 == $1 || isLetter($0) && $0 | 0x20 == $1 }) {
                return index
            }
            index += 1
        }
        return source.count
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
    }

    private nonisolated static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || (0x09...0x0D).contains(byte)
    }

    // MARK: - Text

    private enum Kind: String {
        case time, temp, measure
    }

    //* one block's text with entities decoded, and the source bytes each UTF-16 unit came from
    private struct TextRun {
        var units: [UInt16] = []
        var starts: [Int] = []
        var ends: [Int] = []

        mutating func append(_ bytes: ArraySlice<UInt8>, at offset: Int) {
            let scalars = Array(String(decoding: bytes, as: UTF8.self).unicodeScalars)
            var start = offset
            var index = 0
            while index < scalars.count {
                var scalar = scalars[index]
                var length = 1
                if scalar == "&", let entity = RecipeMarkdownRichChips.entity(in: scalars[index...]) {
                    scalar = entity.scalar
                    length = entity.length
                }
                let end = start + scalars[index..<(index + length)].reduce(0) { $0 + UTF8.width($1) }
                for unit in UTF16.encode(scalar)! {
                    units.append(unit)
                    starts.append(start)
                    ends.append(end)
                }
                start = end
                index += length
            }
        }

        func chips(scale: () -> String?) -> [(kind: Kind, start: Int, end: Int)] {
            guard !units.isEmpty else { return [] }
            return RecipeMarkdownRichChips.matches(in: String(decoding: units, as: UTF16.self), scale: scale).compactMap { match in
                let first = match.range.location
                let last = first + match.range.length - 1
                // a gap in the source is a tag, which a span can't cross
                guard (first..<last).allSatisfy({ ends[$0] == starts[$0 + 1] }) else { return nil }
                return (match.kind, starts[first], ends[last])
            }
        }
    }

    private static let entities: [String: Unicode.Scalar] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "thinsp": "\u{2009}",
        "deg": "°", "ordm": "º", "ndash": "–", "mdash": "—", "minus": "−", "times": "×", "frasl": "⁄",
        "frac12": "½", "half": "½", "frac14": "¼", "frac34": "¾", "frac13": "⅓", "frac23": "⅔",
        "frac18": "⅛", "frac38": "⅜", "frac58": "⅝", "frac78": "⅞"
    ]

    private static func entity(in text: ArraySlice<Unicode.Scalar>) -> (scalar: Unicode.Scalar, length: Int)? {
        guard let end = text.prefix(12).firstIndex(of: ";") else { return nil }
        let name = String(String.UnicodeScalarView(text[(text.startIndex + 1)..<end]))
        let scalar: Unicode.Scalar?
        if name.lowercased().hasPrefix("#x") {
            scalar = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init)
        } else if name.hasPrefix("#") {
            scalar = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init)
        } else {
            scalar = entities[name]
        }
        return scalar.map { ($0, end - text.startIndex + 1) }
    }

    // MARK: - Patterns

    private static let pattern: NSRegularExpression? = {
        let vulgar = "[½¼¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚]"
        let fraction = #"\d{1,2}[/⁄]\d{1,2}"#
        let number = #"(?:\d+(?:\s+and)?\s+\#(fraction)|\#(fraction)|(?:\d+\s?)?\#(vulgar)"#
            + #"|\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?|\.\d+)"#
        let to = #"(?:\s*[-‐‑–—]\s*|\s+(?:to|or)\s+)"#
        let amount = "\(number)(?:\(to)\(number))?"
        let gap = #"(?:[-‐‑]|\s*)"#

        // without a degree mark C needs three digits and F needs two, and the chip rules settle what is left
        let mark = #"\s*(?:°|º|˚|degrees?|deg\.?)\s*"#
        let scale = "(?:Fahrenheit|fahrenheit|Celsius|celsius|[FfCc])"
        let fahrenheit = #"\s*(?:Fahrenheit|fahrenheit|F)"#
        let celsius = #"\s*C"#
        let temperature = #"(?:(?<![^\s(])[-−])?(?:"#
            + [
                #"\d{1,3}(?:(?:\#(mark)\#(scale)?|\s*[℉℃])?\#(to)\d{1,3})?(?:\#(mark)\#(scale)|\s*[℉℃])"#,
                #"\d{2,3}(?:(?:\#(fahrenheit))?\#(to)\d{2,3})?\#(fahrenheit)"#,
                #"\d{2,3}(?:\#(to)\d{2,3})?\s*[Cc]elsius"#,
                #"\d{3}(?:(?:\#(celsius))?\#(to)\d{3})?\#(celsius)"#,
                #"(?i:gas(?:\s*mark)?\s*)(?:1\s?[/⁄]\s?[24]|[½¼]|10|\d)(?:\#(to)(?:10|\d))?"#
            ].joined(separator: "|") + ")"

        let hours = "(?:hours?|hrs?)"
        let minutes = "(?:minutes?|mins?)"
        let seconds = "(?:seconds?|secs?)"
        let and = #"(?:\s*,)?\s*(?:and\s+)?"#
        let word = "(?:(?:twenty|thirty|forty|fifty)[-\\s]five|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen"
            + "|eighteen|twenty|thirty|forty|fifty|sixty|ninety)"
        let part = #"(?:\s+and\s+a\s+(?:half|quarter)(?!\s+(?:of|cups?|tsp|tbsp|teaspoons?|tablespoons?|pounds?|lb)\b))"#
        let time = "(?i:"
            + [
                // 1h30, 1h 30m and 2h
                #"\d{1,2}\s?h(?:\s?[0-5]?\d\s?(?:minutes?|mins?|m)|[0-5]\d|\s[0-5]\d(?=\s*(?:$|[.,;:)])))?"#,
                #"(?:half\s+an?|half|a\s+half|(?:a\s+)?quarter\s+(?:of\s+)?an|three[-\s]quarters\s+of\s+an)[-\s]hour"#,
                #"(?:an?|\d{1,2}|\#(word))\s+(?:hour|minute)s?\#(part)"#,
                #"(?:\d{1,2}|\#(word))\s+and\s+(?:a\s+)?(?:half|quarter)\s+\#(hours)"#,
                "an?\\s+hour",
                #"\#(word)\s+\#(hours)\#(and)\#(word)\s+\#(minutes)"#,
                #"\#(word)(?:\#(to)\#(word))?[-\s]\#(gap)(?:\#(hours)|\#(minutes)|\#(seconds)|days?|weeks?|months?)"#,
                "\(amount)\(gap)\(hours)\(and)\(number)\(gap)\(minutes)",
                "\(amount)\(gap)\(minutes)\(and)\(number)\(gap)\(seconds)",
                "\(amount)\(gap)(?:\(hours)|\(minutes)|\(seconds)|days?|weeks?|months?)"
            ].joined(separator: "|") + ")"

        let ounces = "(?:oz|ounces?)"
        let pounds = "(?:lbs?|pounds?)"
        let units = [
            "g", "grams?", "mg", "kg", "kilos?", "kilograms?", ounces, pounds,
            "ml", "cl", "dl", "l", "(?:milli|centi|deci)?lit(?:er|re)s?",
            "tsps?", "teaspoons?", "tbsps?", "tbs", "tablespoons?", #"(?:fl\.?|fluid)\s*"# + ounces,
            "cups?", "pt", "pints?", "qts?", "quarts?", "gal", "gallons?",
            "mm", "cm", "(?:milli|centi)met(?:er|re)s?", "inch(?:es)?", "(?<=[-‐‑])in",
            "cloves?", "cans?", "tins?", "jars?", "bottles?", "packages?", "packets?", "pkgs?", "bags?", "box(?:es)?",
            "bunch(?:es)?", "heads?", "stalks?", "ribs?", "sprigs?", "stems?", "lea(?:f|ves)", "ears?", "knobs?",
            "sticks?", "slices?", "strips?", "pieces?", "sheets?", "wedges?", "fillets?",
            "pinch(?:es)?", "dash(?:es)?", "drops?", "splash(?:es)?", "handfuls?", "scoops?", "doz", "dozens?"
        ].joined(separator: "|")
        // a lone letter is a cup or a spoon only after a small amount, since 40 C could be either
        let small = #"(?:\d\s+\#(fraction)|\#(fraction)|(?:\d\s?)?\#(vulgar)|\d(?:\.\d+)?)(?:\#(to)\d)?\s?"#
        let pan = #"(?=\.?\s+(?!(?:the|an?|your)\b)(?:\p{L}+\s+){0,2}(?:pans?|dish(?:es)?|tins?|trays?|casserole|skillet|springform|square|round|sheet)\b)"#
        // "2 in round pan" is no cut, so round counts only as a plural
        let cut = #"(?=\.?\s+(?:thick|apart|(?:long|wide)(?=\s*(?:$|[.,;:)]))|(?:(?:long|wide|even|square)\s+)?"#
            + "(?:cubes?|dice|slices?|pieces?|strips?|chunks?|wedges?|lengths?|segments?|sections?|batons?|matchsticks?|coins?|rounds|squares|sticks))"
            + #"\b)"#
        let measure = "(?i:"
            + [
                #"\#(number)\s*[x×]\s*\#(number)\s*in\#(pan)"#,
                #"(?<=\b(?:an?|the|your|lined|greased|buttered)\s)\d{1,2}\s+in\#(pan)"#,
                #"(?:\#(number)\s*[x×]\s*\#(number)|\#(amount))\s*in\#(cut)"#,
                #"\#(number)(?:\s*[x×]\s*\#(number)){1,2}\#(gap)(?:\#(units))"#,
                #"\#(amount)\#(gap)\#(pounds)\#(and)\#(number)\#(gap)\#(ounces)"#,
                "\(amount)\(gap)(?:\(units))",
                small + "c"
            ].joined(separator: "|") + ")"
            // T is a tablespoon and t a teaspoon
            + "|" + small + "[Tt]"
        let low = #"(?:(?<![^\s(])[-−])?\d{1,2}(?:\#(to)\d{1,2})?\s?C"#
        let bare = #"\d{3}(?:\#(to)\d{3})?(?:\s*(?:degrees?|°|º|˚))?"#

        // Chinese, Japanese and Korean put no space between an amount and the word beside it
        let letter = #"[[\p{L}\p{N}_]--[\p{Script=Hangul}\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]]"#

        return try? NSRegularExpression(
            pattern: #"(?<!\#(letter))(?<!\d[.,/⁄])"#
                + "(?:(?<temp>\(temperature))|(?<time>\(time))|(?<measure>\(measure))|(?<low>\(low))|(?<bare>\(bare)))"
                + "(?!\(letter))"
        )
    }()

    // MARK: - Style

    static let stylesheet: String = """
        .rich-chip {
            position: relative;
            display: inline-block;
            max-width: 100%;
            padding: 0 .42em 0 .34em;
            border-radius: .2em .75em .75em .75em;
            background: color-mix(in srgb, var(--chip-fill) 42%, transparent);
            color: var(--chip-color);
            cursor: pointer;
            touch-action: manipulation;
            font-size: .92em;
            font-weight: 500;
            font-variant-numeric: tabular-nums;
            line-height: 1.28;
            vertical-align: baseline;
        }
        :is(b, strong, [style*="font-weight"]) .rich-chip { font-weight: inherit; }
        /* an inline block doesn't take the line through the text around it */
        :is(s, strike) .rich-chip { text-decoration: line-through; }
        .rich-chip:hover { background: color-mix(in srgb, var(--chip-fill) 70%, transparent); }
        .rich-chip::before {
            content: "";
            display: inline-block;
            width: .86em;
            height: .86em;
            margin-right: .28em;
            vertical-align: -.09em;
            background: center / contain no-repeat;
        }
        /* a page swapped mid-entrance sets a negative --chip-delay to carry on from where it was */
        .rich-chip.is-entering {
            animation: rich-chip-enter .22s cubic-bezier(.2, .7, .3, 1) var(--chip-delay, 0s) backwards;
        }
        @keyframes rich-chip-enter {
            from { opacity: 0; transform: scale(.94); }
        }
        .rich-chip.is-updating {
            animation: rich-chip-reveal .3s ease-out var(--chip-delay, 0s) backwards;
        }
        .rich-chip.is-updating::after {
            content: "";
            position: absolute;
            inset: .2em .3em .2em 1.44em; /* 1.44em clears the icon */
            border-radius: .3em;
            background: linear-gradient(
                100deg,
                color-mix(in srgb, var(--chip-color) 20%, transparent) 35%,
                color-mix(in srgb, var(--chip-color) 6%, transparent) 50%,
                color-mix(in srgb, var(--chip-color) 20%, transparent) 65%
            ) 100% 0 / 300% 100%;
            opacity: 0;
            pointer-events: none;
            animation: rich-chip-shimmer .3s ease-out var(--chip-delay, 0s) backwards;
        }
        @keyframes rich-chip-reveal {
            0%, 45% { color: transparent; }
        }
        @keyframes rich-chip-shimmer {
            0% { opacity: 1; background-position: 100% 0; }
            45% { opacity: 1; }
            100% { opacity: 0; background-position: 0 0; }
        }
        @media (prefers-reduced-motion: reduce) {
            .rich-chip:is(.is-entering, .is-updating), .rich-chip.is-updating::after { animation: none; }
        }
        \(rule(.time, color: "#2b5563", fill: "#a9c9d2", glyph: #"<circle cx="8" cy="8" r="6.2"/><path d="M8 4.4V8l2.5 1.6"/>"#))
        \(rule(.temp, color: "#7b440f", fill: "#f1b272", glyph: #"<path d="M6 9.1V3.4a2 2 0 0 1 4 0v5.7a3.4 3.4 0 1 1-4 0Z"/><path d="M8 6.4v5.4"/>"#))
        \(rule(.measure, color: "#5a3d72", fill: "#c6add6", glyph: #"<rect x="1.4" y="4.6" width="13.2" height="6.8" rx="1.4"/><path d="M4.7 4.6v2.8M8 4.6v3.8M11.3 4.6v2.8"/>"#))
        """

    //* a click on a chip opens its modal, and leaves the caret where it was
    static let script = """
        (function() {
            function chip(event) {
                return event.target.closest ? event.target.closest('.rich-chip') : null;
            }
            let tap;
            function moved(point) {
                return !point || point.identifier !== tap.start.identifier
                    || Math.hypot(point.clientX - tap.start.clientX, point.clientY - tap.start.clientY) > 8;
            }
            document.addEventListener('touchstart', function(event) {
                const element = chip(event);
                tap = element && event.touches.length === 1 ? { element, start: event.touches[0], time: event.timeStamp } : null;
            }, { passive: true });
            document.addEventListener('touchmove', function(event) {
                if (tap && moved(event.touches[0])) tap = null;
            }, { passive: true });
            document.addEventListener('touchcancel', function() { tap = null; }, { passive: true });
            document.addEventListener('touchend', function(event) {
                if (!tap) return;
                const isTap = !moved(event.changedTouches[0]) && event.timeStamp - tap.time < 450;
                const hit = tap;
                tap = null;
                if (!isTap || chip(event) !== hit.element || !event.cancelable || event.defaultPrevented) return;
                event.preventDefault();
                hit.element.click();
            }, { passive: false });
            document.addEventListener('mousedown', function(event) {
                if (event.button === 0 && chip(event)) event.preventDefault();
            });
            document.addEventListener('click', function(event) {
                var element = chip(event);
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.inspectChip;
                if (!element || !handler) return;
                event.preventDefault();
                var line = element.closest('li, p') || element;
                handler.postMessage({
                    kind: element.dataset.chipKind,
                    text: element.textContent.trim(),
                    line: line.textContent.replace(/\\s+/g, ' ').trim(),
                    page: element.dataset.chipKind === 'temp' ? document.body.innerText : ''
                });
            });
        })();
        """

    private static func rule(_ kind: Kind, color: String, fill: String, glyph: String) -> String {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" fill="none" stroke="\#(color)" "#
            + #"stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">\#(glyph)</svg>"#
        return """
            .rich-chip--\(kind.rawValue) { --chip-color: \(color); --chip-fill: \(fill); }
            .rich-chip--\(kind.rawValue)::before {
                background-image: url("data:image/svg+xml;base64,\(Data(svg.utf8).base64EncodedString())");
            }
            """
    }
}

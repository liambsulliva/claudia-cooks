//
//  RecipeAmount.swift
//  claudia-cooks
//

import Foundation

nonisolated enum RecipeUnit: CaseIterable, Sendable {
    case gram, kilogram, milliliter, centiliter, deciliter, liter, centimeter, millimeter
    //* the Pfund, pond, pund and livre of 500 g
    case metricPound
    case ounce, pound, teaspoon, tablespoon, fluidOunce, cup, pint, quart, gallon, inch

    //* the short name, then the full one, then other spellings, or none for a unit that English has no word for
    var names: [String] {
        switch self {
        case .gram: ["g", "gram", "gr", "gm", "gramme"]
        case .kilogram: ["kg", "kilogram", "kilo"]
        case .milliliter: ["ml", "milliliter", "millilitre"]
        case .centiliter: ["cl", "centiliter", "centilitre"]
        case .deciliter: ["dl", "deciliter", "decilitre"]
        case .liter: ["l", "liter", "litre"]
        case .centimeter: ["cm", "centimeter", "centimetre"]
        case .millimeter: ["mm", "millimeter", "millimetre"]
        case .metricPound: []
        case .ounce: ["oz", "ounce"]
        case .pound: ["lb", "pound"]
        case .teaspoon: ["tsp", "teaspoon"]
        case .tablespoon: ["tbsp", "tablespoon", "tbs", "tblsp", "tbl"]
        case .fluidOunce: ["fl oz", "fluid ounce", "fl ounce", "floz"]
        case .cup: ["cup", "cup", "c"]
        case .pint: ["pt", "pint"]
        case .quart: ["qt", "quart"]
        case .gallon: ["gal", "gallon"]
        case .inch: ["inch", "inch"]
        }
    }

    //* the names in the app's other languages, longest first where one starts another
    private var localNames: [String] {
        switch self {
        case .gram: ["gramm", "gramos", "gramo", "grammes", "grammi", "grammo", "gramas", "grama", "グラム", "그램", "克"]
        case .kilogram: ["kilogramm", "kilogramo", "kilogramos", "キログラム", "킬로그램", "公斤", "千克"]
        case .milliliter: ["mililitros", "mililitro", "ミリリットル", "밀리리터", "毫升"]
        case .liter: ["litros", "litro", "litri", "リットル", "리터", "升"]
        case .teaspoon: [
            "teelöffel", "tl", "cucharaditas", "cucharadita", "cdtas", "cdta", "cuillères à café", "cuillère à café", "cuilleres a cafe",
            "cuillere a cafe", "c. à café", "c à café", "c. à c", "càc", "cucchiaini", "cucchiaino", "colheres de chá", "colher de chá",
            "theelepels", "theelepel", "小さじ", "작은술", "小勺", "茶匙"
        ]
        case .tablespoon: [
            "esslöffel", "el", "cucharadas", "cucharada", "cdas", "cda", "cuillères à soupe", "cuillère à soupe", "cuilleres a soupe",
            "cuillere a soupe", "c. à soupe", "c à soupe", "c. à s", "càs", "cucchiai", "cucchiaio", "colheres de sopa", "colher de sopa",
            "eetlepels", "eetlepel", "大さじ", "큰술", "大勺", "汤匙"
        ]
        case .cup: ["tassen", "tasse", "tasses", "tazas", "taza", "tazze", "tazza", "xícaras", "xícara", "kopjes", "kopje", "カップ", "컵", "杯"]
        default: []
        }
    }

    var isMetric: Bool {
        switch self {
        case .gram, .kilogram, .milliliter, .centiliter, .deciliter, .liter, .centimeter, .millimeter, .metricPound: true
        default: false
        }
    }

    var isWeight: Bool {
        switch self {
        case .gram, .kilogram, .metricPound, .ounce, .pound: true
        default: false
        }
    }

    var isLength: Bool {
        switch self {
        case .centimeter, .millimeter, .inch: true
        default: false
        }
    }

    //* grams in one unit of weight, milliliters in one of volume, centimeters in one of length
    var base: Double {
        switch self {
        case .gram, .milliliter, .centimeter: 1
        case .kilogram, .liter: 1000
        case .metricPound: 500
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
        case .millimeter: 0.1
        case .inch: 2.54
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

    // MARK: - Reading

    struct Written: Sendable {
        var unit: RecipeUnit
        var word: String
        var isHyphenated: Bool
        //* a name in another language, which scaling leaves in the form it was written
        var isLocal: Bool
        var start: String.Index
        var end: String.Index
        //* end, with an abbreviation's full stop
        var endWithStop: String.Index
    }

    private static let byName: [String: RecipeUnit] = {
        let pairs = allCases.flatMap { unit in unit.names.flatMap { [($0, unit), ($0 + "s", unit)] } }
        return Dictionary(pairs + [("inches", .inch)], uniquingKeysWith: { first, _ in first })
    }()
    private static let byLocalName: [String: RecipeUnit] = Dictionary(
        allCases.flatMap { unit in (unit.localNames + (RecipeLanguageWords.units[unit] ?? [])).map { ($0, unit) } },
        uniquingKeysWith: { first, _ in first }
    )
    //* names with a space or a full stop inside, by their first letter
    private static let localPhrases = Dictionary(
        grouping: byLocalName.keys.filter { $0.contains { " .à".contains($0) } }.sorted { $0.count > $1.count }, by: { $0.first! }
    )
    private static let unspacedNames = byLocalName.keys.filter(isUnspaced).sorted { $0.count > $1.count }
    //* names that a unit word only starts, as in 1 pound cake
    private static let compounds: [RecipeUnit: Set<String>] = [.pound: ["cake", "cakes"], .cup: ["noodle", "noodles", "cake", "cakes"]]

    private static func isUnspaced(_ name: String) -> Bool { (name.unicodeScalars.first?.value ?? 0) > 0x2E80 }

    private static let openings = openings(of: Array(byName.keys) + byLocalName.keys + RecipeAmount.portions + RecipeAmount.qualifiers)

    //* every way the words can begin, since a reply still streaming in asks for them with each new letter
    static func openings(of words: [String]) -> Set<String> {
        Set(words.flatMap { word in word.indices.map { String(word[...$0]) } })
    }

    //* whether a word still streaming in could turn into a unit, a portion or a size such as "large"
    static func mayBecome(_ word: String) -> Bool {
        let start = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return openings.contains(start)
    }

    //* the unit the text opens with, after any spaces and a hyphen
    static func leading(_ text: Substring) -> Written? {
        var start = text.startIndex
        while start < text.endIndex, text[start].isWhitespace { start = text.index(after: start) }
        var isHyphenated = false
        if start < text.endIndex, text[start] == "-" || text[start] == "‑" {
            isHyphenated = true
            start = text.index(after: start)
        }
        let rest = text[start...]
        guard let first = rest.first, first.isLetter else { return nil }

        func written(_ unit: RecipeUnit, end: String.Index, isLocal: Bool = false) -> Written {
            var stop = end
            if end < text.endIndex, text[end] == "." {
                let next = text.index(after: end)
                if next == text.endIndex || text[next].isWhitespace || "),;".contains(text[next]) { stop = next }
            }
            return Written(
                unit: unit, word: String(rest[..<end]), isHyphenated: isHyphenated, isLocal: isLocal, start: start, end: end, endWithStop: stop
            )
        }

        if isUnspaced(String(first)) {
            guard let name = unspacedNames.first(where: { rest.hasPrefix($0) }), let unit = byLocalName[name] else { return nil }
            return written(unit, end: rest.index(start, offsetBy: name.count), isLocal: true)
        }

        let word = rest.prefix { $0.isLetter && !isUnspaced(String($0)) }
        let name = word.lowercased()
        // a capital T is the larger spoon in US recipes
        if word == "T" { return written(.tablespoon, end: word.endIndex) }
        if name == "fl" || name == "fluid" {
            let second = text[word.endIndex...].drop { $0 == " " || $0 == "." }.prefix(while: \.isLetter)
            return ["oz", "ounce", "ounces"].contains(second.lowercased()) ? written(.fluidOunce, end: second.endIndex) : nil
        }
        if let phrases = first.lowercased().first.flatMap({ localPhrases[$0] }) {
            let lowered = rest.prefix(32).lowercased()
            if let phrase = phrases.first(where: { phrase in
                lowered.hasPrefix(phrase) && !(lowered.dropFirst(phrase.count).first?.isLetter ?? false)
            }), let unit = byLocalName[phrase] {
                return written(unit, end: rest.index(start, offsetBy: phrase.count), isLocal: true)
            }
        }
        if word == "t" { return written(.teaspoon, end: word.endIndex) }
        if let unit = byName[name] {
            let next = text[word.endIndex...].drop { $0 == " " }.prefix(while: \.isLetter).lowercased()
            return compounds[unit]?.contains(next) == true ? nil : written(unit, end: word.endIndex)
        }
        return byLocalName[name].map { written($0, end: word.endIndex, isLocal: true) }
    }
}

//* a number as recipes write them: 2, 1.5, 1,5, 1,200, 1/2, 1 1/2, 1-1/2, 1½, "one", "half a"
nonisolated struct RecipeNumber: Sendable {
    var value: Double
    var end: String.Index
    var usesComma = false
    //* the 2 in 2 1/2, for a count with a size after it
    var whole: Whole?

    struct Whole: Sendable {
        var value: Double
        var end: String.Index
    }

    static let fractions: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
        "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8, "⅙": 1.0 / 6, "⅚": 5.0 / 6
    ]
    private static let words: [String: Double] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
        "twelve": 12, "half": 0.5, "quarter": 0.25
    ]

    static func isWord(_ word: String) -> Bool { words[word.lowercased()] != nil }

    //* the number the text opens with, or nil for a share, a temperature, a ratio such as 80/20 or a name such as 7up
    static func leading(_ text: Substring) -> RecipeNumber? {
        guard let first = text.first else { return nil }
        if first.isLetter { return spelled(text) }
        // past this it is no amount to cook with, and too large to count
        guard let number = written(text), number.value < 1_000_000 else { return nil }
        let next = text[number.end...].first
        return next == "%" || next == "°" || next == "º" || next?.isNumber == true ? nil : number
    }

    private static func spelled(_ text: Substring) -> RecipeNumber? {
        let word = text.prefix(while: \.isLetter)
        guard let value = words[word.lowercased()], let after = text[word.endIndex...].first, after == " " else { return nil }
        let rest = text[word.endIndex...].drop { $0 == " " }
        let next = rest.prefix(while: \.isLetter)
        // "half and half" is a cream and "five spice" a powder
        guard !["and", "spice"].contains(next.lowercased()) else { return nil }
        if value < 1 {
            guard ["a", "an"].contains(next.lowercased()) else {
                return RecipeUnit.leading(rest) == nil ? nil : RecipeNumber(value: value, end: word.endIndex)
            }
            return RecipeNumber(value: value, end: next.endIndex)
        }
        return RecipeNumber(value: value, end: word.endIndex)
    }

    private static func digits(_ text: Substring) -> Substring { text.prefix { $0.isASCII && $0.isNumber } }

    private static func fraction(_ text: Substring) -> (value: Double, end: String.Index)? {
        if let first = text.first, let value = fractions[first] { return (value, text.index(after: text.startIndex)) }
        let top = digits(text)
        guard (1...2).contains(top.count), let slash = text[top.endIndex...].first, "/⁄∕".contains(slash) else { return nil }
        let bottom = digits(text[text.index(after: top.endIndex)...])
        guard (1...2).contains(bottom.count), let above = Double(top), let below = Double(bottom), (1...16).contains(below) else { return nil }
        if let next = text[bottom.endIndex...].first, "/⁄∕".contains(next) { return nil }
        return (above / below, bottom.endIndex)
    }

    private static func written(_ text: Substring) -> RecipeNumber? {
        if let fraction = fraction(text) { return RecipeNumber(value: fraction.value, end: fraction.end) }
        let whole = digits(text)
        guard !whole.isEmpty, let value = Double(whole) else { return nil }
        let rest = text[whole.endIndex...]

        // a whole number with a fraction after it
        var joined = rest.drop { $0 == " " }
        for mark in ["and ", "& ", "+ "] where joined.startIndex > rest.startIndex && joined.hasPrefix(mark) {
            joined = joined.dropFirst(mark.count).drop { $0 == " " }
        }
        if joined.startIndex == rest.startIndex, let first = rest.first, "-‑".contains(first) { joined = rest.dropFirst() }
        if let part = fraction(joined), part.value < 1, joined.startIndex > rest.startIndex || fractions[joined.first!] != nil {
            return RecipeNumber(value: value + part.value, end: part.end, whole: Whole(value: value, end: whole.endIndex))
        }
        if let slash = rest.first, "/⁄∕".contains(slash), rest.dropFirst().first?.isNumber == true { return nil }

        var end = whole.endIndex
        var grouped = String(whole)
        if whole.count <= 3 {
            while text[end...].first == "," {
                let group = digits(text[text.index(after: end)...])
                guard group.count == 3 else { break }
                grouped += group
                end = group.endIndex
            }
        }
        if end > whole.endIndex, grouped.first != "0" {
            let after = text[end...]
            let decimals = after.first == "." ? digits(after.dropFirst()) : ""
            return Double(decimals.isEmpty ? grouped : "\(grouped).\(decimals)").map {
                RecipeNumber(value: $0, end: decimals.isEmpty ? end : decimals.endIndex)
            }
        }
        if let point = rest.first, ".,".contains(point) {
            let decimals = digits(rest.dropFirst())
            if !decimals.isEmpty {
                return Double("\(whole).\(decimals)").map { RecipeNumber(value: $0, end: decimals.endIndex, usesComma: point == ",") }
            }
        }
        return RecipeNumber(value: value, end: whole.endIndex)
    }
}

//* the amount a line opens with, which every reader of ingredient lines shares
nonisolated struct RecipeAmount: Sendable {
    var low: RecipeNumber
    var high: RecipeNumber?
    var separator = ""
    var unit: RecipeUnit.Written?

    //* the end of the last number
    var numberEnd: String.Index { high?.end ?? low.end }
    var end: String.Index { unit?.endWithStop ?? numberEnd }
    //* the middle of a range
    var value: Double { high.map { (low.value + $0.value) / 2 } ?? low.value }

    private static let rangeWords = ["to", "or", "bis", "a", "à", "ou", "oder", "o", "tot"] + RecipeLanguageWords.to
    private static let aboutWords = [
        "about", "approximately", "approx.", "approx", "around", "roughly", "up to", "at least", "circa", "ca.", "ca", "etwa", "environ", "unos", "unas", "約", "약"
    ] + RecipeLanguageWords.about

    private static func pattern(_ words: [String]) -> String { words.map(NSRegularExpression.escapedPattern).joined(separator: "|") }

    //* whether the words after a number, still streaming in, could open the second half of a range
    static func mayOpenRange(_ text: String) -> Bool { rangeOpenings.contains(text.lowercased()) }

    //* whether the words could come before an amount, as "abo" does in "about 2 cups" and 大さ in 大さじ2
    static func mayOpenAmount(_ text: String) -> Bool { aboutOpenings.contains(text.lowercased()) }

    private static let rangeOpenings = RecipeUnit.openings(of: rangeWords)
    private static let aboutOpenings = RecipeUnit.openings(of: aboutWords + ["大さじ", "小さじ", "カップ"])
    private static let rangeFirstWords = Set(rangeWords.map { String($0.prefix { $0 != " " }) })

    //* a quick look before the pattern, which few amounts need
    private static func mayHoldRange(_ rest: Substring) -> Bool {
        let text = rest.drop(while: \.isWhitespace)
        guard let first = text.first else { return false }
        guard first.isLetter, first.unicodeScalars.first!.value < 0x2E80 else { return true }
        return rangeFirstWords.contains(text.prefix { !$0.isWhitespace }.lowercased())
    }

    private static let rangeMark = ModelPattern(
        #"^(?:\s*[-–—‑~〜～]\s*|\s*(?:到|至|から)\s*|\s+(?:\#(pattern(rangeWords)))\s+)"#
    )

    static func leading(_ text: Substring) -> RecipeAmount? {
        guard let low = RecipeNumber.leading(text), low.value > 0 else { return nil }
        var amount = RecipeAmount(low: low)
        let rest = text[low.end...]
        if mayHoldRange(rest), let mark = rangeMark.groups(in: String(rest.prefix(12)))?[0] {
            let next = rest.dropFirst(mark.count)
            if let high = RecipeNumber.leading(next), high.value > low.value {
                amount.high = high
                amount.separator = mark
            }
        }
        amount.unit = RecipeUnit.leading(text[amount.numberEnd...])
        return amount
    }

    private static let lead = ModelPattern(
        #"^\s*(?:(?:\#(pattern(aboutWords)))\s*|[~≈]\s*)?(?:大さじ|小さじ|カップ(?=\s*[\d½¼¾⅓⅔]))?\s*"#
    )

    //* past words such as "about", and past the spoon that Japanese names before its number
    static func afterLead(_ text: Substring) -> Substring {
        let bare = text.drop(while: \.isWhitespace)
        if let first = bare.first, first.isASCII, first.isNumber { return bare }
        let mark = lead.groups(in: String(text.prefix(24)))?[0] ?? ""
        let rest = text.dropFirst(mark.count)
        // "around" only counts with an amount after it
        let hasAmount = RecipeNumber.leading(rest) != nil || rest.lowercased().hasPrefix("a ")
        return mark.allSatisfy(\.isWhitespace) || hasAmount ? rest : text.drop(while: \.isWhitespace)
    }

    // MARK: - Counted portions

    static let containers: Set<String> = Set([
        "can", "cans", "tin", "tins", "jar", "jars", "package", "packages", "pkg", "pkgs", "pack", "packs", "packet", "packets", "bag", "bags",
        "box", "boxes", "bottle", "bottles", "carton", "cartons", "container", "containers", "block", "blocks", "tub", "tubs", "sachet", "sachets",
        "dose", "dosen", "lata", "latas", "boîte", "boîtes", "lattina", "blik", "blikken", "缶", "罐", "캔"
    ]).union(RecipeLanguageWords.containers)
    static let portions: Set<String> = containers.union(RecipeLanguageWords.portions).union([
        "clove", "cloves", "bunch", "bunches", "head", "heads", "bulb", "bulbs", "slice", "slices", "piece", "pieces", "pinch", "pinches",
        "dash", "dashes", "stalk", "stalks", "rib", "ribs", "sprig", "sprigs", "fillet", "fillets", "stick", "sticks", "handful", "handfuls", "pc", "pcs",
        "knob", "knobs", "splash", "splashes", "drizzle", "drop", "drops", "dozen", "couple", "few", "sheet", "sheets", "strip", "strips",
        "wedge", "wedges", "cube", "cubes", "ear", "ears", "scoop", "scoops", "squeeze", "touch", "bit", "dollop", "dollops", "doz",
        "zehe", "zehen", "prise", "prisen", "bund", "stück", "stk", "scheibe", "scheiben", "diente", "dientes", "pizca", "pizcas", "manojo",
        "gousse", "gousses", "pincée", "pincées", "brin", "brins", "spicchio", "spicchi", "pizzico", "dente", "dentes", "pitada",
        "teen", "teentje", "teentjes", "snufje", "片", "かけ", "個", "枚", "本", "束", "쪽", "개", "瓣", "个", "根"
    ])
    static let qualifiers: Set<String> = [
        "heaping", "heaped", "scant", "level", "generous", "rounded", "packed", "good", "full", "small", "large", "big", "medium", "gehäufte"
    ]

    private static let sized = ModelPattern(#"^\s*(?:\p{L}+\s+){0,2}(?:[x×]\s*|\(\s*)?(\d.*)$"#)

    //* grams or milliliters in all, counting 2 x 400 g cans and 1 (14 oz) can by what they hold, or nil for a plain count
    static func measured(_ raw: String) -> (value: Double, isWeight: Bool)? {
        var text = afterLead(raw[...])
        if let word = ["a ", "an "].first(where: { text.lowercased().hasPrefix($0) }) {
            text = text.dropFirst(word.count)
            return afterQualifier(text).unit.flatMap { $0.unit.isLength ? nil : ($0.unit.base, $0.unit.isWeight) }
        }
        // the spoon in 大さじ1 comes first
        let prefixed = RecipeUnit.leading(raw.drop(while: \.isWhitespace)[...])
        guard let amount = leading(text) else { return nil }
        if let prefixed, prefixed.isLocal, amount.unit == nil {
            return (amount.value * prefixed.unit.base, prefixed.unit.isWeight)
        }

        if let unit = amount.unit ?? afterQualifier(text[amount.numberEnd...]).unit, !unit.unit.isLength {
            let next = text[unit.endWithStop...].drop { $0 == " " }.prefix(while: \.isLetter).lowercased()
            // "2-14 oz cans" is two cans and not a range
            if let high = amount.high, high.value >= 5, amount.separator == "-", containers.contains(next) {
                return (amount.low.value * high.value * unit.unit.base, unit.unit.isWeight)
            }
            return (amount.value * unit.unit.base, unit.unit.isWeight)
        }

        let rest = String(text[amount.numberEnd...])
        guard let size = sized.groups(in: rest)?[1],
              let each = leading(size[...]), let unit = each.unit, !unit.unit.isLength,
              rest.lowercased().split(whereSeparator: { !$0.isLetter }).contains(where: { containers.contains(String($0)) }) else {
            return nil
        }
        return (amount.value * each.value * unit.unit.base, unit.unit.isWeight)
    }

    //* the unit after a word such as "heaping"
    static func afterQualifier(_ text: Substring) -> (unit: RecipeUnit.Written?, rest: Substring) {
        let rest = text.drop { $0 == " " }
        let word = rest.prefix(while: \.isLetter)
        let after = qualifiers.contains(word.lowercased()) ? text[word.endIndex...] : rest
        return (RecipeUnit.leading(after), after)
    }
}

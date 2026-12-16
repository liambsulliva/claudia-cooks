//
//  RecipeEditLineReader.swift
//  claudia-cooks
//

import Foundation

//* reads one plain-text edit line, such as "replace P2: Stir well" or "- **Change step 2** to Stir well"
enum RecipeEditLineReader {
    enum Verb: String {
        case add, replace, remove

        init?(word: String) {
            switch word.lowercased() {
            case "add", "insert", "append", "create", "new", "include": self = .add
            case "replace", "update", "change", "swap", "set", "edit", "modify", "rewrite", "revise", "make", "adjust", "rename": self = .replace
            case "remove", "delete", "drop", "omit", "cut", "erase": self = .remove
            default: return nil
            }
        }
    }

    enum Target: String {
        case title, summary, layers, macros, ingredient, step, tip

        init?(word: String) {
            switch ModelText.squashed(word) {
            case "t": self = .title
            case "s": self = .summary
            case "i", "ing": self = .ingredient
            case "p": self = .step
            case "k": self = .tip
            case "n": self = .macros
            case "x", "layers", "layer": self = .layers
            default:
                switch RecipeFieldLabel.field(named: word) {
                case .title?: self = .title
                case .summary?: self = .summary
                case .ingredients?: self = .ingredient
                case .steps?: self = .step
                case .tips?: self = .tip
                case .nutrition?: self = .macros
                default: return nil
                }
            }
        }

        var isList: Bool { self == .ingredient || self == .step || self == .tip }
    }

    private static let verb = ModelPattern(#"^(\p{L}+)\s+(?:(?:a|an|the|new|this)\s+)*(.*)$"#)
    private static let noun = ModelPattern(#"^(?:step|ingredient|tip|note|line|one)\s+(?=(?:after|before)\b)"#)
    private static let place = ModelPattern(#"^(?:(after|before|at|to|in|as|for)\s+)?(?:the\s+)?(.*)$"#)
    private static let listTarget = ModelPattern(
        #"^(?:([ipk])|(\p{L}{3,}))\s*(?:#|no\.?\s*|number\s*|line\s*)?[\[(]?\s*#?(\d{1,2})[\])]?(?![\d.]*\d|\s*(?:\||cups?\b|tbsp|tsp))(.*)$"#
    )
    private static let openTarget = ModelPattern(#"^(?:([tsipknx])|(\p{L}{3,}))\s*((?:[:：︰=]|->|→|\s[-–—]\s|\s(?:to|with|as)\b).*)$"#)
    private static let separator = ModelPattern(
        #"^\s*(?:(?:with|to|by|as)\b\s*)?(?:[:：︰]|->|→|=>|=|[-–—](?=\s))?\s*(?:(?:with|to)\s*[:：]\s*)?"#
    )
    private static let moreIndices = ModelPattern(#"^\s*(?:(?:,|&|and\b|\+)\s*)+(?:[ipk]|\p{L}{3,}\s)?\s*#?(\d{1,2})(.*)$"#)
    private static let range = ModelPattern(#"^\s*(?:-|–|to|through)\s*(?:[ipk])?\s*(\d{1,2})(.*)$"#)
    private static let arrow = ModelPattern(#"^.+\s(?:->|→|=>)\s(.+)$"#)

    private static let marked = ModelPattern(
        #"^(\p{L}+)\s+(?:(?:the|after|before)\s+)?(?:([tsipknx])|(\p{L}{3,}))\s*#?\[?(\d{0,2})\]?\s*(?:[:：︰]|->|→|$)"#
    )

    //* whether a line can only be an edit, with a verb, a part and a mark, so a step such as "Add ingredients 1 to 3" is none
    static func isMarked(_ raw: String) -> Bool {
        let line = ModelText.withoutEmphasis(RecipeLineReader.unmarked(raw))
        guard let groups = marked.groups(in: line), let verb = groups[1].flatMap(Verb.init(word:)),
              (groups[2] ?? groups[3]).flatMap(Target.init(word:)) != nil else {
            return false
        }
        return line.last.map { ":：︰>→".contains($0) } != true && (verb != .remove || groups[4]?.isEmpty == false) && !calls(in: line).isEmpty
    }

    static func calls(in raw: String) -> [RecipeEditToolCall] {
        var line = RecipeLineReader.unmarked(raw)
        if line.hasPrefix("*") || line.hasPrefix("_") || line.hasPrefix("`") { line = ModelText.withoutEmphasis(line) }

        var verb: Verb?
        var rest = line
        if let groups = Self.verb.groups(in: line), let word = groups[1], let found = Verb(word: word) {
            verb = found
            rest = ModelText.withoutEmphasis(groups[2] ?? "")
        }

        // "add after P2: …" names its place where "add P2: …" means the same
        var isBefore = false
        if verb == .add { rest = noun.replacing(in: rest, with: "") }
        if verb != nil, let groups = place.groups(in: rest), let word = groups[1] {
            isBefore = word.lowercased() == "before"
            rest = groups[2] ?? rest
        }

        if let groups = listTarget.groups(in: rest), let target = (groups[1] ?? groups[2]).flatMap(Target.init(word:)), target.isList,
           let index = groups[3].flatMap({ Int($0) }) {
            return listCalls(verb: verb, target: target, index: isBefore ? max(index - 1, 0) : index, rest: groups[4] ?? "")
        }
        if let groups = openTarget.groups(in: rest), let target = (groups[1] ?? groups[2]).flatMap(Target.init(word:)) {
            let payload = separator.replacing(in: groups[3] ?? "", with: "").trimmingCharacters(in: .whitespaces)
            return openCalls(verb: verb, target: target, payload: payload)
        }
        return []
    }

    private static func listCalls(verb: Verb?, target: Target, index: Int, rest: String) -> [RecipeEditToolCall] {
        if verb == .remove {
            var indices = [index]
            var rest = rest
            while true {
                if let groups = range.groups(in: rest), let end = groups[1].flatMap({ Int($0) }), let start = indices.last, end > start {
                    indices += Array((start + 1)...end)
                    rest = groups[2] ?? ""
                } else if let groups = moreIndices.groups(in: rest), let next = groups[1].flatMap({ Int($0) }) {
                    indices.append(next)
                    rest = groups[2] ?? ""
                } else {
                    break
                }
            }
            return indices.map { RecipeEditToolCall(name: "remove_\(target.rawValue)", arguments: RecipeEditToolArguments(index: $0)) }
        }

        let hasSeparator = separator.replacing(in: rest, with: "") != rest.trimmingCharacters(in: .whitespaces)
        // with no verb only "P2: …" is an edit, since a sentence can open with a word and a number
        guard verb != nil || hasSeparator && index > 0 else { return [] }
        let payload = separator.replacing(in: rest, with: "").trimmingCharacters(in: .whitespaces)
        return [call(verb ?? .replace, target, index: index, payload: payload)].compactMap { $0 }
    }

    private static func openCalls(verb: Verb?, target: Target, payload: String) -> [RecipeEditToolCall] {
        guard !payload.isEmpty else { return [] }
        switch target {
        case .title, .summary:
            guard verb != .remove else { return [] }
            return [RecipeEditToolCall(name: "set_\(target.rawValue)", arguments: RecipeEditToolArguments(to: ModelText.withoutQuotes(payload)))]
        case .layers:
            return [RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: RecipeLayers.body(of: payload) ?? payload))]
        case .macros:
            guard let macros = RecipeLineFormatParser.parseMacrosLine(payload) else { return [] }
            return [RecipeEditToolCall(
                name: "set_macros",
                arguments: RecipeEditToolArguments(to: RecipeLineFormatParser.formatMacrosSummary(macros), macros: macros)
            )]
        case .ingredient, .step, .tip:
            // with no number only an addition is clear, and it goes last
            return verb == .add ? [call(.add, target, index: nil, payload: payload)].compactMap { $0 } : []
        }
    }

    private static func call(_ verb: Verb, _ target: Target, index: Int?, payload: String) -> RecipeEditToolCall? {
        let text = verb == .replace ? arrow.groups(in: payload)?[1] ?? payload : payload
        guard !text.isEmpty else { return nil }
        let ingredient = target == .ingredient ? RecipeLineFormatParser.parseIngredientColumns(text) : nil
        return RecipeEditToolCall(
            name: "\(verb.rawValue)_\(target.rawValue)",
            arguments: RecipeEditToolArguments(index: index, to: ingredient?.displayLine ?? text, ingredientEntry: ingredient)
        )
    }
}

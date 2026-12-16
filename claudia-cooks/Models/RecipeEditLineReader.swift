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
        case title, summary, layers, macros, ingredient, step, tip, section

        init?(word: String) {
            switch ModelText.squashed(word) {
            case "t": self = .title
            case "s": self = .summary
            case "i", "ing": self = .ingredient
            case "p": self = .step
            case "k": self = .tip
            case "n": self = .macros
            case "x", "section": self = .section
            case "layers", "layer": self = .layers
            default:
                switch RecipeFieldLabel.field(named: word) {
                case .title?: self = .title
                case .summary?: self = .summary
                case .ingredients?: self = .ingredient
                case .steps?: self = .step
                case .tips?: self = .tip
                case .nutrition?: self = .macros
                case .extras?: self = .section
                default: return nil
                }
            }
        }

        var isList: Bool { self == .ingredient || self == .step || self == .tip || self == .section }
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
        if RecipeEditSetting.call(in: line, isMarked: true) != nil { return true }
        guard let groups = marked.groups(in: line), let verb = groups[1].flatMap(Verb.init(word:)),
              let target = (groups[2] ?? groups[3]).flatMap(Target.init(word:)) else {
            return false
        }
        let isNumbered = groups[4]?.isEmpty == false || target == .section
        return line.last.map { ":：︰>→".contains($0) } != true && (verb != .remove || isNumbered) && !calls(in: line).isEmpty
    }

    static func calls(in raw: String) -> [RecipeEditToolCall] {
        var line = RecipeLineReader.unmarked(raw)
        if line.hasPrefix("*") || line.hasPrefix("_") || line.hasPrefix("`") { line = ModelText.withoutEmphasis(line) }

        if let setting = RecipeEditSetting.call(in: line) { return [setting] }

        var verb: Verb?
        var rest = line
        if let groups = Self.verb.groups(in: line), let word = groups[1], let found = Verb(word: word) {
            verb = found
            rest = ModelText.withoutEmphasis(groups[2] ?? "")
        }

        if let calls = sectionCalls(verb: verb, rest: rest, line: line) { return calls }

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
        var edit = call(verb ?? .replace, target, index: index, payload: payload)
        edit?.arguments.canAdd = verb == nil
        return [edit].compactMap { $0 }
    }

    // MARK: - Sections

    private static let sectionTarget = ModelPattern(
        #"^(?:x|(?:(?:extra|optional|additional)\s+)?sections?|extras?)(?!\p{L})\s*#?\[?(\d{0,2})\]?\s*([:：︰=]|->|→|[-–—](?=\s)|(?:to|with|as)\b\s*:?|$)?\s*(.*)$"#
    )
    private static let namedSection = ModelPattern(#"^([^:：]{3,40}?)(\s+section)?\s*([:：]|->|→|=>|\s(?:to|with)\b\s*[:：]?)\s*(\S.*)$"#)
    private static let sectionWord = ModelPattern(#"^(?:section\s+)?(.*?)(?:\s+section)?[.:]?$"#)
    //* names that are also foods, which a line has to call a section
    private static let foodNames = ModelPattern(#"^(?:wine|garnish(?:es)?|swaps|layers)\b"#)

    private static func setLayers(_ body: String) -> RecipeEditToolCall {
        RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: body))
    }

    //* the edit of an optional section, as in "set X: Storage: Chill", "remove X: Storage" and "Storage: Chill", or nil for any other line
    private static func sectionCalls(verb: Verb?, rest: String, line: String) -> [RecipeEditToolCall]? {
        func isNamed(_ name: String?) -> Bool {
            name.map { RecipeLineReader.namesExtra($0) && !foodNames.matches($0) && $0.split(separator: " ").count <= 4 } ?? false
        }
        if let groups = namedSection.groups(in: line), groups[3]?.hasPrefix(" ") == false, isNamed(groups[1]) {
            return section(.replace, index: nil, text: groups[4] ?? "", heading: groups[1])
        }
        if let groups = sectionTarget.groups(in: rest) {
            let text = groups[3] ?? ""
            let index = groups[1].flatMap { Int($0) }
            // "add extra salt" asks for no section
            let isMarked = groups[2] != nil || verb != nil && rest.lowercased().hasPrefix("x") || verb == .remove && rest.lowercased().hasPrefix("section")
            guard isMarked || index != nil || RecipeLineReader.namesExtra(text) else { return nil }
            return section(verb ?? .replace, index: index, text: text, heading: nil)
        }
        guard let verb else { return nil }
        if verb == .remove {
            let name = sectionWord.groups(in: rest)?[1] ?? rest
            let isCalledSection = rest.lowercased().contains("section")
            guard isCalledSection || RecipeLineReader.namesExtra(name) && name.split(separator: " ").count <= 4 else { return nil }
            return section(.remove, index: nil, text: name, heading: nil)
        }
        guard let groups = namedSection.groups(in: rest), groups[2] != nil || groups[3]?.hasPrefix(" ") == false && isNamed(groups[1]) else { return nil }
        return section(verb, index: nil, text: groups[4] ?? "", heading: groups[1])
    }

    private static func section(_ verb: Verb, index: Int?, text raw: String, heading: String?) -> [RecipeEditToolCall] {
        var text = ModelText.withoutEmphasis(raw)
        if verb == .remove {
            let found = RecipeSection(line: text)
            let name = ModelText.withoutQuotes(found.heading.isEmpty ? found.body : found.heading)
            guard index != nil || !name.isEmpty else { return [] }
            return [RecipeEditToolCall(name: "remove_section", arguments: RecipeEditToolArguments(index: index, title: name.isEmpty ? nil : name))]
        }
        if heading == nil, let found = RecipeNutritionReader.misplaced(in: text) { return openCalls(verb: verb, target: .macros, payload: found) }
        if heading == nil, case let item = RecipeLineReader.unnumbered(text, inSteps: false), !RecipeSection(line: item).heading.isEmpty { text = item }
        if let body = RecipeLayers.body(of: text) { return body.isEmpty ? [] : [setLayers(body)] }
        // a new line after an arrow repeats the heading of the old one
        if let new = arrow.groups(in: text)?[1], case let head = RecipeSection(line: new).heading, !head.isEmpty,
           RecipeSection.isSame(head, RecipeSection(line: text).heading) {
            text = new
        }
        if heading == nil, text.contains(">"), RecipeSection(line: text).heading.isEmpty, !RecipeLineReader.namesExtra(text),
           RecipeLayers.slots(inBody: text) != nil {
            return [setLayers(text)]
        }
        guard let line = RecipeSection.line(from: text, heading: heading) else { return [] }
        return [RecipeEditToolCall(
            name: "\(verb.rawValue)_section", arguments: RecipeEditToolArguments(index: verb == .add ? nil : index, to: line)
        )]
    }

    private static func openCalls(verb: Verb?, target: Target, payload: String) -> [RecipeEditToolCall] {
        guard !payload.isEmpty else { return [] }
        switch target {
        case .title, .summary:
            guard verb != .remove else { return [] }
            return [RecipeEditToolCall(name: "set_\(target.rawValue)", arguments: RecipeEditToolArguments(to: ModelText.withoutQuotes(payload)))]
        case .layers:
            return [setLayers(RecipeLayers.body(of: payload) ?? payload)]
        case .section:
            return []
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
        let text = RecipeLineReader.unnumbered(verb == .replace ? arrow.groups(in: payload)?[1] ?? payload : payload, inSteps: target != .ingredient)
        guard !text.isEmpty else { return nil }
        let ingredient = target == .ingredient ? RecipeLineFormatParser.parseIngredientColumns(text) : nil
        return RecipeEditToolCall(
            name: "\(verb.rawValue)_\(target.rawValue)",
            arguments: RecipeEditToolArguments(index: index, to: ingredient?.displayLine ?? text, ingredientEntry: ingredient)
        )
    }
}

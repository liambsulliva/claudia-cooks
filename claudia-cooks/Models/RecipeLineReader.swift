//
//  RecipeLineReader.swift
//  claudia-cooks
//

import Foundation

//* takes a reply one line at a time, loose on how a part is marked and strict on which part a line belongs to
struct RecipeLineReader {
    private(set) var report = RecipeLineFormatParser.Report()
    //* a second recipe started after a whole one
    private(set) var isFinished = false
    //* the title of a whole recipe came again, which starts another copy of it
    private(set) var isRepeated = false

    private var title: String?
    private var summary = ""
    private var entries: [GeneratedIngredient] = []
    private var steps: [String] = []
    private var tips: [String] = []
    private var extras: [String] = []
    private var nutrition: [String] = []
    private var servings: String?

    private var section: RecipeField?
    private var sectionLevel = 0
    //* whether the open list has used numbers or bullets, so a bare line in it carries on the one before
    private var isMarked = false
    //* whether the ingredients come in cells, as "amount | name"
    private var hasCells = false
    private var isAfterBlank = false
    private var isInFence = false
    private var isSummaryImplied = false
    //* text before any label, which holds the title and summary of a reply with no marks for them
    private var preface: [String] = []
    private var pendingExtra: String?
    //* the list a heading with an unknown name came in, which its items may still belong to
    private var interrupted: RecipeField?

    init(expecting: RecipeField?) {
        section = expecting
    }

    //* the reader for the next copy of the same recipe
    func next() -> RecipeLineReader {
        var reader = RecipeLineReader(expecting: nil)
        reader.isInFence = isInFence
        return reader
    }

    // MARK: - Marks

    private static let bullet = ModelPattern(#"^(?:[-*+•●·–—]\s+|[•●▪◦‣▢□☐]\s*)(?:\[[ xX✓]?\]\s*)?"#)
    private static let number = ModelPattern(
        #"^[*_]{0,3}(?:\(\d{1,2}\)|\[\d{1,2}\]|\d{1,2}[.)](?!\d)|\d{1,2}\s*[、:：](?!\d)|[①-⑳])[*_]{0,3}\s*"#
    )
    private static let spacedNumber = ModelPattern(#"^\d{1,2}\s+[-–—]\s+(?=\D)"#)
    private static let stepWord = ModelPattern(
        #"^[*_]{0,3}(?:step|paso|[ée]tape|schritt|passo|passaggio|stap|단계|ステップ|手順|步骤|第)\s*#?\d{1,2}\s*(?:단계|步)?[*_]{0,3}\s*(?:[:：.)]|\s[-–—](?=\s)|$)[*_]{0,3}\s*"#
    )
    private static let rule = ModelPattern(#"^(?:[-*_=]\s*){3,}$"#)
    private static let wholeBold = ModelPattern(#"^(\*\*|__)([^*_]+)\1\s*[:：]?$"#)
    private static let leadingBold = ModelPattern(#"^(\*{1,3}|_{2,3}|`)([^*_`]{1,48}?)\1\s*(.*)$"#)
    private static let chatter = ModelPattern(
        #"^(?:sure\b|certainly\b|of course\b|absolutely\b|great[,!]|okay\b|ok[,!.]|got it\b|here(?:'|’)?s\b|here (?:is|are)\b|below is\b|enjoy\b|bon app|let me know\b|i hope\b|i(?:'|’)ve\b|hope (?:you|this)\b|would you like\b|feel free\b|happy cooking|if you(?:'|’)d like|¡?buen provecho|¡?claro\b|aqu[ií] (?:est[áa]|tienes)|voici\b|bonne d[ée]gustation|guten appetit|hier ist\b|buon appetito|ecco\b|bom apetite|aqui est[áa]|eet smakelijk|召し上がれ|どうぞ|맛있게|请享用|祝您|以下是)"#
    )
    private static let extraLabel = ModelPattern(#"^(\p{Lu}[\p{L}'’ -]{2,28})(?::\s+|：\s*)(\S.*)$"#, options: [])
    private static let extraNames = ModelPattern(
        #"^(?:storage|storing|leftovers|equipment|tools|variations?|substitutions?|swaps|serving suggestions?|to serve|make[- ]ahead|pairings?|wine|allergens|garnish(?:es)?|reheating|freezing|layers)\b"#
    )
    private static let groupWords = ModelPattern(#"^(?:for|to)\b.{2,40}$|^(?:para|pour|für|per|voor)\s.{2,40}$"#)
    private static let sentenceEnd = ModelPattern(#"[.!?。！？…][)"”'’*]*$"#)

    private struct Line {
        var text: String
        var level = 0
        var isBold = false
        var isListed = false
        var isIndented = false
        var isHeading: Bool { level > 0 || isBold }
    }

    private static func dressed(_ raw: String, inSteps: Bool, keepsStepWord: Bool = false) -> Line {
        var line = Line(text: raw.trimmingCharacters(in: .whitespaces))
        line.isIndented = raw.hasPrefix("  ") || raw.hasPrefix("\t")
        while line.text.hasPrefix(">") { line.text = line.text.dropFirst().trimmingCharacters(in: .whitespaces) }
        let hashes = line.text.prefix(while: { $0 == "#" }).count
        if hashes > 0, hashes <= 6, hashes == line.text.count || !line.text.dropFirst(hashes).first!.isNumber {
            line.level = hashes
            line.text = line.text.dropFirst(hashes).trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
        }
        if let groups = wholeBold.groups(in: line.text) {
            line.isBold = true
            line.text = (groups[2] ?? "").trimmingCharacters(in: .whitespaces)
        }
        while let first = line.text.unicodeScalars.first,
              first.properties.isEmojiPresentation || first.value == 0xFE0F || (first.value > 0x2300 && first.properties.isEmoji && !first.properties.isIdeographic) {
            line.text = String(line.text.unicodeScalars.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        let stripped = unlisted(line.text, inSteps: inSteps, keepsStepWord: keepsStepWord)
        line.isListed = stripped != nil
        line.text = stripped ?? line.text
        return line
    }

    //* the text after a list mark, or nil when there is none
    private static func unlisted(_ text: String, inSteps: Bool, keepsStepWord: Bool = false) -> String? {
        var rest = bullet.replacing(in: text, with: "")
        for pattern in [number] + (keepsStepWord ? [] : [stepWord]) + (inSteps ? [spacedNumber] : []) {
            let next = pattern.replacing(in: rest, with: "")
            guard next != rest else { continue }
            // "**1. Sear:** cook" opens its bold before the number
            let mark = rest.dropLast(next.count)
            let marks = mark.filter { $0 == "*" || $0 == "_" }.count
            rest = marks == 2 && (next.contains("**") || next.contains("__")) ? "**" + next : next
        }
        return rest == text ? nil : rest.trimmingCharacters(in: .whitespaces)
    }

    //* a line with any list mark, quote mark or heading mark taken off its front
    static func unmarked(_ raw: String) -> String { dressed(raw, inSteps: false, keepsStepWord: true).text }

    //* the text of a line with the number it has in a list taken off its front, where "1.5 cups" keeps its amount
    static func unnumbered(_ text: String, inSteps: Bool) -> String {
        var rest = number.replacing(in: text, with: "")
        if inSteps, rest == text { rest = spacedNumber.replacing(in: stepWord.replacing(in: text, with: ""), with: "") }
        rest = rest.trimmingCharacters(in: .whitespaces)
        return rest.isEmpty || rest.hasPrefix("|") ? text : rest
    }

    //* whether a heading names an optional section, such as storage or equipment
    static func namesExtra(_ heading: String) -> Bool { extraNames.matches(heading) }

    //* whether the last line of a reply still streaming in is too short to tell what it is
    static func isUndecided(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let item = unmarked(text).trimmingCharacters(in: CharacterSet(charactersIn: "| "))
        let parsed = IngredientLineParser.parse(item)
        if parsed.amount != nil {
            let name = openSize.replacing(in: parsed.name, with: "").trimmingCharacters(in: .whitespaces)
            if name.isEmpty || RecipeUnit.mayBecome(name) { return true }
        }
        // "2 κουταλιές της" is a spoon whose name goes on, and "1 до" a range
        let start = RecipeAmount.afterLead(item[...])
        if let amount = RecipeAmount.leading(start) {
            let rest = start[amount.numberEnd...].trimmingCharacters(in: .whitespaces)
            if RecipeUnit.mayBecome(rest) || amount.high == nil && RecipeAmount.mayOpenRange(rest) { return true }
        } else if RecipeAmount.mayOpenAmount(item) {
            return true
        }
        // a unit in a column of its own is still part of the amount
        if let groups = countCell.groups(in: item), RecipeUnit.mayBecome(groups[1] ?? "") { return true }
        // an amount waits for its name, and so does the half of one in "1/" or "1 1"
        let number = openNumber.replacing(in: item, with: "$1")
        return item.isEmpty || numberMarks.matches(item) || openServings.matches(text) || number != item && IngredientLineParser.isAmount(number)
            || loneMark.matches(text) || !text.contains("|") && RecipeFieldLabel.mayBecome(text) || IngredientLineParser.isAmount(item)
    }

    private static let openServings = ModelPattern(#"^\d{1,2}\s+s(?:e|er|erv|ervi|ervin|erving|ervings)?$"#)
    private static let openSize = ModelPattern(#"^(?:\([^)]*\)?|[x×](?:\s*\d[\d.,/]*\s*\p{L}*)?(?=\s|$))"#)
    private static let countCell = ModelPattern(#"^[\d\s.,/½¼¾⅓⅔⅛]+[|｜]\s*(\p{L}[\p{L}\p{M}. ]*)$"#)
    private static let openNumber = ModelPattern(#"([\d½¼¾⅓⅔⅛])\s*[/⁄.,–-]$"#)
    private static let numberMarks = ModelPattern(#"^[\d½¼¾⅓⅔⅛][\d½¼¾⅓⅔⅛\s.,/⁄–-]*$"#)
    private static let loneMark = ModelPattern(#"^[>#*_(\[`+•-]*\s*\d{0,2}[.)\]*_`]*$"#)

    //* whether the row still streaming in has yet to show which of its cells is the name, as in "Salt | to ta" and "4 pork chops | bon"
    func isAwaitingCells(in raw: String) -> Bool {
        let line = Self.dressed(raw, inSteps: false)
        guard section == .ingredients, !line.text.isEmpty, line.isListed || Self.label(in: line) == nil else { return false }
        let cells = line.text.split(omittingEmptySubsequences: false) { $0 == "|" || $0 == "｜" }.map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count < 3, !cells[0].isEmpty else { return false }
        guard cells.count == 2 else { return hasCells }
        return !IngredientLineParser.isAmount(cells[0])
            && !RecipeAmount.qualifiers.contains(IngredientLineParser.parse(cells[0]).name.lowercased())
    }

    //* the line with emphasis taken off its first words, so "**Tips:** rest it" reads as a label
    private static func label(in line: Line) -> RecipeFieldLabel? {
        var text = line.text
        var isHeading = line.isHeading
        if let groups = leadingBold.groups(in: text), let name = groups[2] {
            let rest = groups[3] ?? ""
            isHeading = isHeading || rest.isEmpty
            text = rest.isEmpty || ":：-–".contains(rest.first!) ? name + rest : name + " " + rest
        }
        guard var match = RecipeFieldLabel.match(text, isHeading: isHeading) else { return nil }
        match.value = match.value.trimmingCharacters(in: CharacterSet(charactersIn: "*_ "))
        return match
    }

    // MARK: - Reading

    mutating func read(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            isAfterBlank = true
            return
        }
        defer { isAfterBlank = false }

        if ModelText.isFence(trimmed) {
            if isInFence { close() }
            isInFence.toggle()
            report.note(.fence, trimmed)
            return
        }
        if Self.rule.matches(trimmed) || section != .steps && RecipeLineFormatParser.isTableFrame(trimmed) {
            report.note(.rule, trimmed)
            isAfterBlank = true
            return
        }

        let line = Self.dressed(raw, inSteps: section == .steps)
        guard !line.text.isEmpty else {
            report.note(.rule, trimmed)
            return
        }
        if line.isListed, section != .nutrition, let found = RecipeNutritionReader.misplaced(in: line.text) {
            return takeMisplaced(found, raw: trimmed)
        }
        // a list item keeps words such as "Note:" to itself, while a listed heading still opens a part
        if !line.isListed || section == nil || line.isHeading, let label = Self.label(in: line), take(label, line: line, raw: trimmed) {
            return
        }
        if line.isHeading, !line.isListed, takeHeading(line, raw: trimmed) { return }
        takeBody(line, raw: trimmed)
    }

    //* keeps the numbers and leaves the list around them open, while a marker with none opens the nutrition
    private mutating func takeMisplaced(_ found: String, raw: String) {
        if found.isEmpty { open(.nutrition, level: 0) } else { nutrition.append(found) }
        report.note(.nutrition, raw)
    }

    private mutating func close() {
        section = nil
        pendingExtra = nil
    }

    private mutating func open(_ field: RecipeField, level: Int) {
        section = field
        sectionLevel = level
        isMarked = false
        pendingExtra = nil
        interrupted = nil
    }

    private var isWhole: Bool { title != nil && !entries.isEmpty && !steps.isEmpty }

    private mutating func take(_ label: RecipeFieldLabel, line: Line, raw: String) -> Bool {
        let isInList = section?.isList == true
        switch label.field {
        case .title:
            guard title == nil else {
                if isWhole, isSameTitle(label.value) {
                    isRepeated = true
                } else if isWhole, !label.value.isEmpty {
                    isFinished = true
                } else {
                    report.note(.duplicate, raw)
                }
                return true
            }
            report.note(.label, raw)
            if label.value.isEmpty { open(.title, level: line.level) } else { setTitle(label.value); close() }
        case .summary:
            guard summary.isEmpty || isSummaryImplied, !isInList || isAfterBlank || line.isHeading else {
                report.note(.duplicate, raw)
                return true
            }
            report.note(.label, raw)
            if !summary.isEmpty { report.note(.duplicate, summary) }
            summary = label.value
            isSummaryImplied = false
            open(.summary, level: line.level)
        case .ingredients, .steps, .tips:
            report.note(.label, raw)
            if label.isPassing {
                tips.append(label.value)
                return true
            }
            if section != label.field { open(label.field, level: line.level) }
            if !label.value.isEmpty {
                add(Self.unlisted(label.value, inSteps: label.field == .steps) ?? label.value, to: label.field, isNew: true, raw: raw)
            }
        case .nutrition:
            report.note(.label, raw)
            open(.nutrition, level: line.level)
            if !label.value.isEmpty { nutrition.append(label.value) }
        case .extras:
            if let found = RecipeNutritionReader.misplaced(in: label.value) {
                close()
                takeMisplaced(found, raw: raw)
                return true
            }
            report.note(.label, raw)
            if label.value.isEmpty { open(.extras, level: line.level) } else { extras.append(label.value); close() }
        case .servings:
            // in steps or tips "Serves: …" is a sentence, and in the nutrition list it is one of the numbers
            if section == .steps || section == .tips { return false }
            if section == .nutrition { nutrition.append(raw) } else { servings = servings ?? label.value }
            report.note(.nutrition, raw)
        case .detail:
            if isInList, !line.isHeading { return false }
            report.note(.detail, raw)
        }
        return true
    }

    private func isSameTitle(_ text: String) -> Bool {
        let name = ModelText.squashed(text)
        return !name.isEmpty && name == title.map(ModelText.squashed)
    }

    private mutating func setTitle(_ text: String) {
        let clean = ModelText.withoutQuotes(ModelText.withoutEmphasis(text))
        guard !clean.isEmpty else { return }
        title = clean
        report.unplaced += preface
        preface = []
    }

    //* a heading that names no known part: the title, a group inside a list, or an optional section
    private mutating func takeHeading(_ line: Line, raw: String) -> Bool {
        if title == nil, section == nil || section == .title, !Self.chatter.matches(line.text), !line.text.hasSuffix(":") {
            setTitle(line.text)
            close()
            report.note(.label, raw)
            return true
        }
        if isWhole, line.level > 0, line.level <= 2, isSameTitle(line.text) {
            isRepeated = true
            return true
        }
        let isExtra = Self.extraNames.matches(line.text)
        if !isExtra, section == .steps || section == .ingredients {
            if line.level == 0 || line.level > sectionLevel || Self.groupWords.matches(line.text) {
                report.note(.subheading, raw)
                isAfterBlank = true
                return true
            }
        }
        guard line.level > 0 || section != .tips, !entries.isEmpty || !steps.isEmpty else { return false }
        let list = isExtra ? nil : section
        open(.extras, level: line.level)
        interrupted = list
        pendingExtra = line.text.trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
        report.note(.extra, raw)
        return true
    }

    private mutating func takeBody(_ line: Line, raw: String) {
        let isChatter = !line.isListed && Self.chatter.matches(line.text)
        // "into" over "4 portions" is one step, where a finished one ends before the count
        let last = section == .steps ? steps.last : section == .tips ? tips.last : nil
        if section != .nutrition, title != nil || section != nil, !line.isListed, RecipeNutritionReader.isServingCount(line.text),
           isAfterBlank || last.map(Self.sentenceEnd.matches) ?? true {
            servings = servings ?? line.text
            return report.note(.nutrition, raw)
        }
        switch section {
        case .title?:
            guard !isChatter else { return report.note(.chatter, raw) }
            setTitle(line.text)
            close()
            report.note(.label, raw)
        case .summary?:
            if summary.isEmpty || !isAfterBlank {
                summary += (summary.isEmpty ? "" : " ") + line.text
                report.note(.paragraph, raw)
            } else {
                close()
                takeLoose(line, isChatter: isChatter, raw: raw)
            }
        case .ingredients?, .steps?, .tips?:
            takeListed(line, in: section!, isChatter: isChatter, raw: raw)
        case .nutrition?:
            guard !isChatter, line.text.contains(where: \.isNumber) || !isAfterBlank else {
                return report.note(.chatter, raw)
            }
            nutrition.append(line.text)
            report.note(.nutrition, raw)
        case .extras?:
            guard !isChatter else { return report.note(.chatter, raw) }
            // "## For the sauce" beside "## Ingredients" names a group of the same list
            if let list = interrupted, line.isListed, list == .steps && Self.number.matches(raw) || list == .ingredients && line.text.contains(where: \.isNumber) {
                open(list, level: sectionLevel)
                return takeListed(line, in: list, isChatter: false, raw: raw)
            }
            if let heading = pendingExtra {
                extras.append("\(heading): \(line.text)")
                pendingExtra = nil
            } else if extras.isEmpty || line.isListed && line.text.contains(":") || Self.extraLabel.matches(line.text) {
                extras.append(line.text)
            } else {
                extras[extras.count - 1] += " \(line.text)"
            }
            report.note(.extra, raw)
        default:
            takeLoose(line, isChatter: isChatter, raw: raw)
        }
    }

    private mutating func takeListed(_ line: Line, in field: RecipeField, isChatter: Bool, raw: String) {
        if isChatter { return report.note(.chatter, raw) }
        if line.isListed {
            isMarked = true
            return add(line.text, to: field, isNew: true, raw: raw)
        }

        if field == .ingredients {
            if !line.text.contains("|"), line.text.hasSuffix(":") || line.text.hasSuffix("：") || Self.groupWords.matches(line.text) {
                return report.note(.subheading, raw)
            }
            let hasAmount = line.text.contains(where: \.isNumber) || line.text.contains("|")
            if isMarked, isAfterBlank, !hasAmount { return report.unplaced.append(raw) }
            return add(line.text, to: field, isNew: true, raw: raw)
        }

        let items = field == .steps ? steps : tips
        if field == .tips || isAfterBlank, let groups = Self.extraLabel.groups(in: line.text), !items.isEmpty, isMarked || isAfterBlank,
           (groups[1] ?? "").split(separator: " ").count <= 3 {
            extras.append(line.text)
            return report.note(.extra, raw)
        }
        if isMarked {
            // the first line after a step's own number or heading is that step's text
            let isCarried = !isAfterBlank || line.isIndented || items.last?.isEmpty == true
            guard isCarried else { return report.unplaced.append(raw) }
            return add(line.text, to: field, isNew: items.isEmpty, raw: raw)
        }
        // with no marks, a new paragraph or a finished sentence starts the next item
        add(line.text, to: field, isNew: items.isEmpty || isAfterBlank || Self.sentenceEnd.matches(items.last ?? ""), raw: raw)
    }

    private mutating func add(_ content: String, to field: RecipeField, isNew: Bool, raw: String) {
        if !isNew { report.note(.continuation, raw) } else if report.entries.last?.line != raw { report.note(.item, raw) }
        func join(_ items: inout [String]) {
            if isNew {
                items.append(content)
            } else {
                items[items.count - 1] += items[items.count - 1].isEmpty ? content : " \(content)"
            }
        }
        switch field {
        case .ingredients:
            if let entry = RecipeLineFormatParser.parseIngredientColumns(content) {
                entries.append(entry)
                hasCells = hasCells || content.contains("|") || content.contains("｜")
            } else if content.contains(where: { $0.isLetter || $0.isNumber }) {
                report.unplaced.append(raw)
            }
        case .steps: join(&steps)
        case .tips: join(&tips)
        default: break
        }
    }

    private mutating func takeLoose(_ line: Line, isChatter: Bool, raw: String) {
        if isChatter { return report.note(.chatter, raw) }
        if entries.isEmpty, steps.isEmpty {
            if title == nil {
                preface.append(line.text)
            } else if summary.isEmpty || isSummaryImplied && !isAfterBlank {
                summary += (summary.isEmpty ? "" : " ") + line.text
                isSummaryImplied = true
            } else {
                return report.unplaced.append(raw)
            }
            return report.note(.paragraph, raw)
        }
        if Self.extraLabel.matches(line.text) {
            extras.append(line.text)
            return report.note(.extra, raw)
        }
        report.unplaced.append(raw)
    }

    // MARK: - Result

    //* the title and summary, out of the lines before any label when none was marked, and the lines left over
    private var opening: (title: String?, summary: String, rest: [String]) {
        guard title == nil, !entries.isEmpty || steps.contains(where: { !$0.isEmpty }),
              let first = preface.firstIndex(where: { $0.count <= 80 && !$0.hasSuffix(".") && !$0.hasSuffix(":") }) else {
            return (title, summary, preface)
        }
        let name = ModelText.withoutQuotes(ModelText.withoutEmphasis(preface[first]))
        let (before, after) = (Array(preface[..<first]), Array(preface[(first + 1)...]))
        return summary.isEmpty ? (name, after.joined(separator: " "), before) : (name, summary, before + after)
    }

    //* the report, with any line the recipe has no place for
    var wholeReport: RecipeLineFormatParser.Report {
        var whole = report
        whole.unplaced += opening.rest
        return whole
    }

    func recipe(isComplete: Bool) -> GeneratedRecipe? {
        let (title, summary, _) = opening
        let steps = steps.filter { !$0.isEmpty }
        let tips = tips.filter { !$0.isEmpty }
        let entries = GeneratedIngredient.sanitized(entries)
        let hasLists = !entries.isEmpty || !steps.isEmpty

        var macros = nutrition.isEmpty ? nil : RecipeLineFormatParser.parseMacrosLine(nutrition.joined(separator: "\n"), isComplete: isComplete)
        // a serving count alone would draw a nutrition section with nothing in it while the rest streams in
        if isComplete, macros == nil, let servings, let count = RecipeMacros.parseServings(fromLineFormat: "N: \(servings)") {
            macros = RecipeMacros(servings: count)
        }

        if macros != nil, macros?.servings == nil { macros?.servings = servings.flatMap { RecipeNutritionReader.read($0)?.servings } }

        guard title != nil || !summary.isEmpty || hasLists || !tips.isEmpty || !extras.isEmpty || macros != nil else {
            return nil
        }
        return GeneratedRecipe(
            title: title ?? "Generating recipe…",
            summary: summary,
            macros: macros,
            ingredients: entries.map(\.displayLine).filter { !$0.isEmpty },
            ingredientEntries: entries,
            steps: steps,
            tips: tips,
            extras: RecipeFigure.generated(extras)
        )
    }
}

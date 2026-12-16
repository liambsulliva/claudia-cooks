//
//  RecipeMarkdownRecipeParser.swift
//  claudia-cooks
//

import Foundation

//* reads a page the app rendered or a person typed, and puts every line in some part of the recipe
enum RecipeMarkdownRecipeParser {
    static func parse(_ markdown: String, framework: RecipeFramework) -> GeneratedRecipe? {
        var page = Page(framework: framework)
        let lines = withHashHeadings(RecipeMarkdownFrontmatter.renderableBody(markdown).components(separatedBy: .newlines))
        for (index, line) in lines.enumerated() {
            page.read(line, next: index + 1 < lines.count ? lines[index + 1] : "")
        }
        let recipe = page.recipe()
        return recipe.hasMinimumRecipeContent ? recipe : nil
    }

    // MARK: - Marks

    private static let listMark = ModelPattern(#"^(?:(?:[-*+•▪◦‣–—]|\d{1,3}[.)])(?:\s+|$)|[•▪◦‣]|\d{1,3}[.)](?=\p{L}))(?:\[[ xX]?\](?:\s+|$))?"#)
    private static let rule = ModelPattern(#"^(?:(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,}|={3,})$"#)
    private static let underline = ModelPattern(#"^\s{0,3}(?:={2,}|-{2,})\s*$"#)
    private static let tableRule = ModelPattern(#"^\|?[\s:|-]*-[\s:|-]*$"#)
    private static let h1 = ModelPattern(#"^<h1\b[^>]*>(.*?)</h1>"#)
    private static let wholeBold = ModelPattern(#"^(\*\*|__).*\1[\s:：]*$"#)
    private static let groupName = ModelPattern(#"^(?:for|to)\s.{2,40}$|^(?:para|pour|für|per|voor)\s.{2,40}$"#)
    private static let sentenceEnd = ModelPattern(#"[.!?。！？…:：;,][)"”'’*]*$"#)

    //* turns a heading with a row of = or - under it into one with a # before it
    private static func withHashHeadings(_ lines: [String]) -> [String] {
        var result = lines
        for index in lines.indices.dropLast() where underline.matches(lines[index + 1]) {
            let text = lines[index].trimmingCharacters(in: .whitespaces)
            guard let first = text.first, !"#<|".contains(first), !listMark.matches(text), !rule.matches(text) else { continue }
            // a row of dashes can also be a rule under a paragraph
            let isTitle = lines[index + 1].contains("=")
            guard isTitle || RecipeFieldLabel.section(named: cleanText(text)) != nil else { continue }
            result[index] = (isTitle ? "# " : "## ") + text
            result[index + 1] = ""
        }
        return result
    }

    private static func cleanText(_ text: String) -> String {
        MarkdownToHTML.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Reading

    private struct Page {
        let framework: RecipeFramework
        private var title = ""
        private var summary: [String] = []
        private var sections: [RecipeField: [String]] = [:]
        private var extras: [String] = []
        private var headings: [String] = []
        private var layers: String?

        private var section: RecipeField?
        private var sectionLevel = 6
        private var hasLabel = false
        //* how far in the last list mark was, so a line further in carries on its item
        private var markIndent: Int?
        //* a heading that names no list, until the line under it shows what it is
        private var heading: String?
        private var isInExtra = false

        init(framework: RecipeFramework) { self.framework = framework }

        mutating func read(_ raw: String, next: String) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !rule.matches(line) else { return }
            if let source = RecipeFigure.source(line) { return addExtra(source) }
            if isFrameworkLabel(line) {
                hasLabel = true
                return
            }
            if let written = h1.groups(in: line)?[1] {
                return take(heading: MarkdownToHTML.plainText(ofHTML: written).trimmingCharacters(in: .whitespacesAndNewlines), level: 1, isHTML: true)
            }

            let level = line.prefix { $0 == "#" }.count
            if level > 0, level <= 6 {
                let rest = line.dropFirst(level)
                let isSpaced = rest.isEmpty || rest.first!.isWhitespace
                if isSpaced || level > 1 || RecipeFieldLabel.field(named: cleanText(String(rest)))?.isList == true {
                    return take(heading: cleanText(String(rest)), level: level, isHTML: false)
                }
            }
            // a plain line such as "Method" is text
            if wholeBold.matches(line), let named = RecipeFieldLabel.section(named: cleanText(line).replacingOccurrences(of: "__", with: "")) {
                headings.append(cleanText(line))
                return open(named, level: 6)
            }
            takeText(raw, line: line, next: next)
        }

        private func isFrameworkLabel(_ line: String) -> Bool {
            if line.hasPrefix("<p") { return line.localizedCaseInsensitiveContains("framework-label") }
            guard !hasLabel, title.isEmpty, summary.isEmpty, section == nil else { return false }
            return ([framework.title] + framework.legacyTitles).contains { line == $0.uppercased() }
        }

        private mutating func open(_ field: RecipeField, level: Int) {
            closeExtra()
            section = field
            sectionLevel = level
            markIndent = nil
        }

        private mutating func take(heading text: String, level: Int, isHTML: Bool) {
            // a title can hold a word such as tips, so only a bare name opens a section in its place
            let mayBeTitle = level == 1 && title.isEmpty
            let isName = [.ingredients, .steps, .tips, .nutrition].contains(RecipeFieldLabel.field(named: text))
            if !isHTML, !mayBeTitle || isName, let named = RecipeFieldLabel.section(named: text) {
                headings.append(text)
                return open(named, level: level)
            }
            if mayBeTitle {
                title = text
                return
            }
            guard !text.isEmpty else { return }
            closeExtra()
            guard let section else {
                summary.append(text)
                return
            }
            if level > sectionLevel || section != .nutrition && groupName.matches(text) {
                add(text, to: section)
            } else {
                heading = text
            }
        }

        private mutating func closeExtra() {
            if let heading { addExtra(heading) }
            heading = nil
            isInExtra = false
        }

        private mutating func addExtra(_ text: String) {
            guard let body = RecipeLayers.body(of: text) else {
                extras.append(text)
                return
            }
            // the paper draws one Layers line, so a second one is text
            if layers == nil, !body.isEmpty { layers = body } else { summary.append(text) }
        }

        private mutating func takeText(_ raw: String, line: String, next: String) {
            let mark = listMark.groups(in: line)?[0] ?? ""
            let text = cleanText(String(line.dropFirst(mark.count)))

            if let name = heading {
                guard !text.isEmpty else { return }
                heading = nil
                // "## Sauce" over more amounts or more numbered steps is a group of the same list
                let isGroup = !mark.isEmpty && !RecipeLineReader.namesExtra(name)
                    && (section == .ingredients && text.contains(where: \.isNumber) || section == .steps && mark.first!.isNumber)
                if isGroup, let section {
                    add(name, to: section)
                } else {
                    let label = name.trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
                    addExtra("\(label): \(text)")
                    isInExtra = true
                    return
                }
            }
            if isInExtra {
                guard !text.isEmpty else { return }
                if let last = extras.indices.last, RecipeLayers.body(of: extras[last]) == nil {
                    extras[last] += (mark.isEmpty || sentenceEnd.matches(extras[last]) ? " " : ", ") + text
                } else {
                    addExtra(text)
                }
                return
            }

            guard let section else {
                let whole = cleanText(line)
                // the app writes its Layers line with a plain colon, and escapes the colon of a summary that starts like it
                if !line.contains(#"\:"#), whole.first(where: { ":：".contains($0) }) == ":", let body = RecipeLayers.body(of: whole), !body.isEmpty {
                    addExtra(RecipeLayers.line(body: body))
                } else if !whole.isEmpty {
                    summary.append(whole)
                }
                return
            }

            let indent = raw.prefix(while: \.isWhitespace).count
            if !mark.isEmpty {
                markIndent = indent
            } else if line.hasPrefix("|") {
                return addRow(line, to: section, next: next)
            } else if let markIndent, indent > markIndent + 1, let last = sections[section]?.indices.last {
                if !text.isEmpty { sections[section]?[last] += " " + text }
                return
            } else if RecipePageWords.isEmptyListNote(text) {
                return
            }
            add(text, to: section)
        }

        private mutating func add(_ text: String, to section: RecipeField) {
            if !text.isEmpty { sections[section, default: []].append(text) }
        }

        //* a row of a table, without its frame and column names
        private mutating func addRow(_ line: String, to section: RecipeField, next: String) {
            let below = next.trimmingCharacters(in: .whitespaces)
            guard !tableRule.matches(line), !(below.contains("|") && tableRule.matches(below)) else { return }
            if section == .ingredients, let entry = RecipeLineFormatParser.parseIngredientColumns(cleanText(line)) {
                return add(entry.displayLine, to: section)
            }
            let cells = line.split(separator: "|").map { cleanText(String($0)) }.filter { !$0.isEmpty }
            add(cells.joined(separator: section == .nutrition && cells.count == 2 ? ": " : " "), to: section)
        }

        // MARK: - Result

        mutating func recipe() -> GeneratedRecipe {
            closeExtra()
            // the label is only on the app's own pages, where an emptied title leaves the summary first
            if title.isEmpty, !hasLabel, let first = summary.first, first.count <= 80, !first.hasSuffix("."), !first.hasSuffix(":") {
                title = first
                summary.removeFirst()
            }
            return GeneratedRecipe(
                title: title.isEmpty ? "Untitled Recipe" : title,
                summary: summary.joined(separator: " "),
                macros: RecipeMacros.parse(markdownLines: sections[.nutrition] ?? []),
                ingredients: sections[.ingredients] ?? [],
                steps: sections[.steps] ?? [],
                tips: sections[.tips] ?? [],
                extras: (layers.map { [RecipeLayers.line(body: $0)] } ?? []) + extras,
                language: RecipePageWords.language(ofHeadings: headings)
            )
        }
    }
}

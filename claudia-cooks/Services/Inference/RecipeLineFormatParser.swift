//
//  RecipeLineFormatParser.swift
//  claudia-cooks
//

import Foundation

enum RecipeLineFormatParser {
    //* which rule took each line of a reply, and the lines none could place
    struct Report: Equatable {
        enum Rule: String {
            case label, item, continuation, paragraph, nutrition, extra, subheading, detail, fence, rule, chatter, duplicate
        }

        struct Entry: Equatable {
            var rule: Rule
            var line: String
        }

        var entries: [Entry] = []
        var unplaced: [String] = []

        mutating func note(_ rule: Rule, _ line: String) { entries.append(Entry(rule: rule, line: line)) }
    }

    //* parses line-delimited or plain markdown recipe text into a partial or complete GeneratedRecipe
    static func parseRecipe(_ text: String) -> GeneratedRecipe? {
        parse(text).recipe
    }

    //* expecting names the list the reply was asked for, for one that leaves its label out
    static func parse(_ text: String, expecting: RecipeField? = nil, isComplete: Bool = false) -> (recipe: GeneratedRecipe?, report: Report) {
        var reader = RecipeLineReader(expecting: expecting)
        var lines = ModelText.cleaned(text, keepsOpenThinking: isComplete).components(separatedBy: "\n")
        if !isComplete, let last = lines.last, RecipeLineReader.isUndecided(last) { lines.removeLast() }
        var rest: [String] = []
        var report = Report()
        var earlier: GeneratedRecipe?
        func finished() -> GeneratedRecipe? {
            report.entries += reader.wholeReport.entries
            report.unplaced += reader.wholeReport.unplaced
            let read = reader.recipe(isComplete: isComplete || reader.isRepeated)
            guard let earlier, let read else { return earlier ?? read }
            let (recipe, replaced) = rewritten(earlier, by: read, isComplete: isComplete || reader.isRepeated)
            replaced.forEach { report.note(.duplicate, $0) }
            return recipe
        }
        for (index, line) in lines.enumerated() {
            if !isComplete, index == lines.count - 1, reader.isAwaitingCells(in: line) { break }
            reader.read(line)
            if reader.isRepeated {
                earlier = finished()
                reader = reader.next()
                reader.read(line)
            }
            guard reader.isFinished else { continue }
            rest = lines[index...].filter { !$0.allSatisfy(\.isWhitespace) }
            break
        }
        let recipe = finished()
        report.unplaced += rest
        return (recipe, report)
    }

    //* a recipe the reply wrote again, where each part of the later copy counts once the next part shows that it ended
    private static func rewritten(
        _ earlier: GeneratedRecipe, by later: GeneratedRecipe, isComplete: Bool
    ) -> (recipe: GeneratedRecipe, replaced: [String]) {
        var recipe = earlier
        var replaced: [String] = []
        func takes(_ new: [String], over old: [String], isFollowed: Bool) -> Bool {
            let isTaken = !new.isEmpty && (isFollowed || isComplete && new.count >= old.count)
            replaced += isTaken ? old.filter { !new.contains($0) } : new.filter { !old.contains($0) }
            return isTaken
        }
        let hasEnd = later.macros != nil || !later.extras.isEmpty
        let hasTail = !later.tips.isEmpty || hasEnd
        let summaries = [later.summary].filter { !$0.isEmpty }
        if takes(summaries, over: [earlier.summary], isFollowed: !later.ingredients.isEmpty || !later.steps.isEmpty) { recipe.summary = later.summary }
        if takes(later.ingredients, over: earlier.ingredients, isFollowed: !later.steps.isEmpty || hasTail) {
            recipe.applyStructuredIngredientEntries(later.ingredientEntries)
        }
        if takes(later.steps, over: earlier.steps, isFollowed: hasTail) { recipe.steps = later.steps }
        if takes(later.tips, over: earlier.tips, isFollowed: hasEnd) { recipe.tips = later.tips }
        // the last section of a reply still streaming in may stop short
        let sections = isComplete ? later.extras : later.extras.dropLast()
        let pairs = RecipeSection.pairs(from: earlier.extras, to: sections)
        for (index, line) in sections.enumerated() {
            guard let pair = pairs[index] else { recipe.extras.append(line); continue }
            if earlier.extras[pair] != line { replaced.append(earlier.extras[pair]) }
            recipe.extras[pair] = line
        }
        recipe.macros = later.macros ?? earlier.macros
        return (recipe, replaced)
    }

    //* formats a GeneratedRecipe into compact numbered Arm D text for fresh-edit fallback
    static func formatRecipe(_ recipe: GeneratedRecipe) -> String {
        var lines: [String] = [
            "T: \(recipe.title)",
            "S: \(recipe.summary)",
            "I:"
        ]

        let entries = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        if !entries.isEmpty {
            for (index, entry) in entries.enumerated() {
                let qty = entry.quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let variant = entry.variant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if variant.isEmpty {
                    lines.append("\(index + 1). \(qty) | \(name)")
                } else {
                    lines.append("\(index + 1). \(qty) | \(name) | \(variant)")
                }
            }
        } else {
            for (index, line) in recipe.ingredients.enumerated() {
                let entry = GeneratedIngredient.fromIngredientLine(line)
                let qty = entry.quantity ?? ""
                lines.append("\(index + 1). \(qty) | \(entry.name)")
            }
        }

        lines.append("P:")
        for (index, step) in recipe.steps.enumerated() {
            lines.append("\(index + 1). \(step)")
        }

        if !recipe.tips.isEmpty {
            lines.append("K:")
            for (index, tip) in recipe.tips.enumerated() {
                lines.append("\(index + 1). \(tip)")
            }
        }

        lines += recipe.extras.map { "X: \($0)" }

        if let macros = recipe.macros, macros.hasMinimumContent,
           let servings = macros.servings,
           let calories = macros.calories,
           let protein = macros.proteinGrams,
           let carbs = macros.carbsGrams,
           let fat = macros.fatGrams {
            lines.append("N: \(servings) servings, \(calories) kcal, \(protein) P, \(carbs) C, \(fat) F")
        } else if let servings = recipe.macros?.servings, servings > 0 {
            lines.append("N: \(servings) servings")
        }

        return lines.joined(separator: "\n")
    }

    //* parses Arm G4/G3 plain-text edit lines into RecipeEditToolCall operations
    static func parseEditLines(_ text: String) -> [RecipeEditToolCall] {
        ModelText.cleaned(text).components(separatedBy: "\n").flatMap { raw -> [RecipeEditToolCall] in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !ModelText.isFence(line) else { return [] }

            let extra = editExtra.replacing(in: line, with: "")
            if let layers = RecipeLayers.body(of: extra), !layers.isEmpty {
                return [RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: layers))]
            }
            return RecipeEditLineReader.calls(in: line)
        }
    }

    private static let editExtra = ModelPattern(#"^(?:set\s+)?(?:X\s*:\s*)?"#)

    static func parseIngredientColumns(_ raw: String) -> GeneratedIngredient? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        guard trimmed.contains("|") || trimmed.contains("｜") else {
            return oneCell(trimmed)
        }
        var cells = trimmed.split(omittingEmptySubsequences: false) { $0 == "|" || $0 == "｜" }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        // a table row has a border on both sides
        if cells.first?.isEmpty == true, cells.count > 3 || !IngredientLineParser.isAmount(cells.last ?? "") && cells.count == 3 && cells[2].isEmpty {
            cells.removeFirst()
        }
        while cells.count > 2, cells.last?.isEmpty == true { cells.removeLast() }

        let isPlainNumber = { (text: String) in RecipeNumber.leading(text[...])?.end == text.endIndex }
        if cells.count >= 3, isPlainNumber(cells[0]), !cells[2].isEmpty {
            if IngredientLineParser.isAmount(cells[1]) {
                // the first column numbers the rows
                cells.removeFirst()
            } else if IngredientLineParser.isAmount("1 " + cells[1]) || RecipeAmount.qualifiers.contains(cells[1].lowercased()) {
                // the unit has a column to itself
                cells.replaceSubrange(0...1, with: ["\(cells[0]) \(cells[1])"])
            }
        }
        guard cells.count >= 2 else { return oneCell(cells.joined()) }
        let notes = cells.dropFirst(2).filter { !ModelText.isPlaceholder($0) }.joined(separator: ", ")
        // "450 g |" is a row whose name has yet to arrive, where "olive oil |" is a name with no amount
        if cells[1].isEmpty, notes.isEmpty {
            return IngredientLineParser.isAmount(cells[0]) ? nil : oneCell(cells[0])
        }
        return GeneratedIngredient.fromCells(quantity: cells[0], name: cells[1].isEmpty ? notes : cells[1], variant: cells[1].isEmpty ? nil : notes)
    }

    private static let trailingAmount = ModelPattern(#"^(\p{L}[^:]*?)\s*(?::|\s[-–—]|,)\s+(\S.*)$"#)

    //* "2 cups rice", or "rice: 2 cups" and "rice - 2 cups" when all that follows the mark is an amount with a unit
    private static func oneCell(_ raw: String) -> GeneratedIngredient? {
        let text = ModelText.withoutEmphasis(raw)
        guard !ModelText.isPlaceholder(text) else { return nil }
        if let groups = trailingAmount.groups(in: text), let name = groups[1], let amount = groups[2],
           amount.contains(where: \.isNumber), IngredientLineParser.isAmount(amount) {
            return GeneratedIngredient(quantity: amount, name: name)
        }
        return GeneratedIngredient.fromIngredientLine(text)
    }

    private static let headerCells: Set<String> = [
        "quantity", "amount", "qty", "measure", "measurement", "ingredient", "ingredients", "item", "name", "unit", "variant", "notes", "note",
        "preparation", "prep", "type", "no", "number", "details"
    ]

    //* the row of column names over a table, or the dashes under it
    static func isTableFrame(_ line: String) -> Bool {
        guard line.contains("|") else { return false }
        let cells = line.split(separator: "|").map { ModelText.squashed(String($0)) }
        let hasDashes = line.allSatisfy { "|-–—: ".contains($0) } && line.contains("-")
        return hasDashes || cells.filter { !$0.isEmpty }.count > 1 && cells.allSatisfy { $0.isEmpty || headerCells.contains($0) }
    }

    //* a partial reply may stop inside a number, so only a whole set counts until isComplete
    static func parseMacrosLine(_ raw: String, isComplete: Bool = true) -> RecipeMacros? {
        RecipeNutritionReader.read(raw).flatMap { isComplete || $0.hasMinimumContent ? $0 : nil }
    }

    static func formatMacrosSummary(_ macros: RecipeMacros) -> String {
        macros.markdownLines.joined(separator: ", ")
    }
}

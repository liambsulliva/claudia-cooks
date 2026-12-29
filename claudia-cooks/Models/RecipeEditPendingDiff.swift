//
//  RecipeEditPendingDiff.swift
//  claudia-cooks
//

import Foundation

struct RecipeEditPendingChange: Identifiable, Equatable, Sendable {
    let id: UUID
    var section: RecipeEditSection
    var before: String?
    var after: String?
}

//* tracks every line against the last accepted recipe, so a later edit to a changed line stays one change
struct RecipeEditPendingDiff: Codable, Hashable, Sendable {
    struct Line: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        var base: String?
        var proposed: String?
        var baseEntry: GeneratedIngredient?
        var proposedEntry: GeneratedIngredient?
        //* whether the new amount stands for the new serving count
        var isScaled = false

        var isChanged: Bool {
            base != proposed
        }
    }

    struct Text: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        var base: String
        var proposed: String

        var isChanged: Bool {
            base != proposed
        }
    }

    struct Macros: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        var base: RecipeMacros?
        var proposed: RecipeMacros?

        var isChanged: Bool {
            base != proposed
        }
    }

    private(set) var hasAcceptedNutrition = false
    private var source: GeneratedRecipe
    private(set) var title: Text
    private(set) var summary: Text
    //* the body of the Layers line, empty when the recipe has none
    private(set) var layers: Text
    private(set) var macros: Macros
    private(set) var ingredients: [Line]
    private(set) var steps: [Line]
    private(set) var tips: [Line]
    //* the optional sections, one line each, as in "Storage: Chill overnight"
    private(set) var extras: [Line]

    init(recipe: GeneratedRecipe) {
        var source = recipe
        if source.ingredientEntries.isEmpty, !source.ingredients.isEmpty {
            source.syncEntriesFromIngredients()
        } else {
            source.syncIngredientsFromEntries()
        }

        self.source = source
        title = Text(base: source.title, proposed: source.title)
        summary = Text(base: source.summary, proposed: source.summary)
        layers = Text(base: source.layersLine ?? "", proposed: source.layersLine ?? "")
        macros = Macros(base: source.macros, proposed: source.macros)
        ingredients = source.ingredientEntries.map { entry in
            Line(base: entry.displayLine, proposed: entry.displayLine, baseEntry: entry, proposedEntry: entry)
        }
        steps = source.steps.map { Line(base: $0, proposed: $0) }
        tips = source.tips.map { Line(base: $0, proposed: $0) }
        extras = source.figureLines.map { Line(base: $0, proposed: $0) }
    }

    var acceptedRecipe: GeneratedRecipe {
        var recipe = source
        recipe.title = title.base
        recipe.summary = summary.base
        recipe.figureLines = extras.compactMap(\.base)
        recipe.layersLine = layers.base
        recipe.macros = macros.base
        recipe.steps = steps.compactMap(\.base)
        recipe.tips = tips.compactMap(\.base)
        recipe.applyStructuredIngredientEntries(ingredients.compactMap(\.baseEntry))
        return recipe
    }

    var proposedRecipe: GeneratedRecipe {
        var recipe = source
        recipe.title = title.proposed
        recipe.summary = summary.proposed
        recipe.figureLines = extras.compactMap(\.proposed)
        recipe.layersLine = layers.proposed
        recipe.macros = macros.proposed
        recipe.steps = steps.compactMap(\.proposed)
        recipe.tips = tips.compactMap(\.proposed)
        recipe.applyStructuredIngredientEntries(ingredients.compactMap(\.proposedEntry))
        return recipe
    }

    var changes: [RecipeEditPendingChange] {
        var changes: [RecipeEditPendingChange] = []
        if title.isChanged {
            changes.append(RecipeEditPendingChange(id: title.id, section: .title, before: title.base, after: title.proposed))
        }
        if summary.isChanged {
            changes.append(RecipeEditPendingChange(id: summary.id, section: .summary, before: summary.base, after: summary.proposed))
        }
        if layers.isChanged {
            changes.append(RecipeEditPendingChange(id: layers.id, section: .layers, before: layers.base, after: layers.proposed))
        }
        for (section, lines) in [(RecipeEditSection.ingredients, ingredients), (.steps, steps), (.tips, tips), (.extras, extras)] {
            changes += lines.filter(\.isChanged).map {
                RecipeEditPendingChange(id: $0.id, section: section, before: $0.base, after: $0.proposed)
            }
        }
        if macros.isChanged {
            changes.append(
                RecipeEditPendingChange(
                    id: macros.id,
                    section: .macros,
                    before: macros.base.map { RecipeLineFormatParser.formatMacrosSummary($0) },
                    after: macros.proposed.map { RecipeLineFormatParser.formatMacrosSummary($0) }
                )
            )
        }
        return changes
    }

    var hasChanges: Bool {
        title.isChanged || summary.isChanged || layers.isChanged || macros.isChanged
            || [ingredients, steps, tips, extras].contains { $0.contains(where: \.isChanged) }
    }

    //* folds in an edit the model made to proposedRecipe, where list indexes count the lines of that recipe
    mutating func merge(_ applied: [RecipeEditAppliedChange]) {
        for change in applied {
            switch change.section {
            case .title:
                if let after = change.after { title.proposed = after }
            case .summary:
                if let after = change.after { summary.proposed = after }
            case .layers:
                if let after = change.after { layers.proposed = after }
            case .macros:
                if let next = change.macros ?? change.after.flatMap({ RecipeLineFormatParser.parseMacrosLine($0) }) {
                    macros.proposed = next
                }
            case .ingredients, .steps, .tips, .extras:
                continue
            }
        }

        ingredients = Self.merged(ingredients, with: applied.filter { $0.section == .ingredients }, hasEntries: true)
        steps = Self.merged(steps, with: applied.filter { $0.section == .steps }, hasEntries: false)
        tips = Self.merged(tips, with: applied.filter { $0.section == .tips }, hasEntries: false)
        extras = Self.merged(extras, with: applied.filter { $0.section == .extras }, hasEntries: false)
    }

    @discardableResult
    mutating func accept(_ changeID: UUID) -> Bool {
        resolve(changeID, accepting: true)
    }

    @discardableResult
    mutating func reject(_ changeID: UUID) -> Bool {
        resolve(changeID, accepting: false)
    }

    private mutating func resolve(_ changeID: UUID, accepting: Bool) -> Bool {
        if title.id == changeID, title.isChanged {
            if accepting { title.base = title.proposed } else { title.proposed = title.base }
            return true
        }
        if summary.id == changeID, summary.isChanged {
            if accepting { summary.base = summary.proposed } else { summary.proposed = summary.base }
            return true
        }
        if layers.id == changeID, layers.isChanged {
            if accepting { layers.base = layers.proposed } else { layers.proposed = layers.base }
            return true
        }
        if macros.id == changeID, macros.isChanged {
            // amounts scaled for a serving count go with that count, or the recipe would say it serves 8 with amounts for 4
            if changesServings {
                for line in ingredients where line.isScaled { _ = Self.resolve(line.id, in: &ingredients, accepting: accepting) }
            }
            if accepting {
                if macros.base?.nutrition != macros.proposed?.nutrition { hasAcceptedNutrition = true }
                macros.base = macros.proposed
            } else {
                macros.proposed = macros.base
            }
            return true
        }
        if let line = ingredients.first(where: { $0.id == changeID && $0.isChanged }), line.isScaled, changesServings {
            _ = Self.resolve(changeID, in: &ingredients, accepting: accepting)
            settleServings(accepting: accepting)
            return true
        }

        return Self.resolve(changeID, in: &ingredients, accepting: accepting)
            || Self.resolve(changeID, in: &steps, accepting: accepting)
            || Self.resolve(changeID, in: &tips, accepting: accepting)
            || Self.resolve(changeID, in: &extras, accepting: accepting)
    }

    //* accepts every change but the ones that were waiting before
    mutating func acceptAll(except waiting: Set<UUID>) {
        for change in changes where !waiting.contains(change.id) { accept(change.id) }
    }

    mutating func updateAcceptedNutrition(_ updated: RecipeMacros) {
        let proposed = macros.proposed
        if proposed?.nutrition == macros.base?.nutrition {
            let servings = changesServings ? proposed?.servings : updated.servings
            macros.proposed = updated
            macros.proposed?.servings = servings
        }
        macros.base = updated
    }

    private var changesServings: Bool { macros.base?.servings != macros.proposed?.servings }

    //* the first scaled amount accepted brings the serving count along, and the count goes back once every scaled amount is rejected
    private mutating func settleServings(accepting: Bool) {
        if accepting {
            var base = macros.base ?? RecipeMacros()
            base.servings = macros.proposed?.servings
            macros.base = base
        } else if !ingredients.contains(where: { $0.isScaled && $0.isChanged }) {
            macros.proposed?.servings = macros.base?.servings
            if macros.proposed?.hasAnyContent == false { macros.proposed = macros.base }
        }
    }

    private static func resolve(_ changeID: UUID, in lines: inout [Line], accepting: Bool) -> Bool {
        guard let index = lines.firstIndex(where: { $0.id == changeID && $0.isChanged }) else {
            return false
        }

        if accepting {
            lines[index].base = lines[index].proposed
            lines[index].baseEntry = lines[index].proposedEntry
        } else {
            lines[index].proposed = lines[index].base
            lines[index].proposedEntry = lines[index].baseEntry
        }
        if lines[index].base == nil {
            lines.remove(at: index)
        }
        return true
    }

    private static func merged(
        _ current: [Line],
        with changes: [RecipeEditAppliedChange],
        hasEntries: Bool
    ) -> [Line] {
        guard !changes.isEmpty else {
            return current
        }

        var lines = current
        let live = lines.indices.filter { lines[$0].proposed != nil }
        let liveText = live.map { lines[$0].proposed ?? "" }
        var additions: [Int: [Line]] = [:]

        for change in changes {
            let entry = hasEntries ? change.after.map { change.ingredientEntry ?? GeneratedIngredient.fromIngredientLine($0) } : nil
            if let entry, !entry.isValidForPersistence {
                continue
            }
            let after = hasEntries ? entry?.displayLine : change.after

            guard let before = change.before else {
                guard let after else { continue }
                let position = min(max(change.index ?? live.count, 0), live.count)
                additions[position, default: []].append(Line(base: nil, proposed: after, proposedEntry: entry))
                continue
            }

            guard let target = liveIndex(change.index, matching: before, in: liveText) else {
                continue
            }
            let index = live[target]
            lines[index].proposed = after
            lines[index].proposedEntry = after == lines[index].base ? lines[index].baseEntry : entry
            lines[index].isScaled = change.isScaled || lines[index].isScaled && after != nil
        }

        var result = additions[0] ?? []
        var seen = 0
        for (index, line) in lines.enumerated() {
            if line.base != nil || line.proposed != nil {
                result.append(line)
            }
            if seen < live.count, live[seen] == index {
                seen += 1
                result += additions[seen] ?? []
            }
        }
        return result
    }

    private static func liveIndex(_ index: Int?, matching before: String, in lines: [String]) -> Int? {
        let wanted = normalized(before)
        if let index, lines.indices.contains(index), normalized(lines[index]) == wanted {
            return index
        }
        if let match = lines.firstIndex(where: { normalized($0) == wanted }) {
            return match
        }
        if let index, lines.indices.contains(index) {
            return index
        }
        return nil
    }

    private static func normalized(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
    }
}

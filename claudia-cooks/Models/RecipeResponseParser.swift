//
//  RecipeResponseParser.swift
//  claudia-cooks
//

import Foundation

//* reads a model's reply in whichever format it came, since a model asked for one sometimes writes another
enum RecipeResponseParser {
    private static let jsonStart = ModelPattern(#"^\s*(?:```\w*\s*)?[{\[]|["'“](?:title|name|ingredients|steps|recipe)["'”]\s*:"#)

    //* isComplete is false while the reply streams in, when only the format it seems to be in is tried
    static func recipe(from text: String, expecting: RecipeField? = nil, isComplete: Bool = true) -> GeneratedRecipe? {
        let cleaned = ModelText.cleaned(text, keepsOpenThinking: isComplete)
        let isJSON = jsonStart.matches(cleaned)
        func lines() -> GeneratedRecipe? {
            RecipeLineFormatParser.parse(cleaned, expecting: expecting, isComplete: isComplete).recipe
        }
        guard isComplete else {
            return isJSON ? GeneratedRecipe.decodeJSON(cleaned) : lines()
        }

        let first = isJSON ? GeneratedRecipe.decodeJSON(cleaned) : lines()
        var best = first
        if !(first.map { answers(expecting, $0) } ?? false) {
            let second = isJSON ? lines() : GeneratedRecipe.decodeJSON(cleaned)
            if let second, weight(second) > first.map(weight) ?? 0 { best = second }
        }
        // a recipe that only lacks its name is worth keeping
        if expecting == nil, var named = best, !named.hasRealTitle, named.hasMinimumIngredientsListContent, named.hasMinimumInstructionsContent,
           let main = named.ingredientEntries.first?.name {
            named.title = main.prefix(1).uppercased() + main.dropFirst()
            best = named
        }
        return best
    }

    private static func answers(_ field: RecipeField?, _ recipe: GeneratedRecipe) -> Bool {
        switch field {
        case .title?: recipe.hasRealTitle
        case .ingredients?: recipe.hasMinimumIngredientsListContent
        case .steps?: recipe.hasMinimumInstructionsContent
        case .nutrition?: recipe.macros != nil
        default: recipe.hasMinimumRecipeContent
        }
    }

    private static func weight(_ recipe: GeneratedRecipe) -> Int {
        [recipe.hasRealTitle, !recipe.ingredients.isEmpty, !recipe.steps.isEmpty, recipe.macros != nil, !recipe.tips.isEmpty]
            .filter { $0 }.count
    }

    // MARK: - Edits

    //* the edits in a reply to an edit prompt, written as lines, as tool calls or as the whole recipe again
    static func edits(from text: String, to recipe: GeneratedRecipe) -> [RecipeEditToolCall] {
        let cleaned = ModelText.cleaned(text, keepsOpenThinking: true)
        if let calls = editsAfterRewrite(in: cleaned, of: recipe) { return calls }
        let isJSON = jsonStart.matches(cleaned) || cleaned.contains("{")
        if isJSON, let rewritten = GeneratedRecipe.decodeJSON(cleaned), !rewritten.ingredients.isEmpty || rewritten.steps.count > 1 {
            return difference(from: recipe, to: rewritten)
        }
        if isJSON, let calls = RecipeEditToolCall.decodeAssistantResponse(cleaned) { return calls }

        let calls = RecipeLineFormatParser.parseEditLines(cleaned)
        if let rewritten = RecipeLineFormatParser.parse(cleaned, isComplete: true).recipe,
           rewritten.hasMinimumRecipeContent || calls.isEmpty && !(rewritten.ingredients.isEmpty && rewritten.steps.isEmpty) {
            return difference(from: recipe, to: rewritten) + settings(in: cleaned)
        }
        return calls
    }

    //* the serving count or unit system a reply asks for beside a whole recipe, for the lines that recipe leaves as they were
    private static func settings(in text: String) -> [RecipeEditToolCall] {
        text.components(separatedBy: "\n").compactMap { RecipeEditSetting.call(in: RecipeLineReader.unmarked($0), isMarked: true) }
    }

    //* the changes in a reply that writes the whole recipe again and then edits that recipe
    private static func editsAfterRewrite(in text: String, of recipe: GeneratedRecipe) -> [RecipeEditToolCall]? {
        let lines = text.components(separatedBy: "\n")
        for start in lines.indices where RecipeEditLineReader.isMarked(lines[start]) {
            let head = lines[..<start].joined(separator: "\n")
            guard let rewritten = Self.recipe(from: head), rewritten.hasMinimumRecipeContent else { continue }
            let later = RecipeLineFormatParser.parseEditLines(lines[start...].joined(separator: "\n"))
            let page = RecipeEditToolCallApplier.apply(difference(from: recipe, to: rewritten), to: recipe).recipe
            let result = RecipeEditToolCallApplier.apply(later.filter { !RecipeEditSetting.names.contains($0.name) }, to: page).recipe
            return difference(from: recipe, to: result, isFinal: true) + settings(in: text)
        }
        return nil
    }

    //* isFinal says that a line or list missing from the rewritten recipe was taken out, and not only left unwritten
    private static func difference(from recipe: GeneratedRecipe, to rewritten: GeneratedRecipe, isFinal: Bool = false) -> [RecipeEditToolCall] {
        var calls: [RecipeEditToolCall] = []
        if rewritten.hasRealTitle, rewritten.title != recipe.title {
            calls.append(RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: rewritten.title)))
        }
        if !rewritten.summary.isEmpty, rewritten.summary != recipe.summary {
            calls.append(RecipeEditToolCall(name: "set_summary", arguments: RecipeEditToolArguments(to: rewritten.summary)))
        }
        let hasEnd = isFinal || rewritten.macros != nil || !rewritten.extras.isEmpty
        let hasTail = hasEnd || !rewritten.tips.isEmpty
        calls += listDifference(
            "ingredient", from: recipe.markdownIngredientLines, to: rewritten.ingredients, entries: rewritten.ingredientEntries,
            isWhole: !rewritten.steps.isEmpty || hasTail, isFinal: isFinal
        )
        calls += listDifference("step", from: recipe.steps, to: rewritten.steps, isWhole: hasTail, isFinal: isFinal)
        calls += listDifference("tip", from: recipe.tips, to: rewritten.tips, isWhole: hasEnd, isFinal: isFinal)
        // a section counts as left out only when the rewrite holds every other part the recipe has
        let holdsRest = rewritten.hasMinimumRecipeContent && hasTail && (recipe.tips.isEmpty || !rewritten.tips.isEmpty)
            && (recipe.macros?.hasNutrition != true || rewritten.macros?.hasNutrition == true)
        calls += sectionDifference(from: recipe, to: rewritten, isWhole: isFinal || holdsRest)
        if let macros = rewritten.macros, macros.hasAnyContent, macros != recipe.macros {
            calls.append(RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(macros: macros)))
        }
        return calls
    }

    private static func sectionDifference(from recipe: GeneratedRecipe, to rewritten: GeneratedRecipe, isWhole: Bool) -> [RecipeEditToolCall] {
        var calls: [RecipeEditToolCall] = []
        if let layers = rewritten.layersLine, layers != recipe.layersLine {
            calls.append(RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: layers)))
        }
        let (old, new) = (recipe.figureLines, rewritten.figureLines)
        let places = recipe.extras.indices.filter { RecipeLayers.body(of: recipe.extras[$0]) == nil }
        let pairs = RecipeSection.pairs(from: old, to: new)
        for (index, line) in new.enumerated() {
            guard let pair = pairs[index] else {
                calls.append(RecipeEditToolCall(name: "add_section", arguments: RecipeEditToolArguments(index: recipe.extras.count, to: line)))
                continue
            }
            if old[pair] != line {
                calls.append(RecipeEditToolCall(
                    name: "replace_section", arguments: RecipeEditToolArguments(index: places[pair] + 1, from: old[pair], to: line)
                ))
            }
        }
        guard isWhole else { return calls }
        return calls + old.indices.filter { !pairs.values.contains($0) }.map {
            RecipeEditToolCall(name: "remove_section", arguments: RecipeEditToolArguments(index: places[$0] + 1, from: old[$0]))
        }
    }

    //* pairs each taken-out line with one put in at the same place, so a changed line stays one change
    private static func listDifference(
        _ name: String, from old: [String], to new: [String], entries: [GeneratedIngredient] = [], isWhole: Bool, isFinal: Bool
    ) -> [RecipeEditToolCall] {
        guard !new.isEmpty || isFinal else { return [] }
        let change = new.difference(from: old)
        let removed = Set(change.removals.map { if case .remove(let offset, _, _) = $0 { offset } else { -1 } })
        let inserted = Set(change.insertions.map { if case .insert(let offset, _, _) = $0 { offset } else { -1 } })
        var calls: [RecipeEditToolCall] = []
        var place = 0
        var next = 0

        while place < old.count || next < new.count {
            let isRemoved = removed.contains(place)
            if next < new.count, inserted.contains(next) {
                calls.append(RecipeEditToolCall(
                    name: "\(isRemoved ? "replace" : "add")_\(name)",
                    arguments: RecipeEditToolArguments(
                        index: isRemoved ? place + 1 : place, to: new[next],
                        ingredientEntry: entries.count == new.count ? entries[next] : nil
                    )
                ))
                next += 1
                if isRemoved { place += 1 }
            } else if isRemoved {
                // a reply that stopped early says nothing about the lines after its last
                if isWhole || next < new.count {
                    calls.append(RecipeEditToolCall(name: "remove_\(name)", arguments: RecipeEditToolArguments(index: place + 1)))
                }
                place += 1
            } else {
                place += 1
                next += 1
            }
        }
        return calls
    }
}

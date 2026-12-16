//
//  GeneratedRecipe+Decoding.swift
//  claudia-cooks
//

import Foundation

extension GeneratedRecipe {
    var hasMinimumTitleSummaryContent: Bool {
        hasRealTitle
    }

    var hasMinimumIngredientsListContent: Bool {
        !ingredients.isEmpty
    }

    var hasMinimumIngredientsContent: Bool {
        hasMinimumTitleSummaryContent && hasMinimumIngredientsListContent
    }

    var hasMinimumMacrosContent: Bool {
        macros?.hasMinimumContent == true
    }

    var hasMinimumInstructionsContent: Bool {
        !steps.isEmpty
    }

    var hasMinimumRecipeContent: Bool {
        hasMinimumIngredientsContent && hasMinimumInstructionsContent
    }

    var hasRealTitle: Bool {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !normalizedTitle.isEmpty
            && normalizedTitle != "generating recipe…"
            && normalizedTitle != "untitled recipe"
    }

    static func decodePartialAssistantResponse(_ text: String) -> GeneratedRecipe? {
        decodeJSON(ModelText.cleaned(text))
    }

    //* the recipe in the first JSON object that holds any part of one
    static func decodeJSON(_ cleaned: String) -> GeneratedRecipe? {
        guard cleaned.contains("{") || cleaned.contains("[") || cleaned.hasPrefix("\"") else { return nil }
        let values = ModelValue.values(in: cleaned)
        var recipe: GeneratedRecipe?
        for value in values {
            guard let found = recipeObject(in: value, depth: 0).flatMap(Self.init(object:)) else { continue }
            // a model that writes one object per part gets them put together
            recipe = recipe?.filled(from: found) ?? found
        }
        if recipe == nil, case .array(let items)? = values.first(where: isIngredientList) {
            recipe = GeneratedRecipe(object: .object([ModelValue.Member(key: "ingredients", value: .array(items))]))
        }
        return recipe
    }

    //* this recipe with each empty part taken from another
    func filled(from other: GeneratedRecipe) -> GeneratedRecipe {
        var result = self
        if !hasRealTitle, other.hasRealTitle { result.title = other.title }
        if summary.isEmpty { result.summary = other.summary }
        if macros == nil { result.macros = other.macros }
        if ingredients.isEmpty {
            result.ingredients = other.ingredients
            result.ingredientEntries = other.ingredientEntries
        }
        if steps.isEmpty { result.steps = other.steps }
        if tips.isEmpty { result.tips = other.tips }
        if extras.isEmpty { result.extras = other.extras }
        return result
    }

    private static func isIngredientList(_ value: ModelValue) -> Bool {
        value.items?.first.map { $0[nameKeys] != nil && $0[quantityKeys] != nil } ?? false
    }

    //* goes into a wrapper such as {"recipe": {…}} only when the object around it names no part of a recipe itself
    private static func recipeObject(in value: ModelValue, depth: Int) -> ModelValue? {
        guard depth < 4 else { return nil }
        if let items = value.items {
            return items.lazy.filter { $0.members != nil && $0[quantityKeys] == nil }
                .compactMap { recipeObject(in: $0, depth: depth + 1) }.first
        }
        guard let members = value.members else { return nil }
        let wrappers = members.filter { $0.value.members != nil && ["recipe", "data", "result", "response", "output"].contains(ModelText.squashed($0.key)) }
        if let wrapped = wrappers.lazy.compactMap({ recipeObject(in: $0.value, depth: depth + 1) }).first {
            return wrapped
        }
        if members.contains(where: { RecipeFieldLabel.field(named: $0.key) != nil }) || RecipeMacros.reading(value) != nil {
            return value
        }
        return members.lazy.compactMap { recipeObject(in: $0.value, depth: depth + 1) }.first
    }

    private init?(object: ModelValue) {
        var title: String?
        var summary: String?
        var entries: [GeneratedIngredient] = []
        var steps: [String] = []
        var tips: [String] = []
        var extras: [String] = []
        var macros: RecipeMacros?

        for member in object.members ?? [] {
            switch RecipeFieldLabel.field(named: member.key) {
            case .title: title = title ?? member.value.text
            case .summary: summary = summary ?? member.value.text
            case .ingredients: entries += Self.ingredientEntries(from: member.value)
            case .steps: steps += Self.lines(from: member.value)
            case .tips: tips += Self.lines(from: member.value)
            case .extras: extras += Self.extraLines(from: member.value)
            case .nutrition: macros = macros ?? RecipeMacros.reading(member.value)
            case .servings, .detail, nil: continue
            }
        }
        if let outer = RecipeMacros.reading(object) {
            var merged = outer
            if let macros { merged.merge(macros) }
            macros = merged
        }
        let misplaced = extras.compactMap(RecipeNutritionReader.misplaced).filter { !$0.isEmpty }
        extras.removeAll { RecipeNutritionReader.misplaced(in: $0) != nil }
        if !misplaced.isEmpty, var found = RecipeNutritionReader.read(misplaced.joined(separator: "\n")) {
            if let macros { found.merge(macros) }
            macros = found
        }
        entries = GeneratedIngredient.sanitized(entries.filter { !$0.displayLine.isEmpty })
        guard title != nil || summary != nil || macros != nil || !entries.isEmpty || !steps.isEmpty || !tips.isEmpty || !extras.isEmpty else {
            return nil
        }
        self.init(
            title: title ?? "Generating recipe…",
            summary: summary ?? "",
            macros: macros,
            ingredients: entries.map(\.displayLine),
            ingredientEntries: entries,
            steps: steps,
            tips: tips,
            extras: RecipeFigure.generated(extras)
        )
    }

    // MARK: - Ingredients

    private static let nameKeys = ["name", "ingredient", "item", "food", "product", "ingredientname"]
    private static let quantityKeys = ["quantity", "amount", "qty", "measure", "measurement"]
    private static let unitKeys = ["unit", "units", "uom"]
    private static let variantKeys = ["variant", "type", "cut", "variety", "form"]

    static func ingredientEntries(from value: ModelValue) -> [GeneratedIngredient] {
        switch value {
        case .array(let items):
            return items.flatMap(ingredientEntries)
        case .string(let text):
            return ingredientLines(in: text).map(GeneratedIngredient.fromIngredientLine)
        case .object(let members):
            if let entry = ingredientEntry(from: value) { return [entry] }
            return members.flatMap { member -> [GeneratedIngredient] in
                // either groups such as {"sauce": […]} or names as keys, as in {"rice": "2 cups"}
                if let amount = member.value.text {
                    return quantityKeys.contains(ModelText.squashed(member.key)) ? [] : [GeneratedIngredient(quantity: amount, name: member.key)]
                }
                return ingredientEntries(from: member.value)
            }
        default:
            return []
        }
    }

    static func ingredientEntry(from value: ModelValue) -> GeneratedIngredient? {
        guard let name = value[nameKeys]?.text else { return nil }
        let amount = value[quantityKeys]?.text
        let unit = value[unitKeys]?.text
        let variant = value[variantKeys]?.text
        guard amount != nil || unit != nil else {
            return GeneratedIngredient.fromCells(quantity: nil, name: name, variant: variant)
        }
        let isRepeated = unit.map { unit in amount?.lowercased().hasSuffix(unit.lowercased()) ?? false } ?? true
        let quantity = [amount, isRepeated ? nil : unit].compactMap { $0.flatMap { ModelText.isPlaceholder($0) ? nil : $0 } }
        return GeneratedIngredient.fromCells(quantity: quantity.joined(separator: " "), name: name, variant: variant)
    }

    // "2 cups rice, 1 lb chicken" holds two, where "2 onions, diced" holds one
    private static let ingredientBreak = ModelPattern(#"\s*[,;]\s+(?=[\d½¼¾⅓⅔⅛])"#)

    private static func ingredientLines(in text: String) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count == 1 else { return lines }
        return ingredientBreak.replacing(in: lines[0], with: "\n").split(separator: "\n").map(String.init)
    }

    // MARK: - Steps, tips and extras

    private static let textKeys = [
        "text", "instruction", "instructions", "description", "detail", "details", "content", "action", "step", "tip", "note", "value", "body"
    ]
    private static let headingKeys = ["title", "heading", "name", "label"]
    private static let inlineNumber = ModelPattern(#"\s+(?=\(?\d{1,2}[.)]\s+\p{Lu})"#, options: [])
    private static let leadingNumber = ModelPattern(#"^\s*(?:(?:step\s*)?\(?\d{1,2}\s*[.):](?!\d)|[-•*]\s)\s*"#)

    static func lines(from value: ModelValue) -> [String] {
        switch value {
        case .array(let items):
            return items.flatMap { item -> [String] in
                guard case .string(let text) = item else { return lines(from: item) }
                let line = leadingNumber.replacing(in: text, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                return line.isEmpty ? [] : [line]
            }
        case .string(let text):
            let broken = text.contains(where: \.isNewline) ? text : inlineNumber.replacing(in: text, with: "\n")
            return broken.split(whereSeparator: \.isNewline)
                .map { leadingNumber.replacing(in: String($0), with: "").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        case .object(let members):
            if let key = textKeys.first(where: { value[$0] != nil && (value[$0]?.text.map { Int($0) == nil } ?? true) }), let body = value[key] {
                return lines(from: body.text.map { .array([.string($0)]) } ?? body)
            }
            if let heading = value[headingKeys]?.text { return [heading] }
            // steps keyed by number, as in {"1": "Heat the oil."}
            return members.flatMap { lines(from: $0.value.text.map { .array([.string($0)]) } ?? $0.value) }
        default:
            return []
        }
    }

    private static func extraLines(from value: ModelValue) -> [String] {
        switch value {
        case .array(let items):
            return items.flatMap(extraLines)
        case .string(let text):
            return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        case .object(let members):
            if let heading = value[headingKeys]?.text, let body = value[textKeys]?.text { return ["\(heading): \(body)"] }
            return members.compactMap { member in
                let body = lines(from: member.value).joined(separator: " ")
                return body.isEmpty ? nil : "\(member.key.capitalizedFirst): \(body)"
            }
        default:
            return []
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst().replacingOccurrences(of: "_", with: " ") }
}

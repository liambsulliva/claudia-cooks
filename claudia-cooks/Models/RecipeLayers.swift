//
//  RecipeLayers.swift
//  claudia-cooks
//

import Foundation

struct RecipeScenePart: Equatable, Sendable {
    var name: String
    //* the place in the ingredient list of the line this part stands for
    var ingredientIndex: Int?
    var category: IngredientCategory?
}

//* reads the line Layers: Bun > Patty > Cheese > Bun and turns it, or else the ingredient list, into scene parts
enum RecipeLayers {
    static let label = "Layers"
    //* the most pieces a scene draws
    static let maximumParts = 12
    //* a line past either of these ran away from the model, so the ingredient list stands in for it
    private static let maximumSlots = 16
    private static let maximumLength = 400

    //* the text after the label, or nil when the line is some other section
    static func body(of line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(of: ":"),
              trimmed[..<colon].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(label) == .orderedSame else {
            return nil
        }
        return trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }

    static func line(body: String) -> String {
        "\(label): \(body)"
    }

    //* one example per dish kind, where only the handheld repeats its first part, since a model copies that shape into every dish
    static func example(for framework: RecipeFramework) -> String {
        switch framework {
        case .handhelds: "Layers: Bun > Patty > Cheddar > Pickles > Bun"
        case .bowls: "Layers: Rice > Salmon > Avocado > Cucumber > Sesame seeds"
        case .soups: "Layers: Onion > Carrot > Chicken > Stock > Noodles"
        case .sautes: "Layers: Oil > Garlic > Shrimp > Broccoli > Soy sauce"
        case .braises: "Layers: Short ribs > Onion > Carrot > Red wine > Stock"
        case .bakes: "Layers: Pasta > Marinara > Ricotta > Spinach > Mozzarella"
        }
    }

    //* what a generation prompt says about the line
    static func guidance(for framework: RecipeFramework) -> String {
        let order = switch framework {
        case .handhelds: "from the bottom up"
        case .bowls: "from the base up"
        case .soups, .braises: "in the order they go into the pot"
        case .sautes: "in the order they go into the pan"
        case .bakes: "in the order they go into the dish"
        }
        let closing = framework == .handhelds ? " Only a closed sandwich or burger names its bread twice, first and last." : ""
        return "Always add one line like \"\(example(for: framework))\" that lists this recipe's main ingredients \(order). "
            + "Use 4 to 7 parts with > between them and no other separator. "
            + "Each part is one ingredient from this recipe's list, in one or two words.\(closing)"
    }

    //* the slots between > or | in a line's body, or nil when it has fewer than two, runs away or repeats its whole chain
    static func slots(inBody body: String) -> [String]? {
        var text = body
            .replacingOccurrences(of: "→", with: ">")
            .replacingOccurrences(of: "->", with: ">")
        guard text.count <= maximumLength else { return nil }

        //! a model sometimes writes a second label first, as in Stack: Bun > Patty
        if let colon = text.firstIndex(of: ":"), !text[..<colon].contains(where: isDelimiter) {
            text = String(text[text.index(after: colon)...])
        }

        let slots = text
            .split(whereSeparator: isDelimiter)
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":"))) }
            .filter { !$0.isEmpty }
        guard slots.count >= 2, slots.count <= maximumSlots, !repeatsChain(slots) else { return nil }
        return slots
    }

    //* the ingredients one slot names, since a model often writes garlic and ginger or cabbage, radish in one slot
    static func pieces(inSlot slot: String) -> [String] {
        slot
            .replacingOccurrences(
                of: #"\s*[,/;&+]\s*(?:and\s+)?|\s+and\s+"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func parts(for recipe: GeneratedRecipe, framework: RecipeFramework) -> [RecipeScenePart] {
        let ingredients = ingredientNames(of: recipe)
        guard var slots = recipe.layersLine.flatMap(slots(inBody:)) else {
            return ingredients.prefix(maximumParts).enumerated().map { index, name in
                RecipeScenePart(
                    name: capitalised(name),
                    ingredientIndex: index,
                    category: RecipeMarkdownIngredientsParser.catalogCategory(for: name)
                )
            }
        }

        //! models close every dish like a sandwich, and only a handheld or a layered bake repeats its first part last
        if framework != .handhelds, framework != .bakes, slots.count > 2,
           words(in: slots[0]) == words(in: slots[slots.count - 1]) {
            slots.removeLast()
        }

        let keys = ingredients.map(words(in:))
        let names = slots.flatMap { slot in
            keys.contains(words(in: slot)) ? [slot] : pieces(inSlot: slot)
        }
        return names.prefix(maximumParts).map { name in
            guard let index = bestMatch(for: words(in: name), among: keys) else {
                return RecipeScenePart(name: capitalised(name))
            }
            let category = RecipeMarkdownIngredientsParser.catalogCategory(for: ingredients[index])
                ?? RecipeMarkdownIngredientsParser.catalogCategory(for: name)
            return RecipeScenePart(name: capitalised(name), ingredientIndex: index, category: category)
        }
    }

    private static func isDelimiter(_ character: Character) -> Bool {
        character == ">" || character == "|"
    }

    private static func capitalised(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    //* true when four or more slots come round again in the same order, as a stuck model writes them
    private static func repeatsChain(_ slots: [String]) -> Bool {
        var chain: [[String]] = []
        for slot in slots.map(words(in:)) where slot != chain.last {
            chain.append(slot)
        }
        guard chain.count >= 8 else { return false }
        return (4...(chain.count - 4)).contains { period in
            (period..<chain.count).allSatisfy { chain[$0] == chain[$0 - period] }
        }
    }

    //* one name per ingredient line, in the order the paper lists them
    private static func ingredientNames(of recipe: GeneratedRecipe) -> [String] {
        let entries = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        if entries.isEmpty {
            return recipe.ingredients.map { IngredientLineParser.parse($0).name }
        }
        return entries.map { entry in
            let variant = entry.variant?.trimmingCharacters(in: .whitespaces) ?? ""
            let name = entry.name.trimmingCharacters(in: .whitespaces)
            return variant.isEmpty || name.localizedCaseInsensitiveContains(variant) ? name : "\(variant) \(name)"
        }
    }

    //* lowercase words without a plural s, so Buns and bun compare equal
    private static func words(in name: String) -> [String] {
        name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { word in
                if word.count > 4, word.hasSuffix("oes") { return String(word.dropLast(2)) }
                if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { return String(word.dropLast()) }
                return word
            }
    }

    //* the ingredient that shares the most of the part's words, where one side's words all appear in the other
    private static func bestMatch(for part: [String], among ingredients: [[String]]) -> Int? {
        guard !part.isEmpty else { return nil }

        var best: (index: Int, score: Double)?
        for (index, ingredient) in ingredients.enumerated() where !ingredient.isEmpty {
            let shared = Set(part).intersection(ingredient).count
            guard shared == Set(part).count || shared == Set(ingredient).count else { continue }
            let score = Double(shared) / Double(max(part.count, ingredient.count))
            if score > (best?.score ?? 0) {
                best = (index, score)
            }
        }
        return best?.index
    }
}

extension GeneratedRecipe {
    //* the extras the paper draws as figures, which is every one but the Layers line
    var figureLines: [String] {
        extras.filter { RecipeLayers.body(of: $0) == nil }
    }

    //* the body of the Layers line among the extras, as in Bun > Patty > Cheese > Bun
    var layersLine: String? {
        get {
            extras.lazy.compactMap { RecipeLayers.body(of: $0) }.first { !$0.isEmpty }
        }
        set {
            extras.removeAll { RecipeLayers.body(of: $0) != nil }
            if let body = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
                extras.insert(RecipeLayers.line(body: body), at: 0)
            }
        }
    }
}

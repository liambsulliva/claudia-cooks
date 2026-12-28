//
//  IngredientContext.swift
//  claudia-cooks
//

import CryptoKit
import Foundation

//* what the store knows about one ingredient's text in one recipe
enum IngredientContextState: Equatable {
    //* no text, and the writer has none queued
    case none
    //* no text yet, and the writer has it queued
    case waiting
    //* the model is streaming it, with the text so far
    case writing(String)
    case done(String)
}

//* a recipe as it stands on the paper once it has stopped changing, with what the writer needs from it
struct IngredientContextSubject: Equatable, Sendable {
    struct Ingredient: Equatable, Sendable {
        let key: String
        let name: String
    }

    //* one ingredient the cook has selected, with the category of the row it was picked from
    struct Pick: Equatable, Sendable {
        let name: String
        let category: String
    }

    let recipeID: UUID
    var fingerprint: String
    let recipeText: String
    let ingredients: [Ingredient]
    var selection: [Pick]
    let languageName: String?

    init(
        recipeID: UUID,
        fingerprint: String,
        recipeText: String,
        ingredientNames: [String],
        selection: [Pick],
        languageName: String? = nil
    ) {
        var seen = Set<String>()
        self.recipeID = recipeID
        self.fingerprint = fingerprint
        self.recipeText = recipeText
        self.ingredients = ingredientNames.compactMap { name in
            let key = IngredientNameKey.key(name)
            return key.isEmpty || !seen.insert(key).inserted ? nil : Ingredient(key: key, name: name)
        }
        self.selection = selection
        self.languageName = languageName
    }

    //* the recipe's own ingredient for a name from a dock tag or a graph node, which may be shorter or carry a variant
    func key(matching name: String) -> String? {
        let key = IngredientNameKey.key(Self.baseName(name))
        if ingredients.contains(where: { $0.key == key }) {
            return key
        }

        return ingredients
            .filter { Self.isSameIngredient($0.key, name) }
            .min { $0.key.count < $1.key.count }?
            .key
    }

    //* a tag's label without its variant, as in "chicken" for "chicken (thigh)"
    static func baseName(_ name: String) -> String {
        name.split(separator: "(").first.map(String.init) ?? name
    }

    //* true when one name is a kind or a cut of the other, as with "garlic" and "garlic cloves", and not for "chicken" and "chicken broth"
    static func isSameIngredient(_ name: String, _ other: String) -> Bool {
        let words = IngredientNameKey.words(baseName(name))
        let otherWords = IngredientNameKey.words(baseName(other))
        guard !words.isEmpty, !otherWords.isEmpty else {
            return false
        }
        let index = IngredientCatalogIndex.current
        let key = index.key(for: baseName(name)).split(separator: " ").map(String.init)
        let otherKey = index.key(for: baseName(other)).split(separator: " ").map(String.init)
        guard key != otherKey, words != otherWords else {
            return true
        }
        let item = index.itemName(ofType: baseName(name)).map(index.key(for:))
        let otherItem = index.itemName(ofType: baseName(other)).map(index.key(for:))
        if item == otherKey.joined(separator: " ") || otherItem == key.joined(separator: " ") {
            return true
        }
        return [(words, otherWords), (key, otherKey)].contains { first, second in
            IngredientSense.isKind(first, of: second) || IngredientSense.isKind(second, of: first)
        }
    }

    static let maxSwapCandidates = 4

    //* what the cook picked and the recipe left out
    var unusedPicks: [Pick] {
        selection.filter { pick in
            !ingredients.contains { Self.isSameIngredient($0.name, pick.name) }
        }
    }

    //* unused picks in the same category come first, then built-in catalog items from that category not already in the recipe
    func swapCandidates(for name: String) -> [String] {
        guard let category = category(for: name) else {
            return []
        }

        var candidates: [String] = []
        func appendIfEligible(_ candidate: String) {
            guard candidates.count < Self.maxSwapCandidates,
                  !Self.isSameIngredient(name, candidate),
                  !ingredients.contains(where: { Self.isSameIngredient($0.name, candidate) }),
                  !candidates.contains(where: { Self.isSameIngredient($0, candidate) }) else {
                return
            }
            candidates.append(candidate)
        }

        for pick in unusedPicks where pick.category == category.rawValue {
            appendIfEligible(pick.name)
        }

        let groups = IngredientCatalog.defaultOptionGroups(for: category)
        let ownGroupIndex = groups.firstIndex { group in
            group.options.contains { Self.isSameIngredient($0, name) }
        }
        let orderedGroups: [IngredientOptionGroup]
        if let ownGroupIndex {
            orderedGroups = [groups[ownGroupIndex]] + groups.indices.filter { $0 != ownGroupIndex }.map { groups[$0] }
        } else {
            orderedGroups = groups
        }

        for group in orderedGroups {
            for option in group.options {
                appendIfEligible(option)
                if candidates.count == Self.maxSwapCandidates {
                    return candidates
                }
            }
        }
        return candidates
    }

    private func category(for name: String) -> IngredientCategory? {
        if let own = selection.first(where: { Self.isSameIngredient($0.name, name) }),
           let category = IngredientCategory(rawValue: own.category) {
            return category
        }
        return RecipeMarkdownIngredientsParser.catalogCategory(for: name) ?? IngredientCategory.allCases.first { category in
            IngredientCatalog.defaultOptionGroups(for: category).contains { group in
                group.options.contains { Self.isSameIngredient($0, name) }
            }
        }
    }

    func request(for key: String) -> IngredientContextRequest? {
        guard let ingredient = ingredients.first(where: { $0.key == key }) else {
            return nil
        }

        return IngredientContextRequest(
            recipeText: recipeText,
            swapCandidates: swapCandidates(for: ingredient.name),
            ingredient: ingredient.name,
            languageName: languageName
        )
    }
}

extension IngredientContextSubject {
    //* nil for a page with no recipe on it yet
    init?(
        recipeID: UUID,
        markdown: String,
        framework: RecipeFramework,
        ingredientEntries: [GeneratedIngredient],
        selections: RecipeSelections,
        language: RecipeGenerationLanguage
    ) {
        guard var recipe = RecipeMarkdownRecipeParser.parse(markdown, framework: framework) else {
            return nil
        }

        let typed = recipe.ingredients
        let entries = GeneratedIngredient.sanitized(ingredientEntries)
        if !entries.isEmpty {
            recipe.applyStructuredIngredientEntries(entries)
            //! stored entries go stale when the ingredient lines are typed over, so the paper's own lines win then
            if recipe.markdownIngredientLines != typed {
                recipe.ingredients = typed
                recipe.ingredientEntries = []
            }
        }
        guard recipe.hasMinimumRecipeContent else {
            return nil
        }

        let kept = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        let names = kept.isEmpty
            ? recipe.ingredients.map { GeneratedIngredient.fromIngredientLine($0).name }
            : kept.map(\.name)

        //* tips, macros and extra sections say little about an ingredient's role, and each costs prompt tokens
        recipe.tips = []
        recipe.macros = nil
        recipe.extras = []

        let selection = selections.activeIngredients(for: framework.applicableCategories).map {
            Pick(name: $0.label, category: $0.category.rawValue)
        }
        let isPicked = { (name: String) in selection.contains { Self.isSameIngredient($0.name, name) } }

        self.init(
            recipeID: recipeID,
            fingerprint: Self.fingerprint(of: markdown),
            recipeText: RecipeLineFormatParser.formatRecipe(recipe),
            //* the ingredients the user picked come first, since those are the ones with a tag to open
            ingredientNames: names.filter(isPicked) + names.filter { !isPicked($0) },
            selection: selection,
            languageName: language.promptLanguageName
        )
    }
}

nonisolated extension IngredientContextSubject {
    //* changes with the recipe's text and with the prompt, so text written for either an older recipe or an older prompt is dropped
    static func fingerprint(of markdown: String) -> String {
        let text = "v\(IngredientContextRequest.promptVersion)\n"
            + markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

//* a short prompt for the model to answer while nothing else needs it
nonisolated struct IdleModelRequest: Equatable, Sendable {
    let systemPrompt: String
    let userPrompt: String
    let maxCompletionTokens: Int
    let temperature: Double
}

//* one model request, for one ingredient of one recipe
nonisolated struct IngredientContextRequest: Equatable, Sendable {
    static let promptVersion = 2
    static let maxCompletionTokens = 96
    static let temperature = 0.3

    let recipeText: String
    let swapCandidates: [String]
    let ingredient: String
    let languageName: String?

    var systemPrompt: String {
        let opening = languageName.map { ["Write in \($0), whatever language the recipe is in."] } ?? []
        var lines = opening + [
            "You explain one ingredient of a home cook's recipe.",
            "Reply in plain text with no lists, no markdown and no title, in under 60 words.",
            "Say in 2 or 3 short sentences what the ingredient adds to this dish and how the recipe uses it.",
            "If the message ends with a \"Swap with:\" line, add one last sentence that starts with \"Swap:\" and says what would change if the cook used that item in its place. Otherwise write nothing about swaps."
        ]
        if let languageName {
            lines.append("Write in \(languageName), and keep the word Swap: in English.")
        }
        return lines.joined(separator: "\n")
    }

    //! the ingredient goes last, so every request for one recipe shares the prompt before it and the server prefills that part once
    var userPrompt: String {
        let swap = swapCandidates.isEmpty ? "" : "\nSwap with: \(swapCandidates.joined(separator: " or "))"
        return """
        Recipe:
        \(recipeText)
        Ingredient: \(ingredient)\(swap)
        """
    }

    var allowsSwap: Bool {
        !swapCandidates.isEmpty
    }

    var modelRequest: IdleModelRequest {
        IdleModelRequest(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            maxCompletionTokens: Self.maxCompletionTokens,
            temperature: Self.temperature
        )
    }
}

nonisolated enum IngredientContextText {
    static let maxLength = 480
    private static let swapLabel = ModelPattern(#"\bswap(?:\s+(?:option|idea|suggestion|tip))?\s*[:：]"#)

    //* the model's reply as plain sentences, with the swap on its own line, or cut off when none was asked for
    static func clean(_ raw: String, allowsSwap: Bool = true) -> String {
        var text = ModelText.cleaned(raw)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .split(whereSeparator: \.isNewline)
            .map { line in
                var line = line.trimmingCharacters(in: .whitespaces)
                while let first = line.first, "-*#>".contains(first) {
                    line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                }
                return line
            }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        if let swap = swapLabel.ranges(in: text).first {
            let role = text[..<swap.lowerBound].trimmingCharacters(in: .whitespaces)
            let offer = text[swap.upperBound...].trimmingCharacters(in: .whitespaces)
            text = offer.isEmpty || !allowsSwap ? role : (role.isEmpty ? "" : role + "\n") + "Swap: " + offer
        }

        return String(text.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parts(_ text: String) -> (role: String, swap: String?) {
        guard let swap = text.range(of: "Swap:") else {
            return (text, nil)
        }

        let offer = text[swap.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            text[..<swap.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines),
            offer.isEmpty ? nil : offer
        )
    }
}

//* what is kept on disk for one recipe, beside its markdown file
nonisolated struct IngredientContextRecord: Codable, Equatable, Sendable {
    var fingerprint: String
    var texts: [String: String]
}

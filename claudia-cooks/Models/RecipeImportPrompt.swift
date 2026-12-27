//
//  RecipeImportPrompt.swift
//  claudia-cooks
//

import Foundation

enum RecipeImportPrompt {
    static let rules = """
    You copy a recipe out of a file into a fixed format. The text may come from a photo, so letters can be misread and lines can be out of order.
    Keep the file's own language, wording, amounts and units. Fix a misread word when the right one is obvious. Never change a number. Join lines that were wrapped. Copy every ingredient and every step, and add none the file doesn't have. Leave out ads, links, page headers, credits, ratings and photo captions. If the steps stop before the dish is finished, say so on the M line.
    The F line names the kind of dish with one of these words:
    handhelds: sandwiches, wraps, tacos, burgers
    bowls: salads, slaws, grain bowls, pasta, rice dishes
    soups: soups, noodle soups, chili
    sautes: food cooked in a pan, stir-fries, eggs, pancakes
    braises: food simmered covered
    bakes: food cooked in the oven
    Reply with only these lines:
    F: handhelds, bowls, soups, sautes, braises or bakes
    T: title, or a plain name for the dish if the file has none
    S: the file's own intro, if it has one
    I:
    1. the whole ingredient line
    P:
    1. step
    K:
    1. tip
    N: servings, kcal, P, C, F, only if given
    M: ingredients, amounts or steps the file leaves out, or none
    """

    private static let fillRules = """
    A recipe was copied from a file that left something out. Write only the missing lines, so a cook can finish the dish. Use the recipe's own language, ingredients and servings, and match its wording. Don't repeat a line it already has, unless it's an ingredient that needs an amount.
    Reply with only these lines, and leave out a part with nothing missing:
    I: one missing ingredient with its amount, one line each
    P: one missing step, one line each
    """

    //* English runs to about 4 bytes a token, and most other scripts to about 3
    static func tokens(in text: String) -> Int {
        let isMostlyASCII = text.utf8.count < text.count * 11 / 10
        return text.utf8.count * 10 / (isMostlyASCII ? 38 : 28) + 1
    }

    //* the copy of a long page is shorter than the page, so the reply has a cap of its own
    static func request(for text: RecipeImportText, contextLength: Int) throws -> IdleModelRequest {
        let source = tokens(in: text.text)
        let reply = min(source * 6 / 5 + 300, contextLength * 3 / 10)
        guard tokens(in: rules) + source + reply + 100 <= contextLength else { throw RecipeImportError.tooLong }
        return IdleModelRequest(systemPrompt: rules, userPrompt: text.text, maxCompletionTokens: reply, temperature: 0.1)
    }

    //* asks again after a reply with no usable recipe, with more freedom to read a messy page
    static func retry(_ request: IdleModelRequest) -> IdleModelRequest {
        IdleModelRequest(
            systemPrompt: request.systemPrompt,
            userPrompt: request.userPrompt + "\n\nThe text above is messy. Find the ingredients and the steps in it, even without headings, and write the I and P lines in full.",
            maxCompletionTokens: request.maxCompletionTokens,
            temperature: 0.4
        )
    }

    static func fillRequest(for recipe: GeneratedRecipe, unlisted: [String]) -> IdleModelRequest {
        var shown = ["T: \(recipe.title)", "I:"] + recipe.markdownIngredientLines
        shown += ["P:"] + recipe.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }
        shown.append("N: \(recipe.servingCount) servings")
        if !unlisted.isEmpty { shown.append("The steps use these, and the list leaves them out: \(unlisted.joined(separator: ", ").lowercased())") }
        return IdleModelRequest(systemPrompt: fillRules, userPrompt: shown.joined(separator: "\n"), maxCompletionTokens: 400, temperature: 0.1)
    }
}

//* the reply to an import prompt, with the lines only an import has taken out of the recipe
struct RecipeImportReply {
    var framework: RecipeFramework?
    var missing: String?
    var recipe: GeneratedRecipe?

    private static let frameworkLine = ModelPattern(#"^[*\s]*F[*\s]*[:：][*\s]*(\p{L}+)"#, options: [])
    private static let missingLine = ModelPattern(#"^[*\s]*M[*\s]*[:：]\s*(.*)$"#, options: [])

    init(_ text: String, isComplete: Bool) {
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if let name = Self.frameworkLine.groups(in: line)?[1] {
                framework = framework ?? Self.framework(named: name)
            } else if let words = Self.missingLine.groups(in: line)?[1] {
                missing = words
            } else {
                lines.append(line)
            }
        }
        // the first word of a reply can still be growing into a longer one
        if !isComplete, !text.contains("\n") { framework = nil }
        recipe = RecipeResponseParser.recipe(from: lines.joined(separator: "\n"), isComplete: isComplete)
        if recipe?.ingredientEntries.isEmpty == true { recipe?.syncEntriesFromIngredients() }
    }

    private static func framework(named name: String) -> RecipeFramework? {
        let name = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return RecipeFramework.allCases.first { name.hasPrefix($0.rawValue.dropLast()) }
    }

    var leavesSomethingOut: Bool {
        guard let missing else { return false }
        let words = missing.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .*"))
        return !words.isEmpty && !words.hasPrefix("none") && !words.hasPrefix("nothing")
    }
}

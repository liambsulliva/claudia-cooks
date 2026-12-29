//
//  RecipeMarkdownRenderer.swift
//  claudia-cooks
//

import Foundation

enum RecipeMarkdownRenderer {
    static func render(
        recipe: GeneratedRecipe,
        framework: RecipeFramework,
        factsLibrary: IngredientFactsLibrary? = nil
    ) -> String {
        let renderedTips = factsLibrary.map {
            recipe.tips + offlineGuidanceTips(for: recipe, library: $0)
        } ?? recipe.tips

        let words = recipe.language.pageWords
        return renderDocument(framework: framework) {
            [
                htmlTitle(recipe.title, framework: framework),
                paragraph(recipe.summary),
                recipe.layersLine.map { RecipeLayers.line(body: escaped($0)) } ?? "",
                section(words.ingredients),
                bullets(recipe.markdownIngredientLines, emptyMessage: words.noIngredients),
                section(words.steps),
                numbered(recipe.steps, emptyMessage: words.noSteps),
                renderedTips.isEmpty ? "" : section(words.tips),
                bullets(renderedTips)
            ] + recipe.figureLines.map { RecipeFigure.html($0) } + [
                recipe.macros?.markdownLines.isEmpty == false ? section(words.nutrition) : "",
                bullets(recipe.macros?.markdownLines ?? [])
            ]
        }
    }

    //* surfaces up to limit vetted offline prep or storage notes from IngredientFactsLibrary when not already covered
    static func offlineGuidanceTips(
        for recipe: GeneratedRecipe,
        library: IngredientFactsLibrary = .shared,
        limit: Int = 2
    ) -> [String] {
        let existingOfflineCount = recipe.tips.filter {
            $0.contains(" prep: ") || $0.contains(" storage: ")
        }.count
        let remaining = limit - existingOfflineCount
        guard remaining > 0 else {
            return []
        }

        let existingText = (recipe.steps + recipe.tips + recipe.extras)
            .joined(separator: " ")
            .lowercased()
        let hasStorageGuidance = storageGuidance.matches(existingText)

        let entries = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        let names = entries.isEmpty
            ? recipe.ingredients.map { GeneratedIngredient.fromIngredientLine($0).name }
            : entries.map(\.name)

        var notes: [String] = []
        var seenKeys = Set<String>()
        var addedStorage = hasStorageGuidance

        for name in names {
            guard notes.count < remaining,
                  let facts = RecipeMacroCalculator.facts(for: name, in: library) else {
                continue
            }
            let key = IngredientNameKey.key(facts.name)
            guard !key.isEmpty, seenKeys.insert(key).inserted else {
                continue
            }

            let prep = facts.prep.trimmingCharacters(in: .whitespacesAndNewlines)
            if !prep.isEmpty, !existingText.contains(prep.lowercased()) {
                notes.append("\(facts.name) prep: \(prep)")
                if notes.count == remaining {
                    break
                }
            }

            if !addedStorage {
                let storage = facts.storage.trimmingCharacters(in: .whitespacesAndNewlines)
                if !storage.isEmpty, !existingText.contains(storage.lowercased()) {
                    let duration = facts.fridgeDays.map { " (\(IngredientFacts.formattedFridgeDuration($0)) in the fridge)." } ?? ""
                    let cleanStorage = duration.isEmpty
                        ? storage
                        : storage.trimmingCharacters(in: CharacterSet(charactersIn: ".")) + duration
                    notes.append("\(facts.name) storage: \(cleanStorage)")
                    addedStorage = true
                }
            }
        }

        return notes
    }

    // "store-bought" and "store brand" say nothing about keeping food
    private static let storageGuidance = ModelPattern(
        #"\bstorage:|\bstor(?:e|es|ed|ing)\b(?![- ]?(?:bought|brand|cupboard))|refrigerat|fridge|leftover|chill overnight"#
    )

    //* a saved page with the label and title line the app writes, or nil when it doesn't open with a title
    static func retitled(_ markdown: String, title: String, framework: RecipeFramework) -> String? {
        var lines = markdown.components(separatedBy: "\n")
        func dropBlankLines() { lines = Array(lines.drop { $0.allSatisfy(\.isWhitespace) }) }
        dropBlankLines()
        let labels = ([framework.title] + framework.legacyTitles).map { $0.uppercased() }
        if let line = lines.first?.trimmingCharacters(in: .whitespaces), line.hasPrefix("<p class=\"framework-label\"") || labels.contains(line) {
            lines.removeFirst()
            dropBlankLines()
        }
        guard let line = lines.first, titleLine.matches(line) else { return nil }
        lines.removeFirst()
        dropBlankLines()
        return [frameworkHeader(framework), htmlTitle(title, framework: framework), lines.joined(separator: "\n")].joined(separator: "\n\n")
    }

    private static let titleLine = ModelPattern(#"^\s*(?:#\s+\S.*|<h1\b[^>]*>.*</h1>\s*)$"#)

    private static func renderDocument(
        framework: RecipeFramework,
        content: () -> [String]
    ) -> String {
        ([frameworkHeader(framework)] + content())
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    private static func frameworkHeader(_ framework: RecipeFramework) -> String {
        "<p class=\"framework-label\">\(MarkdownToHTML.escapeHTML(framework.title.uppercased()))</p>"
    }

    private static func htmlTitle(_ text: String, framework: RecipeFramework) -> String {
        let escaped = MarkdownToHTML.escapeHTML(MarkdownToHTML.singleLine(text))
        return "<h1 class=\"recipe-title\" style=\"color: \(framework.htmlAccentHex)\">\(escaped)</h1>"
    }

    private static func section(_ text: String) -> String {
        "## \(MarkdownToHTML.escapeMarkdown(text))"
    }

    private static func paragraph(_ text: String) -> String {
        let text = listNumber.replacing(in: escaped(text), with: #"$1\\$2"#)
        guard RecipeLayers.body(of: text) != nil, let colon = text.firstIndex(where: { ":：".contains($0) }), text[colon] == ":" else { return text }
        return text[..<colon] + #"\"# + text[colon...]
    }

    // a paragraph that starts with a number would open a list, and one of = signs is a rule
    private static let listNumber = ModelPattern(#"^(\d*)([.)=])"#)

    private static func escaped(_ text: String) -> String {
        MarkdownToHTML.escapeMarkdown(MarkdownToHTML.singleLine(text))
    }

    private static func bullets(_ items: [String], emptyMessage: String? = nil) -> String {
        let items = items.map(escaped).filter { !$0.isEmpty }
        guard !items.isEmpty else {
            if let emptyMessage {
                return paragraph(emptyMessage)
            }
            return ""
        }

        return items
            .map { "- \($0)" }
            .joined(separator: "\n")
    }

    private static func numbered(_ items: [String], emptyMessage: String) -> String {
        let items = items.map(escaped).filter { !$0.isEmpty }
        guard !items.isEmpty else {
            return paragraph(emptyMessage)
        }

        return items.enumerated()
            .map { index, item in
                "\(index + 1). \(item)"
            }
            .joined(separator: "\n")
    }
}

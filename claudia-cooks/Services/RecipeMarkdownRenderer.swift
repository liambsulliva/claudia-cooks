//
//  RecipeMarkdownRenderer.swift
//  claudia-cooks
//

import Foundation

enum RecipeMarkdownRenderer {
    static func render(error: RecipePromptError) -> String {
        let message = MarkdownToHTML.escapeHTML(error.localizedDescription)
        return """
        <section role="alert" style="margin:15% auto 0;text-align:center;max-width:28em">
        <svg aria-hidden="true" width="44" height="44" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round"><path d="M16 3 30 28H2Z M16 12V19 M16 23V23.2"/></svg>
        <h1 style="font-size:1.5em">Invalid prompt</h1>
        <p>\(message)</p>
        </section>
        """
    }

    static func render(
        recipe: GeneratedRecipe,
        framework: RecipeFramework
    ) -> String {
        renderDocument(framework: framework) {
            [
                htmlTitle(recipe.title, framework: framework),
                paragraph(recipe.summary),
                section("Ingredients"),
                bullets(recipe.markdownIngredientLines, emptyMessage: "No ingredients generated yet."),
                section("Steps"),
                numbered(recipe.steps, emptyMessage: "No steps generated yet."),
                recipe.tips.isEmpty ? "" : section("Tips"),
                bullets(recipe.tips)
            ] + recipe.extras.map { RecipeFigure.html($0) } + [
                recipe.macros?.markdownLines.isEmpty == false ? section("Nutrition") : "",
                bullets(recipe.macros?.markdownLines ?? [])
            ]
        }
    }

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
        let escaped = MarkdownToHTML.escapeHTML(text)
        return "<h1 class=\"recipe-title\" style=\"color: \(framework.htmlAccentHex)\">\(escaped)</h1>"
    }

    private static func section(_ text: String) -> String {
        "## \(MarkdownToHTML.escapeMarkdown(text))"
    }

    private static func paragraph(_ text: String) -> String {
        let escaped = MarkdownToHTML.escapeMarkdown(text)
        return escaped.trimmingCharacters(in: .whitespaces).hasPrefix("<") ? "\\" + escaped : escaped
    }

    private static func bullets(_ items: [String], emptyMessage: String? = nil) -> String {
        guard !items.isEmpty else {
            if let emptyMessage {
                return paragraph(emptyMessage)
            }
            return ""
        }

        return items
            .map { "- \(MarkdownToHTML.escapeMarkdown($0))" }
            .joined(separator: "\n")
    }

    private static func numbered(_ items: [String], emptyMessage: String) -> String {
        guard !items.isEmpty else {
            return paragraph(emptyMessage)
        }

        return items.enumerated()
            .map { index, item in
                "\(index + 1). \(MarkdownToHTML.escapeMarkdown(item))"
            }
            .joined(separator: "\n")
    }
}

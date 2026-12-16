//
//  RecipeMarkdownDiffRenderer.swift
//  claudia-cooks
//

import Foundation

enum RecipeMarkdownDiffRenderer {
    static func html(
        pendingDiff: RecipeEditPendingDiff,
        framework: RecipeFramework,
        isReviewEnabled: Bool,
        scroll: RecipePageScroll = .firstChange,
        showsScene: Bool = false
    ) -> String {
        RecipeMarkdownDocument.diffHTML(
            body: body(pendingDiff: pendingDiff, framework: framework, isReviewEnabled: isReviewEnabled, showsScene: showsScene),
            framework: framework,
            scroll: scroll
        )
    }

    static func body(
        pendingDiff: RecipeEditPendingDiff,
        framework: RecipeFramework,
        isReviewEnabled: Bool,
        showsScene: Bool = false,
        markdown: String? = nil
    ) -> String {
        let actions = actionsHTML(isEnabled: isReviewEnabled)
        //* the scene stays on the accepted recipe, and a changed Layers line reads as text under it until it is accepted
        let scene = RecipeMarkdownScene.html(
            parts: RecipeLayers.parts(for: pendingDiff.acceptedRecipe, framework: framework),
            framework: framework,
            mode: showsScene ? .settled : .off,
            layersMarkdown: nil,
            listIndexes: pendingDiff.ingredients.indices.filter { pendingDiff.ingredients[$0].base != nil }
        )
        let layers = pendingDiff.layers
        let layersChange = !layers.isChanged ? "" : "<p data-diff=\"replaced\" data-change-id=\"\(layers.id.uuidString)\">"
            + "<span class=\"diff-text\">\(RecipeLayers.label): \(markedHTML(from: layers.base, to: layers.proposed))</span>\(actions)</p>"

        let accepted = pendingDiff.acceptedRecipe
        let words = accepted.language.pageWords
        let original = markdown ?? RecipeMarkdownRenderer.render(recipe: accepted, framework: framework)
        let prose = Prose(markdown: original)
        var blocks = [
            "<p class=\"framework-label\">\(MarkdownToHTML.escapeHTML(framework.title.uppercased()))</p>",
            scalarHTML(
                pendingDiff.title,
                tag: "h1",
                attributes: " class=\"recipe-title\" style=\"color: \(framework.htmlAccentHex)\"",
                actions: actions
            ),
            scalarHTML(pendingDiff.summary, tag: "p", attributes: "", actions: actions, original: prose.summary),
            scene,
            layersChange,
            RecipeMarkdownMacroChart.review(pendingDiff.macros, words: words, actions: actions),
            heading(words.ingredients),
            listHTML(pendingDiff.ingredients, original: prose.ingredients, isIngredient: true, isOrdered: false, emptyMessage: words.noIngredients, actions: actions),
            heading(words.steps),
            listHTML(pendingDiff.steps, original: prose.steps, isOrdered: true, emptyMessage: words.noSteps, actions: actions)
        ]

        if !pendingDiff.tips.isEmpty {
            blocks.append(heading(words.tips))
            blocks.append(listHTML(pendingDiff.tips, original: prose.tips, isOrdered: false, emptyMessage: nil, actions: actions))
        }

        blocks += pendingDiff.extras.map { sectionHTML($0, actions: actions) }

        return blocks
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private struct Prose {
        var summary: String?
        var ingredients: [String] = []
        var steps: [String] = []
        var tips: [String] = []

        init(markdown: String) {
            let page = MarkdownToHTML.convert(RecipeMarkdownFrontmatter.renderableBody(markdown))
            var section: RecipeField?
            for line in RecipeMarkdownRichChips.annotate(page).components(separatedBy: "\n") {
                if line.hasPrefix("<h2>") {
                    section = RecipeFieldLabel.section(named: MarkdownToHTML.plainText(ofHTML: line))
                } else if line.hasPrefix("<p>"), line.hasSuffix("</p>"), summary == nil, section == nil {
                    summary = String(line.dropFirst(3).dropLast(4))
                } else if line.hasPrefix("<li>"), line.hasSuffix("</li>") {
                    let item = String(line.dropFirst(4).dropLast(5))
                    switch section {
                    case .ingredients: ingredients.append(item)
                    case .steps: steps.append(item)
                    case .tips: tips.append(item)
                    default: break
                    }
                }
            }
        }
    }

    private static func richHTML(_ text: String, original: String? = nil) -> String {
        if let original, MarkdownToHTML.plainText(ofHTML: original) == text { return original }
        let html = RecipeMarkdownRichChips.annotate("<p>\(MarkdownToHTML.escapeHTML(text))</p>")
        return String(html.dropFirst(3).dropLast(4))
    }

    static func markedHTML(from old: String, to new: String, rich: Bool = true) -> String {
        var html = ""
        var previous: RecipeWordDiff.Segment.Kind?

        let segments = rich
            ? RecipeWordDiff.richSegments(from: richHTML(old), to: richHTML(new))
            : RecipeWordDiff.segments(from: old, to: new)
        for segment in segments {
            let followsRemoval = previous == .removed && segment.kind == .added
            if previous != nil, segment.hasSpaceBefore || followsRemoval {
                html += " "
            }

            let text = rich ? segment.text : MarkdownToHTML.escapeHTML(segment.text)
            switch segment.kind {
            case .same: html += text
            case .removed: html += "<del>\(text)</del>"
            case .added: html += "<ins>\(text)</ins>"
            }
            previous = segment.kind
        }

        return html
    }

    private static func heading(_ title: String) -> String {
        "<h2>\(MarkdownToHTML.escapeHTML(title))</h2>"
    }

    private static func actionsHTML(isEnabled: Bool) -> String {
        let disabled = isEnabled ? "" : " disabled"
        let icon = "<svg viewBox=\"0 0 16 16\" width=\"12\" height=\"12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\">"
        return """
        <span class="diff-actions" role="group" aria-label="Review change">\
        <button type="button" class="diff-action" data-review="accept" aria-label="Accept change" title="Accept"\(disabled)>\
        \(icon)<path d="M3.5 8.5 6.5 11.5 12.5 4.5"/></svg></button>\
        <button type="button" class="diff-action" data-review="reject" aria-label="Reject change" title="Reject"\(disabled)>\
        \(icon)<path d="M4 4 12 12M12 4 4 12"/></svg></button>\
        </span>
        """
    }

    private static func scalarHTML(
        _ value: RecipeEditPendingDiff.Text,
        tag: String,
        attributes: String,
        actions: String,
        original: String? = nil
    ) -> String {
        guard value.isChanged else {
            return value.base.isEmpty ? "" : "<\(tag)\(attributes)>\(tag == "p" ? richHTML(value.base, original: original) : MarkdownToHTML.escapeHTML(value.base))</\(tag)>"
        }

        let marked = markedHTML(from: value.base, to: value.proposed, rich: tag == "p")
        return "<\(tag)\(attributes) data-diff=\"replaced\" data-change-id=\"\(value.id.uuidString)\">"
            + "<span class=\"diff-text\">\(marked)</span>\(actions)</\(tag)>"
    }

    private static func listHTML(
        _ lines: [RecipeEditPendingDiff.Line],
        original: [String],
        isIngredient: Bool = false,
        isOrdered: Bool,
        emptyMessage: String?,
        actions: String
    ) -> String {
        guard !lines.isEmpty else {
            return emptyMessage.map { "<p>\(MarkdownToHTML.escapeHTML($0))</p>" } ?? ""
        }

        var originals = original.makeIterator()
        var number = 0
        let items = lines.map { line -> String in
            if line.proposed != nil { number += 1 }
            let marker = isOrdered ? (line.proposed == nil ? "" : "\(number).") : "•"
            return lineHTML(
                before: line.base,
                original: line.base == nil ? nil : originals.next(),
                after: line.proposed,
                marker: marker,
                icon: isIngredient ? RecipeMarkdownIngredientIcons.button(forLine: line.proposed ?? line.base ?? "") : "",
                changeID: line.isChanged ? line.id : nil,
                actions: actions
            )
        }

        let tag = isOrdered ? "ol" : "ul"
        return "<\(tag) class=\"diff-list\">\n\(items.joined(separator: "\n"))\n</\(tag)>"
    }

    private static func lineHTML(
        before: String?,
        original: String?,
        after: String?,
        marker: String,
        icon: String,
        changeID: UUID?,
        actions: String
    ) -> String {
        let markerHTML = "<span class=\"diff-marker\">\(marker)</span>" + icon
        let change = changeID.map { " data-change-id=\"\($0.uuidString)\"" } ?? ""

        switch (before, after) {
        case (.some(let before), .some(let after)) where before == after:
            return "<li>\(markerHTML)\(richHTML(after, original: original))</li>"
        case (.some(let before), .some(let after)):
            return "<li data-diff=\"replaced\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(markedHTML(from: before, to: after))</span>\(actions)</li>"
        case (.none, .some(let after)):
            return "<li data-diff=\"added\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(richHTML(after))</span>\(actions)</li>"
        case (.some(let before), .none):
            return "<li data-diff=\"removed\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(richHTML(before, original: original))</span>\(actions)</li>"
        case (.none, .none):
            return ""
        }
    }

    //* a changed section keeps its heading in place and marks its text, and a renamed one marks both
    private static func sectionHTML(_ line: RecipeEditPendingDiff.Line, actions: String) -> String {
        guard line.isChanged else { return RecipeFigure.html(line.base ?? "") }
        let before = line.base.map { RecipeSection(line: $0) }
        let after = line.proposed.map { RecipeSection(line: $0) }
        let title = after?.heading ?? before?.heading ?? ""
        let isRenamed = before != nil && after != nil && before?.heading != after?.heading
        let text: String
        switch (before, after) {
        case (.some(let before), .some(let after)):
            text = isRenamed ? markedHTML(from: line.base ?? "", to: line.proposed ?? "") : markedHTML(from: before.body, to: after.body)
        default: text = richHTML((after ?? before)?.body ?? "")
        }
        let kind = before == nil ? "added" : after == nil ? "removed" : "replaced"
        return (title.isEmpty || isRenamed ? "" : heading(title) + "\n")
            + "<p data-diff=\"\(kind)\" data-change-id=\"\(line.id.uuidString)\"><span class=\"diff-text\">\(text)</span>\(actions)</p>"
    }
}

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
        showsScene: Bool = false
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

        var blocks = [
            "<p class=\"framework-label\">\(MarkdownToHTML.escapeHTML(framework.title.uppercased()))</p>",
            scalarHTML(
                pendingDiff.title,
                tag: "h1",
                attributes: " class=\"recipe-title\" style=\"color: \(framework.htmlAccentHex)\"",
                actions: actions
            ),
            scalarHTML(pendingDiff.summary, tag: "p", attributes: "", actions: actions),
            scene,
            layersChange,
            heading("Ingredients"),
            listHTML(pendingDiff.ingredients, isOrdered: false, emptyMessage: "No ingredients generated yet.", actions: actions),
            heading("Steps"),
            listHTML(pendingDiff.steps, isOrdered: true, emptyMessage: "No steps generated yet.", actions: actions)
        ]

        if !pendingDiff.tips.isEmpty {
            blocks.append(heading("Tips"))
            blocks.append(listHTML(pendingDiff.tips, isOrdered: false, emptyMessage: nil, actions: actions))
        }

        blocks += pendingDiff.extras.map { sectionHTML($0, actions: actions) }
        blocks.append(nutritionHTML(pendingDiff.macros, actions: actions))

        return blocks
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func markedHTML(from old: String, to new: String) -> String {
        var html = ""
        var previous: RecipeWordDiff.Segment.Kind?

        for segment in RecipeWordDiff.segments(from: old, to: new) {
            let followsRemoval = previous == .removed && segment.kind == .added
            if previous != nil, segment.hasSpaceBefore || followsRemoval {
                html += " "
            }

            let text = MarkdownToHTML.escapeHTML(segment.text)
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
        actions: String
    ) -> String {
        guard value.isChanged else {
            return value.base.isEmpty ? "" : "<\(tag)\(attributes)>\(MarkdownToHTML.escapeHTML(value.base))</\(tag)>"
        }

        let marked = markedHTML(from: value.base, to: value.proposed)
        return "<\(tag)\(attributes) data-diff=\"replaced\" data-change-id=\"\(value.id.uuidString)\">"
            + "<span class=\"diff-text\">\(marked)</span>\(actions)</\(tag)>"
    }

    private static func listHTML(
        _ lines: [RecipeEditPendingDiff.Line],
        isOrdered: Bool,
        emptyMessage: String?,
        actions: String
    ) -> String {
        guard !lines.isEmpty else {
            return emptyMessage.map { "<p>\(MarkdownToHTML.escapeHTML($0))</p>" } ?? ""
        }

        var number = 0
        let items = lines.map { line -> String in
            if line.proposed != nil { number += 1 }
            let marker = isOrdered ? (line.proposed == nil ? "" : "\(number).") : "•"
            return lineHTML(
                before: line.base,
                after: line.proposed,
                marker: marker,
                changeID: line.isChanged ? line.id : nil,
                actions: actions
            )
        }

        let tag = isOrdered ? "ol" : "ul"
        return "<\(tag) class=\"diff-list\">\n\(items.joined(separator: "\n"))\n</\(tag)>"
    }

    private static func lineHTML(
        before: String?,
        after: String?,
        marker: String,
        changeID: UUID?,
        actions: String
    ) -> String {
        let markerHTML = "<span class=\"diff-marker\">\(marker)</span>"
        let change = changeID.map { " data-change-id=\"\($0.uuidString)\"" } ?? ""

        switch (before, after) {
        case (.some(let before), .some(let after)) where before == after:
            return "<li>\(markerHTML)\(MarkdownToHTML.escapeHTML(after))</li>"
        case (.some(let before), .some(let after)):
            return "<li data-diff=\"replaced\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(markedHTML(from: before, to: after))</span>\(actions)</li>"
        case (.none, .some(let after)):
            return "<li data-diff=\"added\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(MarkdownToHTML.escapeHTML(after))</span>\(actions)</li>"
        case (.some(let before), .none):
            return "<li data-diff=\"removed\"\(change)>\(markerHTML)"
                + "<span class=\"diff-text\">\(MarkdownToHTML.escapeHTML(before))</span>\(actions)</li>"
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
        default: text = MarkdownToHTML.escapeHTML((after ?? before)?.body ?? "")
        }
        let kind = before == nil ? "added" : after == nil ? "removed" : "replaced"
        return (title.isEmpty || isRenamed ? "" : heading(title) + "\n")
            + "<p data-diff=\"\(kind)\" data-change-id=\"\(line.id.uuidString)\"><span class=\"diff-text\">\(text)</span>\(actions)</p>"
    }

    private static func nutritionHTML(
        _ macros: RecipeEditPendingDiff.Macros,
        actions: String
    ) -> String {
        let before = labelledLines(macros.base)
        let after = labelledLines(macros.proposed)
        let allLabels = labelledLines(RecipeMacros(servings: 0, calories: 0, proteinGrams: 0, carbsGrams: 0, fatGrams: 0))
        let numbers = allLabels.compactMap { entry -> String? in
            let old = before.first { $0.label == entry.label }?.line
            let new = after.first { $0.label == entry.label }?.line
            guard old != nil || new != nil else { return nil }
            return lineHTML(before: old, after: new, marker: "•", changeID: nil, actions: "")
        }
        // an edit prompt only ever sets the five numbers, so the other lines stay
        let others = (macros.proposed ?? macros.base)?.others ?? []
        let items = numbers + others.map { lineHTML(before: $0, after: $0, marker: "•", changeID: nil, actions: "") }
        guard !items.isEmpty else {
            return ""
        }

        let list = "<ul class=\"diff-list\">\n\(items.joined(separator: "\n"))\n</ul>"
        guard macros.isChanged else {
            return "\(heading("Nutrition"))\n\(list)"
        }

        return "\(heading("Nutrition"))\n<div data-diff=\"block\" data-change-id=\"\(macros.id.uuidString)\">\n\(list)\n\(actions)</div>"
    }

    //* pairs each macro line with the label before its colon, in the order RecipeMacros writes them
    private static func labelledLines(_ macros: RecipeMacros?) -> [(label: String, line: String)] {
        (macros?.markdownLines ?? []).map { (String($0.prefix { $0 != ":" }), $0) }
    }
}

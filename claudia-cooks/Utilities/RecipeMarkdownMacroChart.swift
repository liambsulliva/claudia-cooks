//
//  RecipeMarkdownMacroChart.swift
//  claudia-cooks
//

import Foundation

//* draws the Nutrition section as a ring beside the ingredients, which carries the section's markdown for saving
enum RecipeMarkdownMacroChart {
    //* keeps the place of a Nutrition section that has something after it
    private static let anchor = "<div class=\"macro-anchor\" hidden></div>"

    //* swaps the Nutrition section for the chart above the Ingredients heading, when both are there and it has numbers
    static func replacingNutrition(in markdown: String) -> String {
        var lines = markdown.components(separatedBy: .newlines)
        guard let nutrition = nutritionSection(in: lines), lines.contains(where: { section($0) == .ingredients }) else {
            return markdown
        }

        let start = nutrition.lowerBound, end = nutrition.upperBound
        let words = words(of: lines)
        let facts = Facts(items: lines[start..<end].compactMap { item($0) }, words: words)
        guard facts.hasNumbers || facts.hasOnlyServings else { return markdown }

        let chart = html(facts, words: words, nutrition: lines[start..<end].joined(separator: "\n"))
        let isLast = lines[end...].allSatisfy { isBlank($0) }
        lines.replaceSubrange(start..<end, with: isLast ? [] : [anchor])
        let ingredients = lines.firstIndex { section($0) == .ingredients }!
        lines.insert(contentsOf: [chart, ""], at: ingredients)
        return lines.joined(separator: "\n")
    }

    //* the last Nutrition heading with the items under it
    static func nutritionSection(in lines: [String]) -> Range<Int>? {
        guard let start = lines.lastIndex(where: { section($0) == .nutrition }) else { return nil }
        var end = start + 1
        while end < lines.count, isBlank(lines[end]) || item(lines[end]) != nil { end += 1 }
        while isBlank(lines[end - 1]) { end -= 1 }
        return start..<end
    }

    static func words(of lines: [String]) -> RecipePageWords {
        RecipePageWords.language(ofHeadings: lines.compactMap { heading($0) }).pageWords
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(\.isWhitespace)
    }

    private static func section(_ line: String) -> RecipeField? {
        heading(line).flatMap { RecipeFieldLabel.section(named: $0) }
    }

    private static func heading(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        return MarkdownToHTML.unescapeMarkdown(MarkdownToHTML.strippingInlineMarkers(trimmed))
            .trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    }

    private static func item(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let marker = trimmed.range(of: #"^(?:[-*]|\d+\.)\s+"#, options: .regularExpression) else { return nil }
        return MarkdownToHTML.unescapeMarkdown(MarkdownToHTML.strippingInlineMarkers(String(trimmed[marker.upperBound...])))
    }

    // MARK: - Numbers

    private struct Macro {
        let category: IngredientCategory
        let label: String
        let grams: Int?
        let energy: Int
        var share = 0.0
        var percent = 0
    }

    private struct Facts {
        var servings: Int?
        var calories: Int?
        var macros: [Macro] = []
        //* items the chart has no slice for, such as fiber
        var others: [String] = []

        var hasNumbers: Bool { calories != nil || macros.contains { $0.grams != nil } }
        var hasOnlyServings: Bool { servings != nil && !hasNumbers && others.isEmpty }

        init(items: [String], words: RecipePageWords) {
            var protein: Int?, carbs: Int?, fat: Int?
            for item in items {
                let parts = item.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                let number = parts.count == 2 ? Self.number(in: parts[1]) : nil
                switch (parts.first?.lowercased() ?? "", number) {
                case ("servings", let value?), ("serves", let value?), ("yield", let value?): servings = value
                case ("calories", let value?), ("calorie", let value?), ("kcal", let value?), ("energy", let value?): calories = value
                case ("protein", let value?): protein = value
                case ("carbs", let value?), ("carbohydrates", let value?), ("carb", let value?): carbs = value
                case ("fat", let value?), ("fats", let value?): fat = value
                default: if !item.isEmpty { others.append(item) }
                }
            }

            macros = [
                Macro(category: .protein, label: words.protein, grams: protein, energy: 4),
                Macro(category: .carbs, label: words.carbs, grams: carbs, energy: 4),
                Macro(category: .fats, label: words.fat, grams: fat, energy: 9)
            ]
            let total = macros.reduce(0.0) { $0 + Double($1.grams ?? 0) * Double($1.energy) }
            guard total > 0 else { return }
            for index in macros.indices {
                macros[index].share = Double(macros[index].grams ?? 0) * Double(macros[index].energy) / total * 100
                macros[index].percent = Int(macros[index].share)
            }
            // the points lost to rounding down go to the largest remainders, so the three add up to 100
            let missing = 100 - macros.reduce(0) { $0 + $1.percent }
            for index in macros.indices.sorted(by: {
                macros[$0].share - Double(macros[$0].percent) > macros[$1].share - Double(macros[$1].percent)
            }).prefix(missing) {
                macros[index].percent += 1
            }
        }

        private static func number(in text: String) -> Int? {
            guard let range = text.range(of: #"\d{1,3}(?:,\d{3})+|\d{1,6}(?:\.\d+)?"#, options: .regularExpression),
                  let value = Double(text[range].replacingOccurrences(of: ",", with: "")) else { return nil }
            return Int(value.rounded())
        }
    }

    // MARK: - Drawing

    private static func html(_ facts: Facts, words: RecipePageWords, nutrition: String) -> String {
        let hasShares = facts.macros.contains { $0.percent > 0 }
        var start = 0.0
        var slices = ""
        var rows = ""
        for macro in facts.macros {
            let name = macro.category.rawValue
            if macro.share > 0 {
                slices += "<circle class=\"macro-slice\" data-macro=\"\(name)\" cx=\"21\" cy=\"21\" r=\"17\" pathLength=\"100\""
                    + " stroke=\"\(macro.category.htmlAccentHex)\" style=\"--start: \(rounded(start)); --share: \(rounded(macro.share))\"/>"
                start += macro.share
            }
            if let grams = macro.grams {
                let share = hasShares ? ", \(macro.percent)%" : ""
                rows += "<div class=\"macro-row\" title=\"\(macro.label): \(grams) g\(share)\">"
                    + "<i style=\"background: \(macro.category.htmlAccentHex)\"></i><span>\(macro.label)</span>"
                    + "<b class=\"macro-value\" data-macro=\"\(name)\">\(grams) g</b>"
                    + (hasShares ? "<span class=\"macro-value\" data-macro=\"\(name)-share\">\(macro.percent)%</span>" : "") + "</div>"
            }
        }

        let calories = facts.calories.map {
            "<div class=\"macro-energy\"><b class=\"macro-value\" data-macro=\"calories\">\($0)</b><span>kcal</span></div>"
        } ?? ""
        let others = facts.others.map { "<div class=\"macro-note\">\(MarkdownToHTML.escapeHTML($0))</div>" }.joined()
        let source = MarkdownToHTML.escapeHTML(nutrition).replacingOccurrences(of: "\n", with: "&#10;")

        // the servings menu shows the count, so a section with nothing else is only kept for saving
        let isHidden = facts.hasOnlyServings ? " hidden" : ""
        let figure = "<figure class=\"macro-chart\"\(isHidden) data-nutrition=\"\(source)\" contenteditable=\"false\" aria-label=\"\(words.nutrition)\">"
        guard !facts.hasOnlyServings else { return figure + "</figure>" }

        return figure + "<div class=\"macro-ring\"><svg viewBox=\"0 0 42 42\" aria-hidden=\"true\">"
            + "<circle class=\"macro-track\" cx=\"21\" cy=\"21\" r=\"17\"/>\(slices)</svg>\(calories)</div>"
            + "<div class=\"macro-note macro-estimate\">\(words.estimated)</div>\(rows)<div class=\"macro-note\">\(words.perServing)</div>\(others)</figure>"
    }

    private static func rounded(_ value: Double) -> String {
        String((value * 1000).rounded() / 1000)
    }

    static let stylesheet = """
        @property --sweep { syntax: "<number>"; inherits: true; initial-value: 100; }
        @property --start { syntax: "<number>"; inherits: false; initial-value: 0; }
        @property --share { syntax: "<number>"; inherits: false; initial-value: 0; }
        #claudia-content { container: paper / inline-size; }
        .macro-chart {
            --chip-color: #636366;
            float: right;
            width: 8.6rem;
            max-width: 100%;
            margin: 12px 0 8px 14px;
            color: #1d1d1f;
            font-size: .82rem;
            line-height: 1.4;
            font-variant-numeric: tabular-nums;
            cursor: default;
            -webkit-user-select: none;
            user-select: none;
        }
        .macro-chart[hidden] { display: none; }
        .macro-ring { position: relative; width: 5.8rem; height: 5.8rem; margin: 0 auto 5px; }
        .macro-ring svg { display: block; width: 100%; height: 100%; transform: rotate(-90deg); }
        .macro-ring circle { fill: none; stroke-width: 5.5; }
        .macro-track { stroke: rgba(29, 29, 31, .08); }
        .macro-slice {
            stroke-dasharray: calc(max(0, min(var(--share) - .8, var(--sweep) - var(--start))) * 1px) 200px;
            stroke-dashoffset: calc(var(--start) * -1px);
        }
        .macro-energy {
            position: absolute;
            inset: 0;
            display: flex;
            flex-direction: column;
            align-items: center;
            justify-content: center;
            line-height: 1.15;
        }
        .macro-energy b { font-size: 1.2rem; }
        .macro-energy span, .macro-note { color: #636366; font-size: .72rem; }
        .macro-row { display: flex; align-items: center; gap: .35em; white-space: nowrap; }
        .macro-row i { flex: none; width: .6em; height: .6em; border-radius: 50%; }
        .macro-row span:not(.macro-value) { flex: 1; }
        .macro-row b { font-weight: 600; }
        .macro-row span.macro-value { min-width: 2.4em; color: #636366; text-align: right; }
        .macro-note { margin-top: 2px; text-align: center; }
        .macro-estimate { margin: 0 0 4px; }
        .macro-value { position: relative; }
        @container paper (max-width: 18rem) {
            .macro-chart { float: none; margin-inline: auto; }
        }
        .macro-chart.is-entering { animation: macro-enter .8s cubic-bezier(.3, .6, .2, 1) var(--chip-delay, 0s) backwards; }
        @keyframes macro-enter {
            from { --sweep: 0; opacity: 0; }
            25% { opacity: 1; }
        }
        .macro-chart.is-updating .macro-slice { animation: macro-move .5s cubic-bezier(.3, .6, .2, 1) var(--chip-delay, 0s) backwards; }
        @keyframes macro-move {
            from { --start: var(--from-start); --share: var(--from-share); }
        }
        .macro-value.is-updating { animation: rich-chip-reveal .3s ease-out var(--chip-delay, 0s) backwards; }
        .macro-value.is-updating::after {
            content: "";
            position: absolute;
            inset: .15em 0;
            border-radius: .3em;
            background: linear-gradient(100deg, #d9d9dc 35%, #efeff1 50%, #d9d9dc 65%) 100% 0 / 300% 100%;
            opacity: 0;
            animation: rich-chip-shimmer .3s ease-out var(--chip-delay, 0s) backwards;
        }
        @media (prefers-reduced-motion: reduce) {
            .macro-chart:is(.is-entering, .is-updating), .macro-chart .macro-slice,
            .macro-value.is-updating, .macro-value.is-updating::after { animation: none !important; }
        }
        """
}

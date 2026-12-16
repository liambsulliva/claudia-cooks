//
//  RecipeSection.swift
//  claudia-cooks
//

import Foundation

//* one of the optional sections a recipe ends with, which it holds as a line such as "Storage: Chill overnight"
struct RecipeSection: Equatable {
    //* empty for a section that is all text
    var heading: String
    var body: String

    private static let colon = ModelPattern(#"^([^:：]{0,60}?)\s*[:：](?!\d)\s*(.*)$"#)

    init(line: String) {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let groups = Self.colon.groups(in: text)
        heading = groups?[1] ?? ""
        body = groups?[2] ?? text
    }

    // MARK: - Finding one by its heading

    private static let fillers: Set<String> = ["the", "a", "an", "section", "note", "tip", "instruction", "and", "for", "of"]
    private static let spellings = ["storing": "storage", "store": "storage", "reheat": "reheating", "freeze": "freezing", "leftover": "leftovers"]

    private static func words(_ heading: String) -> [String] {
        let words = IngredientNameKey.words(heading).map { spellings[$0] ?? $0 }
        let kept = words.filter { !fillers.contains($0) }
        return kept.isEmpty ? words : kept
    }

    //* whether two headings name the same section, as "Storing" and "storage notes" do
    static func isSame(_ heading: String, _ other: String) -> Bool { words(heading) == words(other) }

    //* the place of the section with that heading, or of the only one whose heading holds all of it, as "Serving ideas" does for "Serving"
    static func place(of heading: String, in lines: [String], isExact: Bool = false) -> Int? {
        let wanted = words(heading)
        guard !wanted.isEmpty else { return nil }
        let headings = lines.map { words(RecipeSection(line: $0).heading) }
        if let place = headings.firstIndex(of: wanted) { return place }
        guard !isExact else { return nil }
        let near = headings.indices.filter { place in
            let held = Set(headings[place])
            return !held.isEmpty && (held.isSubset(of: wanted) || held.isSuperset(of: wanted))
        }
        return near.count == 1 ? near[0] : nil
    }

    //* the old section each new one stands for, where each old one counts once
    static func pairs(from old: [String], to new: [String]) -> [Int: Int] {
        var pairs: [Int: Int] = [:]
        func match(_ place: (String, [(offset: Int, element: String)]) -> Int?) {
            for (index, line) in new.enumerated() where pairs[index] == nil {
                let left = old.enumerated().filter { !pairs.values.contains($0.offset) }.map { (offset: $0.offset, element: $0.element) }
                if let found = place(line, left) { pairs[index] = left[found].offset }
            }
        }
        match { line, left in left.firstIndex { $0.element == line } }
        match { line, left in Self.place(of: RecipeSection(line: line).heading, in: left.map(\.element), isExact: true) }
        match { line, left in Self.place(of: RecipeSection(line: line).heading, in: left.map(\.element)) }
        return pairs
    }

    // MARK: - Reading one a model wrote

    private static let wordyHeading = ModelPattern(#"^([^:：]{2,40}?)\s*(?:->|→|=>|\s[-–—]\s)\s*(.+)$"#)

    //* the line for a section, with a heading the model gave apart from its text, or nil when it holds no text to show
    static func line(from raw: String, heading: String? = nil) -> String? {
        var text = ModelText.withoutQuotes(ModelText.withoutEmphasis(raw.trimmingCharacters(in: .whitespacesAndNewlines)))
        var section = RecipeSection(line: text)
        if section.heading.isEmpty, let groups = wordyHeading.groups(in: text), let name = groups[1], let body = groups[2],
           RecipeLineReader.namesExtra(name) {
            text = "\(name): \(body)"
            section = RecipeSection(line: text)
        }
        if let heading = heading.map(ModelText.withoutEmphasis), !heading.isEmpty, !isSame(section.heading, heading) {
            section = RecipeSection(line: "\(heading): \(text)")
            text = "\(heading): \(text)"
        }
        guard RecipeNutritionReader.misplaced(in: text) == nil else { return nil }
        let isBare = section.body.isEmpty || section.heading.isEmpty && RecipeLineReader.namesExtra(text) && text.split(separator: " ").count < 4
        return isBare ? nil : RecipeFigure.generated([text]).first
    }
}

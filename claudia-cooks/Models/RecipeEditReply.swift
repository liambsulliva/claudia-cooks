//
//  RecipeEditReply.swift
//  claudia-cooks
//

import Foundation

//* what an edit prompt shows of the recipe, and which part of it each line of the reply belongs to
enum RecipeEditReply {
    //* the recipe with each line under the name an edit calls it by, as in "I2: 2 tbsp | olive oil", so the model has nothing to count
    static func labelled(_ recipe: GeneratedRecipe) -> String {
        let lines = RecipeLineFormatParser.formatRecipe(recipe).components(separatedBy: "\n")
        return zip(lines, sections(of: lines)).compactMap { line, place in
            guard let groups = row.groups(in: line), let number = groups[1], let text = groups[2] else {
                return line == "\(place.section):" ? nil : line
            }
            return "\(place.section)\(number): \(text)"
        }.joined(separator: "\n")
    }

    private static let row = ModelPattern(#"^(\d+)\. (.*)$"#)
    private static let label = ModelPattern(#"^\s*(?:X\s*:\s*)?([TSIPKNX])\s*:"#)
    private static let editLine = ModelPattern(#"^\s*(?:set|replace|add|remove)\s+([TSIPKNX])\s*\d*\b"#)

    //* whether the reply writes a list of the recipe out again, where edit lines were asked for
    static func isRewrite(_ text: String) -> Bool {
        sections(of: text.components(separatedBy: "\n")).contains { $0.isLabel && ["I", "P"].contains($0.section) }
    }

    //* a reply cut off at the token cap, without the part it was in the middle of, so no list ends up half changed
    static func finishedPart(of text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let sections = sections(of: lines)
        guard let last = sections.last else { return "" }
        return zip(lines, sections).dropLast().filter { $0.1.section != last.section }.map(\.0).joined(separator: "\n")
    }

    private static func sections(of lines: [String]) -> [(section: String, isLabel: Bool)] {
        var open = ""
        return lines.map { line in
            let edited = editLine.groups(in: line)?[1]
            let labelled = edited == nil ? label.groups(in: line)?[1] : nil
            open = (edited ?? labelled)?.uppercased() ?? open
            return (open, labelled != nil)
        }
    }
}

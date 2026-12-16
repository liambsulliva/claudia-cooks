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
        return zip(lines, sections(of: lines)).compactMap { line, section in
            guard let groups = row.groups(in: line), let number = groups[1], let text = groups[2] else {
                return line == "\(section):" ? nil : line
            }
            return "\(section)\(number): \(text)"
        }.joined(separator: "\n")
    }

    private static let row = ModelPattern(#"^(\d+)\. (.*)$"#)
    private static let label = ModelPattern(#"^\s*(?:X\s*:\s*)?([TSIPKNX])\s*\d*\s*:"#)
    private static let editLine = ModelPattern(#"^\s*(?:set|replace|add|remove)\s+([TSIPKNX])\s*\d*\b"#)

    //* a reply cut off at the token cap, without the part it was in the middle of, so no list ends up half changed
    static func finishedPart(of text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let sections = sections(of: lines)
        return zip(lines, sections).filter { $0.1 != sections.last }.map(\.0).joined(separator: "\n")
    }

    //* the letter of the part each line belongs to, which the rows under "I:" take from it
    private static func sections(of lines: [String]) -> [String] {
        var open = ""
        return lines.map { line in
            open = (editLine.groups(in: line)?[1] ?? label.groups(in: line)?[1])?.uppercased() ?? open
            return open
        }
    }
}

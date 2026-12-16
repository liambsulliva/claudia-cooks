import Foundation

enum RecipeFigure {
    static func guidance(for framework: RecipeFramework, example: String = "Storage: Chill overnight") -> String {
        """
        Add optional sections only when useful for this dish or request. Give each a specific heading.
        Use one line per section, like "\(example)". Use plain text, with no tables.
        """
    }

    //* the optional sections a model wrote, without a timing section or any table
    static func generated(_ extras: [String]) -> [String] {
        extras.compactMap { written in
            var line = written
            if let colon = line.firstIndex(of: "："), !line[..<colon].contains(":") { line.replaceSubrange(colon...colon, with: ": ") }
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return line }
            // a table has the same number of cells in every row, where "red wine | white wine" is only a choice
            let rows = parts[1].split(separator: ";").map { $0.split(separator: "|", omittingEmptySubsequences: false).count }
            let isTable = rows.count > 1 && rows[0] > 1 && rows.allSatisfy { $0 == rows[0] }
            return isTable || parts[0].localizedCaseInsensitiveContains("timing") ? nil : line
        }
    }

    private static let prefix = "<figure data-recipe=\""

    static func source(_ line: String) -> String? {
        guard line.hasPrefix(prefix),
              let end = line.dropFirst(prefix.count).firstIndex(of: "\""),
              let data = Data(base64Encoded: String(line[line.index(line.startIndex, offsetBy: prefix.count)..<end])) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    //* whether a line of a saved page is a section headed N, which holds the model's serving count and no text of the recipe
    static func isStrayNutrition(_ line: String) -> Bool {
        guard line.hasPrefix(prefix), let section = source(line).map(RecipeSection.init(line:)), section.heading == "N" else { return false }
        return RecipeNutritionReader.read(section.body, countsBareNumber: false) != nil
    }

    static func html(_ source: String) -> String {
        let line = MarkdownToHTML.singleLine(source)
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.contains(where: { !$0.isEmpty }) else { return "" }

        // a section with no heading is all text
        let heading = parts.count == 2 ? parts[0] : ""
        let body = parts[parts.count - 1]
        let rows = body.components(separatedBy: ";").map { $0.components(separatedBy: "|") }
        let content: String
        if let header = rows.first, header.count > 1, rows.count > 1,
           rows.allSatisfy({ $0.count == header.count }) {
            let table = rows.enumerated().map { index, row in
                let tag = index == 0 ? "th" : "td"
                let cells = row.map { "<\(tag)>\(MarkdownToHTML.escapeHTML($0))</\(tag)>" }.joined()
                return "<tr>\(cells)</tr>"
            }.joined()
            content = "<table><tbody>\(table)</tbody></table>"
        } else {
            content = body.isEmpty ? "" : "<p>\(MarkdownToHTML.escapeHTML(body))</p>"
        }

        let encoded = Data(line.utf8).base64EncodedString()
        let title = heading.isEmpty ? "" : "<h2>\(MarkdownToHTML.escapeHTML(heading))</h2>"
        return "\(prefix)\(encoded)\" contenteditable=\"false\">\(title)\(content)</figure>"
    }
}

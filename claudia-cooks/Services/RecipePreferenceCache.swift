//
//  RecipePreferenceCache.swift
//  claudia-cooks
//

import Foundation

struct RecipePreferenceCache {
    static let fileName = "cache.md"
    static let maxCharacterCount = 5000

    private let libraryURL: URL
    private let fileManager: FileManager

    init(libraryURL: URL, fileManager: FileManager = .default) {
        self.libraryURL = libraryURL
        self.fileManager = fileManager
    }

    static func defaultLibraryURL(fileManager: FileManager = .default) -> URL {
        let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupportURL.appendingPathComponent("RecipeLibrary", isDirectory: true)
    }

    static func promptContext(fileManager: FileManager = .default) -> String? {
        let cacheURL = defaultLibraryURL(fileManager: fileManager)
            .appendingPathComponent(fileName, isDirectory: false)

        guard let contents = try? String(contentsOf: cacheURL, encoding: .utf8) else {
            return nil
        }

        let trimmed = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func recordRemovedMarkdown(
        previousMarkdown: String,
        updatedMarkdown: String,
        recipeTitle: String?
    ) {
        let diff = Self.lineDiff(previousMarkdown: previousMarkdown, updatedMarkdown: updatedMarkdown)
        guard !diff.removed.isEmpty else {
            return
        }

        do {
            try fileManager.createDirectory(at: libraryURL, withIntermediateDirectories: true)

            let existing = (try? String(contentsOf: cacheURL, encoding: .utf8)) ?? ""
            let entry = Self.cacheEntry(
                removedLines: diff.removed,
                addedLines: diff.added,
                recipeTitle: recipeTitle
            )
            
            let updatedCache = Self.cacheDocument(byAppending: entry, to: existing)
            try updatedCache.write(to: cacheURL, atomically: true, encoding: .utf8)

            if updatedCache.count > Self.maxCharacterCount {
                Task {
                    await summarizeIfNeeded()
                }
            }
        } catch {
            // Preference learning should never block recipe editing or saving.'
            // Return no-op here
        }
    }

    func summarizeIfNeeded() async {
        do {
            let current = try String(contentsOf: cacheURL, encoding: .utf8)
            guard current.count > Self.maxCharacterCount else {
                return
            }

            let summary = try await MLXClient().summarizeRecipePreferenceCache(current)

            let latest = try String(contentsOf: cacheURL, encoding: .utf8)
            guard latest == current else {
                return
            }

            let summarized = Self.summarizedCacheDocument(summary)
            try summarized.write(to: cacheURL, atomically: true, encoding: .utf8)
        } catch {
            // If the local model is unavailable or breaks, keep the raw cache to re-try
        }
    }

    private var cacheURL: URL {
        libraryURL.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    private static func lineDiff(
        previousMarkdown: String,
        updatedMarkdown: String
    ) -> (removed: [String], added: [String]) {
        let previousLines = meaningfulLines(previousMarkdown)
        let updatedLines = meaningfulLines(updatedMarkdown)
        guard !previousLines.isEmpty else {
            return ([], [])
        }

        let table = longestCommonSubsequenceTable(previousLines, updatedLines)
        var removed: [String] = []
        var added: [String] = []
        var oldIndex = 0
        var newIndex = 0

        while oldIndex < previousLines.count || newIndex < updatedLines.count {
            if oldIndex < previousLines.count,
               newIndex < updatedLines.count,
               previousLines[oldIndex] == updatedLines[newIndex] {
                oldIndex += 1
                newIndex += 1
            } else if newIndex < updatedLines.count,
                      (oldIndex == previousLines.count
                        || table[oldIndex][newIndex + 1] >= table[oldIndex + 1][newIndex]) {
                added.append(updatedLines[newIndex])
                newIndex += 1
            } else if oldIndex < previousLines.count {
                removed.append(previousLines[oldIndex])
                oldIndex += 1
            }
        }

        return (deduplicated(removed), deduplicated(added))
    }

    private static func longestCommonSubsequenceTable(_ oldLines: [String], _ newLines: [String]) -> [[Int]] {
        var table = Array(
            repeating: Array(repeating: 0, count: newLines.count + 1),
            count: oldLines.count + 1
        )

        guard !oldLines.isEmpty, !newLines.isEmpty else {
            return table
        }

        for oldIndex in stride(from: oldLines.count - 1, through: 0, by: -1) {
            for newIndex in stride(from: newLines.count - 1, through: 0, by: -1) {
                if oldLines[oldIndex] == newLines[newIndex] {
                    table[oldIndex][newIndex] = table[oldIndex + 1][newIndex + 1] + 1
                } else {
                    table[oldIndex][newIndex] = max(
                        table[oldIndex + 1][newIndex],
                        table[oldIndex][newIndex + 1]
                    )
                }
            }
        }

        return table
    }

    private static func meaningfulLines(_ markdown: String) -> [String] {
        markdown
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func deduplicated(_ lines: [String]) -> [String] {
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }

    private static func cacheEntry(
        removedLines: [String],
        addedLines: [String],
        recipeTitle: String?
    ) -> String {
        let formatter = ISO8601DateFormatter()
        let timestamp = formatter.string(from: Date())
        let title = recipeTitle
            .map { " - \($0.trimmingCharacters(in: .whitespacesAndNewlines))" }
            ?? ""
        let removed = markdownList(removedLines)
        let added = addedLines.isEmpty
            ? ""
            : "\n\nAdded nearby or as replacements:\n\(markdownList(addedLines))"

        return """
        ### \(timestamp)\(title)

        Removed:
        \(removed)\(added)
        """
    }

    private static func markdownList(_ lines: [String]) -> String {
        lines
            .map { "- `\($0.replacingOccurrences(of: "`", with: "'"))`" }
            .joined(separator: "\n")
    }

    private static func cacheDocument(byAppending entry: String, to existing: String) -> String {
        let trimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return """
            # Recipe Preference Cache

            This file is maintained by Claudia Cooks from recipe markdown edits. Removed lines show what the user deleted; added lines provide nearby replacement context for future preference inference.

            ## Recent Removed Recipe Edits

            \(entry)
            """
        }

        if trimmed.contains("## Recent Removed Recipe Edits") {
            return "\(trimmed)\n\n\(entry)"
        }

        return """
        \(trimmed)

        ## Recent Removed Recipe Edits

        \(entry)
        """
    }

    private static func summarizedCacheDocument(_ summary: String) -> String {
        let normalizedSummary = normalizedSummaryBody(summary)
        return """
        # Recipe Preference Cache

        This file is maintained by Claudia Cooks from recipe markdown edits. It is summarized when the raw edit history grows large.

        ## User Preferences

        \(normalizedSummary)
        """
    }

    private static func normalizedSummaryBody(_ summary: String) -> String {
        var trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("```") {
            trimmed = trimmed
                .replacingOccurrences(of: "```markdown", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if trimmed.hasPrefix("## User Preferences") {
            trimmed = String(trimmed.dropFirst("## User Preferences".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return trimmed.isEmpty ? "- No stable preferences inferred yet." : trimmed
    }
}

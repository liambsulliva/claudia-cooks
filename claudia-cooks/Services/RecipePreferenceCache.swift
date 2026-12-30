//
//  RecipePreferenceCache.swift
//  claudia-cooks
//

import Foundation

@MainActor
final class RecipePreferenceCache {
    nonisolated static let fileName = "cache.md"
    nonisolated static let maxRawCharacterCount = 5000
    nonisolated static let maxPromptBullets = 4
    nonisolated static let maxPromptCharacterCount = 480

    private let libraryURL: URL
    private let fileManager: FileManager
    private var pendingRecordTasks: [UUID: Task<Void, Never>] = [:]
    private var baselineMarkdownByRecipe: [UUID: String] = [:]

    init(libraryURL: URL, fileManager: FileManager = .default) {
        self.libraryURL = libraryURL
        self.fileManager = fileManager
    }

    nonisolated static func defaultLibraryURL(fileManager: FileManager = .default) -> URL {
        #if os(iOS)
        // the Files app shows this folder
        (fileManager.urls(for: .documentDirectory, in: .userDomainMask).first ?? fileManager.temporaryDirectory)
            .appendingPathComponent("Recipes", isDirectory: true)
        #else
        privateURL(fileManager: fileManager)
        #endif
    }

    //* the folder for notes and caches, which on the Mac is the library itself
    nonisolated static func privateURL(fileManager: FileManager = .default) -> URL {
        let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupportURL.appendingPathComponent("RecipeLibrary", isDirectory: true)
    }

    //* returns only summarized user-preference bullets capped for prompt budget safety
    nonisolated static func promptContext(fileManager: FileManager = .default) -> String? {
        let cacheURL = privateURL(fileManager: fileManager)
            .appendingPathComponent(fileName, isDirectory: false)

        guard let contents = try? String(contentsOf: cacheURL, encoding: .utf8) else {
            return nil
        }

        return extractPromptBullets(from: contents)
    }

    nonisolated static func cachedPreferenceBullets(fileManager: FileManager = .default) -> [String] {
        guard let context = promptContext(fileManager: fileManager) else {
            return []
        }

        return context
            .split(whereSeparator: \.isNewline)
            .map { line -> String in
                let trimmed = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.hasPrefix("- ") ? String(trimmed.dropFirst(2)) : trimmed
            }
            .filter { !$0.isEmpty }
    }

    struct ListedBullet: Identifiable {
        let id: String
        let index: Int
        let text: String
    }

    //* two notes can say the same, so the second one's id says it is the second
    nonisolated static func listed(_ bullets: [String]) -> [ListedBullet] {
        var counts: [String: Int] = [:]
        return bullets.enumerated().map { index, text in
            counts[text, default: 0] += 1
            return ListedBullet(id: "\(counts[text, default: 1]) \(text)", index: index, text: text)
        }
    }

    nonisolated static func removePreferenceBullet(at index: Int, fileManager: FileManager = .default) throws {
        var bullets = cachedPreferenceBullets(fileManager: fileManager)
        guard bullets.indices.contains(index) else {
            return
        }

        bullets.remove(at: index)
        let cacheURL = privateURL(fileManager: fileManager)
            .appendingPathComponent(fileName, isDirectory: false)

        if bullets.isEmpty {
            if fileManager.fileExists(atPath: cacheURL.path) {
                try fileManager.removeItem(at: cacheURL)
            }
            return
        }

        let summaryBody = bullets.map { "- \($0)" }.joined(separator: "\n")
        let document = summarizedCacheDocument(summaryBody)
        try document.write(to: cacheURL, atomically: true, encoding: .utf8)
    }

    nonisolated static func clearPreferences(fileManager: FileManager = .default) throws {
        let cacheURL = privateURL(fileManager: fileManager)
            .appendingPathComponent(fileName, isDirectory: false)
        if fileManager.fileExists(atPath: cacheURL.path) {
            try fileManager.removeItem(at: cacheURL)
        }
    }

    //* debounces markdown edit diffs per recipe so mid-word typing pauses are not logged
    func scheduleRecordRemovedMarkdown(
        recipeID: UUID,
        previousMarkdown: String,
        updatedMarkdown: String,
        recipeTitle: String?,
        debounce: Duration = .seconds(2.5)
    ) {
        if baselineMarkdownByRecipe[recipeID] == nil {
            baselineMarkdownByRecipe[recipeID] = previousMarkdown
        }

        pendingRecordTasks[recipeID]?.cancel()
        pendingRecordTasks[recipeID] = Task { [weak self] in
            do {
                try await Task.sleep(for: debounce)
            } catch {
                return
            }

            guard let self else {
                return
            }

            let baseline = self.baselineMarkdownByRecipe.removeValue(forKey: recipeID) ?? previousMarkdown
            self.pendingRecordTasks.removeValue(forKey: recipeID)
            self.recordRemovedMarkdown(
                previousMarkdown: baseline,
                updatedMarkdown: updatedMarkdown,
                recipeTitle: recipeTitle
            )
        }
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

            if updatedCache.count > Self.maxRawCharacterCount {
                Task {
                    await summarizeIfNeeded()
                }
            }
        } catch {
            // preference learning never blocks recipe edits or saves
        }
    }

    func summarizeIfNeeded() async {
        //! avoid background summarization while active inference owns the KV prefix
        guard await !InferenceActivityTracker.shared.isBusy else {
            return
        }

        do {
            let current = try String(contentsOf: cacheURL, encoding: .utf8)
            guard current.count > Self.maxRawCharacterCount else {
                return
            }

            let summary = try await RecipeGenerationService.summarizePreferenceCache(current)

            let latest = try String(contentsOf: cacheURL, encoding: .utf8)
            guard latest == current else {
                return
            }

            let summarized = Self.summarizedCacheDocument(summary)
            try summarized.write(to: cacheURL, atomically: true, encoding: .utf8)
        } catch {
            // keep raw cache so summarization can retry later
        }
    }

    private var cacheURL: URL {
        libraryURL.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    nonisolated static func extractPromptBullets(from cacheDocument: String) -> String? {
        guard let range = cacheDocument.range(of: "## User Preferences") else {
            return nil
        }

        let afterHeading = cacheDocument[range.upperBound...]
        let sectionBody: Substring
        if let nextHeading = afterHeading.range(of: "\n## ") {
            sectionBody = afterHeading[..<nextHeading.lowerBound]
        } else {
            sectionBody = afterHeading
        }

        let bullets = sectionBody
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("- ") }
            .filter { !$0.lowercased().contains("no stable preferences inferred") }
            .prefix(maxPromptBullets)

        guard !bullets.isEmpty else {
            return nil
        }

        var selected: [String] = []
        var totalChars = 0
        for bullet in bullets {
            let nextChars = totalChars + bullet.count + (selected.isEmpty ? 0 : 1)
            if nextChars > maxPromptCharacterCount, !selected.isEmpty {
                break
            }
            selected.append(bullet)
            totalChars = nextChars
        }

        return selected.isEmpty ? nil : selected.joined(separator: "\n")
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

            This file is maintained by Claudia Cooks from recipe markdown edits.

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

    private nonisolated static func summarizedCacheDocument(_ summary: String) -> String {
        let normalizedSummary = normalizedSummaryBody(summary)
        return """
        # Recipe Preference Cache

        This file is maintained by Claudia Cooks from recipe markdown edits.

        ## User Preferences

        \(normalizedSummary)
        """
    }

    private nonisolated static func normalizedSummaryBody(_ summary: String) -> String {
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

        let capped = trimmed
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("- ") }
            .prefix(maxPromptBullets)
            .joined(separator: "\n")

        return capped.isEmpty ? "- No stable preferences inferred yet." : capped
    }
}

//
//  RecipeLibraryStore.swift
//  claudia-cooks
//

import Foundation
import Observation

//* pure ordering and drop-target calculations shared by the sidebar list and recipe library store
enum SidebarRecipeReorder {
    enum Edge: Equatable, Sendable {
        case before
        case after
    }

    struct DropPlacement: Equatable, Sendable {
        let recipeID: UUID
        let edge: Edge
    }

    //* picks the top or bottom half of a row from the pointer's local y coordinate
    static func edge(forLocationY y: CGFloat, rowHeight: CGFloat) -> Edge {
        guard rowHeight > 0 else {
            return .before
        }
        return y < rowHeight / 2 ? .before : .after
    }

    //* maps a dragged row and a hovered edge to the target id expected by moveRecipe, or nil for a no-op
    static func targetRecipeID(
        moving draggedID: UUID,
        toHovered hoveredID: UUID,
        edge: Edge,
        in ids: [UUID],
        isFiltering: Bool = false
    ) -> UUID? {
        guard !isFiltering,
              draggedID != hoveredID,
              let from = ids.firstIndex(of: draggedID),
              let hoveredIndex = ids.firstIndex(of: hoveredID) else {
            return nil
        }

        let gap = edge == .before ? hoveredIndex : hoveredIndex + 1
        if gap == from || gap == from + 1 {
            return nil
        }

        let targetIndex = gap < from ? gap : gap - 1
        return ids.indices.contains(targetIndex) ? ids[targetIndex] : nil
    }

    //* returns the insertion indicator only when dropping at that edge would change the order
    static func dropPlacement(
        moving draggedID: UUID,
        toHovered hoveredID: UUID,
        edge: Edge,
        in ids: [UUID],
        isFiltering: Bool = false
    ) -> DropPlacement? {
        guard targetRecipeID(
            moving: draggedID,
            toHovered: hoveredID,
            edge: edge,
            in: ids,
            isFiltering: isFiltering
        ) != nil else {
            return nil
        }

        return DropPlacement(recipeID: hoveredID, edge: edge)
    }

    //* target id for Move Up (-1) and Move Down (+1) in the visible list
    static func stepTarget(for id: UUID, offset: Int, in ids: [UUID]) -> UUID? {
        guard offset != 0, let current = ids.firstIndex(of: id) else {
            return nil
        }
        let targetIndex = current + offset
        return ids.indices.contains(targetIndex) ? ids[targetIndex] : nil
    }

    //* removes the moved item and inserts it at the target's index, keeping unknown or self moves unchanged
    static func moved<Item: Identifiable>(_ items: [Item], id: Item.ID, to target: Item.ID) -> [Item] {
        guard id != target,
              let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == target }) else {
            return items
        }

        var copy = items
        let item = copy.remove(at: from)
        copy.insert(item, at: to)
        return copy
    }

    //* puts newly added recipes first by creation date, then preserves the saved manual order
    static func ordered(_ items: [SavedRecipe], savedOrder: [String]) -> [SavedRecipe] {
        var ranks: [String: Int] = [:]
        for (index, id) in savedOrder.enumerated() where ranks[id] == nil {
            ranks[id] = index
        }
        return items.sorted {
            let lhs = ranks[$0.id.uuidString] ?? -1
            let rhs = ranks[$1.id.uuidString] ?? -1
            return lhs == rhs ? $0.createdAt > $1.createdAt : lhs < rhs
        }
    }
}

//* the rules for renaming a recipe from its sidebar row
enum SidebarRecipeRename {
    //* a finishing generation or an accepted review writes its own title, so a busy recipe can't be renamed
    static func isAllowed(for id: UUID, in selection: SidebarRecipeSelection, isBusy: Bool) -> Bool {
        !isBusy && !(selection.hasMultiple && selection.contains(id))
    }

    //* the title to save on one line, or nil when the typed text is empty or unchanged
    static func newTitle(from typed: String, replacing title: String) -> String? {
        let cleaned = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return cleaned.isEmpty || cleaned == title ? nil : cleaned
    }

    //* swaps the heading the title is read from, and adds one to text that has none
    static func markdown(_ markdown: String, titled title: String, framework: RecipeFramework) -> String {
        var lines = markdown.components(separatedBy: "\n")
        let headings = lines.indices.filter { isTitleHeading(lines[$0]) }
        guard let index = headings.first else {
            let label = lines.firstIndex { $0.localizedCaseInsensitiveContains("framework-label") }
            lines.insert(contentsOf: label == nil ? [heading(title), ""] : ["", heading(title)], at: label.map { $0 + 1 } ?? 0)
            return lines.joined(separator: "\n")
        }

        if let text = htmlHeadingText(in: lines[index]) {
            lines[index].replaceSubrange(text, with: MarkdownToHTML.escapeHTML(title))
        } else {
            lines[index] = heading(title)
        }
        return lines.joined(separator: "\n")
    }

    private static func heading(_ title: String) -> String {
        // a title like <hot> reads as a tag in a plain heading
        title.contains("<") ? "<h1>\(MarkdownToHTML.escapeHTML(title))</h1>" : "# \(MarkdownToHTML.escapeMarkdown(title))"
    }

    private static func isTitleHeading(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return RecipeFigure.source(trimmed) == nil && (trimmed.hasPrefix("# ") || htmlHeadingText(in: trimmed) != nil)
    }

    private static func htmlHeadingText(in line: String) -> Range<String.Index>? {
        guard let open = line.range(of: #"<h1\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]),
              let close = line.range(of: "</h1>", options: .caseInsensitive, range: open.upperBound..<line.endIndex) else {
            return nil
        }
        return open.upperBound..<close.lowerBound
    }
}

@MainActor
@Observable
final class RecipeLibraryStore {
    private struct PendingMarkdownSave {
        let recipeID: UUID
        let markdown: String
        let ingredientEntries: [GeneratedIngredient]?
        let original: RecipeOriginal?
    }

    static let blankPageTitle = "Blank Page"

    private(set) var recipes: [SavedRecipe] = []
    //* goes up for a recipe each time another app changes its body on disk
    private(set) var externalEditRevisions: [UUID: Int] = [:]
    var errorMessage: String?

    @ObservationIgnored private let fileManager: FileManager
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let libraryURL: URL
    @ObservationIgnored private let manifestURL: URL
    @ObservationIgnored private let preferenceCache: RecipePreferenceCache
    @ObservationIgnored private var markdownCache: [UUID: String] = [:]
    //* each file's text as this store last read or wrote it, so anything else on disk came from another app
    @ObservationIgnored private var knownDocuments: [String: String] = [:]
    @ObservationIgnored private var pendingMarkdownSave: PendingMarkdownSave?
    @ObservationIgnored private var markdownSaveTask: Task<Void, Never>?
    @ObservationIgnored private var pendingDraft: (recipeID: UUID, selections: RecipeSelections)?
    @ObservationIgnored private var draftSaveTask: Task<Void, Never>?
    @ObservationIgnored private var directoryWatcher: RecipeLibraryDirectoryWatcher?
    @ObservationIgnored private var syncDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncingFromDisk = false

    init(
        fileManager: FileManager = .default,
        libraryURL: URL? = nil,
        userDefaults: UserDefaults = .standard,
        watchDirectory: Bool = true
    ) {
        self.fileManager = fileManager
        self.userDefaults = userDefaults
        self.libraryURL = libraryURL ?? RecipePreferenceCache.defaultLibraryURL(fileManager: fileManager)
        self.manifestURL = self.libraryURL.appendingPathComponent("manifest.json")
        #if os(iOS)
        self.preferenceCache = RecipePreferenceCache(libraryURL: RecipePreferenceCache.privateURL(fileManager: fileManager), fileManager: fileManager)
        #else
        self.preferenceCache = RecipePreferenceCache(libraryURL: self.libraryURL, fileManager: fileManager)
        #endif

        load()
        if watchDirectory {
            startWatchingLibraryDirectory()
        }
    }

    deinit {
        syncDebounceTask?.cancel()
        directoryWatcher = nil
    }

    var libraryFolderURL: URL {
        libraryURL
    }

    func recipe(for sessionID: UUID) -> SavedRecipe? {
        recipes.first { $0.id == sessionID }
    }

    private let orderKey = "recipeLibraryOrder"

    func moveRecipe(_ id: UUID, to target: UUID) {
        let reordered = SidebarRecipeReorder.moved(recipes, id: id, to: target)
        guard reordered.map(\.id) != recipes.map(\.id) else {
            return
        }
        recipes = reordered
        userDefaults.set(recipes.map { $0.id.uuidString }, forKey: orderKey)
    }

    private func ordered(_ items: [SavedRecipe]) -> [SavedRecipe] {
        let ids = userDefaults.stringArray(forKey: orderKey) ?? []
        return SidebarRecipeReorder.ordered(items, savedOrder: ids)
    }

    func ensureBlankSession(
        sessionID: UUID,
        framework: RecipeFramework,
        selections: RecipeSelections = RecipeSelections(),
        title: String = RecipeLibraryStore.blankPageTitle,
        source: RecipeSource? = nil
    ) {
        guard !recipes.contains(where: { $0.id == sessionID }) else {
            return
        }

        let now = Date()
        let recipe = SavedRecipe(
            id: sessionID,
            title: title,
            framework: framework,
            createdAt: now,
            updatedAt: now,
            fileName: "",
            isBlank: true,
            selections: selections.stored,
            source: source
        )

        do {
            try ensureLibraryDirectory()
            let fileName = try writeRecipeDocument(recipe, body: "")
            var persistedRecipe = recipe
            persistedRecipe.fileName = fileName
            recipes.insert(persistedRecipe, at: 0)
            markdownCache[sessionID] = ""
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not save this file."
        }
    }

    //* saves typed text once typing pauses, always to the recipe it was typed in
    func scheduleMarkdownSave(
        _ markdown: String,
        for recipeID: UUID,
        ingredientEntries: [GeneratedIngredient]? = nil,
        original: RecipeOriginal? = nil,
        delay: Duration = .milliseconds(350)
    ) {
        if pendingMarkdownSave?.recipeID != recipeID {
            flushPendingMarkdownSave()
        }

        markdownSaveTask?.cancel()
        pendingMarkdownSave = PendingMarkdownSave(
            recipeID: recipeID,
            markdown: markdown,
            ingredientEntries: ingredientEntries,
            original: original
        )
        markdownSaveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }

            self?.flushPendingMarkdownSave()
        }
    }

    //* saves a request while it's typed, so it comes back after a relaunch
    func scheduleDraftSave(_ selections: RecipeSelections, for recipeID: UUID) {
        if pendingDraft?.recipeID != recipeID { flushPendingDraft() }
        draftSaveTask?.cancel()
        pendingDraft = (recipeID, selections)
        draftSaveTask = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            self?.flushPendingDraft()
        }
    }

    private func flushPendingDraft() {
        guard let pending = pendingDraft else { return }
        dropPendingDraft(for: pending.recipeID)
        updateSelections(pending.selections, for: pending.recipeID)
    }

    private func dropPendingDraft(for recipeID: UUID) {
        guard pendingDraft?.recipeID == recipeID else { return }
        draftSaveTask?.cancel()
        pendingDraft = nil
    }

    func flushPendingMarkdownSave() {
        flushPendingDraft()
        guard let pending = pendingMarkdownSave else {
            return
        }

        markdownSaveTask?.cancel()
        pendingMarkdownSave = nil
        updateRecipeMarkdown(
            pending.markdown,
            for: pending.recipeID,
            ingredientEntries: pending.ingredientEntries,
            original: pending.original
        )
    }

    private func dropPendingMarkdownSave(for recipeID: UUID) {
        guard pendingMarkdownSave?.recipeID == recipeID else {
            return
        }

        markdownSaveTask?.cancel()
        pendingMarkdownSave = nil
    }

    func updateRecipeMarkdown(
        _ markdown: String,
        for recipeID: UUID,
        ingredientEntries: [GeneratedIngredient]? = nil,
        original: RecipeOriginal? = nil
    ) {
        guard recipe(for: recipeID) != nil else {
            return
        }

        do {
            try ensureLibraryDirectory()
            let body = RecipeMarkdownFrontmatter.renderableBody(markdown)
            try keepExternalEdit(of: recipeID, besides: body)
            guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else {
                return
            }
            let previousBody = (try? recipeBody(for: recipes[index])) ?? ""
            syncTitleFromMarkdown(body, at: index)

            recipes[index].isBlank = false
            recipes[index].updatedAt = Date()
            recipes[index].original = original

            if let ingredientEntries {
                let sanitized = GeneratedIngredient.sanitized(ingredientEntries)
                if !sanitized.isEmpty {
                    recipes[index].ingredientEntries = sanitized
                }
            }

            let fileName = try writeRecipeDocument(recipes[index], body: body)
            recipes[index].fileName = fileName
            markdownCache[recipeID] = body
            preferenceCache.scheduleRecordRemovedMarkdown(
                recipeID: recipeID,
                previousMarkdown: previousBody,
                updatedMarkdown: body,
                recipeTitle: recipes[index].title
            )
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not save this recipe."
        }
    }

    //* turns the notes on past edits into preferences, if they were left for a charger
    func summarizePreferences() async {
        await preferenceCache.summarizeIfNeeded()
    }

    //* saves a page that only gained nutrition, which leaves the date of the recipe's last change alone
    func addNutrition(page: String, for recipeID: UUID) -> Bool {
        flushPendingMarkdownSave()
        do {
            try ensureLibraryDirectory()
            let body = RecipeMarkdownFrontmatter.renderableBody(page)
            try keepExternalEdit(of: recipeID, besides: body)
            guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else {
                return false
            }
            recipes[index].original = nil
            let fileName = try writeRecipeDocument(recipes[index], body: body)
            recipes[index].fileName = fileName
            markdownCache[recipeID] = body
            return true
        } catch {
            return false
        }
    }

    func clearRecipeDocument(for recipeID: UUID) {
        dropPendingMarkdownSave(for: recipeID)
        guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else {
            return
        }

        do {
            try ensureLibraryDirectory()

            recipes[index].title = Self.blankPageTitle
            recipes[index].isBlank = true
            recipes[index].updatedAt = Date()
            recipes[index].original = nil
            recipes[index].review = nil

            let fileName = try writeRecipeDocument(recipes[index], body: "")
            recipes[index].fileName = fileName
            markdownCache[recipeID] = ""
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not clear this file."
        }
    }

    //* saves the new title in the recipe's heading, details and file name, and returns false when nothing was saved
    @discardableResult
    func renameRecipe(_ recipeID: UUID, to title: String) -> Bool {
        flushPendingMarkdownSave()
        guard let index = recipes.firstIndex(where: { $0.id == recipeID }),
              let title = SidebarRecipeRename.newTitle(from: title, replacing: recipes[index].title) else {
            return false
        }

        adoptExternalBody(at: index)
        do {
            try ensureLibraryDirectory()
            var renamed = recipes[index]
            var body = try recipeBody(for: renamed)
            renamed.title = title
            renamed.updatedAt = Date()
            renamed.original = nil
            if !renamed.isBlank {
                body = SidebarRecipeRename.markdown(body, titled: title, framework: renamed.framework)
            }

            renamed.fileName = try writeRecipeDocument(renamed, body: body)
            recipes[index] = renamed
            markdownCache[recipeID] = body
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Recipe library could not rename this recipe."
            return false
        }
    }

    //* takes in text another app saved, so the next write keeps it
    @discardableResult
    private func adoptExternalBody(at index: Int) -> Bool {
        guard let externalBody = externalBody(of: recipes[index]) else {
            return false
        }

        let recipeID = recipes[index].id
        recipes[index] = recipe(recipes[index], adoptingExternalBody: externalBody)
        markdownCache[recipeID] = externalBody
        externalEditRevisions[recipeID, default: 0] += 1
        return true
    }

    func updateSelections(_ selections: RecipeSelections, for recipeID: UUID) {
        dropPendingDraft(for: recipeID)
        flushPendingMarkdownSave()
        guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else {
            return
        }

        adoptExternalBody(at: index)
        recipes[index].selections = selections.stored
        recipes[index].updatedAt = Date()

        do {
            try ensureLibraryDirectory()
            let body = try recipeBody(for: recipes[index])
            let fileName = try writeRecipeDocument(recipes[index], body: body)
            recipes[index].fileName = fileName
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not save ingredient selections."
        }
    }

    func upsert(
        sessionID: UUID,
        title: String,
        framework: RecipeFramework,
        recipeMarkdown: String,
        selections: RecipeSelections,
        ingredientEntries: [GeneratedIngredient] = [],
        original: RecipeOriginal? = nil
    ) {
        dropPendingDraft(for: sessionID)
        dropPendingMarkdownSave(for: sessionID)

        do {
            try ensureLibraryDirectory()
            try keepExternalEdit(of: sessionID, besides: recipeMarkdown)

            let now = Date()
            let existingIndex = recipes.firstIndex(where: { $0.id == sessionID })
            let body = RecipeMarkdownFrontmatter.renderableBody(recipeMarkdown)

            var recipe: SavedRecipe
            if let existingIndex {
                recipe = recipes[existingIndex]
                recipe.title = title
                recipe.framework = framework
                recipe.updatedAt = now
                recipe.isBlank = false
                recipe.selections = selections.stored
                recipe.original = original
                recipe.source?.isRead = true
                if !ingredientEntries.isEmpty {
                    recipe.ingredientEntries = ingredientEntries
                }
            } else {
                recipe = SavedRecipe(
                    id: sessionID,
                    title: title,
                    framework: framework,
                    createdAt: now,
                    updatedAt: now,
                    fileName: "",
                    isBlank: false,
                    selections: selections.stored,
                    ingredientEntries: ingredientEntries,
                    original: original
                )
            }

            recipe.fileName = try writeRecipeDocument(recipe, body: body)
            if let existingIndex {
                recipes[existingIndex] = recipe
            } else {
                recipes.append(recipe)
            }
            recipes = ordered(recipes)
            markdownCache[sessionID] = body
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not save this recipe."
        }
    }

    // MARK: - Imports

    private static let originalsFolder = "Originals"

    private func originalsURL(for recipeID: UUID) -> URL {
        libraryURL.appendingPathComponent(Self.originalsFolder, isDirectory: true).appendingPathComponent(recipeID.uuidString, isDirectory: true)
    }

    //* copies the files into the library and puts a page for them in the sidebar, or takes over an untouched blank page
    func addImport(of files: [URL], kind: RecipeSourceKind, for recipeID: UUID, framework: RecipeFramework) -> Bool {
        guard let first = files.first, recipe(for: recipeID)?.source == nil else { return false }
        do {
            let paths = try files.map { try keepOriginal($0, for: recipeID) }
            let source = RecipeSource(kind: kind, files: paths)
            let title = first.deletingPathExtension().lastPathComponent
            guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else {
                ensureBlankSession(sessionID: recipeID, framework: framework, title: title, source: source)
                guard recipe(for: recipeID) != nil else { throw RecipeImportError.couldNotSave }
                return true
            }
            var draft = recipes[index]
            draft.title = title
            draft.source = source
            draft.fileName = try writeRecipeDocument(draft, body: "")
            recipes[index] = draft
            errorMessage = nil
            return true
        } catch {
            removeOriginals(of: recipeID)
            errorMessage = "Recipe library could not save this file."
            return false
        }
    }

    private func keepOriginal(_ file: URL, for recipeID: UUID) throws -> String {
        let folder = originalsURL(for: recipeID)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        let stem = file.deletingPathExtension().lastPathComponent
        var name = file.lastPathComponent
        var count = 2
        while fileManager.fileExists(atPath: folder.appendingPathComponent(name).path) {
            name = "\(stem) \(count).\(file.pathExtension)"
            count += 1
        }
        try fileManager.copyItem(at: file, to: folder.appendingPathComponent(name))
        return [Self.originalsFolder, recipeID.uuidString, name].joined(separator: "/")
    }

    //* moves the photo of a further page to the recipe it belongs to
    func joinImport(_ pageID: UUID, to recipeID: UUID) -> Bool {
        guard pageID != recipeID, let page = recipe(for: pageID), let index = position(of: recipeID),
              let source = page.source, !source.files.isEmpty, recipes[index].source != nil else { return false }
        var copies: [String] = []
        do {
            for file in source.files {
                copies.append(try keepOriginal(libraryURL.appendingPathComponent(file), for: recipeID))
            }
            var joined = recipes[index]
            joined.source?.files += copies
            joined.fileName = try writeRecipeDocument(joined, body: recipeBody(for: joined))
            recipes[index] = joined
        } catch {
            for copy in copies { try? fileManager.removeItem(at: libraryURL.appendingPathComponent(copy)) }
            errorMessage = "Claudia couldn't save the next page."
            return false
        }
        delete(recipe: page)
        return true
    }

    //* turns an import that was stopped back into the blank page it took over
    func resetImport(_ recipeID: UUID) {
        removeOriginals(of: recipeID)
        if let index = position(of: recipeID) { recipes[index].source = nil }
        clearRecipeDocument(for: recipeID)
    }

    func updateReview(_ review: RecipeEditPendingDiff?, for recipeID: UUID) {
        guard let recipe = recipe(for: recipeID), recipe.review != review else {
            return
        }
        flushPendingMarkdownSave()
        //! the save above can add a recipe, which moves the others
        guard let index = position(of: recipeID) else {
            return
        }
        // the changes were made to the text before another app changed it
        let isOutdated = adoptExternalBody(at: index)
        recipes[index].review = isOutdated ? nil : review
        saveDetails(at: index)
    }

    //* the copies of the files a recipe came from that are still in the library
    func originals(of recipe: SavedRecipe) -> [URL] {
        (recipe.source?.files ?? [])
            .map { libraryURL.appendingPathComponent($0, isDirectory: false) }
            .filter { fileManager.fileExists(atPath: $0.path) }
    }

    private func position(of recipeID: UUID) -> Int? {
        recipes.firstIndex { $0.id == recipeID }
    }

    private func saveDetails(at index: Int?) {
        guard let index else { return }
        do {
            recipes[index].fileName = try writeRecipeDocument(recipes[index], body: recipeBody(for: recipes[index]))
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not save this recipe."
        }
    }

    private func removeOriginals(of recipeID: UUID) {
        try? fileManager.removeItem(at: originalsURL(for: recipeID))
    }

    // MARK: - Files

    func fileURL(for recipe: SavedRecipe) -> URL? {
        guard !recipe.fileName.isEmpty else {
            return nil
        }

        return libraryURL.appendingPathComponent(recipe.fileName, isDirectory: false)
    }

    func delete(recipe: SavedRecipe) {
        dropPendingDraft(for: recipe.id)
        dropPendingMarkdownSave(for: recipe.id)

        do {
            if let fileURL = fileURL(for: recipe), fileManager.fileExists(atPath: fileURL.path) {
                try fileManager.removeItem(at: fileURL)
            }
            if recipe.source != nil { removeOriginals(of: recipe.id) }

            markdownCache.removeValue(forKey: recipe.id)
            knownDocuments.removeValue(forKey: recipe.fileName)
            externalEditRevisions.removeValue(forKey: recipe.id)
            recipes.removeAll { $0.id == recipe.id }
            if userDefaults.stringArray(forKey: orderKey) != nil {
                userDefaults.set(recipes.map { $0.id.uuidString }, forKey: orderKey)
            }
            errorMessage = nil
        } catch {
            errorMessage = "Recipe library could not delete this file."
        }
    }

    func recipeMarkdown(for recipe: SavedRecipe) -> String? {
        if let pendingMarkdownSave, pendingMarkdownSave.recipeID == recipe.id {
            let body = RecipeMarkdownFrontmatter.renderableBody(pendingMarkdownSave.markdown)
            return body.isEmpty ? nil : body
        }

        guard !recipe.isBlank else {
            return nil
        }

        if let cachedMarkdown = markdownCache[recipe.id] {
            return cachedMarkdown.isEmpty ? nil : cachedMarkdown
        }

        guard let body = try? recipeBody(for: recipe), !body.isEmpty else {
            return nil
        }

        markdownCache[recipe.id] = body
        return body
    }

    /// Reloads recipe metadata and markdown caches after external file changes.
    func syncFromDisk() {
        guard !isSyncingFromDisk else {
            return
        }

        isSyncingFromDisk = true
        defer { isSyncingFromDisk = false }

        flushPendingMarkdownSave()

        let previousMarkdownCache = markdownCache
        let previousRecipeIDs = Set(recipes.map(\.id))
        reloadRecipesFromDisk(recordingExternalChangesFrom: previousMarkdownCache)

        let removedRecipeIDs = previousRecipeIDs.subtracting(recipes.map(\.id))
        for recipeID in removedRecipeIDs {
            markdownCache.removeValue(forKey: recipeID)
        }
    }

    private func load() {
        do {
            try ensureLibraryDirectory()
            // a damaged manifest must not hide the recipes beside it
            try? migrateManifestToFrontmatterIfNeeded()
            reloadRecipesFromDisk()
            try migrateLegacyFileNamesIfNeeded()
        } catch {
            recipes = []
            errorMessage = "Recipe library could not be loaded."
        }
    }

    private func reloadRecipesFromDisk(recordingExternalChangesFrom previousMarkdownCache: [UUID: String]? = nil) {
        guard let fileNames = try? fileManager.contentsOfDirectory(atPath: libraryURL.path) else {
            recipes = []
            markdownCache.removeAll()
            knownDocuments.removeAll()
            errorMessage = "Recipe library could not be loaded."
            return
        }

        var loadedRecipes: [SavedRecipe] = []
        var loadedMarkdownCache: [UUID: String] = [:]
        var loadedDocuments: [String: String] = [:]
        var externallyEditedIDs: [UUID] = []

        for fileName in fileNames where shouldLoadRecipeFile(named: fileName) {
            let fileURL = libraryURL.appendingPathComponent(fileName, isDirectory: false)
            guard let contents = try? String(contentsOf: fileURL, encoding: .utf8) else {
                continue
            }

            loadedDocuments[fileName] = contents
            let knownRecipe = recipes.first { $0.fileName == fileName }

            // an unchanged file keeps the recipe in memory, whose dates are finer than the ones on disk
            if let knownRecipe, knownDocuments[fileName] == contents {
                loadedRecipes.append(knownRecipe)
                loadedMarkdownCache[knownRecipe.id] = markdownCache[knownRecipe.id] ?? RecipeMarkdownFrontmatter.renderableBody(contents)
                continue
            }
            let body = RecipeMarkdownFrontmatter.renderableBody(contents)

            guard var recipe = savedRecipe(
                fromFileName: fileName,
                contents: contents,
                fileURL: fileURL,
                knownRecipe: knownRecipe
            ) else {
                continue
            }

            if let previousBody = previousMarkdownCache?[recipe.id],
               !RecipeMarkdownFrontmatter.hasSameBody(previousBody, body) {
                recipe = self.recipe(recipe, adoptingExternalBody: body)
                externallyEditedIDs.append(recipe.id)
            }
            loadedRecipes.append(recipe)
            loadedMarkdownCache[recipe.id] = body
        }

        giveCopiesTheirOwnID(&loadedRecipes, markdown: &loadedMarkdownCache, documents: &loadedDocuments)
        let sortedRecipes = ordered(loadedRecipes)
        recordExternalPreferenceDiffs(
            previousMarkdownCache: previousMarkdownCache,
            loadedMarkdownCache: loadedMarkdownCache,
            loadedRecipes: sortedRecipes
        )

        if sortedRecipes != recipes {
            recipes = sortedRecipes
        }
        markdownCache = loadedMarkdownCache
        knownDocuments = loadedDocuments
        for recipeID in externallyEditedIDs {
            externalEditRevisions[recipeID, default: 0] += 1
        }

        errorMessage = nil
    }

    //* a file copied in another app still names the original's id, and two recipes with one id save over each other
    private func giveCopiesTheirOwnID(
        _ loaded: inout [SavedRecipe],
        markdown: inout [UUID: String],
        documents: inout [String: String]
    ) {
        for (id, files) in Dictionary(grouping: loaded.indices, by: { loaded[$0].id }) where files.count > 1 {
            let original = files.first { index in recipes.contains { $0.id == id && $0.fileName == loaded[index].fileName } }
                ?? files.min { loaded[$0].fileName.count < loaded[$1].fileName.count }
            for index in files {
                let contents = documents[loaded[index].fileName] ?? ""
                let body = RecipeMarkdownFrontmatter.renderableBody(contents)
                guard index != original else {
                    markdown[id] = body
                    continue
                }
                loaded[index] = loaded[index].withNewID()
                markdown[loaded[index].id] = body
                let fileName = loaded[index].fileName
                let document = RecipeMarkdownFrontmatter.document(for: loaded[index], body: body)
                if (try? document.write(to: libraryURL.appendingPathComponent(fileName), atomically: true, encoding: .utf8)) != nil {
                    documents[fileName] = document
                }
            }
        }
    }

    private func shouldLoadRecipeFile(named fileName: String) -> Bool {
        fileName.hasSuffix(".md") && fileName != RecipePreferenceCache.fileName
    }

    private func recordExternalPreferenceDiffs(
        previousMarkdownCache: [UUID: String]?,
        loadedMarkdownCache: [UUID: String],
        loadedRecipes: [SavedRecipe]
    ) {
        guard let previousMarkdownCache else {
            return
        }

        for recipe in loadedRecipes {
            guard let previousBody = previousMarkdownCache[recipe.id],
                  let updatedBody = loadedMarkdownCache[recipe.id],
                  previousBody != updatedBody, !RecipeMarkdownFrontmatter.hasSameBody(previousBody, updatedBody) else {
                continue
            }

            preferenceCache.recordRemovedMarkdown(
                previousMarkdown: previousBody,
                updatedMarkdown: updatedBody,
                recipeTitle: recipe.title
            )
        }
    }

    private func savedRecipe(
        fromFileName fileName: String,
        contents: String,
        fileURL: URL,
        knownRecipe: SavedRecipe?
    ) -> SavedRecipe? {
        let (metadata, body) = RecipeMarkdownFrontmatter.split(contents)

        // a file that lost its frontmatter in another app is still the recipe it was
        if var recipe = metadata?.savedRecipe(fileName: fileName) ?? knownRecipe {
            recipe.isBlank = body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if let parsedRecipe = RecipeMarkdownRecipeParser.parse(body, framework: recipe.framework) {
                recipe.title = parsedRecipe.title
            }
            return recipe
        }

        return legacySavedRecipe(
            fromFileName: fileName,
            body: RecipeMarkdownFrontmatter.renderableBody(contents),
            fileURL: fileURL
        )
    }

    private func legacySavedRecipe(
        fromFileName fileName: String,
        body: String,
        fileURL: URL
    ) -> SavedRecipe? {
        let fileDates = (try? fileURL.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])) ?? nil
        let createdAt = fileDates?.creationDate ?? Date()
        let updatedAt = fileDates?.contentModificationDate ?? createdAt

        let stem = String(fileName.dropLast(3))
        let recipeID = UUID(uuidString: stem) ?? UUID()
        let framework: RecipeFramework = .bowls
        let parsedTitle = RecipeMarkdownRecipeParser.parse(body, framework: framework)?.title
        let title = parsedTitle ?? stem

        return SavedRecipe(
            id: recipeID,
            title: title,
            framework: framework,
            createdAt: createdAt,
            updatedAt: updatedAt,
            fileName: fileName,
            isBlank: body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            selections: StoredRecipeSelections()
        )
    }

    private func migrateManifestToFrontmatterIfNeeded() throws {
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            return
        }

        let data = try Data(contentsOf: manifestURL)
        let manifestRecipes = try JSONDecoder().decode([SavedRecipe].self, from: data)

        for recipe in manifestRecipes {
            let body: String
            if !recipe.fileName.isEmpty {
                let fileURL = libraryURL.appendingPathComponent(recipe.fileName, isDirectory: false)
                if fileManager.fileExists(atPath: fileURL.path),
                   let contents = try? String(contentsOf: fileURL, encoding: .utf8) {
                    body = RecipeMarkdownFrontmatter.renderableBody(contents)
                } else {
                    body = ""
                }
            } else {
                body = ""
            }

            _ = try writeRecipeDocument(recipe, body: body)
        }

        for fileName in try fileManager.contentsOfDirectory(atPath: libraryURL.path) where shouldLoadRecipeFile(named: fileName) {
            let recipeID = manifestRecipes.first(where: { $0.fileName == fileName })?.id
            if recipeID == nil, let contents = try? String(
                contentsOf: libraryURL.appendingPathComponent(fileName),
                encoding: .utf8
            ),
               RecipeMarkdownFrontmatter.split(contents).metadata == nil,
               let legacyRecipe = legacySavedRecipe(
                   fromFileName: fileName,
                   body: RecipeMarkdownFrontmatter.renderableBody(contents),
                   fileURL: libraryURL.appendingPathComponent(fileName)
               ) {
                _ = try writeRecipeDocument(legacyRecipe, body: RecipeMarkdownFrontmatter.renderableBody(contents))
            }
        }

        try fileManager.removeItem(at: manifestURL)
    }

    private func startWatchingLibraryDirectory() {
        do {
            try ensureLibraryDirectory()
        } catch {
            return
        }

        directoryWatcher = RecipeLibraryDirectoryWatcher(libraryURL: libraryURL) { [weak self] in
            Task { @MainActor in
                self?.scheduleSyncFromDisk()
            }
        }
    }

    private func scheduleSyncFromDisk() {
        syncDebounceTask?.cancel()
        syncDebounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }

            self?.syncFromDisk()
        }
    }

    private func ensureLibraryDirectory() throws {
        try fileManager.createDirectory(at: libraryURL, withIntermediateDirectories: true)
    }

    //* every name another recipe or another file in the folder already has
    private func occupiedFileNames(besides recipe: SavedRecipe) -> Set<String> {
        let ownKey = RecipeLibraryFileNaming.collisionKey(recipe.fileName)
        let onDisk = (try? fileManager.contentsOfDirectory(atPath: libraryURL.path)) ?? []
        var occupied = Set(onDisk.filter { RecipeLibraryFileNaming.collisionKey($0) != ownKey })
        occupied.formUnion(recipes.filter { $0.id != recipe.id && !$0.fileName.isEmpty }.map(\.fileName))
        occupied.insert(RecipePreferenceCache.fileName)
        return occupied
    }

    //* the body another app saved since this store last read or wrote the file, or nil
    private func externalBody(of recipe: SavedRecipe) -> String? {
        guard let cachedBody = markdownCache[recipe.id],
              let fileURL = fileURL(for: recipe),
              let contents = try? String(contentsOf: fileURL, encoding: .utf8),
              contents != knownDocuments[recipe.fileName] else {
            return nil
        }

        let body = RecipeMarkdownFrontmatter.renderableBody(contents)
        return RecipeMarkdownFrontmatter.hasSameBody(body, cachedBody) ? nil : body
    }

    private func recipe(_ recipe: SavedRecipe, adoptingExternalBody body: String) -> SavedRecipe {
        var updated = recipe
        updated.isBlank = body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        //! the text as written no longer scales to this body, so going back to it would undo the change made in the other app
        updated.original = nil
        updated.review = nil
        guard let parsedRecipe = RecipeMarkdownRecipeParser.parse(body, framework: recipe.framework) else {
            return updated
        }

        updated.title = parsedRecipe.title
        updated.ingredientEntries = parsedRecipe.ingredients.map { line in
            recipe.ingredientEntries.first { $0.displayLine == line } ?? .fromIngredientLine(line)
        }
        return updated
    }

    //* when a save would replace text another app just wrote, that text becomes its own recipe
    private func keepExternalEdit(of recipeID: UUID, besides body: String) throws {
        guard let original = recipe(for: recipeID),
              let externalBody = externalBody(of: original),
              !externalBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !RecipeMarkdownFrontmatter.hasSameBody(externalBody, body) else {
            return
        }

        let now = Date()
        var copy = recipe(
            SavedRecipe(
                id: UUID(),
                title: original.title,
                framework: original.framework,
                createdAt: now,
                updatedAt: now,
                fileName: "",
                selections: original.selections,
                ingredientEntries: original.ingredientEntries
            ),
            adoptingExternalBody: externalBody
        )
        copy.fileName = try writeRecipeDocument(copy, body: externalBody)
        markdownCache[copy.id] = externalBody
        recipes = ordered(recipes + [copy])
    }

    private func syncTitleFromMarkdown(_ markdown: String, at index: Int) {
        guard let parsedRecipe = RecipeMarkdownRecipeParser.parse(
            markdown,
            framework: recipes[index].framework
        ) else {
            return
        }

        recipes[index].title = parsedRecipe.title
    }

    @discardableResult
    private func writeRecipeDocument(_ recipe: SavedRecipe, body: String) throws -> String {
        let preferredFileName = RecipeLibraryFileNaming.fileName(
            forTitle: recipe.title,
            occupiedFileNames: occupiedFileNames(besides: recipe)
        )

        var fileName = recipe.fileName
        if fileName.isEmpty {
            fileName = preferredFileName
        } else if fileName != preferredFileName {
            try renameRecipeFileOnDisk(from: fileName, to: preferredFileName)
            fileName = preferredFileName
        }

        let fileURL = libraryURL.appendingPathComponent(fileName, isDirectory: false)
        let document = RecipeMarkdownFrontmatter.document(for: recipe, body: body)
        do {
            try document.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            // the recipe keeps its old file name, so the file gets it back too
            if !recipe.fileName.isEmpty {
                try? renameRecipeFileOnDisk(from: fileName, to: recipe.fileName)
            }
            throw error
        }
        knownDocuments[fileName] = document
        return fileName
    }

    private func recipeBody(for recipe: SavedRecipe) throws -> String {
        if let cachedBody = markdownCache[recipe.id] {
            return cachedBody
        }

        guard let fileURL = fileURL(for: recipe) else {
            return ""
        }

        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        return RecipeMarkdownFrontmatter.renderableBody(contents)
    }

    private func renameRecipeFileOnDisk(from oldFileName: String, to newFileName: String) throws {
        guard oldFileName != newFileName else {
            return
        }

        let oldURL = libraryURL.appendingPathComponent(oldFileName, isDirectory: false)
        let newURL = libraryURL.appendingPathComponent(newFileName, isDirectory: false)

        guard fileManager.fileExists(atPath: oldURL.path) else {
            return
        }

        knownDocuments[newFileName] = knownDocuments.removeValue(forKey: oldFileName)

        guard RecipeLibraryFileNaming.collisionKey(oldFileName) == RecipeLibraryFileNaming.collisionKey(newFileName) else {
            try fileManager.moveItem(at: oldURL, to: newURL)
            return
        }

        //! both names are one file when only the case differs, so the move goes through a third name
        let temporaryURL = libraryURL.appendingPathComponent(".\(UUID().uuidString).renaming", isDirectory: false)
        try fileManager.moveItem(at: oldURL, to: temporaryURL)
        do {
            try fileManager.moveItem(at: temporaryURL, to: newURL)
        } catch {
            try? fileManager.moveItem(at: temporaryURL, to: oldURL)
            throw error
        }
    }

    private func migrateLegacyFileNamesIfNeeded() throws {
        var didMigrate = false

        for index in recipes.indices {
            let recipe = recipes[index]
            guard !recipe.fileName.isEmpty else {
                continue
            }

            let shouldMigrate = RecipeLibraryFileNaming.isUUIDBasedFileName(recipe.fileName)
                || recipe.fileName != RecipeLibraryFileNaming.preferredFileName(
                    for: recipe,
                    occupiedFileNames: occupiedFileNames(besides: recipe)
                )

            guard shouldMigrate else {
                continue
            }

            let newFileName = RecipeLibraryFileNaming.fileName(
                forTitle: recipe.title,
                occupiedFileNames: occupiedFileNames(besides: recipe)
            )

            if recipe.fileName != newFileName {
                try renameRecipeFileOnDisk(from: recipe.fileName, to: newFileName)
                recipes[index].fileName = newFileName
                if let body = try? recipeBody(for: recipes[index]) {
                    _ = try writeRecipeDocument(recipes[index], body: body)
                }
                didMigrate = true
            }
        }

        if didMigrate {
            reloadRecipesFromDisk()
        }
    }
}

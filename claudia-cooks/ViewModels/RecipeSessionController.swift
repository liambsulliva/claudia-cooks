//
//  RecipeSessionController.swift
//  claudia-cooks
//

import Foundation
import Observation

/// Keeps a builder for every recipe opened since launch, so one can go on writing while another is on screen.
@MainActor
@Observable
final class RecipeSessionController {
    let mlxSetup: MLXSetupViewModel
    private(set) var activeRecipeID: UUID
    private(set) var activeBuilder: RecipeBuilderViewModel

    private var builders: [UUID: RecipeBuilderViewModel]
    @ObservationIgnored private let libraryStore: RecipeLibraryStore
    @ObservationIgnored private let generationService: RecipeGenerationService
    //* recipes another app changed while a prompt was running on them
    @ObservationIgnored private var deferredExternalEditIDs: Set<UUID> = []
    @ObservationIgnored private let fileReader: (any RecipeFileReading)?
    //* what a stopped or failed import goes back to, where nil is the blank page it took over
    @ObservationIgnored private var importReturns: [UUID: UUID?] = [:]
    @ObservationIgnored private var importTask: Task<Void, Never>?
    private(set) var importFailures: [RecipeImportFailure] = []

    init(
        recipeID: UUID,
        framework: RecipeFramework,
        libraryStore: RecipeLibraryStore,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil,
        fileReader: (any RecipeFileReading)? = nil,
        ensureBlank: Bool = true
    ) {
        let service = generationService ?? RecipeGenerationService()
        let setup = mlxSetup ?? MLXSetupViewModel(generationService: service)
        if ensureBlank {
            libraryStore.ensureBlankSession(sessionID: recipeID, framework: framework)
        }

        let builder = Self.makeBuilder(
            for: recipeID,
            framework: framework,
            libraryStore: libraryStore,
            generationService: service,
            mlxSetup: setup
        )
        self.libraryStore = libraryStore
        self.generationService = service
        self.mlxSetup = setup
        activeRecipeID = recipeID
        activeBuilder = builder
        builders = ensureBlank ? [recipeID: builder] : [:]
        self.fileReader = fileReader
        watchImport(in: builder, for: recipeID)
        resumeImports()
    }

    //* opens the most recent recipe, or starts empty on the starter screen without creating a blank file
    convenience init(
        libraryStore: RecipeLibraryStore,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil,
        fileReader: (any RecipeFileReading)? = nil
    ) {
        if let mostRecent = libraryStore.recipes.first {
            self.init(
                recipeID: mostRecent.id,
                framework: mostRecent.framework,
                libraryStore: libraryStore,
                generationService: generationService,
                mlxSetup: mlxSetup,
                fileReader: fileReader,
                ensureBlank: true
            )
        } else {
            self.init(
                recipeID: UUID(),
                framework: .handhelds,
                libraryStore: libraryStore,
                generationService: generationService,
                mlxSetup: mlxSetup,
                fileReader: fileReader,
                ensureBlank: false
            )
        }
    }

    //* every recipe with a generation or an edit prompt running or waiting for its turn
    var generatingRecipeIDs: Set<UUID> {
        Set(builders.filter { $0.value.isGenerating }.keys)
    }

    //* what to send again if the app is closed now, where imports are left out since the library keeps those
    var unfinishedPrompts: [UnfinishedPrompt] {
        libraryStore.recipes.flatMap { recipe -> [UnfinishedPrompt] in
            guard let builder = builders[recipe.id] else { return [] }
            let running = builder.isGenerating
                ? builder.unfinishedPrompt(for: recipe.id, page: libraryStore.recipeMarkdown(for: recipe))
                : nil
            return [running, builder.givenBackEdits(for: recipe.id)].compactMap { $0 }
        }
    }

    func resume(_ prompts: [UnfinishedPrompt]) {
        for prompt in prompts {
            guard let (recipe, builder) = builder(for: prompt) else { continue }
            if prompt.kind == .write, !builder.isGenerating { keepChangedPage(of: recipe, in: builder, since: prompt) }
            builder.resume(prompt)
        }
    }

    //* puts back the text of prompts that aren't sent again
    func returnToDraft(_ prompts: [UnfinishedPrompt]) {
        for prompt in prompts { builder(for: prompt)?.builder.returnToDraft(prompt) }
    }

    private func builder(for prompt: UnfinishedPrompt) -> (recipe: SavedRecipe, builder: RecipeBuilderViewModel)? {
        guard let recipe = libraryStore.recipe(for: prompt.recipeID) else { return nil }
        let builder = currentBuilder(for: recipe)
        builders[recipe.id] = builder
        if recipe.id != activeRecipeID { builder.didClose() }
        return (recipe, builder)
    }

    //* a new recipe replaces its page, so text another app put there while this one was closed becomes a recipe of its own
    private func keepChangedPage(of recipe: SavedRecipe, in builder: RecipeBuilderViewModel, since prompt: UnfinishedPrompt) {
        guard let page = libraryStore.recipeMarkdown(for: recipe), !RecipeMarkdownFrontmatter.hasSameBody(page, prompt.page ?? "") else { return }
        libraryStore.upsert(
            sessionID: UUID(), title: recipe.title, framework: recipe.framework, recipeMarkdown: page,
            selections: RecipeSelections(stored: recipe.selections), ingredientEntries: builder.currentRecipe?.ingredientEntries ?? []
        )
    }

    //* imports in line behind another recipe, or behind a model that isn't downloaded
    var waitingRecipeIDs: Set<UUID> {
        Set(builders.filter { $0.value.recipeImport?.isWaiting == true }.keys)
    }

    //* one count over all builders, so switching recipes doesn't look like an undo
    var reviewUndoRevision: Int {
        builders.values.reduce(0) { $0 + $1.recipeEditReviewUndoRevision }
    }

    func builder(for recipeID: UUID) -> RecipeBuilderViewModel? {
        builders[recipeID]
    }

    // MARK: - Opening recipes

    func open(_ recipeID: UUID) {
        guard recipeID != activeRecipeID, let recipe = libraryStore.recipe(for: recipeID) else {
            return
        }

        closeActiveRecipe()
        activate(currentBuilder(for: recipe), for: recipeID)
    }

    //* opens an untouched blank page of this framework if the library has one, and adds a page otherwise
    func startRecipe(with framework: RecipeFramework) {
        let untouched = libraryStore.recipes.first { recipe in
            recipe.framework == framework
                && isBlankSheet(recipe)
                && recipe.title == RecipeLibraryStore.blankPageTitle
                && builders[recipe.id]?.isBusy != true
                && builders[recipe.id]?.promptDraft.allSatisfy(\.isWhitespace) != false
                && !RecipeSelections(stored: recipe.selections).hasGenerationInput
        }
        if let untouched {
            open(untouched.id)
            return
        }

        closeActiveRecipe()
        let recipeID = UUID()
        libraryStore.ensureBlankSession(sessionID: recipeID, framework: framework)
        activate(makeBuilder(for: recipeID, framework: framework), for: recipeID)
    }

    private func closeActiveRecipe() {
        SwitchPacer.hold()
        libraryStore.flushPendingMarkdownSave()
        if let saved = libraryStore.recipe(for: activeRecipeID),
           RecipeSelections(stored: saved.selections) != activeBuilder.acceptedSelections {
            libraryStore.updateSelections(activeBuilder.acceptedSelections, for: activeRecipeID)
        }
        activeBuilder.didClose()
    }

    private func activate(_ builder: RecipeBuilderViewModel, for recipeID: UUID) {
        // writing the same builder again would redraw everything that looks through them
        if builders[recipeID] !== builder { builders[recipeID] = builder }
        activeBuilder = builder
        activeRecipeID = recipeID
        mlxSetup.onModelReady = { [weak builder] in
            builder?.modelDidBecomeReady()
        }
        builder.didOpen()
    }

    private func currentBuilder(for recipe: SavedRecipe) -> RecipeBuilderViewModel {
        if let builder = builders[recipe.id], builder.isBusy || builder.framework == recipe.framework {
            return builder
        }
        builders[recipe.id]?.discard()
        return makeBuilder(for: recipe.id, framework: recipe.framework)
    }

    private func makeBuilder(for recipeID: UUID, framework: RecipeFramework) -> RecipeBuilderViewModel {
        let builder = Self.makeBuilder(
            for: recipeID,
            framework: framework,
            libraryStore: libraryStore,
            generationService: generationService,
            mlxSetup: mlxSetup
        )
        watchImport(in: builder, for: recipeID)
        return builder
    }

    private static func makeBuilder(
        for recipeID: UUID,
        framework: RecipeFramework,
        libraryStore: RecipeLibraryStore,
        generationService: RecipeGenerationService,
        mlxSetup: MLXSetupViewModel
    ) -> RecipeBuilderViewModel {
        let saved = libraryStore.recipe(for: recipeID)
        let builder = RecipeBuilderViewModel(
            framework: framework,
            recipeID: recipeID,
            initialSelections: RecipeSelections(stored: saved?.selections ?? StoredRecipeSelections()),
            hadPersistedGeneratedRecipe: saved.map(isGenerated) ?? false,
            generationService: generationService,
            mlxSetup: mlxSetup
        )
        if let saved, let markdown = libraryStore.recipeMarkdown(for: saved) {
            builder.updateRecipeMarkdown(markdown, preservedIngredientEntries: saved.ingredientEntries)
            builder.restoreOriginal(saved.original)
            if let review = saved.review {
                builder.restoreReview(review)
                // a file changed outside the app no longer matches its suggestions
                if builder.pendingRecipeEdit == nil { libraryStore.updateReview(nil, for: recipeID) }
            }
        }

        // each builder saves to its own recipe, whichever one is open when its work finishes
        builder.onSelectionsChanged = { selections in
            libraryStore.updateSelections(selections, for: recipeID)
        }
        builder.onDraftChanged = { selections in
            libraryStore.scheduleDraftSave(selections, for: recipeID)
        }
        builder.onRecipeDocumentCleared = {
            libraryStore.clearRecipeDocument(for: recipeID)
        }
        builder.onRecipeTextRestored = { markdown in
            libraryStore.scheduleMarkdownSave(markdown, for: recipeID, ingredientEntries: nil)
        }
        builder.onReviewChanged = { review in
            libraryStore.updateReview(review, for: recipeID)
        }
        builder.onRecipeGenerated = { [weak builder] recipe, markdown in
            guard let builder else {
                return
            }
            libraryStore.upsert(
                sessionID: recipeID,
                title: recipe.title,
                framework: builder.framework,
                recipeMarkdown: markdown,
                selections: builder.acceptedSelections,
                ingredientEntries: GeneratedIngredient.sanitized(recipe.ingredientEntries),
                original: builder.recipeOriginal
            )
        }
        return builder
    }

    // MARK: - Importing

    var canImport: Bool { fileReader != nil }

    //* makes a recipe of each file, opens the first and leaves the recipe that was open as it is
    func importFiles(_ droppedFiles: [URL]) {
        guard canImport else { return }
        // a drag gives photos in any order, and their names keep the order they were taken in
        let files = droppedFiles.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        importFailures = []
        var pages: [(id: UUID, kind: RecipeSourceKind)] = []
        var opened: UUID?
        var sources: [(file: URL, kind: RecipeSourceKind)] = []
        for file in files {
            if let (recipe, body) = ownRecipe(in: file) {
                if let id = importOwnRecipe(recipe, body: body) {
                    if opened == nil { opened = id }
                } else {
                    importFailures.append(RecipeImportFailure(fileName: file.lastPathComponent, error: .couldNotSave))
                }
            } else if let kind = RecipeSourceKind(fileExtension: file.pathExtension) {
                sources.append((file, kind))
            }
        }
        // each new row goes on top, so the last file goes first
        for (index, source) in sources.enumerated().reversed() {
            let (file, kind) = source
            let blankID = index == 0 ? untouchedPageID : nil
            let recipeID = blankID ?? UUID()
            guard libraryStore.addImport(of: [file], kind: kind, for: recipeID, framework: activeBuilder.framework) else {
                importFailures.append(RecipeImportFailure(fileName: file.lastPathComponent, error: .couldNotSave))
                continue
            }
            importReturns[recipeID] = .some(blankID == nil ? activeRecipeID : nil)
            pages.insert((recipeID, kind), at: 0)
        }
        for page in pages { holdImport(page.id) }
        if let first = pages.first?.id ?? opened { open(first) }

        start(pages)
    }

    private func start(_ pages: [(id: UUID, kind: RecipeSourceKind)]) {
        let photos = pages.filter { $0.kind == .photo }.map(\.id)
        for page in pages where page.kind != .photo || photos.count == 1 { runImport(page.id) }
        if photos.count > 1 { runPhotoImports(photos) }
    }

    //* the open page, when nothing has been typed, picked or generated on it
    private var untouchedPageID: UUID? {
        guard let recipe = libraryStore.recipe(for: activeRecipeID), isBlankSheet(recipe), recipe.title == RecipeLibraryStore.blankPageTitle,
              !activeBuilder.isBusy, !activeBuilder.selections.hasGenerationInput, activeBuilder.promptDraft.isEmpty else {
            return nil
        }
        return recipe.id
    }

    private func ownRecipe(in file: URL) -> (recipe: SavedRecipe, body: String)? {
        guard RecipeSourceKind(fileExtension: file.pathExtension) == .markdown else { return nil }
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let (metadata, body) = RecipeMarkdownFrontmatter.split(text)
        guard let recipe = metadata?.savedRecipe(fileName: ""), !recipe.isBlank else { return nil }
        return (recipe, RecipeMarkdownFrontmatter.renderableBody(body))
    }

    //* a file this app saved goes in without the model, and only its title line can change
    private func importOwnRecipe(_ recipe: SavedRecipe, body: String) -> UUID? {
        let language = RecipeMarkdownRecipeParser.parse(body, framework: recipe.framework)?.writtenLanguage()
        let title = RecipeTitleCase.title(recipe.title, in: language)
        let recipeID = UUID()
        libraryStore.upsert(
            sessionID: recipeID,
            title: title,
            framework: recipe.framework,
            recipeMarkdown: RecipeMarkdownRenderer.retitled(body, title: title, framework: recipe.framework)
                ?? SidebarRecipeRename.markdown(body, titled: title, framework: recipe.framework),
            selections: RecipeSelections(stored: recipe.selections),
            ingredientEntries: recipe.ingredientEntries,
            original: title == recipe.title ? recipe.original : nil
        )
        return libraryStore.recipe(for: recipeID)?.id
    }

    private func holdImport(_ recipeID: UUID) {
        guard let recipe = libraryStore.recipe(for: recipeID), let source = recipe.source else { return }
        let builder = builders[recipeID] ?? makeBuilder(for: recipeID, framework: recipe.framework)
        builders[recipeID] = builder
        if recipeID != activeRecipeID { builder.didClose() }
        let preview = libraryStore.originals(of: recipe).first
        builder.holdImport(RecipeImportProgress(
            fileName: preview?.lastPathComponent ?? source.files.first.map { ($0 as NSString).lastPathComponent } ?? recipe.title,
            preview: preview
        ))
    }

    private func runImport(_ recipeID: UUID, text: RecipeImportText? = nil) {
        guard let fileReader, let recipe = libraryStore.recipe(for: recipeID) else { return }
        let files = libraryStore.originals(of: recipe)
        builders[recipeID]?.runImport {
            if let text { return text }
            guard !files.isEmpty else { throw RecipeImportError.unreadable }
            return try await fileReader.text(of: files)
        }
    }

    //* reads the text of every photo first, since one with no title of its own is the next page of the one before
    private func runPhotoImports(_ recipeIDs: [UUID]) {
        guard let fileReader else { return }
        importTask = Task { [weak self, previous = importTask] in
            await previous?.value
            var texts: [RecipeImportText] = []
            for recipeID in recipeIDs {
                let files = self?.libraryStore.recipe(for: recipeID).map { self?.libraryStore.originals(of: $0) ?? [] } ?? []
                texts.append((try? await fileReader.text(of: files)) ?? RecipeImportText(lines: [], isScanned: true))
            }
            guard let self else { return }
            for group in RecipePhotoPages.groups(texts) {
                // a page that was stopped or deleted meanwhile stays gone
                let pages = group.filter { self.libraryStore.recipe(for: recipeIDs[$0])?.isImporting == true }
                guard let lead = pages.first else { continue }
                let first = recipeIDs[lead]
                var text = texts[lead]
                for page in pages.dropFirst() {
                    let wasOpen = activeRecipeID == recipeIDs[page]
                    guard libraryStore.joinImport(recipeIDs[page], to: first) else {
                        let name = self.libraryStore.recipe(for: recipeIDs[page])?.title ?? "Photo"
                        importFailures.append(RecipeImportFailure(fileName: name, error: .couldNotSave))
                        runImport(recipeIDs[page], text: texts[page])
                        continue
                    }
                    if wasOpen { open(first) }
                    drop([recipeIDs[page]])
                    text = text + texts[page]
                }
                runImport(first, text: text)
            }
        }
    }

    //* picks up the files that were still waiting when the app quit
    private func resumeImports() {
        guard fileReader != nil else { return }
        let pages = libraryStore.recipes.filter { $0.isImporting && $0.isBlank }
        for recipe in pages {
            importReturns[recipe.id] = .some(libraryStore.recipes.first { !$0.isImporting }?.id)
            holdImport(recipe.id)
        }
        start(pages.compactMap { recipe in recipe.source.map { (recipe.id, $0.kind) } })
    }

    private func watchImport(in builder: RecipeBuilderViewModel, for recipeID: UUID) {
        builder.onImportFailed = { [weak self, weak builder] error in
            guard let self else { return }
            if let error, let recipe = libraryStore.recipe(for: recipeID) {
                let name = libraryStore.originals(of: recipe).first?.lastPathComponent ?? recipe.title
                importFailures.append(RecipeImportFailure(fileName: name, error: error))
            }
            leaveImport(recipeID, builder: builder)
        }
    }

    //* takes back the page of an import that came to nothing, and opens the recipe from before it
    private func leaveImport(_ recipeID: UUID, builder: RecipeBuilderViewModel?) {
        let previous = importReturns.removeValue(forKey: recipeID) ?? nil
        guard let recipe = libraryStore.recipe(for: recipeID) else { return }
        guard let previous else {
            libraryStore.resetImport(recipeID)
            return
        }
        if activeRecipeID == recipeID, previous != recipeID { open(previous) }
        delete(recipe)
    }

    func dismissImportFailure() {
        if !importFailures.isEmpty { importFailures.removeFirst() }
    }

    //* `recipeID` is the page the choice was made on, which another recipe can have replaced by now
    func changeFramework(to framework: RecipeFramework, for recipeID: UUID? = nil) {
        guard recipeID == nil || recipeID == activeRecipeID else { return }
        libraryStore.flushPendingMarkdownSave()
        activeBuilder.changeFramework(to: framework)
    }

    private static func isGenerated(_ recipe: SavedRecipe) -> Bool {
        !recipe.isBlank && !recipe.fileName.isEmpty
    }

    // MARK: - Renaming

    func isBusy(_ recipeID: UUID) -> Bool {
        builders[recipeID]?.isBusy == true
    }

    func listTitle(for recipe: SavedRecipe) -> String {
        guard recipe.isBlank, !recipe.isImporting, recipe.title == RecipeLibraryStore.blankPageTitle else {
            return recipe.title
        }
        let prompt = builders[recipe.id]?.promptDraft ?? recipe.selections.customPrompt
        let request = prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !request.isEmpty { return request }
        let selections = RecipeSelections(stored: recipe.selections)
        let foods = selections.activeIngredients(for: recipe.framework.applicableCategories).map(\.label)
        return foods.isEmpty ? "\(recipe.framework.title) draft" : foods.joined(separator: ", ")
    }

    func rename(_ recipeID: UUID, to title: String) {
        // a prompt can start while the new title is being typed
        guard !isBusy(recipeID),
              libraryStore.renameRecipe(recipeID, to: title),
              let recipe = libraryStore.recipe(for: recipeID),
              let markdown = libraryStore.recipeMarkdown(for: recipe) else {
            return
        }

        builders[recipeID]?.updateRecipeMarkdown(markdown, preservedIngredientEntries: recipe.ingredientEntries)
    }

    // MARK: - Deleting

    func delete(_ recipe: SavedRecipe) {
        delete([recipe])
    }

    func delete(_ recipes: [SavedRecipe]) {
        var failure: String?
        // a recipe that finished generating behind the alert can have a new file name by now
        for recipe in recipes.compactMap({ libraryStore.recipe(for: $0.id) }) {
            libraryStore.delete(recipe: recipe)
            failure = libraryStore.errorMessage ?? failure
        }
        // a later delete that works clears the message from one that failed
        libraryStore.errorMessage = failure
        drop(Set(recipes.map(\.id)).filter { libraryStore.recipe(for: $0) == nil })
    }

    private func drop(_ recipeIDs: Set<UUID>) {
        deferredExternalEditIDs.subtract(recipeIDs)
        for recipeID in recipeIDs {
            importReturns.removeValue(forKey: recipeID)
            builders.removeValue(forKey: recipeID)?.discard()
        }

        guard recipeIDs.contains(activeRecipeID) else {
            return
        }
        if let next = libraryStore.recipes.first {
            activate(currentBuilder(for: next), for: next.id)
        } else {
            let nextID = UUID()
            activate(makeBuilder(for: nextID, framework: activeBuilder.framework), for: nextID)
        }
    }

    // MARK: - What the paper and sidebar show

    #if os(macOS)
    //* the open recipe's sheet shows the live text, which runs ahead of the saved one while typing or streaming
    var paperSheets: [PaperSheet] {
        paperSheets(open: activeRecipeID, activeBuilder, depth: libraryStore.recipes.count)
    }

    //* the sheets of a recipe that is or was open, with the last ones of the library behind it
    func paperSheets(open openID: UUID, _ builder: RecipeBuilderViewModel, depth: Int) -> [PaperSheet] {
        var behind = libraryStore.recipes.filter { $0.id != openID }.suffix(depth)[...]
        return libraryStore.recipes.compactMap { recipe in
            if recipe.id == openID {
                let markdown = builder.recipeMarkdown
                return PaperSheet(
                    id: recipe.id,
                    markdown: markdown.isEmpty ? nil : markdown,
                    isBlank: markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    framework: builder.framework
                )
            }
            guard behind.first?.id == recipe.id else { return nil }
            behind.removeFirst()
            return PaperSheet(
                id: recipe.id, markdown: libraryStore.recipeMarkdown(for: recipe), isBlank: recipe.isBlank, framework: recipe.framework
            )
        }
    }
    #endif

    func markdown(for recipe: SavedRecipe) -> String? {
        guard recipe.id == activeRecipeID else {
            return libraryStore.recipeMarkdown(for: recipe)
        }
        return activeBuilder.recipeMarkdown.isEmpty ? nil : activeBuilder.recipeMarkdown
    }

    func isBlankSheet(_ recipe: SavedRecipe) -> Bool {
        guard recipe.id == activeRecipeID else {
            return recipe.isBlank
        }
        return activeBuilder.recipeMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Changes from typing and from disk

    func updateMarkdown(_ markdown: String, for recipeID: UUID) {
        let builder = builders[recipeID]
        // a sheet left behind can report late, when its recipe is being rewritten or reviewed
        guard builder?.isGenerating != true, builder?.hasPendingRecipeEdit != true else {
            return
        }

        builder?.typeRecipeMarkdown(markdown)
        libraryStore.scheduleMarkdownSave(
            markdown,
            for: recipeID,
            ingredientEntries: builder?.currentRecipe?.ingredientEntries,
            original: builder?.recipeOriginal
        )
    }

    //* puts nutrition on a saved page, unless the recipe is in use or its text has moved on since
    func addNutrition(page: String, replacing original: String, for recipeID: UUID) -> Bool {
        guard MacroCalculationsPreferenceStore.isEnabled,
              let recipe = libraryStore.recipe(for: recipeID), libraryStore.recipeMarkdown(for: recipe) == original else {
            return false
        }
        let builder = builders[recipeID]
        if let builder {
            guard builder.canTakeNutrition, RecipeMarkdownFrontmatter.hasSameBody(builder.recipeMarkdown, original) else {
                return false
            }
        }
        guard libraryStore.addNutrition(page: page, for: recipeID) else {
            return false
        }
        builder?.addNutrition(page: page)
        return true
    }

    func libraryDidChange(from previousRecipes: [SavedRecipe]) {
        let recipes = Dictionary(libraryStore.recipes.map { ($0.id, $0) }) { first, _ in first }
        drop(Set(previousRecipes.map(\.id)).filter { builders[$0] != nil && recipes[$0] == nil })

        // a file added to an empty library opens, since no page was open
        if previousRecipes.isEmpty, libraryStore.recipe(for: activeRecipeID) == nil, let first = libraryStore.recipes.first {
            open(first.id)
        }

        for previous in previousRecipes where builders[previous.id] != nil {
            guard let updated = recipes[previous.id] else {
                continue
            }

            // only a change in the file counts, and never over a prompt that is running or in review
            guard let builder = builders[previous.id], !builder.isBusy else {
                continue
            }
            if updated.framework != builder.framework {
                let rebuilt = currentBuilder(for: updated)
                if updated.id == activeRecipeID {
                    activate(rebuilt, for: updated.id)
                } else {
                    rebuilt.didClose()
                    builders[updated.id] = rebuilt
                }
            } else if previous.selections != updated.selections,
                      RecipeSelections(stored: updated.selections) != builder.selections {
                reload(builder, from: updated)
            }
        }
    }

    func loadExternalEdits(to recipeIDs: Set<UUID>) {
        for recipeID in recipeIDs {
            guard let builder = builders[recipeID], let recipe = libraryStore.recipe(for: recipeID) else {
                continue
            }
            guard !builder.isGenerating else {
                deferredExternalEditIDs.insert(recipeID)
                continue
            }

            let markdown = libraryStore.recipeMarkdown(for: recipe) ?? ""
            guard !RecipeMarkdownFrontmatter.hasSameBody(markdown, builder.recipeMarkdown) else {
                continue
            }

            // changes in review were made to the old text, so they go with it
            if markdown.isEmpty || builder.isEditSessionActive {
                reload(builder, from: recipe)
            } else {
                builder.updateRecipeMarkdown(markdown, preservedIngredientEntries: recipe.ingredientEntries)
            }
        }
    }

    func loadDeferredExternalEdits() {
        let ready = deferredExternalEditIDs.subtracting(generatingRecipeIDs)
        deferredExternalEditIDs.subtract(ready)
        loadExternalEdits(to: ready)
    }

    private func reload(_ builder: RecipeBuilderViewModel, from recipe: SavedRecipe) {
        builder.loadRecipeState(
            selections: RecipeSelections(stored: recipe.selections),
            hadPersistedGeneratedRecipe: Self.isGenerated(recipe)
        )
        builder.updateRecipeMarkdown(
            libraryStore.recipeMarkdown(for: recipe) ?? "",
            preservedIngredientEntries: recipe.ingredientEntries
        )
    }
}

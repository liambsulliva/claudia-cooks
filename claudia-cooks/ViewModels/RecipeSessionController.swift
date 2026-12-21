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

    init(
        recipeID: UUID,
        framework: RecipeFramework,
        libraryStore: RecipeLibraryStore,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil,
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
    }

    //* opens the most recent recipe, or starts empty on the starter screen without creating a blank file
    convenience init(
        libraryStore: RecipeLibraryStore,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil
    ) {
        if let mostRecent = libraryStore.recipes.first {
            self.init(
                recipeID: mostRecent.id,
                framework: mostRecent.framework,
                libraryStore: libraryStore,
                generationService: generationService,
                mlxSetup: mlxSetup,
                ensureBlank: true
            )
        } else {
            self.init(
                recipeID: UUID(),
                framework: .handhelds,
                libraryStore: libraryStore,
                generationService: generationService,
                mlxSetup: mlxSetup,
                ensureBlank: false
            )
        }
    }

    //* every recipe with a generation or an edit prompt running or waiting for its turn
    var generatingRecipeIDs: Set<UUID> {
        Set(builders.filter { $0.value.isGenerating }.keys)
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
        libraryStore.flushPendingMarkdownSave()
        if let saved = libraryStore.recipe(for: activeRecipeID),
           RecipeSelections(stored: saved.selections) != activeBuilder.acceptedSelections {
            libraryStore.updateSelections(activeBuilder.acceptedSelections, for: activeRecipeID)
        }
        activeBuilder.didClose()
    }

    private func activate(_ builder: RecipeBuilderViewModel, for recipeID: UUID) {
        builders[recipeID] = builder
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
        Self.makeBuilder(
            for: recipeID,
            framework: framework,
            libraryStore: libraryStore,
            generationService: generationService,
            mlxSetup: mlxSetup
        )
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
        }

        // each builder saves to its own recipe, whichever one is open when its work finishes
        builder.onSelectionsChanged = { selections in
            libraryStore.updateSelections(selections, for: recipeID)
        }
        builder.onRecipeDocumentCleared = {
            libraryStore.clearRecipeDocument(for: recipeID)
        }
        builder.onRecipeTextRestored = { markdown in
            libraryStore.scheduleMarkdownSave(markdown, for: recipeID, ingredientEntries: nil)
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

    private static func isGenerated(_ recipe: SavedRecipe) -> Bool {
        !recipe.isBlank && !recipe.fileName.isEmpty
    }

    // MARK: - Renaming

    func isBusy(_ recipeID: UUID) -> Bool {
        builders[recipeID]?.isBusy == true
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

    //* the open recipe's sheet shows the live text, which runs ahead of the saved one while typing or streaming
    var paperSheets: [PaperSheet] {
        libraryStore.recipes.map { recipe in
            PaperSheet(
                id: recipe.id,
                markdown: markdown(for: recipe),
                isBlank: isBlankSheet(recipe),
                framework: recipe.framework
            )
        }
    }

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
        drop(Set(previousRecipes.map(\.id)).filter { builders[$0] != nil && libraryStore.recipe(for: $0) == nil })

        // a file added to an empty library opens, since no page was open
        if previousRecipes.isEmpty, libraryStore.recipe(for: activeRecipeID) == nil, let first = libraryStore.recipes.first {
            open(first.id)
        }

        for previous in previousRecipes where builders[previous.id] != nil {
            guard let updated = libraryStore.recipe(for: previous.id) else {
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

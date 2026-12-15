//
//  RecipeBuilderViewModel.swift
//  claudia-cooks
//

import Foundation
import Observation

@MainActor
@Observable
final class RecipeBuilderViewModel {
    let framework: RecipeFramework
    var selections: RecipeSelections
    var recipeMarkdown: String
    var currentRecipe: GeneratedRecipe?
    var pendingRecipeEdit: RecipeEditPendingDiff?
    /// Bumped when undo/redo restores recipe review state so the preview reloads.
    private(set) var recipeEditReviewUndoRevision = 0
    var isGenerating = false
    var errorMessage: String?
    var promptError: RecipePromptError?
    private(set) var rejectedTag: UUID?

    var canEditGeneratedRecipe: Bool {
        currentRecipe?.hasMinimumRecipeContent == true && !isGenerating
    }

    var hasPendingRecipeEdit: Bool {
        pendingRecipeEdit?.hasChanges == true
    }

    var hasStaleSelections: Bool {
        guard currentRecipe?.hasMinimumRecipeContent == true,
              !isGenerating,
              let lastGeneratedMakeup else {
            return false
        }

        return selections.ingredientMakeup != lastGeneratedMakeup
    }

    private var lastGeneratedMakeup: IngredientMakeup? {
        lastGeneratedSelections?.ingredientMakeup
    }

    @ObservationIgnored var onRecipeGenerated: ((GeneratedRecipe, String) -> Void)?
    @ObservationIgnored var onRecipeMarkdownChanged: ((String) -> Void)?
    @ObservationIgnored var onRecipeDocumentCleared: (() -> Void)?
    @ObservationIgnored var onSelectionsChanged: ((RecipeSelections) -> Void)?
    var mlxSetup: MLXSetupViewModel
    @ObservationIgnored private let generationService: RecipeGenerationService
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var makeupDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var modelChangeObserver: NSObjectProtocol?
    @ObservationIgnored private var generationRequestID = 0
    @ObservationIgnored private var lastStreamRenderInstant: ContinuousClock.Instant?
    @ObservationIgnored private var lastGeneratedSelections: RecipeSelections?
    //* the last settled recipe, held from the moment a generation starts replacing it
    @ObservationIgnored private var generationRestorePoint: RecipeEditUndoSnapshot?
    @ObservationIgnored private var activeEditPrompt: String?
    @ObservationIgnored private let recipeEditUndoManager = UndoManager()

    var usesExplicitGenerateTrigger: Bool {
        generationService.usesExplicitGenerateTrigger
    }

    var activeModelDisplayName: String {
        MLXModelCatalog.option(for: generationService.activeModelName).displayName
    }

    var recipeEditUndoManagerForPreview: UndoManager {
        recipeEditUndoManager
    }

    init(
        framework: RecipeFramework,
        initialSelections: RecipeSelections = RecipeSelections(),
        initialMarkdown: String? = nil,
        hadPersistedGeneratedRecipe: Bool = false,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil
    ) {
        let service = generationService ?? RecipeGenerationService()
        let setup = mlxSetup ?? MLXSetupViewModel(generationService: service)

        self.framework = framework
        self.selections = initialSelections
        self.generationService = service
        self.mlxSetup = setup
        self.recipeMarkdown = initialMarkdown ?? ""
        self.currentRecipe = initialMarkdown.flatMap {
            RecipeMarkdownRecipeParser.parse($0, framework: framework)
        }
        self.lastGeneratedSelections = hadPersistedGeneratedRecipe ? initialSelections : nil

        setup.onModelReady = { [weak self] in
            guard let self,
                  !self.generationService.usesExplicitGenerateTrigger,
                  !self.selections.ingredientMakeup.isEmpty else {
                return
            }
            self.scheduleGenerationIfMakeupChanged()
        }

        modelChangeObserver = NotificationCenter.default.addObserver(
            forName: .activeModelSelectionDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                Task { @MainActor in
                    await self.mlxSetup.refreshAvailability()
                    self.syncPreviewMessage()
                    if self.mlxSetup.modelAvailability == nil {
                        self.generationService.prewarmIfNeeded(for: self.framework)
                    }
                }
            }
        }

        Task {
            await setup.refreshAvailability()
            self.syncPreviewMessage()
            if self.mlxSetup.modelAvailability == nil {
                self.generationService.prewarmIfNeeded(for: self.framework)
            }
        }
    }

    deinit {
        debounceTask?.cancel()
        makeupDebounceTask?.cancel()
        if let modelChangeObserver {
            NotificationCenter.default.removeObserver(modelChangeObserver)
        }
    }

    func prewarmActiveFramework(_ activeFramework: RecipeFramework) {
        guard mlxSetup.modelAvailability == nil else {
            return
        }
        generationService.prewarmIfNeeded(for: activeFramework)
    }

    func toggle(_ option: String, in category: IngredientCategory) {
        applyTagChange { $0.toggle(option, in: category) }
    }

    func toggleVariant(_ variant: String, for base: String, in category: IngredientCategory) {
        applyTagChange { $0.toggle(base: base, variant: variant, in: category) }
    }

    private func applyTagChange(_ change: (inout RecipeSelections) -> Void) {
        var updated = selections
        change(&updated)
        guard updated != selections else {
            rejectedTag = UUID()
            return
        }
        selections = updated
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
    }

    func setOtherText(_ text: String, for category: IngredientCategory) {
        selections.setOtherText(text, for: category)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged(debounced: true)
    }

    @discardableResult
    func addCustomIngredient(_ text: String, in category: IngredientCategory) -> Bool {
        guard selections.addCustomItem(text, in: category) else {
            if !selections.canAddCustomItem(in: category) { rejectedTag = UUID() }
            return false
        }

        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
        return true
    }

    func removeCustomIngredient(_ item: String, in category: IngredientCategory) {
        selections.removeCustomItem(item, in: category)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
    }

    func removeActiveIngredient(_ item: ActiveIngredientItem) {
        selections.removeActiveIngredient(item)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
    }

    func clearAllIngredients() {
        selections.clearAllIngredients()
        persistSelectionsAndRefreshPreview()
    }

    //* puts the ingredients back to the ones the recipe was generated from, and keeps the prompt
    func resetSelectionsToGeneratedRecipe() {
        guard hasStaleSelections, let lastGeneratedSelections else {
            return
        }

        selections.selectedOptions = lastGeneratedSelections.selectedOptions
        selections.otherText = lastGeneratedSelections.otherText
        persistSelectionsAndRefreshPreview()
    }

    /// Stops the active request and puts back the recipe it was replacing.
    /// Returns the prompt when the request was an edit, so it can be submitted again.
    @discardableResult
    func stopGeneration() -> String? {
        guard isGenerating else { return nil }
        cancelActiveGeneration()
        if let generationRestorePoint {
            restoreRecipeEditSnapshot(generationRestorePoint)
        }
        return activeEditPrompt
    }

    private func holdGenerationRestorePoint() {
        generationRestorePoint = generationRestorePoint ?? captureRecipeEditSnapshot()
    }

    func loadRecipeState(
        selections newSelections: RecipeSelections,
        hadPersistedGeneratedRecipe: Bool
    ) {
        debounceTask?.cancel()
        makeupDebounceTask?.cancel()
        generationRequestID += 1
        isGenerating = false
        generationRestorePoint = nil
        errorMessage = nil

        promptError = nil
        selections = newSelections
        currentRecipe = nil
        pendingRecipeEdit = nil
        lastGeneratedSelections = hadPersistedGeneratedRecipe ? newSelections : nil

        if hadPersistedGeneratedRecipe {
            syncPreviewMessage()
        } else {
            currentRecipe = nil
            recipeMarkdown = ""
        }
    }

    private func acceptsPrompt(_ prompt: String) -> Bool {
        do {
            try RecipePromptError.validate(prompt)
            promptError = nil
            return true
        } catch {
            cancelActiveGeneration()
            promptError = error
            return false
        }
    }

    func submitRecipePrompt(_ prompt: String) {
        let capped = String(prompt.prefix(RecipeSelections.maxGenerationPromptLength))
        let trimmed = capped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard acceptsPrompt(trimmed) else { return }
        holdGenerationRestorePoint()
        pendingRecipeEdit = nil

        if trimmed.isEmpty {
            selections.customPrompt = ""
            guard selections.hasGenerationInput else {
                return
            }
            persistSelectionsAndRefreshPreview()
            scheduleGeneration(force: true)
            return
        }

        selections.customPrompt = capped
        persistSelectionsAndRefreshPreview()
        scheduleGeneration(force: true)
    }

    func submitRecipeEditPrompt(_ prompt: String) {
        let capped = String(prompt.prefix(RecipeSelections.maxEditPromptLength))
        let editPrompt = capped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !editPrompt.isEmpty, acceptsPrompt(editPrompt) else {
            return
        }

        let recipe = currentRecipe ?? pendingRecipeEdit?.originalRecipe
        guard let recipe else {
            return
        }

        scheduleRecipeEdit(recipe: recipe, editPrompt: editPrompt)
    }

    func acceptPendingRecipeEditChange(_ changeID: UUID) {
        guard var pendingRecipeEdit,
              let changeIndex = pendingRecipeEdit.changes.firstIndex(where: { $0.id == changeID }) else {
            return
        }

        registerRecipeEditUndo()

        let change = pendingRecipeEdit.changes.remove(at: changeIndex)
        let updatedRecipe = RecipeEditToolCallApplier.apply(
            change,
            to: currentRecipe ?? pendingRecipeEdit.originalRecipe
        )

        commitRecipeEdit(updatedRecipe)

        if pendingRecipeEdit.changes.isEmpty {
            self.pendingRecipeEdit = nil
        } else {
            pendingRecipeEdit.originalRecipe = updatedRecipe
            self.pendingRecipeEdit = pendingRecipeEdit
        }
    }

    func denyPendingRecipeEditChange(_ changeID: UUID) {
        guard var pendingRecipeEdit else {
            return
        }

        registerRecipeEditUndo()

        pendingRecipeEdit.changes.removeAll { $0.id == changeID }

        if pendingRecipeEdit.changes.isEmpty {
            self.pendingRecipeEdit = nil
        } else {
            self.pendingRecipeEdit = pendingRecipeEdit
        }
    }

    func acceptAllPendingRecipeEditChanges() {
        guard let pendingRecipeEdit else {
            return
        }

        registerRecipeEditUndo()

        commitRecipeEdit(pendingRecipeEdit.proposedRecipe)
        self.pendingRecipeEdit = nil
    }

    func updateRecipeDuringPendingEdit(_ update: PendingDiffMarkdownUpdate) {
        guard var pendingRecipeEdit,
              let parsedRecipe = RecipeMarkdownRecipeParser.parse(update.markdown, framework: framework) else {
            return
        }

        pendingRecipeEdit.originalRecipe = parsedRecipe

        for edit in update.additions {
            guard let changeID = UUID(uuidString: edit.id),
                  let changeIndex = pendingRecipeEdit.changes.firstIndex(where: { $0.id == changeID }) else {
                continue
            }

            pendingRecipeEdit.changes[changeIndex].after = edit.text
        }

        self.pendingRecipeEdit = pendingRecipeEdit
        currentRecipe = parsedRecipe
    }

    private struct RecipeEditUndoSnapshot {
        var pendingRecipeEdit: RecipeEditPendingDiff?
        var recipeMarkdown: String
        var currentRecipe: GeneratedRecipe?
    }

    private func captureRecipeEditSnapshot() -> RecipeEditUndoSnapshot {
        RecipeEditUndoSnapshot(
            pendingRecipeEdit: pendingRecipeEdit,
            recipeMarkdown: recipeMarkdown,
            currentRecipe: currentRecipe
        )
    }

    private func restoreRecipeEditSnapshot(_ snapshot: RecipeEditUndoSnapshot) {
        pendingRecipeEdit = snapshot.pendingRecipeEdit
        recipeMarkdown = snapshot.recipeMarkdown
        currentRecipe = snapshot.currentRecipe
        generationRestorePoint = nil
        recipeEditReviewUndoRevision += 1
        onRecipeMarkdownChanged?(recipeMarkdown)
    }

    private func registerRecipeEditUndo() {
        let snapshot = captureRecipeEditSnapshot()
        recipeEditUndoManager.registerUndo(withTarget: self) { viewModel in
            let currentSnapshot = viewModel.captureRecipeEditSnapshot()
            viewModel.restoreRecipeEditSnapshot(snapshot)
            viewModel.registerRecipeEditUndoRestoring(to: currentSnapshot)
        }
        recipeEditUndoManager.setActionName("Review Recipe Change")
    }

    private func registerRecipeEditUndoRestoring(to snapshot: RecipeEditUndoSnapshot) {
        recipeEditUndoManager.registerUndo(withTarget: self) { viewModel in
            let currentSnapshot = viewModel.captureRecipeEditSnapshot()
            viewModel.restoreRecipeEditSnapshot(snapshot)
            viewModel.registerRecipeEditUndoRestoring(to: currentSnapshot)
        }
        recipeEditUndoManager.setActionName("Review Recipe Change")
    }

    private func persistSelectionsAndRefreshPreview() {
        onSelectionsChanged?(selections)

        if selections.ingredientMakeup.isEmpty {
            if selections.normalizedCustomPrompt.isEmpty {
                resetPreviewAndClearDocument()
            }
            return
        }

        if selections.ingredientMakeup != lastGeneratedMakeup,
           !generationService.usesExplicitGenerateTrigger {
            holdGenerationRestorePoint()
            cancelActiveGeneration()
            currentRecipe = nil
            pendingRecipeEdit = nil
            setRecipeMarkdown("")
        }
    }

    private func resetPreviewAndClearDocument() {
        cancelActiveGeneration()
        generationRestorePoint = nil
        lastGeneratedSelections = nil
        currentRecipe = nil
        pendingRecipeEdit = nil
        setRecipeMarkdown("")
        onRecipeDocumentCleared?()
    }

    private func cancelActiveGeneration() {
        debounceTask?.cancel()
        makeupDebounceTask?.cancel()
        generationRequestID += 1
        isGenerating = false
        lastStreamRenderInstant = nil
    }

    private func scheduleGenerationIfMakeupChanged(debounced: Bool = false) {
        guard !generationService.usesExplicitGenerateTrigger else {
            return
        }

        if debounced {
            makeupDebounceTask?.cancel()
            makeupDebounceTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(300))
                } catch {
                    return
                }

                guard let self else {
                    return
                }

                self.scheduleGenerationIfMakeupChanged()
            }
            return
        }

        guard !selections.ingredientMakeup.isEmpty,
              selections.ingredientMakeup != lastGeneratedMakeup else {
            return
        }

        scheduleGeneration()
    }

    func scheduleGeneration(force: Bool = false) {
        guard acceptsPrompt(selections.customPrompt) else { return }
        debounceTask?.cancel()
        activeEditPrompt = nil
        generationRequestID += 1
        let requestID = generationRequestID
        let framework = framework
        let selections = selections
        let forceGeneration = force

        debounceTask = Task { [weak self] in
            if !forceGeneration {
                do {
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    return
                }
            }

            guard let self, requestID == self.generationRequestID else {
                return
            }

            await self.performGeneration(
                requestID: requestID,
                framework: framework,
                selections: selections,
                force: forceGeneration
            )
        }
    }

    private func scheduleRecipeEdit(recipe: GeneratedRecipe, editPrompt: String) {
        debounceTask?.cancel()
        generationRestorePoint = nil
        activeEditPrompt = editPrompt
        generationRequestID += 1
        let requestID = generationRequestID
        let framework = framework
        let selections = selections

        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }

            guard let self, requestID == self.generationRequestID else {
                return
            }

            await self.performRecipeEdit(
                requestID: requestID,
                framework: framework,
                selections: selections,
                recipe: recipe,
                editPrompt: editPrompt
            )
        }
    }

    private func performGeneration(
        requestID: Int,
        framework: RecipeFramework,
        selections: RecipeSelections,
        force: Bool
    ) async {
        guard requestID == generationRequestID else {
            return
        }

        if generationService.lastAvailability == nil {
            await mlxSetup.refreshAvailability()
        }

        guard requestID == generationRequestID else {
            return
        }

        errorMessage = nil

        guard selections.hasGenerationInput else {
            isGenerating = false
            return
        }

        if !force {
            guard !selections.ingredientMakeup.isEmpty,
                  selections.ingredientMakeup != lastGeneratedMakeup else {
                isGenerating = false
                return
            }
        }

        if mlxSetup.modelAvailability != nil {
            isGenerating = false
            return
        }

        isGenerating = true
        lastStreamRenderInstant = nil
        holdGenerationRestorePoint()
        pendingRecipeEdit = nil

        do {
            let recipe = try await generationService.generateRecipe(
                framework: framework,
                selections: selections
            ) { [weak self] partialRecipe in
                Task { @MainActor in
                    self?.renderStreamingPreview(
                        partialRecipe: partialRecipe,
                        requestID: requestID,
                        framework: framework
                    )
                }
            }

            guard requestID == generationRequestID else {
                return
            }

            let renderedMarkdown = RecipeMarkdownRenderer.render(
                recipe: recipe,
                framework: framework
            )
            generationRestorePoint = nil
            var committedRecipe = recipe
            committedRecipe.syncIngredientsFromEntries()
            currentRecipe = committedRecipe
            setRecipeMarkdown(renderedMarkdown, structuredRecipe: committedRecipe)
            lastGeneratedSelections = selections
            onRecipeGenerated?(committedRecipe, renderedMarkdown)
            isGenerating = false
        } catch {
            guard requestID == generationRequestID else {
                return
            }

            guard !(error is CancellationError) else {
                stopGeneration()
                return
            }

            isGenerating = false
            errorMessage = Self.userFacingGenerationError(error)
        }
    }

    private func performRecipeEdit(
        requestID: Int,
        framework: RecipeFramework,
        selections: RecipeSelections,
        recipe: GeneratedRecipe,
        editPrompt: String
    ) async {
        guard requestID == generationRequestID else {
            return
        }

        if generationService.lastAvailability == nil {
            await mlxSetup.refreshAvailability()
        }

        guard requestID == generationRequestID else {
            return
        }

        errorMessage = nil

        guard mlxSetup.modelAvailability == nil else {
            isGenerating = false
            return
        }

        isGenerating = true
        lastStreamRenderInstant = nil

        do {
            let patch = try await generationService.editRecipe(
                recipe,
                framework: framework,
                editPrompt: editPrompt
            )

            guard requestID == generationRequestID else {
                return
            }

            if var existingPendingEdit = pendingRecipeEdit, existingPendingEdit.hasChanges {
                existingPendingEdit.changes.append(contentsOf: patch.changes)
                existingPendingEdit.proposedRecipe = Self.recipe(
                    byApplying: existingPendingEdit.changes,
                    to: existingPendingEdit.originalRecipe
                )
                pendingRecipeEdit = existingPendingEdit
            } else {
                pendingRecipeEdit = RecipeEditPendingDiff(
                    originalRecipe: recipe,
                    proposedRecipe: patch.recipe,
                    changes: patch.changes
                )
            }
            isGenerating = false
        } catch {
            guard requestID == generationRequestID else {
                return
            }

            guard !(error is CancellationError) else {
                stopGeneration()
                return
            }

            isGenerating = false
            errorMessage = Self.userFacingGenerationError(error)
        }
    }

    func updateRecipeMarkdown(
        _ markdown: String,
        preservedIngredientEntries: [GeneratedIngredient] = []
    ) {
        if !isGenerating { generationRestorePoint = nil }
        recipeMarkdown = markdown
        guard var parsed = RecipeMarkdownRecipeParser.parse(markdown, framework: framework) else {
            onRecipeMarkdownChanged?(markdown)
            return
        }

        let preserved = GeneratedIngredient.sanitized(preservedIngredientEntries)
        let inMemory = GeneratedIngredient.sanitized(currentRecipe?.ingredientEntries ?? [])
        if !preserved.isEmpty {
            parsed.applyStructuredIngredientEntries(preserved)
        } else if !inMemory.isEmpty {
            parsed.applyStructuredIngredientEntries(inMemory)
        }

        currentRecipe = parsed
        onRecipeMarkdownChanged?(markdown)
    }

    private func setRecipeMarkdown(_ markdown: String, structuredRecipe: GeneratedRecipe? = nil) {
        recipeMarkdown = markdown
        guard var parsed = RecipeMarkdownRecipeParser.parse(markdown, framework: framework) else {
            onRecipeMarkdownChanged?(markdown)
            return
        }

        if let structuredRecipe,
           !GeneratedIngredient.sanitized(structuredRecipe.ingredientEntries).isEmpty {
            parsed.applyStructuredIngredientEntries(structuredRecipe.ingredientEntries)
        }

        currentRecipe = parsed
        onRecipeMarkdownChanged?(markdown)
    }

    private static func recipe(
        byApplying changes: [RecipeEditAppliedChange],
        to recipe: GeneratedRecipe
    ) -> GeneratedRecipe {
        changes.reduce(recipe) { partialRecipe, change in
            RecipeEditToolCallApplier.apply(change, to: partialRecipe)
        }
    }

    private func commitRecipeEdit(_ recipe: GeneratedRecipe) {
        let renderedMarkdown = RecipeMarkdownRenderer.render(
            recipe: recipe,
            framework: framework
        )

        var committedRecipe = recipe
        committedRecipe.syncIngredientsFromEntries()
        currentRecipe = committedRecipe
        setRecipeMarkdown(renderedMarkdown, structuredRecipe: committedRecipe)
        lastGeneratedSelections = selections
        onRecipeGenerated?(committedRecipe, renderedMarkdown)
    }

    private func syncPreviewMessage() {
        errorMessage = mlxSetup.modelAvailability
    }

    private func renderStreamingPreview(
        partialRecipe: GeneratedRecipe,
        requestID: Int,
        framework: RecipeFramework
    ) {
        guard requestID == generationRequestID, isGenerating else {
            return
        }

        let now = ContinuousClock.now
        if let lastStreamRenderInstant,
           now - lastStreamRenderInstant < .milliseconds(120) {
            return
        }
        lastStreamRenderInstant = now

        var recipeForRender = partialRecipe
        recipeForRender.syncIngredientsFromEntries()

        setRecipeMarkdown(
            RecipeMarkdownRenderer.render(
                recipe: recipeForRender,
                framework: framework
            ),
            structuredRecipe: recipeForRender
        )
    }

    private static func userFacingGenerationError(_ error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }

        return "Recipe generation failed. Try again from the builder panel."
    }
}

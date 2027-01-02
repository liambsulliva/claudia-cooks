//
//  RecipeBuilderViewModel.swift
//  claudia-cooks
//

import Foundation
import Observation

@MainActor
protocol RecipeStreamingEditProviding: AnyObject {
    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult
}

@MainActor
protocol RecipeIngredientPrewarmProviding: AnyObject {
    //* true while the prompt field is being typed in, which is when a prompt is read on battery
    var isPromptActive: Bool { get set }
    func prewarmIfNeeded(for framework: RecipeFramework, selections: RecipeSelections)
    func prewarmEditIfNeeded(of recipe: GeneratedRecipe, framework: RecipeFramework, selections: RecipeSelections)
}

//* keeps the answer for the last input, for work a view asks for on every redraw
private final class LastResult<Input: Equatable, Output> {
    private var last: (input: Input, output: Output)?

    func value(for input: Input, make: (Input) -> Output) -> Output {
        if let last, last.input == input { return last.output }
        let output = make(input)
        last = (input, output)
        return output
    }
}

@MainActor
@Observable
final class RecipeBuilderViewModel {
    private(set) var framework: RecipeFramework
    var selections: RecipeSelections {
        didSet {
            if selections.customPrompt != oldValue.customPrompt {
                promptDraft = Self.promptDraft(from: selections)
            }
        }
    }
    var recipeMarkdown: String
    var currentRecipe: GeneratedRecipe?
    @ObservationIgnored private let unitSystem = LastResult<GeneratedRecipe, CookingMeasurementSystem?>()
    @ObservationIgnored private let mixedUnits = LastResult<GeneratedRecipe, Bool>()
    @ObservationIgnored private let pageLanguage = LastResult<GeneratedRecipe, RecipeGenerationLanguage?>()
    var pendingRecipeEdit: RecipeEditPendingDiff? {
        didSet { saveReview() }
    }
    //* the import this page is waiting for or streaming in
    private(set) var recipeImport: RecipeImportProgress?
    //* true until the window has opened the model setup
    var asksForModel = false
    /// Bumped when undo, redo, a unit switch or a servings change replaces the recipe, so the preview reloads in place.
    private(set) var recipeEditReviewUndoRevision = 0
    //* bumped when a generation finishes, which is the one time the paper's scene plays its intro
    private(set) var recipeIntroRevision = 0
    @ObservationIgnored private var consumedRecipeIntroRevision = 0
    //* true from the moment a request is sent until its result is in
    var isGenerating = false {
        didSet {
            if !isGenerating {
                hasFirstText = false
                saveReview()
            }
        }
    }
    private var hasFirstText = false
    var errorMessage: String?
    var promptError: RecipePromptError?
    private(set) var rejectedTag: UUID?
    //* what the dock's field holds before it is sent, kept here so each recipe has its own
    var promptDraft: String {
        didSet {
            // a typed request can name the recipe's language, so the warmed prompt has to change with it
            if Self.isBlank(promptDraft) != Self.isBlank(oldValue) {
                prewarmSelectionsIfNeeded()
            }
            if promptDraft != oldValue, holdsDraft { onDraftChanged?(acceptedSelections) }
        }
    }
    var editPromptDraft = "" {
        didSet {
            guard Self.isBlank(editPromptDraft) else { return }
            holdsGivenBackEdits = false
            editPromptDraftLimit = RecipeSelections.maxEditPromptLength
        }
    }
    //* true until edits given back after a crash are sent or cleared, since nothing else keeps them
    private var holdsGivenBackEdits = false
    //* higher while the draft holds edits that were given back, which can be longer together than one edit may be
    private(set) var editPromptDraftLimit = RecipeSelections.maxEditPromptLength
    private(set) var editQueue = RecipeEditPromptQueue()
    private(set) var activeEditPrompt: String?
    private(set) var showsNoChangesNotice = false
    @ObservationIgnored var noChangesNoticeDuration: Duration = .seconds(3)

    var hasPendingRecipeEdit: Bool {
        pendingRecipeEdit?.hasChanges == true
    }

    //* a request was sent, and the model is loading, reading it or busy with another recipe
    var isWaitingForText: Bool {
        isGenerating && !hasFirstText
    }

    var canReviewPendingRecipeEdit: Bool {
        hasPendingRecipeEdit && !isGenerating && editQueue.isEmpty
    }

    //* true from the first edit prompt until its changes are all accepted or rejected
    var isEditSessionActive: Bool {
        activeEditPrompt != nil || !editQueue.isEmpty || hasPendingRecipeEdit
    }

    //* the dock takes edit prompts while this holds, and generation prompts otherwise
    var acceptsEditPrompts: Bool {
        if isGenerating || isEditSessionActive {
            return true
        }
        return currentRecipe?.hasMinimumRecipeContent == true && !hasStaleSelections
    }

    var canSendEditPrompt: Bool {
        !isGenerating || !editQueue.isFull
    }

    var canSwitchRecipeUnits: Bool {
        !isGenerating && !isEditSessionActive
    }

    var canScaleRecipeServings: Bool {
        canSwitchRecipeUnits && promptError == nil
    }

    //* the units the paper's amounts are in, or nil when it has none to tell by or mixes both
    var recipeMeasurementSystem: CookingMeasurementSystem? {
        if let system = adjustmentOnPaper?.system { return system }
        return isRecipeInMixedUnits ? nil : currentRecipe.flatMap { unitSystem.value(for: $0, make: RecipeUnitConverter.system) }
    }

    //* true while the paper has amounts or temperatures in both systems, so neither side of the toggle is on
    var isRecipeInMixedUnits: Bool {
        !isGenerating && adjustmentOnPaper?.system == nil && currentRecipe.map { mixedUnits.value(for: $0, make: RecipeUnitConverter.isMixed) } == true
    }

    var recipeServings: Int? {
        currentRecipe?.servingCount
    }

    //* the servings the recipe was written for, before any scaling
    var originalRecipeServings: Int? {
        adjustmentOnPaper?.origin.recipe.servingCount ?? recipeServings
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
    //* text an undo put back on a page that doesn't read as a recipe, which still has to reach its file
    @ObservationIgnored var onRecipeTextRestored: ((String) -> Void)?
    @ObservationIgnored var onRecipeDocumentCleared: (() -> Void)?
    @ObservationIgnored var onSelectionsChanged: ((RecipeSelections) -> Void)?
    @ObservationIgnored var onDraftChanged: ((RecipeSelections) -> Void)?
    @ObservationIgnored var onReviewChanged: ((RecipeEditPendingDiff?) -> Void)?
    //* gives nil when the import was stopped
    @ObservationIgnored var onImportFailed: ((RecipeImportError?) -> Void)?
    //* the changes in the recipe's file, which holds them until each one is decided
    @ObservationIgnored private var savedReview: RecipeEditPendingDiff?
    //* the page from before a translation, which a stop or a failure puts back
    @ObservationIgnored private var translationStart: RecipeEditUndoSnapshot?
    //* the framework of the page before an import, which the model can change
    @ObservationIgnored private var frameworkBeforeImport: RecipeFramework?
    var mlxSetup: MLXSetupViewModel
    @ObservationIgnored private let generationService: RecipeGenerationService
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var makeupDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var modelChangeObserver: NSObjectProtocol?
    @ObservationIgnored private var generationRequestID = 0
    @ObservationIgnored private var lastStreamRenderInstant: ContinuousClock.Instant?
    @ObservationIgnored private var streamRenderInterval = Duration.milliseconds(40)
    @ObservationIgnored private var lastGeneratedSelections: RecipeSelections?
    //* the chips and the recipe from before the open edit prompts, which the chips shown now are worked out from
    @ObservationIgnored private var editChips: EditChips?
    //* the last settled recipe, held from the moment a generation starts replacing it
    @ObservationIgnored private var generationRestorePoint: RecipeEditUndoSnapshot?
    //* the pre-edit pending diff, restored if a streaming edit is cancelled or fails
    @ObservationIgnored private var editRestorePendingDiff: RecipeEditPendingDiff?
    @ObservationIgnored private var hasEditRestorePendingDiff = false
    @ObservationIgnored private var noChangesNoticeTask: Task<Void, Never>?
    @ObservationIgnored private let typedNutritionKey: String?
    @ObservationIgnored private var hasTypedNutrition = false {
        didSet {
            guard let typedNutritionKey, oldValue != hasTypedNutrition else { return }
            if hasTypedNutrition {
                UserDefaults.standard.set(true, forKey: typedNutritionKey)
            } else {
                UserDefaults.standard.removeObject(forKey: typedNutritionKey)
            }
        }
    }
    private var adjustment: RecipeAdjustment?
    //* false while another recipe is on screen, when only the model work already asked for goes on
    @ObservationIgnored private var isOpen = true
    @ObservationIgnored private var shownAvailabilityMessage: String?
    @ObservationIgnored private let recipeEditUndoManager: UndoManager = {
        let manager = UndoManager()
        manager.levelsOfUndo = 200
        return manager
    }()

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
        recipeID: UUID? = nil,
        initialSelections: RecipeSelections = RecipeSelections(),
        initialMarkdown: String? = nil,
        hadPersistedGeneratedRecipe: Bool = false,
        generationService: RecipeGenerationService? = nil,
        mlxSetup: MLXSetupViewModel? = nil
    ) {
        let service = generationService ?? RecipeGenerationService()
        let setup = mlxSetup ?? MLXSetupViewModel(generationService: service)

        typedNutritionKey = recipeID.map { "typedNutrition." + $0.uuidString }
        self.framework = framework
        self.selections = initialSelections
        self.promptDraft = Self.promptDraft(from: initialSelections)
        self.generationService = service
        self.mlxSetup = setup
        self.recipeMarkdown = initialMarkdown ?? ""
        self.currentRecipe = initialMarkdown.flatMap {
            RecipeMarkdownRecipeParser.parse($0, framework: framework)
        }
        self.lastGeneratedSelections = hadPersistedGeneratedRecipe ? initialSelections : nil

        if let typedNutritionKey { hasTypedNutrition = UserDefaults.standard.bool(forKey: typedNutritionKey) }
        setup.onModelReady = { [weak self] in
            self?.modelDidBecomeReady()
        }

        modelChangeObserver = NotificationCenter.default.addObserver(
            forName: .activeModelSelectionDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isOpen else {
                    return
                }
                Task { @MainActor in
                    await self.mlxSetup.refreshAvailability()
                    self.syncPreviewMessage()
                    if self.mlxSetup.modelAvailability == nil {
                        self.prewarmSelectionsIfNeeded(for: self.framework)
                    }
                }
            }
        }

        Task {
            await setup.refreshAvailability()
            self.syncPreviewMessage()
            if self.mlxSetup.modelAvailability == nil {
                self.prewarmSelectionsIfNeeded(for: self.framework)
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

    var isBusy: Bool {
        isGenerating || isEditSessionActive || recipeImport != nil
    }

    func modelDidBecomeReady() {
        guard !isGenerating, recipeImport == nil, !generationService.usesExplicitGenerateTrigger, !selections.ingredientMakeup.isEmpty else {
            return
        }
        scheduleGenerationIfMakeupChanged()
    }

    func didOpen() {
        isOpen = true
        // an error from work that ran in the background stays up, and only an old setup message is refreshed
        if errorMessage == shownAvailabilityMessage {
            syncPreviewMessage()
        }
        prewarmSelectionsIfNeeded()
    }

    func didClose() {
        isOpen = false
    }

    //* stops everything for a recipe that is gone, and lets no late result save it again
    func discard() {
        onRecipeGenerated = nil
        onRecipeMarkdownChanged = nil
        onRecipeTextRestored = nil
        onRecipeDocumentCleared = nil
        onSelectionsChanged = nil
        onDraftChanged = nil
        onReviewChanged = nil
        onImportFailed = nil
        recipeImport = nil
        isOpen = false
        cancelActiveGeneration()
        noChangesNoticeTask?.cancel()
    }

    private static func promptDraft(from selections: RecipeSelections) -> String {
        String(selections.customPrompt.prefix(RecipeSelections.maxGenerationPromptLength))
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    //* the model reads what it can of the next prompt once its field is tapped
    func promptFieldDidChange(isActive: Bool) {
        (generationService as? any RecipeIngredientPrewarmProviding)?.isPromptActive = isActive
        if isActive { prewarmSelectionsIfNeeded() }
    }

    private func prewarmSelectionsIfNeeded(for targetFramework: RecipeFramework? = nil) {
        guard isOpen, mlxSetup.modelAvailability == nil, !isBusy else {
            return
        }
        let resolvedFramework = targetFramework ?? framework
        if let prewarmService = generationService as? any RecipeIngredientPrewarmProviding {
            if prewarmService.isPromptActive, acceptsEditPrompts, let currentRecipe {
                let recipe = pendingRecipeEdit?.proposedRecipe ?? currentRecipe
                return prewarmService.prewarmEditIfNeeded(of: recipe, framework: resolvedFramework, selections: selections)
            }
            var upcoming = selections
            upcoming.customPrompt = promptDraft
            prewarmService.prewarmIfNeeded(for: resolvedFramework, selections: upcoming)
        } else {
            generationService.prewarmIfNeeded(for: resolvedFramework)
        }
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
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    func setOtherText(_ text: String, for category: IngredientCategory) {
        selections.setOtherText(text, for: category)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged(debounced: true)
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    @discardableResult
    func addCustomIngredient(_ text: String, in category: IngredientCategory, keeping kept: [String] = []) -> Bool {
        guard selections.addCustomItem(text, in: category, keeping: kept) else {
            if !selections.canAddCustomItem(in: category, keeping: kept) { rejectedTag = UUID() }
            return false
        }

        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
        return true
    }

    func toggleKeptIngredient(_ item: String, in category: IngredientCategory) {
        applyTagChange { $0.toggleKeptItem(item, in: category, generated: lastGeneratedSelections) }
    }

    func removeCustomIngredient(_ item: String, in category: IngredientCategory) {
        // an unpicked kept ingredient isn't in the recipe, so removing it must not save or regenerate anything
        guard selections.hasCustomItem(item, in: category) else { return }
        selections.removeCustomItem(item, in: category)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    func removeActiveIngredient(_ item: ActiveIngredientItem) {
        selections.removeActiveIngredient(item)
        persistSelectionsAndRefreshPreview()
        scheduleGenerationIfMakeupChanged()
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    func clearAllIngredients() {
        selections.clearAllIngredients()
        persistSelectionsAndRefreshPreview()
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    //* puts the ingredients back to the ones the recipe was generated from, and keeps the prompt
    func resetSelectionsToGeneratedRecipe() {
        guard hasStaleSelections, let lastGeneratedSelections else {
            return
        }

        selections.selectedOptions = lastGeneratedSelections.selectedOptions
        selections.otherText = lastGeneratedSelections.otherText
        persistSelectionsAndRefreshPreview()
        if generationService.usesExplicitGenerateTrigger {
            prewarmSelectionsIfNeeded()
        }
    }

    /// Stops the active request, clears the queue and puts back the recipe a generation was replacing.
    /// A stopped edit prompt goes back to the draft, and the changes from earlier prompts stay pending.
    @discardableResult
    func stopGeneration() -> String? {
        if recipeImport != nil {
            endImport(with: nil)
            return nil
        }
        guard isGenerating else { return nil }
        let stoppedEditPrompt = translationStart == nil ? activeEditPrompt : nil
        cancelActiveGeneration()
        if let start = translationStart { restoreTranslationStart(start) }
        if let generationRestorePoint {
            restoreRecipeEditSnapshot(generationRestorePoint)
        }
        if hasEditRestorePendingDiff {
            pendingRecipeEdit = editRestorePendingDiff
            editRestorePendingDiff = nil
            hasEditRestorePendingDiff = false
        }
        if let stoppedEditPrompt {
            returnEditPromptToDraft(stoppedEditPrompt)
        }
        followEditWithChips()
        return stoppedEditPrompt
    }

    private func holdGenerationRestorePoint() {
        generationRestorePoint = generationRestorePoint ?? captureRecipeEditSnapshot()
    }

    //* returns true once for the generation that just finished, so a fresh sheet plays its intro and later loads open settled
    func consumeRecipeIntro() -> Bool {
        guard consumedRecipeIntroRevision != recipeIntroRevision else {
            return false
        }
        consumedRecipeIntroRevision = recipeIntroRevision
        return true
    }

    func loadRecipeState(
        selections newSelections: RecipeSelections,
        hadPersistedGeneratedRecipe: Bool
    ) {
        debounceTask?.cancel()
        makeupDebounceTask?.cancel()
        generationRequestID += 1
        consumedRecipeIntroRevision = recipeIntroRevision
        isGenerating = false
        generationRestorePoint = nil
        editRestorePendingDiff = nil
        hasEditRestorePendingDiff = false
        errorMessage = nil
        editQueue.removeAll()
        activeEditPrompt = nil
        editChips = nil
        dropRecipeHistory()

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
        guard !isGenerating, recipeImport == nil else { return }
        let capped = String(prompt.prefix(RecipeSelections.maxGenerationPromptLength))
        let trimmed = capped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard acceptsPrompt(trimmed) else { return }
        holdGenerationRestorePoint()
        pendingRecipeEdit = nil
        editRestorePendingDiff = nil
        hasEditRestorePendingDiff = false
        editQueue.removeAll()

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

    //* runs the prompt at once when the model is idle, and queues it behind the running one otherwise
    @discardableResult
    func submitRecipeEditPrompt(_ prompt: String) -> Bool {
        let capped = String(prompt.prefix(RecipeSelections.maxEditPromptLength))
        let editPrompt = capped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !editPrompt.isEmpty, acceptsEditPrompt(editPrompt) else {
            return false
        }

        if isGenerating {
            return editQueue.append(editPrompt)
        }

        guard currentRecipe?.hasMinimumRecipeContent == true else {
            return false
        }
        //! an edit starts from the last page that read as a recipe, and accepting it would replace what was typed since
        guard hasPendingRecipeEdit || RecipeMarkdownRecipeParser.parse(recipeMarkdown, framework: framework) != nil else {
            errorMessage = "Add at least one ingredient and one step before you ask for a change."
            return false
        }

        syncPreviewMessage()
        startRecipeEdit(editPrompt)
        return true
    }

    // MARK: - Picking up after the app was closed

    //* `page` is the saved text the prompt was sent on
    func unfinishedPrompt(for recipeID: UUID, page: String?) -> UnfinishedPrompt? {
        guard isGenerating, recipeImport == nil else { return nil }
        let kind: UnfinishedPrompt.Kind = activeEditPrompt == nil ? .write : translationStart == nil ? .edit : .translate
        return UnfinishedPrompt(recipeID: recipeID, kind: kind, text: activeEditPrompt ?? "", queuedEdits: editQueue.items.map(\.text), page: page)
    }

    func givenBackEdits(for recipeID: UUID) -> UnfinishedPrompt? {
        guard holdsGivenBackEdits else { return nil }
        return UnfinishedPrompt(recipeID: recipeID, kind: .draft, text: editPromptDraft, queuedEdits: [], page: nil)
    }

    func resume(_ prompt: UnfinishedPrompt) {
        guard prompt.kind == .draft || (!isGenerating && recipeImport == nil) else { return }
        switch prompt.kind {
        case .draft:
            return returnToDraft(prompt)
        case .write:
            submitRecipePrompt(selections.customPrompt)
        case .edit:
            submitRecipeEditPrompt(prompt.text)
        case .translate:
            if canTranslateRecipe { startTranslation(prompt.text) }
        }
        guard isGenerating else { return returnToDraft(prompt) }
        for edit in prompt.queuedEdits { submitRecipeEditPrompt(edit) }
    }

    //* keeps the edits of a prompt that isn't sent again, while a new recipe's prompt is already in its own draft
    func returnToDraft(_ prompt: UnfinishedPrompt) {
        let edits = ([.edit, .draft].contains(prompt.kind) ? [prompt.text] : []) + prompt.queuedEdits
        guard !edits.allSatisfy(Self.isBlank) else { return }
        putInEditDraft(edits + [editPromptDraft])
        holdsGivenBackEdits = true
    }

    //* one edit to a line, with room in the field for all of them
    private func putInEditDraft(_ edits: [String]) {
        editPromptDraft = edits.filter { !Self.isBlank($0) }.joined(separator: "\n")
        editPromptDraftLimit = max(RecipeSelections.maxEditPromptLength, editPromptDraft.count)
    }

    //* edits that were given back go out one by one, and those that don't fit in the queue stay in the draft
    func submitEditPromptDraft() {
        let isLong = editPromptDraft.count > RecipeSelections.maxEditPromptLength
        var edits = isLong ? editPromptDraft.split(separator: "\n").map(String.init).filter { !Self.isBlank($0) } : [editPromptDraft]
        let count = edits.count
        while let edit = edits.first, submitRecipeEditPrompt(edit) { edits.removeFirst() }
        guard edits.count < count else { return }
        putInEditDraft(edits)
    }

    func removeQueuedEditPrompt(_ id: UUID) {
        editQueue.remove(id)
    }

    //* pulls a queued prompt into the draft, and a draft with text takes that prompt's place
    func editQueuedEditPrompt(_ id: UUID) {
        let typed = editPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        // several edits don't fit in one place of the line, so they stay in the draft
        let isLong = typed.count > RecipeSelections.maxEditPromptLength
        guard acceptsEditPrompt(typed), let text = editQueue.take(id, replacingWith: isLong ? "" : typed) else {
            return
        }
        putInEditDraft(isLong ? [text, typed] : [text])
    }

    func acceptPendingRecipeEditChange(_ changeID: UUID) {
        guard canReviewPendingRecipeEdit, var review = pendingRecipeEdit else {
            return
        }

        let snapshot = captureReviewSnapshot()
        guard review.accept(changeID) else {
            return
        }

        registerRecipeEditUndo(restoring: snapshot)
        let recipe = reviewedRecipe(review.acceptedRecipe, in: review)
        if let macros = recipe.macros, macros != review.acceptedRecipe.macros {
            review.updateAcceptedNutrition(macros)
        }
        commitRecipeEdit(recipe)
        pendingRecipeEdit = review.hasChanges ? review : nil
        followEditWithChips()
    }

    func denyPendingRecipeEditChange(_ changeID: UUID) {
        guard canReviewPendingRecipeEdit, var review = pendingRecipeEdit else {
            return
        }

        let snapshot = captureReviewSnapshot()
        guard review.reject(changeID) else {
            return
        }

        registerRecipeEditUndo(restoring: snapshot)
        pendingRecipeEdit = review.hasChanges ? review : nil
        followEditWithChips()
    }

    func acceptAllPendingRecipeEditChanges() {
        guard canReviewPendingRecipeEdit, let review = pendingRecipeEdit else {
            return
        }

        registerRecipeEditUndo(restoring: captureReviewSnapshot())
        commitRecipeEdit(reviewedRecipe(review.proposedRecipe, in: review))
        pendingRecipeEdit = nil
        followEditWithChips()
    }

    func rejectAllPendingRecipeEditChanges() {
        guard canReviewPendingRecipeEdit else {
            return
        }

        registerRecipeEditUndo(restoring: captureReviewSnapshot())
        pendingRecipeEdit = nil
        followEditWithChips()
    }

    //* converts the paper, or puts back the text from before the last switch while its result is still shown
    func switchRecipeUnits(to system: CookingMeasurementSystem) {
        guard canSwitchRecipeUnits, promptError == nil, let recipe = recipeOnPaper,
              var next = adjustmentOnPaper ?? newAdjustment(of: recipe), next.system != system else {
            return
        }

        if next.system == nil {
            let written = next.origin.recipe
            guard RecipeUnitConverter.convert(written, to: system) != written else {
                return
            }
            // a recipe written in both systems has no side to put back, so each switch converts it from the text as written
            let other: CookingMeasurementSystem = system == .metric ? .usCustomary : .metric
            next.origin.system = RecipeUnitConverter.convert(written, to: other) == written ? other : nil
        }
        next.system = system
        apply(next)
    }

    //* scales the paper's ingredients, always from the recipe as written, so no rounding builds up between changes
    func scaleRecipeServings(to servings: Int) {
        guard canScaleRecipeServings, servings > 0, let recipe = recipeOnPaper, recipe.servingCount != servings,
              var next = adjustmentOnPaper ?? newAdjustment(of: recipe) else {
            return
        }

        next.servings = servings
        apply(next)
    }

    private var adjustmentOnPaper: RecipeAdjustment? {
        adjustment.flatMap { isOnPaper($0.markdown) ? $0 : nil }
    }

    private func newAdjustment(of recipe: GeneratedRecipe) -> RecipeAdjustment? {
        currentRecipe.map {
            RecipeAdjustment(
                markdown: recipeMarkdown,
                origin: RecipeAdjustment.Origin(markdown: recipeMarkdown, currentRecipe: $0, recipe: recipe),
                servings: recipe.servingCount
            )
        }
    }

    private func apply(_ next: RecipeAdjustment) {
        let origin = next.origin
        registerRecipeEditUndo(restoring: captureRecipeEditSnapshot())
        if next.isOrigin {
            restoreRecipeEditSnapshot(RecipeEditUndoSnapshot(
                pendingRecipeEdit: nil, recipeMarkdown: origin.markdown, currentRecipe: origin.currentRecipe,
                hasTypedNutrition: hasTypedNutrition
            ))
            onRecipeGenerated?(origin.currentRecipe, origin.markdown)
        } else {
            commitRecipeEdit(Self.adjustedRecipe(next), adjusting: next)
            recipeEditReviewUndoRevision += 1
        }
        adjustment = next
        adjustment?.markdown = recipeMarkdown
    }

    private static func adjustedRecipe(_ next: RecipeAdjustment) -> GeneratedRecipe {
        let origin = next.origin
        var recipe = origin.recipe
        if let servings = next.servings {
            recipe = RecipeServingsScaler.scale(recipe, to: servings)
        }
        if let system = next.system, system != origin.system {
            recipe = RecipeUnitConverter.convert(recipe, to: system)
        }
        return recipe
    }

    //* what a relaunch needs to go back to the text as written, or nil while the paper shows that text
    var recipeOriginal: RecipeOriginal? {
        guard let adjustment = adjustmentOnPaper, !adjustment.isOrigin else {
            return nil
        }
        return RecipeOriginal(markdown: adjustment.origin.markdown, system: adjustment.origin.system, shownSystem: adjustment.system)
    }

    //* takes back the text as written from a saved file, unless the paper no longer reads as what that text scales to
    func restoreOriginal(_ original: RecipeOriginal?) {
        guard let original, adjustmentOnPaper == nil, let current = currentRecipe,
              var written = RecipeMarkdownRecipeParser.parse(original.markdown, framework: framework) else {
            return
        }
        written.applyStructuredIngredientEntries(Self.entries(for: written.ingredients, stored: current.ingredientEntries))
        let next = RecipeAdjustment(
            markdown: recipeMarkdown,
            origin: RecipeAdjustment.Origin(markdown: original.markdown, currentRecipe: written, recipe: written, system: original.system),
            system: original.shownSystem,
            servings: current.servingCount
        )
        guard !next.isOrigin,
              RecipeMarkdownFrontmatter.hasSameBody(rendered(Self.adjustedRecipe(next)).markdown, recipeMarkdown) else {
            return
        }
        adjustment = next
    }

    //* the current recipe, with the paper's own ingredient lines when typing has moved them off the stored entries
    private var recipeOnPaper: GeneratedRecipe? {
        //! a page that doesn't read as a recipe keeps its text, which the recipe it used to be would replace
        guard var recipe = currentRecipe,
              let typed = RecipeMarkdownRecipeParser.parse(recipeMarkdown, framework: framework)?.ingredients else {
            return nil
        }
        if typed != recipe.markdownIngredientLines || recipe.ingredientEntries.isEmpty {
            recipe.applyStructuredIngredientEntries(Self.entries(for: typed, stored: recipe.ingredientEntries))
        }
        return recipe
    }

    private func isOnPaper(_ markdown: String) -> Bool {
        markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            == recipeMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    //* undo steps and the kept original belong to one recipe text, so both go when it's replaced
    private func dropRecipeHistory() {
        recipeEditUndoManager.removeAllActions()
        adjustment = nil
    }

    private func acceptsEditPrompt(_ prompt: String) -> Bool {
        do {
            try RecipePromptError.validate(prompt)
            promptError = nil
            return true
        } catch {
            promptError = error
            return false
        }
    }

    private func returnEditPromptToDraft(_ prompt: String) {
        putInEditDraft([prompt, editPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    private func showNoChangesNotice() {
        noChangesNoticeTask?.cancel()
        showsNoChangesNotice = true
        let duration = noChangesNoticeDuration
        noChangesNoticeTask = Task { [weak self] in
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }
            self?.showsNoChangesNotice = false
        }
    }

    private struct RecipeEditUndoSnapshot {
        var pendingRecipeEdit: RecipeEditPendingDiff?
        var recipeMarkdown: String
        var currentRecipe: GeneratedRecipe?
        var adjustment: RecipeAdjustment?
        var hasTypedNutrition = false
        //* set for a review step, which moves the chips along with the recipe
        var chips: ReviewChips?
    }

    private struct ReviewChips {
        var selections: RecipeSelections
        var generated: RecipeSelections?
        var editChips: EditChips?
    }

    //* the text a unit switch or servings change left on the paper, with the recipe from before any of them
    private struct RecipeAdjustment {
        struct Origin {
            var markdown: String
            var currentRecipe: GeneratedRecipe
            //* the same recipe, with ingredient lines typed on the paper
            var recipe: GeneratedRecipe
            var system: CookingMeasurementSystem?
        }

        var markdown: String
        var origin: Origin
        var system: CookingMeasurementSystem?
        var servings: Int?

        var isOrigin: Bool {
            system == origin.system && servings == origin.recipe.servingCount
        }
    }

    private func captureRecipeEditSnapshot() -> RecipeEditUndoSnapshot {
        RecipeEditUndoSnapshot(
            pendingRecipeEdit: pendingRecipeEdit,
            recipeMarkdown: recipeMarkdown,
            currentRecipe: currentRecipe,
            adjustment: adjustment,
            hasTypedNutrition: hasTypedNutrition
        )
    }

    private func captureReviewSnapshot() -> RecipeEditUndoSnapshot {
        var snapshot = captureRecipeEditSnapshot()
        snapshot.chips = ReviewChips(selections: selections, generated: lastGeneratedSelections, editChips: editChips)
        return snapshot
    }

    private func restoreRecipeEditSnapshot(_ snapshot: RecipeEditUndoSnapshot) {
        if let chips = snapshot.chips {
            show(chips.selections)
            lastGeneratedSelections = chips.generated
            editChips = chips.editChips
        }
        pendingRecipeEdit = snapshot.pendingRecipeEdit
        recipeMarkdown = snapshot.recipeMarkdown
        currentRecipe = snapshot.currentRecipe
        adjustment = snapshot.adjustment
        hasTypedNutrition = snapshot.hasTypedNutrition
        generationRestorePoint = nil
        recipeEditReviewUndoRevision += 1
        onRecipeMarkdownChanged?(recipeMarkdown)
    }

    private func registerRecipeEditUndo(restoring snapshot: RecipeEditUndoSnapshot, named name: String = "Review Recipe Change") {
        recipeEditUndoManager.registerUndo(withTarget: self) { viewModel in
            let currentSnapshot = snapshot.chips == nil
                ? viewModel.captureRecipeEditSnapshot()
                : viewModel.captureReviewSnapshot()
            let savedSelections = viewModel.acceptedSelections
            viewModel.restoreRecipeEditSnapshot(snapshot)
            if viewModel.acceptedSelections != savedSelections {
                viewModel.onSelectionsChanged?(viewModel.acceptedSelections)
            }
            // an accepted change is already in the saved file, so the restored recipe replaces it there
            if snapshot.recipeMarkdown != currentSnapshot.recipeMarkdown {
                if let recipe = snapshot.currentRecipe {
                    viewModel.onRecipeGenerated?(recipe, snapshot.recipeMarkdown)
                } else {
                    viewModel.onRecipeTextRestored?(snapshot.recipeMarkdown)
                }
            }
            viewModel.registerRecipeEditUndo(restoring: currentSnapshot, named: name)
        }
        recipeEditUndoManager.setActionName(name)
    }

    // MARK: - Chips that follow an edit

    private struct EditChips {
        var selections: RecipeSelections
        var generated: RecipeSelections?
        let ingredients: [GeneratedIngredient]
        let language: RecipeGenerationLanguage?
    }

    //* true for a page with no recipe on it, whose typed request is saved before it's sent
    private var holdsDraft: Bool {
        !isGenerating && recipeImport == nil && Self.isBlank(recipeMarkdown)
    }

    //* the chips without any change still in review, which is what gets saved
    var acceptedSelections: RecipeSelections {
        guard let editChips, let currentRecipe else {
            var saved = selections
            if holdsDraft { saved.customPrompt = Self.isBlank(promptDraft) ? "" : promptDraft }
            return saved
        }
        return follow(editChips.selections, in: editChips, to: currentRecipe)
    }

    private func follow(_ start: RecipeSelections, in edit: EditChips, to recipe: GeneratedRecipe) -> RecipeSelections {
        // a translated recipe names the same foods in other words
        guard recipe.ingredientEntries != edit.ingredients, recipe.writtenLanguage() == edit.language else { return start }
        return IngredientChipChange.apply(
            to: start, from: edit.ingredients, to: recipe.ingredientEntries, categories: framework.applicableCategories
        )
    }

    private func holdEditChips(for recipe: GeneratedRecipe) {
        editChips = EditChips(
            selections: selections,
            generated: lastGeneratedSelections,
            ingredients: recipe.ingredientEntries,
            language: recipe.writtenLanguage()
        )
    }

    //* whether the running prompt asks for another language, which streams in with the ingredients before the steps
    private var isTranslating: Bool {
        guard let language = editChips?.language, let activeEditPrompt else { return false }
        return language.requested(in: activeEditPrompt).map { $0 != language } ?? false
    }

    //* adds and drops chips as the recipe on the paper gains and loses their foods, and lets go once the review is over
    private func followEditWithChips() {
        guard let edit = editChips, let recipe = pendingRecipeEdit?.proposedRecipe ?? currentRecipe else { return }
        show(follow(edit.selections, in: edit, to: recipe))
        // the recipe already has these changes, so they don't ask for Regenerate
        if let generated = edit.generated {
            lastGeneratedSelections = follow(generated, in: edit, to: recipe)
        } else if lastGeneratedSelections != nil {
            lastGeneratedSelections = selections
        }

        guard !isEditSessionActive else { return }
        editChips = nil
        if selections.ingredientMakeup != edit.selections.ingredientMakeup {
            onSelectionsChanged?(selections)
        }
    }

    private func show(_ chips: RecipeSelections) {
        guard chips.ingredientMakeup != selections.ingredientMakeup else { return }
        selections.selectedOptions = chips.selectedOptions
        selections.otherText = chips.otherText
    }

    private func persistSelectionsAndRefreshPreview() {
        // a chip clicked during a review is kept, whatever happens to the changes
        if editChips != nil, let recipe = pendingRecipeEdit?.proposedRecipe ?? currentRecipe {
            holdEditChips(for: recipe)
        }
        onSelectionsChanged?(acceptedSelections)

        // ingredient changes wait for Regenerate while edit prompts run or their changes are in review
        guard !isEditSessionActive, recipeImport == nil else {
            return
        }

        if selections.ingredientMakeup.isEmpty {
            // a recipe on the paper stays, so its selections can still be reset
            if selections.normalizedCustomPrompt.isEmpty, currentRecipe?.hasMinimumRecipeContent != true {
                resetPreviewAndClearDocument()
            }
            return
        }

        if selections.ingredientMakeup != lastGeneratedMakeup,
           !generationService.usesExplicitGenerateTrigger {
            holdGenerationRestorePoint()
            let queuedForNextRecipe = editQueue
            cancelActiveGeneration()
            editQueue = queuedForNextRecipe
            currentRecipe = nil
            pendingRecipeEdit = nil
            setRecipeMarkdown("")
        }
    }

    private func resetPreviewAndClearDocument() {
        cancelActiveGeneration()
        generationRestorePoint = nil
        editRestorePendingDiff = nil
        hasEditRestorePendingDiff = false
        lastGeneratedSelections = nil
        editChips = nil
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
        activeEditPrompt = nil
        editQueue.removeAll()
    }

    private func runNextQueuedEdit() {
        saveReview(beforeNextEdit: true)
        activeEditPrompt = nil
        guard let next = editQueue.popFirst() else {
            isGenerating = false
            return
        }
        startRecipeEdit(next)
    }

    private func scheduleGenerationIfMakeupChanged(debounced: Bool = false) {
        guard !generationService.usesExplicitGenerateTrigger, recipeImport == nil else {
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

        guard !isEditSessionActive,
              !selections.ingredientMakeup.isEmpty,
              selections.ingredientMakeup != lastGeneratedMakeup else {
            return
        }

        scheduleGeneration()
    }

    func scheduleGeneration(force: Bool = false) {
        guard acceptsPrompt(selections.customPrompt) else { return }
        makeupDebounceTask?.cancel()
        debounceTask?.cancel()
        activeEditPrompt = nil
        editChips = nil
        generationRequestID += 1
        let requestID = generationRequestID
        let framework = framework
        let selections = selections
        let forceGeneration = force
        // a request the user sent counts at once, so a second press can't send it again
        isGenerating = force
        hasFirstText = false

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

    private func startRecipeEdit(_ editPrompt: String) {
        debounceTask?.cancel()
        generationRestorePoint = nil
        dropRecipeHistory()
        if editChips == nil, let currentRecipe { holdEditChips(for: currentRecipe) }
        activeEditPrompt = editPrompt
        isGenerating = true
        hasFirstText = false
        lastStreamRenderInstant = nil
        generationRequestID += 1
        let requestID = generationRequestID

        debounceTask = Task { [weak self] in
            await self?.performRecipeEdit(requestID: requestID, editPrompt: editPrompt)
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

        errorMessage = nil

        guard selections.hasGenerationInput else {
            isGenerating = false
            editQueue.removeAll()
            return
        }

        if !force {
            guard !selections.ingredientMakeup.isEmpty,
                  selections.ingredientMakeup != lastGeneratedMakeup else {
                isGenerating = false
                editQueue.removeAll()
                return
            }
        }

        isGenerating = true
        if generationService.lastAvailability == nil {
            await mlxSetup.refreshAvailability()
        }

        guard requestID == generationRequestID else {
            return
        }

        guard mlxSetup.modelAvailability == nil else {
            stopGeneration()
            syncPreviewMessage()
            return
        }

        lastStreamRenderInstant = nil
        holdGenerationRestorePoint()
        pendingRecipeEdit = nil
        dropRecipeHistory()

        do {
            let recipe = try await ModelTextSignal.$onFirstText.withValue(firstTextHandler(for: requestID)) {
                try await generationService.generateRecipe(
                    framework: framework,
                    selections: selections
                ) { [weak self] partialRecipe in
                    Task { @MainActor [weak self] in
                        self?.renderStreamingPreview(
                            partialRecipe: partialRecipe,
                            requestID: requestID,
                            framework: framework
                        )
                    }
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
            hasTypedNutrition = false
            recipeIntroRevision += 1
            let committedRecipe = settle(recipe, as: renderedMarkdown)
            lastGeneratedSelections = selections
            onRecipeGenerated?(committedRecipe, renderedMarkdown)
            runNextQueuedEdit()
        } catch {
            guard requestID == generationRequestID else {
                return
            }

            guard !(error is CancellationError) else {
                stopGeneration()
                return
            }

            stopGeneration()
            errorMessage = Self.userFacingGenerationError(error)
        }
    }

    private func performRecipeEdit(requestID: Int, editPrompt: String) async {
        if generationService.lastAvailability == nil {
            await mlxSetup.refreshAvailability()
        }

        guard requestID == generationRequestID else {
            return
        }

        guard mlxSetup.modelAvailability == nil, let recipe = currentRecipe else {
            syncPreviewMessage()
            if translationStart == nil { returnEditPromptToDraft(editPrompt) }
            translationStart = nil
            runNextQueuedEdit()
            followEditWithChips()
            return
        }

        let baselinePendingEdit = pendingRecipeEdit
        let baseReview = baselinePendingEdit ?? RecipeEditPendingDiff(recipe: recipe)
        editRestorePendingDiff = baselinePendingEdit
        hasEditRestorePendingDiff = true

        do {
            let patch = try await ModelTextSignal.$onFirstText.withValue(firstTextHandler(for: requestID)) {
                guard let streamingService = generationService as? any RecipeStreamingEditProviding else {
                    return try await generationService.editRecipe(
                        baseReview.proposedRecipe,
                        framework: framework,
                        editPrompt: editPrompt
                    )
                }
                return try await streamingService.editRecipe(
                    baseReview.proposedRecipe,
                    framework: framework,
                    editPrompt: editPrompt
                ) { [weak self] partialPatch in
                    Task { @MainActor [weak self] in
                        self?.renderStreamingEditPreview(
                            partialPatch: partialPatch,
                            baseReview: baseReview,
                            requestID: requestID
                        )
                    }
                }
            }

            guard requestID == generationRequestID else {
                return
            }

            editRestorePendingDiff = nil
            hasEditRestorePendingDiff = false

            if patch.changes.isEmpty {
                if let start = translationStart { restoreTranslationStart(start) }
                pendingRecipeEdit = baselinePendingEdit
                showNoChangesNotice()
            } else if let start = translationStart {
                finishTranslation(patch.changes, of: baseReview, from: start)
            } else {
                var review = baseReview
                review.merge(patch.changes)
                review.merge(patch.fixes)
                pendingRecipeEdit = review.hasChanges ? review : nil
            }
            runNextQueuedEdit()
            followEditWithChips()
        } catch {
            guard requestID == generationRequestID else {
                return
            }

            guard !(error is CancellationError) else {
                stopGeneration()
                return
            }

            if hasEditRestorePendingDiff {
                pendingRecipeEdit = editRestorePendingDiff
                editRestorePendingDiff = nil
                hasEditRestorePendingDiff = false
            }

            errorMessage = Self.userFacingGenerationError(error)
            if let start = translationStart {
                restoreTranslationStart(start)
            } else {
                returnEditPromptToDraft(editPrompt)
            }
            runNextQueuedEdit()
            followEditWithChips()
        }
    }

    // MARK: - Translating

    var canTranslateRecipe: Bool {
        !isGenerating && recipeImport == nil && editQueue.isEmpty && promptError == nil && currentRecipe?.hasMinimumRecipeContent == true
    }

    //* the language the page is written in, or nil when its text doesn't tell
    var recipeLanguage: RecipeGenerationLanguage? {
        guard recipeImport == nil, let recipe = pendingRecipeEdit?.acceptedRecipe ?? currentRecipe else { return nil }
        return pageLanguage.value(for: recipe) { $0.writtenLanguage() }
    }

    //* rewrites the whole page at once, and leaves changes that were waiting for a review waiting
    func translateRecipe(to language: RecipeGenerationLanguage) {
        guard canTranslateRecipe else { return }
        syncPreviewMessage()
        guard mlxSetup.modelAvailability == nil else {
            asksForModel = true
            return
        }
        startTranslation("Translate the whole recipe to \(language.promptLanguageName).")
    }

    private func startTranslation(_ prompt: String) {
        let start = captureReviewSnapshot()
        startRecipeEdit(prompt)
        translationStart = start
    }

    private func finishTranslation(_ changes: [RecipeEditAppliedChange], of base: RecipeEditPendingDiff, from start: RecipeEditUndoSnapshot) {
        var review = base
        review.merge(changes)
        review.acceptAll(except: Set(base.changes.map(\.id)))
        translationStart = nil
        registerRecipeEditUndo(restoring: start, named: "Translate Recipe")
        commitRecipeEdit(review.acceptedRecipe)
        pendingRecipeEdit = review.hasChanges ? review : nil
        recipeEditReviewUndoRevision += 1
    }

    private func restoreTranslationStart(_ start: RecipeEditUndoSnapshot) {
        translationStart = nil
        recipeMarkdown = start.recipeMarkdown
        recipeEditReviewUndoRevision += 1
    }

    // MARK: - Importing

    //* shows the page as waiting, before anyone knows whether its file is a recipe of its own
    func holdImport(_ progress: RecipeImportProgress) {
        recipeImport = progress
        frameworkBeforeImport = framework
        errorMessage = nil
        promptError = nil
    }

    //* reads the held file once a model is ready, and fills the page with it
    func runImport(_ text: @escaping () async throws -> RecipeImportText) {
        guard recipeImport != nil else { return }
        debounceTask?.cancel()
        generationRequestID += 1
        let requestID = generationRequestID
        debounceTask = Task { [weak self] in
            await self?.performImport(requestID: requestID, text: text)
        }
    }

    private func performImport(requestID: Int, text: () async throws -> RecipeImportText) async {
        if generationService.lastAvailability == nil {
            await mlxSetup.refreshAvailability()
        }
        if mlxSetup.modelAvailability != nil, isOpen {
            asksForModel = true
        }
        while mlxSetup.modelAvailability != nil {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        }
        guard requestID == generationRequestID else { return }

        isGenerating = true
        lastStreamRenderInstant = nil
        dropRecipeHistory()
        do {
            guard let model = generationService as? any RecipeTextProviding else { throw RecipeImportError.modelStopped }
            let source = try await text()
            let result = try await ModelTextSignal.$onFirstText.withValue(firstTextHandler(for: requestID)) {
                try await RecipeImporter(model: model).read(
                    source,
                    includeMacros: MacroCalculationsPreferenceStore.isEnabled,
                    onStart: { [weak self] in
                        guard let self, requestID == self.generationRequestID else { return }
                        self.recipeImport?.isWaiting = false
                    }
                ) { [weak self] partialText in
                    Task { @MainActor [weak self] in
                        self?.renderImport(partialText, requestID: requestID)
                    }
                }
            }
            guard requestID == generationRequestID else { return }
            finishImport(result)
        } catch {
            //! a model that is let go cancels its work on its own, while a stop by the user cancels this task
            guard requestID == generationRequestID, !Task.isCancelled else { return }
            endImport(with: error as? RecipeImportError ?? .modelStopped)
        }
    }

    private func renderImport(_ text: String, requestID: Int) {
        guard requestID == generationRequestID, isGenerating, recipeImport != nil else { return }
        let reply = RecipeImportReply(text, isComplete: false)
        if let picked = reply.framework { framework = picked }
        guard let recipe = reply.recipe else { return }
        renderStreamingPreview(partialRecipe: recipe, requestID: requestID, framework: framework)
    }

    private func finishImport(_ result: RecipeImportResult) {
        framework = result.framework ?? framework
        recipeImport = nil
        hasTypedNutrition = result.recipe.macros?.hasNutrition == true
        recipeIntroRevision += 1
        let markdown = RecipeMarkdownRenderer.render(recipe: result.recipe, framework: framework)
        let recipe = settle(result.recipe, as: markdown)

        // these picks describe the recipe, so they never ask for a new one
        selections = IngredientChipChange.apply(
            to: selections, from: [], to: recipe.ingredientEntries, categories: framework.applicableCategories
        )
        lastGeneratedSelections = selections
        onRecipeGenerated?(recipe, markdown)
        holdEditChips(for: recipe)
        pendingRecipeEdit = result.review
        runNextQueuedEdit()
        followEditWithChips()
    }

    private func endImport(with error: RecipeImportError?) {
        cancelActiveGeneration()
        recipeImport = nil
        recipeMarkdown = ""
        framework = frameworkBeforeImport ?? framework
        onImportFailed?(error)
    }

    //* puts the undecided changes of an import or an edit back on the page, unless its text has moved on since
    func restoreReview(_ review: RecipeEditPendingDiff) {
        let accepted = review.acceptedRecipe
        guard let recipe = currentRecipe, review.hasChanges, accepted.title == recipe.title, accepted.steps == recipe.steps,
              accepted.ingredients == recipe.ingredients else {
            return
        }
        savedReview = review
        holdEditChips(for: recipe)
        pendingRecipeEdit = review
        followEditWithChips()
    }

    //* a review that is still streaming in is saved once it settles, which can be before the next edit in line
    private func saveReview(beforeNextEdit: Bool = false) {
        guard beforeNextEdit || !isGenerating else { return }
        let review = pendingRecipeEdit?.hasChanges == true ? pendingRecipeEdit : nil
        guard review != savedReview else { return }
        savedReview = review
        onReviewChanged?(review)
    }

    var canChangeFramework: Bool {
        !isGenerating && recipeImport == nil && !recipeMarkdown.isEmpty
    }

    //* moves the recipe to another framework, with its text as it is but for the label and the title's color
    func changeFramework(to next: RecipeFramework) {
        guard canChangeFramework, next != framework else { return }
        let labels = [(framework.title.uppercased(), next.title.uppercased()), (framework.htmlAccentHex, next.htmlAccentHex)]
        var lines = recipeMarkdown.components(separatedBy: "\n")
        for index in lines.indices where lines[index].contains("framework-label") || lines[index].contains("recipe-title") {
            for (old, new) in labels { lines[index] = lines[index].replacingOccurrences(of: old, with: new) }
        }
        dropRecipeHistory()
        framework = next
        recipeMarkdown = lines.joined(separator: "\n")
        if let currentRecipe { onRecipeGenerated?(currentRecipe, recipeMarkdown) }
    }

    //* text typed on the paper, which one undo takes back
    func typeRecipeMarkdown(_ markdown: String) {
        guard !hasPendingRecipeEdit, !isOnPaper(markdown) else {
            updateRecipeMarkdown(markdown)
            return
        }

        let snapshot = captureRecipeEditSnapshot()
        updateRecipeMarkdown(markdown, keepsUndoSteps: true)
        if currentRecipe?.macros?.nutrition != snapshot.currentRecipe?.macros?.nutrition {
            hasTypedNutrition = currentRecipe?.macros?.hasNutrition == true
        }
        registerRecipeEditUndo(restoring: snapshot, named: "Typing")
    }

    //* false while the paper is in use or scaled, since its text then belongs to something else
    var canTakeNutrition: Bool {
        !isBusy && adjustmentOnPaper == nil
    }

    func addNutrition(page: String) {
        updateRecipeMarkdown(page, preservedIngredientEntries: currentRecipe?.ingredientEntries ?? [], keepsUndoSteps: true)
        recipeEditReviewUndoRevision += 1
    }

    func updateRecipeMarkdown(
        _ markdown: String,
        preservedIngredientEntries: [GeneratedIngredient] = [],
        keepsUndoSteps: Bool = false
    ) {
        //! text that arrives during a review is the diff, not the recipe
        guard !hasPendingRecipeEdit else {
            return
        }

        if !isGenerating { generationRestorePoint = nil }
        if keepsUndoSteps {
            adjustment = nil
        } else if !isOnPaper(markdown) {
            dropRecipeHistory()
        }
        recipeMarkdown = markdown
        guard var parsed = RecipeMarkdownRecipeParser.parse(markdown, framework: framework) else {
            onRecipeMarkdownChanged?(markdown)
            return
        }

        let preserved = GeneratedIngredient.sanitized(preservedIngredientEntries)
        let stored = preserved.isEmpty ? currentRecipe?.ingredientEntries ?? [] : preserved
        parsed.applyStructuredIngredientEntries(Self.entries(for: parsed.ingredients, stored: stored))

        currentRecipe = parsed
        onRecipeMarkdownChanged?(markdown)
    }

    //* keeps the stored entry of each unchanged line, and parses the typed ones
    private static func entries(for lines: [String], stored: [GeneratedIngredient]) -> [GeneratedIngredient] {
        var unused = stored
        func take(where matches: (GeneratedIngredient) -> Bool) -> GeneratedIngredient? {
            unused.firstIndex(where: matches).map { unused.remove(at: $0) }
        }

        let unchanged = lines.map { line in take { $0.displayLine == line } }
        return zip(lines, unchanged).map { line, entry in
            if let entry {
                return entry
            }

            var typed = GeneratedIngredient.fromIngredientLine(line)
            // a line that would read differently from its parts, such as "a lemon", stays in one piece
            if typed.displayLine != line { typed = GeneratedIngredient(name: line) }
            // only the amount changed, so keep the variant
            var sameIngredient = take { stored in
                var changed = stored
                changed.quantity = typed.quantity
                return changed.displayLine == typed.displayLine
            }
            sameIngredient?.quantity = typed.quantity
            return sameIngredient ?? typed
        }
    }

    private func setRecipeMarkdown(_ markdown: String, structuredRecipe: GeneratedRecipe? = nil) {
        recipeMarkdown = markdown
        guard var parsed = RecipeMarkdownRecipeParser.parse(markdown, framework: framework) else {
            onRecipeMarkdownChanged?(markdown)
            return
        }

        if let structuredRecipe {
            parsed.applyStructuredIngredientEntries(Self.entries(for: parsed.ingredients, stored: structuredRecipe.ingredientEntries))
        }

        currentRecipe = parsed
        onRecipeMarkdownChanged?(markdown)
    }

    //* shows the recipe's text, and returns the recipe as that text reads, with the parts of its ingredients
    private func settle(_ recipe: GeneratedRecipe, as markdown: String) -> GeneratedRecipe {
        var settled = recipe
        if !GeneratedIngredient.sanitized(recipe.ingredientEntries).isEmpty { settled.syncIngredientsFromEntries() }
        currentRecipe = settled
        setRecipeMarkdown(markdown, structuredRecipe: settled)
        return currentRecipe ?? settled
    }

    private func reviewedRecipe(_ edited: GeneratedRecipe, in review: RecipeEditPendingDiff) -> GeneratedRecipe {
        guard let currentRecipe else { return edited }
        if edited.macros?.nutrition != currentRecipe.macros?.nutrition {
            hasTypedNutrition = false
            return edited
        }
        guard MacroCalculationsPreferenceStore.isEnabled, !hasTypedNutrition, !review.hasAcceptedNutrition,
              edited.ingredients != currentRecipe.ingredients || edited.servingCount != currentRecipe.servingCount else {
            return edited
        }

        var recipe = edited
        var macros = RecipeMacroCalculator.calculate(for: recipe, servings: recipe.servingCount)
            ?? RecipeMacros(servings: recipe.servingCount)
        macros.others = edited.macros?.others ?? []
        recipe.macros = macros
        return recipe
    }

    //* an adjustment goes in before the recipe is saved, so the save keeps the text as written
    private func commitRecipeEdit(_ recipe: GeneratedRecipe, adjusting next: RecipeAdjustment? = nil) {
        let (recipe, renderedMarkdown) = rendered(recipe)
        let committedRecipe = settle(recipe, as: renderedMarkdown)
        if var next {
            next.markdown = recipeMarkdown
            adjustment = next
        }
        // selections changed during the review stay stale, so the dock offers Regenerate afterwards
        lastGeneratedSelections = lastGeneratedSelections ?? selections
        onRecipeGenerated?(committedRecipe, renderedMarkdown)
    }

    private func rendered(_ recipe: GeneratedRecipe) -> (recipe: GeneratedRecipe, markdown: String) {
        var recipe = recipe
        // the headings follow an edit that translated the recipe
        if let language = recipe.writtenLanguage(), language != currentRecipe?.writtenLanguage() { recipe.language = language }
        return (recipe, RecipeMarkdownRenderer.render(recipe: recipe, framework: framework).keepingStyles(of: recipeMarkdown))
    }

    private func syncPreviewMessage() {
        shownAvailabilityMessage = mlxSetup.modelAvailability
        errorMessage = shownAvailabilityMessage
    }

    private func firstTextHandler(for requestID: Int) -> @Sendable () -> Void {
        { [weak self] in
            Task { @MainActor [weak self] in
                self?.firstTextDidArrive(for: requestID)
            }
        }
    }

    private func firstTextDidArrive(for requestID: Int) {
        guard requestID == generationRequestID, isGenerating, !hasFirstText else {
            return
        }
        hasFirstText = true
    }

    private func renderStreamingPreview(
        partialRecipe: GeneratedRecipe,
        requestID: Int,
        framework: RecipeFramework
    ) {
        guard requestID == generationRequestID, isGenerating else {
            return
        }
        firstTextDidArrive(for: requestID)

        let now = ContinuousClock.now
        if let lastStreamRenderInstant,
           now - lastStreamRenderInstant < streamRenderInterval {
            return
        }
        // a long page on a slow phone updates less often, up to a limit so one slow update doesn't hold the text back
        defer {
            let finished = ContinuousClock.now
            // the page's own time is from the update before, since it is drawn after this returns
            let spent = finished - now + StreamPace.takeSpent()
            streamRenderInterval = min(max(.milliseconds(40), spent * 6), .milliseconds(300))
            lastStreamRenderInstant = finished
        }

        var recipeForRender = partialRecipe
        if !recipeForRender.ingredientEntries.isEmpty { recipeForRender.syncIngredientsFromEntries() }

        let rendered = RecipeMarkdownRenderer.render(
            recipe: recipeForRender,
            framework: framework
        )
        recipeMarkdown = rendered
        onRecipeMarkdownChanged?(rendered)
    }

    private func renderStreamingEditPreview(
        partialPatch: RecipeEditPatchResult,
        baseReview: RecipeEditPendingDiff,
        requestID: Int
    ) {
        guard requestID == generationRequestID, isGenerating, activeEditPrompt != nil else {
            return
        }
        firstTextDidArrive(for: requestID)

        var streamingReview = baseReview
        streamingReview.merge(partialPatch.changes)
        // a translation rewrites every line, so the page shows it as text and not as changes
        if translationStart != nil {
            if pendingRecipeEdit == nil {
                recipeMarkdown = RecipeMarkdownRenderer.render(recipe: streamingReview.proposedRecipe, framework: framework)
            }
            return
        }
        if streamingReview.hasChanges {
            let shown = (pendingRecipeEdit ?? baseReview).proposedRecipe.ingredientEntries
            pendingRecipeEdit = streamingReview
            if streamingReview.proposedRecipe.ingredientEntries != shown, !isTranslating { followEditWithChips() }
        }
    }

    private static func userFacingGenerationError(_ error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }

        return "Claudia couldn't finish the recipe."
    }
}

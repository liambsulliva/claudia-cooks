//
//  RecipeGenerationService.swift
//  claudia-cooks
//

import Foundation

//* hands the model to one request at a time in the order they came, so recipes writing at once never stop each other
@MainActor
final class ModelTurnQueue {
    static let shared = ModelTurnQueue()

    private var isTaken = false
    private var waiting: [(id: UUID, turn: CheckedContinuation<Void, Error>)] = []

    func run<Result>(_ work: () async throws -> Result) async throws -> Result {
        try await takeTurn()
        defer { passTurn() }
        try Task.checkCancellation()
        return try await work()
    }

    private func takeTurn() async throws {
        try Task.checkCancellation()
        guard isTaken else {
            isTaken = true
            return
        }

        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (turn: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    turn.resume(throwing: CancellationError())
                } else {
                    waiting.append((id: id, turn: turn))
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.leave(id)
            }
        }
    }

    private func passTurn() {
        guard !waiting.isEmpty else {
            isTaken = false
            return
        }
        waiting.removeFirst().turn.resume()
    }

    private func leave(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else {
            return
        }
        waiting.remove(at: index).turn.resume(throwing: CancellationError())
    }
}

@MainActor
final class RecipeGenerationService: RecipeStreamingEditProviding, RecipeIngredientPrewarmProviding, RecipeTextProviding {
    private let mlx = MLXClient()
    private let turbo = TurboFieldfareBackend.shared

    private(set) var lastAvailability: MLXAvailability?
    private(set) var lastAvailabilityMessage: String?

    private var modelChangeObserver: NSObjectProtocol?

    init() {
        modelChangeObserver = NotificationCenter.default.addObserver(
            forName: .activeModelSelectionDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.invalidateAvailability()
            }
        }
    }

    deinit {
        if let modelChangeObserver {
            NotificationCenter.default.removeObserver(modelChangeObserver)
        }
    }

    var activeModelName: String {
        mlx.activeModel
    }

    var activeBackendKind: ModelBackendKind {
        TurboFieldfareModelStore.isTurboFieldfareModel(activeModelName) ? .turboFieldfare : .mlx
    }

    var usesExplicitGenerateTrigger: Bool {
        activeBackendKind == .turboFieldfare
    }

    func invalidateAvailability() {
        lastAvailability = nil
        lastAvailabilityMessage = nil
    }

    func prewarmIfNeeded(for framework: RecipeFramework) {
        guard activeBackendKind == .turboFieldfare else {
            return
        }

        turbo.prewarmGenerationPrefix(for: framework)
    }

    func prewarmIfNeeded(for framework: RecipeFramework, selections: RecipeSelections) {
        guard activeBackendKind == .turboFieldfare else {
            return
        }

        turbo.prewarmGenerationPrefix(for: framework, selections: selections)
    }

    var isPromptActive: Bool {
        get { turbo.isPromptActive }
        set { turbo.isPromptActive = newValue }
    }

    func prewarmEditIfNeeded(of recipe: GeneratedRecipe, framework: RecipeFramework, selections: RecipeSelections) {
        guard activeBackendKind == .turboFieldfare else {
            return
        }

        turbo.prewarmEditPrompt(for: recipe, framework: framework, selections: selections)
    }

    @discardableResult
    func refreshAvailability() async -> MLXAvailability {
        let status = await activeBackend.availability()
        lastAvailability = status
        lastAvailabilityMessage = message(for: status)
        return status
    }

    func availability() async -> MLXAvailability {
        if let lastAvailability {
            return lastAvailability
        }

        return await refreshAvailability()
    }

    var availabilityMessage: String? {
        get async {
            if let lastAvailabilityMessage {
                return lastAvailabilityMessage
            }

            _ = await refreshAvailability()
            return lastAvailabilityMessage
        }
    }

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)? = nil
    ) async throws -> GeneratedRecipe {
        //* the user's request takes the model from any ingredient text that is being written
        IngredientContextStore.shared.userWorkDidBegin()
        defer { IngredientContextStore.shared.userWorkDidEnd() }

        do {
            return try await ModelTurnQueue.shared.run {
                try await requireModel()
                return try await activeBackend.generateRecipe(
                    framework: framework,
                    selections: selections,
                    onPartialResponse: onPartialResponse
                )
            }
        } catch let error as MLXClientError {
            throw RecipeGenerationError.mlx(error)
        } catch let error as TurboFieldfareError {
            throw RecipeGenerationError.turboFieldfare(error)
        }
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        try await editRecipe(recipe, framework: framework, editPrompt: editPrompt, onPartialPatch: nil)
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult {
        IngredientContextStore.shared.userWorkDidBegin()
        defer { IngredientContextStore.shared.userWorkDidEnd() }

        do {
            return try await ModelTurnQueue.shared.run {
                try await requireModel()
                return try await activeBackend.editRecipe(
                    recipe,
                    framework: framework,
                    editPrompt: editPrompt,
                    onPartialPatch: onPartialPatch
                )
            }
        } catch let error as MLXClientError {
            throw RecipeGenerationError.mlx(error)
        } catch let error as TurboFieldfareError {
            throw RecipeGenerationError.turboFieldfare(error)
        }
    }

    //* every model gets the context the built-in one has on this Mac
    var contextLength: Int { TurboFieldfareModelStore.recommendedMaxContext }

    func writeText(
        _ request: IdleModelRequest,
        onStart: () -> Void,
        onPartialText: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        IngredientContextStore.shared.userWorkDidBegin()
        defer { IngredientContextStore.shared.userWorkDidEnd() }

        do {
            return try await ModelTurnQueue.shared.run {
                try await requireModel()
                onStart()
                await InferenceActivityTracker.shared.begin()
                defer {
                    Task { await InferenceActivityTracker.shared.end() }
                }
                return try await activeBackend.writeIdleText(request, onPartialText: onPartialText)
            }
        } catch let error as MLXClientError {
            throw RecipeGenerationError.mlx(error)
        } catch let error as TurboFieldfareError {
            throw RecipeGenerationError.turboFieldfare(error)
        }
    }

    private func requireModel() async throws {
        if await refreshAvailability() != .ready, let message = lastAvailabilityMessage {
            throw RecipeGenerationError.unavailable(message)
        }
    }

    static func summarizePreferenceCache(_ cacheText: String) async throws -> String {
        // on battery the notes wait for a charger, until they get so long that they would crowd the model's context
        guard !PowerSource.isOnBattery || cacheText.count > 2 * RecipePreferenceCache.maxRawCharacterCount else { throw CancellationError() }
        return try await ModelTurnQueue.shared.run {
            if TurboFieldfareModelStore.isTurboFieldfareModel(MLXClient().activeModel) {
                return try await TurboFieldfareBackend.shared.summarizePreferenceCache(cacheText)
            }

            return try await MLXClient().summarizeRecipePreferenceCache(cacheText)
        }
    }

    static func writeIdleText(
        _ request: IdleModelRequest,
        onPartialText: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        if TurboFieldfareModelStore.isTurboFieldfareModel(MLXClient().activeModel) {
            return try await TurboFieldfareBackend.shared.writeIdleText(request, onPartialText: onPartialText)
        }

        return try await MLXClient().writeIdleText(request, onPartialText: onPartialText)
    }

    static func isReadyForBackgroundWriting() async -> Bool {
        let backend: any RecipeInferenceBackend = TurboFieldfareModelStore.isTurboFieldfareModel(MLXClient().activeModel)
            ? TurboFieldfareBackend.shared
            : MLXClient()
        return await backend.availability() == .ready
    }

    //* the built-in model gets its generation prompt back in the server's cache, which the writing pushed out
    static func backgroundWritingDidDrain() {
        if TurboFieldfareModelStore.isTurboFieldfareModel(MLXClient().activeModel) {
            TurboFieldfareBackend.shared.restoreWarmPrefix()
        }
    }

    //* the open recipe's edits and the warmed prompt both name the old language
    static func recipeLanguageDidChange() {
        TurboFieldfareBackend.shared.invalidateContinuation()
        backgroundWritingDidDrain()
    }

    static func fastReadingDidChange() {
        guard TurboFieldfareModelStore.isTurboFieldfareModel(MLXClient().activeModel) else { return }
        TurboFieldfareBackend.shared.fastReadingDidChange()
    }

    private var activeBackend: any RecipeInferenceBackend {
        switch activeBackendKind {
        case .turboFieldfare:
            turbo
        case .mlx:
            mlx
        }
    }

    private func message(for status: MLXAvailability) -> String? {
        switch status {
        case .ready:
            nil
        case .modelNotDownloaded(let missingModel):
            """
            \(MLXModelCatalog.option(for: missingModel).displayName) is not downloaded yet. \
            Open Settings > Models to download it or choose an installed model.
            """
        }
    }
}

enum RecipeGenerationError: LocalizedError {
    case unavailable(String)
    case mlx(MLXClientError)
    case turboFieldfare(TurboFieldfareError)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message):
            message
        case .mlx(let error):
            error.localizedDescription
        case .turboFieldfare(let error):
            error.localizedDescription
        }
    }
}

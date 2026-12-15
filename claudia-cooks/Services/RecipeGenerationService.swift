//
//  RecipeGenerationService.swift
//  claudia-cooks
//

import Foundation

@MainActor
final class RecipeGenerationService: RecipeStreamingEditProviding, RecipeIngredientPrewarmProviding {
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

        let status = await refreshAvailability()

        switch status {
        case .ready:
            break
        case .modelNotDownloaded:
            if let message = lastAvailabilityMessage {
                throw RecipeGenerationError.unavailable(message)
            }
        }

        do {
            return try await activeBackend.generateRecipe(
                framework: framework,
                selections: selections,
                onPartialResponse: onPartialResponse
            )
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

        let status = await refreshAvailability()

        switch status {
        case .ready:
            break
        case .modelNotDownloaded:
            if let message = lastAvailabilityMessage {
                throw RecipeGenerationError.unavailable(message)
            }
        }

        do {
            return try await activeBackend.editRecipe(
                recipe,
                framework: framework,
                editPrompt: editPrompt,
                onPartialPatch: onPartialPatch
            )
        } catch let error as MLXClientError {
            throw RecipeGenerationError.mlx(error)
        } catch let error as TurboFieldfareError {
            throw RecipeGenerationError.turboFieldfare(error)
        }
    }

    static func summarizePreferenceCache(_ cacheText: String) async throws -> String {
        let activeModel = MLXClient().activeModel
        if TurboFieldfareModelStore.isTurboFieldfareModel(activeModel) {
            return try await TurboFieldfareBackend.shared.summarizePreferenceCache(cacheText)
        }

        return try await MLXClient().summarizeRecipePreferenceCache(cacheText)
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

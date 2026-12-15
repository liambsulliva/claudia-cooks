//
//  RecipeInferenceBackend.swift
//  claudia-cooks
//

import Foundation

nonisolated enum ModelBackendKind: String, Sendable, Equatable {
    case turboFieldfare
    case mlx
}

nonisolated struct InferenceMetrics: Sendable, Equatable {
    let backend: ModelBackendKind
    let modelID: String
    let promptTokens: Int
    let cachedTokens: Int
    let completionTokens: Int
    let ttftMilliseconds: Int?
    let wallMilliseconds: Int
}

protocol RecipeInferenceBackend: Sendable {
    var backendKind: ModelBackendKind { get }

    func availability() async -> MLXAvailability

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String
    ) async throws -> RecipeEditPatchResult

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult

    //* streams a short text written while the model is idle, and returns the whole of it
    func writeIdleText(
        _ request: IdleModelRequest,
        onPartialText: (@Sendable (String) -> Void)?
    ) async throws -> String
}

extension RecipeInferenceBackend {
    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult {
        try await editRecipe(recipe, framework: framework, editPrompt: editPrompt)
    }
}

//! tracks active inference so background preference summarization never evicts KV cache
actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()

    private var activeCount = 0

    var isBusy: Bool {
        activeCount > 0
    }

    func begin() {
        activeCount += 1
    }

    func end() {
        activeCount = max(0, activeCount - 1)
    }
}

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

    //* streams a short text about one ingredient's role in a recipe, and returns the whole of it
    func writeIngredientContext(
        _ request: IngredientContextRequest,
        onPartialText: (@Sendable (String) -> Void)?
    ) async throws -> String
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

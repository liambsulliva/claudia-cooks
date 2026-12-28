//
//  MLXModelCache.swift
//  claudia-cooks
//

import Foundation
import HuggingFace
import MLXLLM
import MLXLMCommon

actor MLXModelCache {
    static let shared = MLXModelCache()

    private var loadedModelName: String?
    private var loadedContainer: ModelContainer?
    private var loadingModel: (name: String, task: Task<ModelContainer, Error>)?

    private var hub: HubClient {
        guard !TurboFieldfareModelStore.allowsCellularDownloads else { return .default }
        let session = URLSessionConfiguration.default
        session.allowsCellularAccess = false
        return HubClient(session: URLSession(configuration: session))
    }

    func unload() {
        loadedModelName = nil
        loadedContainer = nil
    }

    func container(
        modelName: String,
        configuration: MLXConfiguration,
        progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)?
    ) async throws -> ModelContainer {
        if loadedModelName == modelName, let loadedContainer {
            return loadedContainer
        }

        //! stop TurboFieldfare before loading MLX so both never coexist in 8 GB RAM
        await TurboFieldfareServerController.shared.stop()

        // a file missing from an unfinished download makes the load fail, and the hub then fills it in
        if progressHandler == nil,
           let modelDirectory = try? await localModelDirectory(modelName: modelName, configuration: configuration),
           let container = try? await load(modelName, from: modelDirectory) {
            return container
        }
        try Task.checkCancellation()

        progressHandler?(.starting)

        let repoID = try configuration.repoID(for: modelName)
        let modelDirectory = try await hub.downloadSnapshot(
            of: repoID,
            revision: "main",
            matching: configuration.downloadPatterns,
            progressHandler: { @MainActor progress in
                progressHandler?(.downloading(progress))
            }
        )
        progressHandler?(.loading)
        return try await load(modelName, from: modelDirectory)
    }

    private func load(_ modelName: String, from modelDirectory: URL) async throws -> ModelContainer {
        //! a retry after a stop joins the load still running, so two copies never share 8 GB RAM
        if let loadingModel, loadingModel.name == modelName {
            return try await loadingModel.task.value
        }
        if loadedModelName == modelName, let loadedContainer {
            return loadedContainer
        }

        let task = Task {
            try await LLMModelFactory.shared.loadContainer(
                from: modelDirectory,
                using: TransformersTokenizerLoader()
            )
        }
        loadingModel = (modelName, task)
        defer {
            if loadingModel?.task == task { loadingModel = nil }
        }
        let container = try await task.value

        loadedModelName = modelName
        loadedContainer = container
        return container
    }

    func isModelDownloaded(
        modelName: String,
        configuration: MLXConfiguration
    ) async -> Bool {
        do {
            _ = try await localModelDirectory(modelName: modelName, configuration: configuration)
            return true
        } catch {
            return false
        }
    }

    func removeModel(
        modelName: String,
        configuration: MLXConfiguration
    ) async throws -> Bool {
        let modelDirectory: URL
        do {
            modelDirectory = try await localModelDirectory(modelName: modelName, configuration: configuration)
        } catch {
            return false
        }

        if loadedModelName == modelName {
            loadedModelName = nil
            loadedContainer = nil
        }

        let removalURL = cacheDirectoryToRemove(containing: modelDirectory)
        try FileManager.default.removeItem(at: removalURL)
        return true
    }

    private func localModelDirectory(
        modelName: String,
        configuration: MLXConfiguration
    ) async throws -> URL {
        let repoID = try configuration.repoID(for: modelName)
        return try await HubClient.default.downloadSnapshot(
            of: repoID,
            revision: "main",
            matching: configuration.downloadPatterns,
            localFilesOnly: true,
            maxConcurrentDownloads: 1
        )
    }

    private func cacheDirectoryToRemove(containing modelDirectory: URL) -> URL {
        let snapshotDirectory = modelDirectory.deletingLastPathComponent()
        let repositoryDirectory = snapshotDirectory.deletingLastPathComponent()

        if snapshotDirectory.lastPathComponent == "snapshots",
           repositoryDirectory.lastPathComponent.hasPrefix("models--") {
            return repositoryDirectory
        }

        return modelDirectory
    }
}

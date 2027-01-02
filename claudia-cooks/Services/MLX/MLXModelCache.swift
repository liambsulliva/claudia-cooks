//
//  MLXModelCache.swift
//  claudia-cooks
//

import Foundation
import HuggingFace
import MLX
import MLXLLM
import MLXLMCommon

actor MLXModelCache {
    static let shared = MLXModelCache()

    private var loadedModelName: String?
    private var loadedContainer: ModelContainer?
    private var loadingModel: (name: String, task: Task<ModelContainer, Error>)?
    private var unloadCount = 0
    //* how the loaded model writes tool calls, which plain text turns off and an edit turns back on
    private(set) var toolCallFormat: ToolCallFormat?

    private var hub: HubClient {
        guard !TurboFieldfareModelStore.allowsCellularDownloads else { return .default }
        let session = URLSessionConfiguration.default
        session.allowsCellularAccess = false
        return HubClient(session: URLSession(configuration: session))
    }

    var isLoaded: Bool { loadedContainer != nil || loadingModel != nil }

    //* returns once the memory is free, since the caller loads another model next
    func unload() async {
        // a caller that was stopped loads nothing, so this model can stay
        guard !Task.isCancelled else { return }
        unloadCount += 1
        loadedModelName = nil
        loadedContainer = nil
        while let loadingModel {
            _ = await loadingModel.task.result
            await Task.yield()
        }
        Memory.clearCache()
    }

    func container(
        modelName: String,
        configuration: MLXConfiguration
    ) async throws -> ModelContainer {
        if loadedModelName == modelName, let loadedContainer {
            return loadedContainer
        }

        // a file missing from an unfinished download makes the load fail, and the hub then fills it in
        if let modelDirectory = try? await localModelDirectory(modelName: modelName, configuration: configuration) {
            do {
                return try await load(modelName, from: modelDirectory)
            } catch let error as CancellationError {
                throw error
            } catch {}
        }
        try Task.checkCancellation()

        return try await load(modelName, from: download(modelName: modelName, configuration: configuration))
    }

    //* only gets the files, so the model in use goes on writing
    @discardableResult
    func download(
        modelName: String,
        configuration: MLXConfiguration,
        progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)? = nil
    ) async throws -> URL {
        progressHandler?(.starting)

        let repoID = try configuration.repoID(for: modelName)
        return try await hub.downloadSnapshot(
            of: repoID,
            revision: "main",
            matching: configuration.downloadPatterns,
            progressHandler: { @MainActor progress in
                progressHandler?(.downloading(progress))
            }
        )
    }

    private func load(_ modelName: String, from modelDirectory: URL) async throws -> ModelContainer {
        let unloadsBefore = unloadCount
        //! stop TurboFieldfare right before loading MLX so both never coexist in 8 GB RAM
        await TurboFieldfareServerController.shared.stop()
        //! TurboFieldfare can start again during the stop, when its unload finds no load to wait for
        guard unloadCount == unloadsBefore else { throw CancellationError() }
        if loadedModelName == modelName, let loadedContainer {
            return loadedContainer
        }

        //! another custom model goes first, so the two never share 8 GB RAM
        loadedModelName = nil
        loadedContainer = nil
        //! MLX keeps every buffer it frees unless it has a limit, which grew to 5 GB over a few recipes
        Memory.cacheLimit = 32 << 20
        Memory.clearCache()

        //! a retry after a stop joins the load still running, so two copies never share 8 GB RAM
        let running = loadingModel.flatMap { $0.name == modelName ? $0.task : nil }
        let task = running ?? Task {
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
        let format = await container.configuration.toolCallFormat
        //! a model that was let go while it loaded would share the memory with the next one
        guard unloadCount == unloadsBefore else { throw CancellationError() }

        loadedModelName = modelName
        loadedContainer = container
        toolCallFormat = format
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
            Memory.clearCache()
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

//
//  MLXModelSettingsViewModel.swift
//  claudia-cooks
//

import Foundation
import Observation

struct MLXModelSettingsItem: Identifiable, Equatable {
    let option: MLXModelOption
    var isDownloaded: Bool
    var hasResumableDownload: Bool = false

    var id: String { option.id }
    var modelName: String { option.modelName }
    var displayName: String { option.displayName }
    var detail: String { option.detail }
    var isCustom: Bool { option.isCustom }
}

@MainActor
@Observable
final class MLXModelSettingsViewModel {
    static let shared = MLXModelSettingsViewModel()

    var modelItems: [MLXModelSettingsItem] = []
    var selectedModelName: String
    var customModelDraft = ""
    var isRefreshing = false
    var activeRemovalModelName: String?
    var modelActionError: String?

    @ObservationIgnored private let mlx = MLXClient()
    @ObservationIgnored private let configuration = MLXConfiguration.shared
    @ObservationIgnored private let installCoordinator: ModelInstallCoordinator

    var activeDownloadModelName: String? {
        installCoordinator.activeDownloadModelName
    }

    var downloadProgress: MLXModelDownloadProgress? {
        installCoordinator.downloadProgress
    }

    var displayedError: String? {
        modelActionError ?? installCoordinator.downloadError
    }

    init(installCoordinator: ModelInstallCoordinator? = nil) {
        self.installCoordinator = installCoordinator ?? .shared
        selectedModelName = MLXModelPreferenceStore.preferredModelName
            ?? TurboFieldfareModelStore.modelIdentifier
    }

    var isBusy: Bool {
        activeDownloadModelName != nil || activeRemovalModelName != nil
    }

    var installedModelCount: Int {
        modelItems.filter(\.isDownloaded).count
    }

    var selectedItem: MLXModelSettingsItem? {
        modelItems.first { $0.modelName == selectedModelName }
    }

    func refreshAvailability() async {
        isRefreshing = true

        let options = MLXModelCatalog.allOptions
        let mlxModelNames = options
            .map(\.modelName)
            .filter { !TurboFieldfareModelStore.isTurboFieldfareModel($0) }
        var downloaded = await mlx.downloadedModels(in: mlxModelNames)
        if TurboFieldfareModelStore.isInstalled() {
            downloaded.insert(TurboFieldfareModelStore.modelIdentifier)
        }
        let hasResumableTurbo = !downloaded.contains(TurboFieldfareModelStore.modelIdentifier)
            && TurboFieldfareModelStore.hasResumableDownload()

        modelItems = options.map { option in
            MLXModelSettingsItem(
                option: option,
                isDownloaded: downloaded.contains(option.modelName),
                hasResumableDownload: TurboFieldfareModelStore.isTurboFieldfareModel(option.modelName) && hasResumableTurbo
            )
        }

        reconcileSelectedModel()
        isRefreshing = false
    }

    func selectModel(named modelName: String) {
        guard let normalized = MLXModelPreferenceStore.normalizedModelName(modelName) else {
            return
        }

        selectedModelName = normalized
        MLXModelPreferenceStore.preferredModelName = normalized
        modelActionError = nil
        installCoordinator.clearError()

        Task {
            //! a recipe being written keeps its model, and another one can be picked before it is done
            try? await ModelTurnQueue.shared.run {
                if TurboFieldfareModelStore.isTurboFieldfareModel(mlx.activeModel) {
                    await MLXModelCache.shared.unload()
                } else {
                    await TurboFieldfareServerController.shared.stop()
                }
            }
        }

        NotificationCenter.default.post(name: .activeModelSelectionDidChange, object: normalized)
    }

    func addCustomModel() {
        let draft = customModelDraft
        guard let normalized = MLXModelPreferenceStore.normalizedModelName(draft) else {
            modelActionError = "Enter a Hugging Face model ID like organization/model-name."
            return
        }

        guard !TurboFieldfareModelStore.isTurboFieldfareModel(normalized) else {
            modelActionError = "Gemma 4 26B via TurboFieldfare is already a built-in model."
            return
        }

        do {
            _ = try configuration.repoID(for: normalized)
        } catch {
            modelActionError = error.localizedDescription
            return
        }

        MLXModelPreferenceStore.addCustomModelName(normalized)

        customModelDraft = ""
        #if os(macOS)
        selectModel(named: normalized)
        #endif

        Task {
            await refreshAvailability()
        }
    }

    func downloadModel(named modelName: String) {
        guard !isBusy else {
            return
        }

        modelActionError = nil
        installCoordinator.startDownload(modelName: modelName) { [weak self] in
            Task { @MainActor in
                self?.selectModel(named: modelName)
                await self?.refreshAvailability()
            }
        }
    }

    func cancelDownload() {
        installCoordinator.cancelDownload()
        Task {
            await refreshAvailability()
        }
    }

    func removeDownloadedModel(named modelName: String) {
        guard !isBusy else {
            return
        }

        guard canRemoveDownloadedModel(named: modelName) else {
            modelActionError = "Keep at least one downloaded model available."
            return
        }

        activeRemovalModelName = modelName
        modelActionError = nil

        let fallbackModelName = modelItems.first {
            $0.modelName != modelName && $0.isDownloaded
        }?.modelName

        Task {
            do {
                if TurboFieldfareModelStore.isTurboFieldfareModel(modelName) {
                    await TurboFieldfareServerController.shared.stop()
                    TurboFieldfareBackend.shared.invalidateContinuation()
                    _ = try TurboFieldfareModelStore.removeModel()
                } else {
                    _ = try await mlx.removeDownloadedModel(modelName)
                }

                if selectedModelName == modelName, let fallbackModelName {
                    selectModel(named: fallbackModelName)
                }

                activeRemovalModelName = nil
                await refreshAvailability()
            } catch {
                activeRemovalModelName = nil
                modelActionError = error.localizedDescription
            }
        }
    }

    func forgetCustomModel(named modelName: String) {
        guard let item = modelItems.first(where: { $0.modelName == modelName }),
              item.isCustom else {
            return
        }

        guard !item.isDownloaded else {
            modelActionError = "Remove this model's downloaded files before forgetting it."
            return
        }

        MLXModelPreferenceStore.removeCustomModelName(modelName)
        if selectedModelName == modelName {
            selectedModelName = MLXModelPreferenceStore.preferredModelName
                ?? TurboFieldfareModelStore.modelIdentifier
        }
        modelActionError = nil

        Task {
            await refreshAvailability()
        }
    }

    func canRemoveDownloadedModel(named modelName: String) -> Bool {
        guard modelItems.contains(where: { $0.modelName == modelName && $0.isDownloaded }) else {
            return false
        }

        #if os(iOS)
        // the room matters more on a phone, and the download page brings the model back
        return true
        #else
        return installedModelCount > 1
        #endif
    }

    private func reconcileSelectedModel() {
        if !modelItems.contains(where: { $0.modelName == selectedModelName }) {
            selectedModelName = MLXModelPreferenceStore.preferredModelName
                ?? TurboFieldfareModelStore.modelIdentifier
        }
    }
}

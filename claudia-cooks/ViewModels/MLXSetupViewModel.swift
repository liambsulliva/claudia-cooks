//
//  MLXSetupViewModel.swift
//  claudia-cooks
//

import Foundation
import Observation

@MainActor
@Observable
final class MLXSetupViewModel {
    var showModelSetupSheet = false
    var modelAvailability: String?

    @ObservationIgnored private let generationService: RecipeGenerationService
    @ObservationIgnored private let installCoordinator: ModelInstallCoordinator
    @ObservationIgnored private var userDismissedModelSetup = false
    @ObservationIgnored var onModelReady: (() -> Void)?

    var isPullingModel: Bool {
        installCoordinator.isDownloading
    }

    var modelPullProgress: MLXModelDownloadProgress? {
        installCoordinator.downloadProgress
    }

    var modelPullError: String? {
        installCoordinator.downloadError
    }

    init(
        generationService: RecipeGenerationService,
        installCoordinator: ModelInstallCoordinator? = nil
    ) {
        self.generationService = generationService
        self.installCoordinator = installCoordinator ?? .shared
    }

    func refreshAvailability() async {
        let status = await generationService.refreshAvailability()
        modelAvailability = generationService.lastAvailabilityMessage

        switch status {
        case .ready:
            showModelSetupSheet = false
            installCoordinator.clearError()
            userDismissedModelSetup = false
        case .modelNotDownloaded:
            if !userDismissedModelSetup {
                showModelSetupSheet = true
            }
        }
    }

    func cancelModelSetup() {
        if isPullingModel {
            installCoordinator.cancelDownload()
        }
        userDismissedModelSetup = true
        showModelSetupSheet = false
        installCoordinator.clearError()
    }

    //* closes the download page without stopping the download
    func leaveModelSetup() {
        userDismissedModelSetup = true
        showModelSetupSheet = false
    }

    func presentModelSetup() {
        userDismissedModelSetup = false
        installCoordinator.clearError()
        showModelSetupSheet = true
    }

    func downloadModel() {
        guard !isPullingModel else {
            return
        }

        installCoordinator.startDownload(modelName: TurboFieldfareModelStore.modelIdentifier) { [weak self] in
            Task { @MainActor in
                guard let self else {
                    return
                }
                self.showModelSetupSheet = false
                await self.refreshAvailability()
                self.onModelReady?()
            }
        }
    }
}

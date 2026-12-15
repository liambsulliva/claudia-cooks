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
    var modelSetupTier: MLXModelTier = .turboGemma4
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
        self.modelSetupTier = generationService.recommendedSetupTier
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
            modelSetupTier = generationService.recommendedSetupTier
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

    func presentModelSetup() {
        userDismissedModelSetup = false
        modelSetupTier = generationService.recommendedSetupTier
        installCoordinator.clearError()
        showModelSetupSheet = true
    }

    func downloadSelectedModel() {
        guard !isPullingModel else {
            return
        }

        let tier = modelSetupTier
        installCoordinator.startDownload(modelName: tier.modelName) { [weak self] in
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

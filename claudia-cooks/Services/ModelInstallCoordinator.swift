//
//  ModelInstallCoordinator.swift
//  claudia-cooks
//

import Foundation
import Observation

extension Notification.Name {
    static let activeModelSelectionDidChange = Notification.Name("claudiaActiveModelSelectionDidChange")
}

@MainActor
@Observable
final class ModelInstallCoordinator {
    static let shared = ModelInstallCoordinator()

    private(set) var activeDownloadModelName: String?
    private(set) var downloadProgress: MLXModelDownloadProgress?
    private(set) var downloadError: String?

    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    //* counts downloads, so one that was cancelled can't change what a newer one shows
    @ObservationIgnored private var downloadID = 0

    var isDownloading: Bool {
        activeDownloadModelName != nil
    }

    func startDownload(
        modelName: String,
        onComplete: (@MainActor () -> Void)? = nil
    ) {
        guard !isDownloading else {
            return
        }

        activeDownloadModelName = modelName
        downloadProgress = .starting
        downloadError = nil

        downloadID += 1
        let id = downloadID
        let previous = downloadTask
        let report: @Sendable (MLXModelDownloadProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                guard let self, self.downloadID == id, self.isDownloading else { return }
                self.downloadProgress = progress
            }
        }

        downloadTask = Task { [weak self] in
            // a cancelled download holds the model folder until it has stopped
            await previous?.value
            do {
                try Task.checkCancellation()
                if TurboFieldfareModelStore.isTurboFieldfareModel(modelName) {
                    try await TurboFieldfareModelStore.installModel(progressHandler: report)
                } else {
                    try await MLXClient().downloadModel(modelName, progressHandler: report)
                    //! loading it stops Gemma, so a recipe being written is finished first
                    try await ModelTurnQueue.shared.run { try await MLXClient().loadModel(modelName) }
                }

                guard let self, self.downloadID == id, !Task.isCancelled else {
                    return
                }

                MLXModelPreferenceStore.preferredModelName = modelName
                NotificationCenter.default.post(name: .activeModelSelectionDidChange, object: modelName)
                self.finishDownload()
                onComplete?()
            } catch {
                // a stopped download can also fail with the network's own cancelled error
                guard let self, self.downloadID == id, !Task.isCancelled else {
                    return
                }
                self.finishDownload()
                if !(error is CancellationError) { self.downloadError = error.localizedDescription }
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        activeDownloadModelName = nil
        downloadProgress = nil
    }

    #if DEBUG
    //* a download that only shows, for pictures of its page
    func showSample(_ modelName: String, fraction: Double) {
        activeDownloadModelName = modelName
        downloadProgress = MLXModelDownloadProgress(status: "", fraction: fraction)
    }
    #endif

    private func finishDownload() {
        activeDownloadModelName = nil
        downloadProgress = nil
        downloadTask = nil
    }

    func clearError() {
        downloadError = nil
    }
}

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

        downloadTask = Task { [weak self] in
            do {
                if TurboFieldfareModelStore.isTurboFieldfareModel(modelName) {
                    try await TurboFieldfareModelStore.installModel { [weak self] progress in
                        Task { @MainActor in
                            self?.downloadProgress = progress
                        }
                    }
                } else {
                    try await MLXClient().downloadModel(modelName) { [weak self] progress in
                        Task { @MainActor in
                            self?.downloadProgress = progress
                        }
                    }
                }

                guard !Task.isCancelled else {
                    return
                }

                MLXModelPreferenceStore.preferredModelName = modelName
                NotificationCenter.default.post(name: .activeModelSelectionDidChange, object: modelName)
                self?.activeDownloadModelName = nil
                self?.downloadProgress = nil
                self?.downloadTask = nil
                onComplete?()
            } catch is CancellationError {
                self?.activeDownloadModelName = nil
                self?.downloadProgress = nil
                self?.downloadTask = nil
            } catch {
                self?.activeDownloadModelName = nil
                self?.downloadProgress = nil
                self?.downloadError = error.localizedDescription
                self?.downloadTask = nil
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        activeDownloadModelName = nil
        downloadProgress = nil
    }

    func clearError() {
        downloadError = nil
    }
}

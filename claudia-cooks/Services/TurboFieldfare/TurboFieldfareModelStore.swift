//
//  TurboFieldfareModelStore.swift
//  claudia-cooks
//

import Foundation
import TurboFieldfareRepackCore

nonisolated enum TurboFieldfareModelStore {
    static let modelIdentifier = "turbofieldfare/gemma-4-26b-a4b-it"
    static let serverModelID = "gemma-4-26b-a4b-it"
    static let displayName = "Gemma 4 26B (TurboFieldfare)"
    static let requiredFreeDiskBytes: UInt64 = SupportedModelSource.installedBytes + SupportedModelSource.reserveBytes
    static let downloadBytes: UInt64 = SupportedModelSource.approximateDownloadBytes
    static let minimumPhysicalMemoryBytes: UInt64 = 7_500_000_000
    static let cellularDownloadsKey = "downloadsOverCellular"

    static var allowsCellularDownloads: Bool {
        #if os(iOS)
        UserDefaults.standard.bool(forKey: cellularDownloadsKey)
        #else
        true
        #endif
    }

    static var modelsDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Models", isDirectory: true)
    }

    static var modelDirectoryURL: URL {
        modelsDirectoryURL.appendingPathComponent("gemma4.gturbo", isDirectory: true)
    }

    static var pidFileURL: URL {
        modelsDirectoryURL.appendingPathComponent("turbofieldfare.pid", isDirectory: false)
    }

    static func isTurboFieldfareModel(_ modelName: String) -> Bool {
        modelName == modelIdentifier || modelName == serverModelID
    }

    static var isHardwareSupported: Bool {
        #if arch(arm64)
        ProcessInfo.processInfo.physicalMemory >= minimumPhysicalMemoryBytes
        #else
        false
        #endif
    }

    static var recommendedMaxContext: Int {
        let memoryBytes = ProcessInfo.processInfo.physicalMemory
        return memoryBytes <= 10 * 1024 * 1024 * 1024 ? 4096 : 8192
    }

    static var availableDiskBytes: UInt64? {
        try? FileManager.default.createDirectory(at: modelsDirectoryURL, withIntermediateDirectories: true)
        guard let values = try? modelsDirectoryURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let available = values.volumeAvailableCapacityForImportantUsage,
              available >= 0 else {
            return nil
        }
        return UInt64(available)
    }

    static func isInstalled(at directory: URL = modelDirectoryURL) -> Bool {
        let fm = FileManager.default
        let requiredFiles = [
            "manifest.json",
            "verified-install.json",
            "model_weights.bin",
            "packed_experts/layout.json",
            "tokenizer/tokenizer.json"
        ]
        return requiredFiles.allSatisfy { relativePath in
            fm.fileExists(atPath: directory.appendingPathComponent(relativePath).path)
        }
    }

    static func hasResumableDownload(at directory: URL = modelDirectoryURL) -> Bool {
        (try? RemoteStreamingRepacker.inspectPersistentInstall(
            outputDirectory: directory.path,
            repoID: SupportedModelSource.repoID,
            requestedRevision: SupportedModelSource.revision
        )) != nil
    }

    static func installModel(
        at directory: URL = modelDirectoryURL,
        progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)? = nil
    ) async throws {
        guard isHardwareSupported else {
            throw TurboFieldfareError.unsupportedHardware
        }

        if isInstalled(at: directory) {
            return
        }

        let fm = FileManager.default
        try fm.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        excludeFromBackup(directory.deletingLastPathComponent())

        var shouldResume = false
        do {
            shouldResume = try RemoteStreamingRepacker.inspectPersistentInstall(
                outputDirectory: directory.path,
                repoID: SupportedModelSource.repoID,
                requestedRevision: SupportedModelSource.revision
            ) != nil
        } catch {
            try? RemoteStreamingRepacker.discardPartial(outputDirectory: directory.path)
            shouldResume = false
        }

        if !shouldResume, let freeBytes = availableDiskBytes, freeBytes < requiredFreeDiskBytes {
            throw TurboFieldfareError.insufficientDiskSpace(
                availableBytes: freeBytes,
                requiredBytes: requiredFreeDiskBytes
            )
        }

        progressHandler?(
            MLXModelDownloadProgress(
                status: shouldResume ? "Resuming Gemma 4 26B download..." : "Preparing Gemma 4 26B download...",
                fraction: nil
            )
        )

        let options = SupportedModelSource.installOptions(
            outputDirectory: directory,
            overwrite: false,
            token: nil,
            resume: shouldResume,
            downloadSession: RemoteDownloadSession(policy: RemoteDownloadSessionPolicy(allowsCellularAccess: allowsCellularDownloads))
        )
        let repacker = RemoteStreamingRepacker(options: options)
        _ = try await repacker.run { stage in
            progressHandler?(mapProgress(stage))
        }

        excludeFromBackup(directory)
    }

    @discardableResult
    static func removeModel(at directory: URL = modelDirectoryURL) throws -> Bool {
        let fm = FileManager.default
        var removed = false

        if fm.fileExists(atPath: directory.path) {
            try fm.removeItem(at: directory)
            removed = true
        }

        if (try? RemoteStreamingRepacker.discardPartial(outputDirectory: directory.path)) != nil {
            removed = true
        }

        return removed
    }

    private static func excludeFromBackup(_ url: URL) {
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(resourceValues)
    }

    private static func mapProgress(_ stage: ModelInstallProgress) -> MLXModelDownloadProgress {
        switch stage {
        case .downloadingMetadata:
            return MLXModelDownloadProgress(status: "Checking Gemma 4 26B manifest...", fraction: nil)
        case .planning:
            return MLXModelDownloadProgress(status: "Planning streaming repack...", fraction: nil)
        case .checkingDisk:
            return MLXModelDownloadProgress(status: "Checking free disk space...", fraction: nil)
        case .reservingOutput:
            return MLXModelDownloadProgress(status: "Allocating model storage...", fraction: nil)
        case .copyingPayload(let reusedBytes, let downloadedThisRunBytes, let totalBytes):
            let completed = reusedBytes + downloadedThisRunBytes
            let fraction: Double? = totalBytes > 0
                ? min(1, max(0, Double(completed) / Double(totalBytes)))
                : nil
            let completedGB = Double(completed) / 1_000_000_000
            let totalGB = Double(totalBytes) / 1_000_000_000
            let label = String(format: "Downloading Gemma 4 26B (%.1f / %.1f GB)...", completedGB, totalGB)
            return MLXModelDownloadProgress(status: label, fraction: fraction)
        case .hashingOutput(let fileName):
            return MLXModelDownloadProgress(status: "Verifying \(fileName)...", fraction: nil)
        case .finalizing:
            return MLXModelDownloadProgress(status: "Finalizing Gemma 4 26B install...", fraction: 1.0)
        }
    }
}

nonisolated enum TurboFieldfareError: LocalizedError, Sendable {
    case unsupportedHardware
    case insufficientDiskSpace(availableBytes: UInt64, requiredBytes: UInt64)
    case helperBinaryMissing
    case modelNotInstalled
    case serverStartFailed(String)
    case engineFailed(String)
    case httpError(statusCode: Int, message: String)
    case invalidRecipePayload
    case invalidRecipeEditPayload

    var errorDescription: String? {
        switch self {
        case .unsupportedHardware:
            #if os(iOS)
            return "Gemma 4 26B needs an iPhone 15 Pro or later."
            #else
            return "Gemma 4 26B requires an Apple Silicon Mac with at least 8 GB of unified memory."
            #endif
        case .insufficientDiskSpace(let availableBytes, let requiredBytes):
            let availableGB = String(format: "%.1f", Double(availableBytes) / 1_000_000_000)
            let requiredGB = String(format: "%.1f", Double(requiredBytes) / 1_000_000_000)
            return "Need at least \(requiredGB) GB free to install Gemma 4 26B (\(availableGB) GB available)."
        case .helperBinaryMissing:
            return "Bundled TurboFieldfareServer helper was not found inside Claudia Cooks."
        case .modelNotInstalled:
            #if os(iOS)
            return "Gemma 4 26B isn't downloaded yet. Open Settings, then Model, to download it."
            #else
            return "Gemma 4 26B is not downloaded yet. Open Settings > Models to download it."
            #endif
        case .serverStartFailed(let detail):
            #if os(iOS)
            return "Gemma 4 26B could not start. \(detail)"
            #else
            return "TurboFieldfareServer could not start: \(detail)"
            #endif
        case .engineFailed(let detail):
            return "Gemma 4 26B stopped before it was done. \(detail)"
        case .httpError(let statusCode, let message):
            return "TurboFieldfareServer returned HTTP \(statusCode): \(message)"
        case .invalidRecipePayload:
            return "The recipe response from Gemma 4 could not be parsed. Try generating again."
        case .invalidRecipeEditPayload:
            return "The recipe edit from Gemma 4 could not be applied. Try a more specific edit request."
        }
    }
}

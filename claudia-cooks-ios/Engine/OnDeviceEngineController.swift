//
//  OnDeviceEngineController.swift
//  claudia-cooks-ios
//

import Foundation
import OSLog
import TurboFieldfare
import TurboFieldfareServerCore

//* keeps Gemma loaded inside the app, with the same calls as the Mac's helper controller
actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()
    static let expertCacheSlots = 16

    private let logger = Logger(subsystem: "com.liambsullivan.claudia-cooks", category: "Engine")
    private var session: ServerModelSession?
    private var loading: Task<ServerModelSession, Error>?

    func ensureRunning() async throws -> ServerModelSession {
        await EngineLog.shared.requestBegan()
        if let session { return session }
        if let loading { return try await loading.value }

        guard TurboFieldfareModelStore.isHardwareSupported else { throw TurboFieldfareError.unsupportedHardware }
        guard TurboFieldfareModelStore.isInstalled() else { throw TurboFieldfareError.modelNotInstalled }

        let task = Task.detached(priority: .userInitiated) {
            //! both models at once would go over the app's memory limit
            await MLXModelCache.shared.unload()
            return try await ServerModelSession.load(
                modelDirectory: TurboFieldfareModelStore.modelDirectoryURL,
                maxContext: TurboFieldfareModelStore.recommendedMaxContext,
                promptCacheMode: .singlePrefix,
                runtimeConfiguration: RuntimeConfiguration(
                    expertCacheSlots: Self.expertCacheSlots,
                    rdadvisePolicy: .bounded,
                    prefillChunkTokens: 256
                )
            )
        }
        loading = task
        defer { if loading == task { loading = nil } }

        let started = ContinuousClock.now
        do {
            let loaded = try await task.value
            guard loading == task else { throw CancellationError() }
            session = loaded
            let seconds = (ContinuousClock.now - started) / .seconds(1)
            await EngineLog.shared.modelLoaded(in: seconds)
            logger.info("model loaded in \(seconds) s")
            return loaded
        } catch let error as CancellationError {
            throw error
        } catch {
            logger.error("model failed to load: \(String(describing: error))")
            throw TurboFieldfareError.serverStartFailed(error.localizedDescription)
        }
    }

    func markHealthy() {}

    func markUnhealthy() {}

    func stop() {
        loading?.cancel()
        loading = nil
        session = nil
    }

    //* gives the memory back while nothing is being written
    func stopIfIdle() async {
        guard loading == nil, await !InferenceActivityTracker.shared.isBusy else { return }
        session = nil
    }
}

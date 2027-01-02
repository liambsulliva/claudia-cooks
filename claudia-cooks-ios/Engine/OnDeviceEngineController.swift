//
//  OnDeviceEngineController.swift
//  claudia-cooks-ios
//

import Foundation
import OSLog
import TurboFieldfare
import TurboFieldfareServerCore

private nonisolated struct LateSession: Sendable {
    weak let session: ServerModelSession?
}

//* keeps Gemma loaded inside the app, with the same calls as the Mac's helper controller
actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()
    static let expertCacheSlots = RuntimeConfiguration.phone.expertCacheSlots

    private let logger = Logger(subsystem: "com.liambsullivan.claudia-cooks", category: "Engine")
    private var session: ServerModelSession?
    private var loading: Task<ServerModelSession, Error>?
    //* ends once every session let go so far has left memory
    private var leaving: Task<Void, Never>?

    func ensureRunning() async throws -> ServerModelSession {
        await EngineLog.shared.requestBegan()
        if let session { return session }
        if let loading { return try await loading.value }

        guard TurboFieldfareModelStore.isHardwareSupported else { throw TurboFieldfareError.unsupportedHardware }
        guard TurboFieldfareModelStore.isInstalled() else { throw TurboFieldfareError.modelNotInstalled }

        let leaving = leaving
        let task = Task.detached(priority: .userInitiated) {
            //! two models at once would go over the app's memory limit
            await leaving?.value
            await MLXModelCache.shared.unload()
            // the model can be switched while the other one unloads
            try Task.checkCancellation()
            return try await ServerModelSession.load(
                modelDirectory: TurboFieldfareModelStore.modelDirectoryURL,
                maxContext: TurboFieldfareModelStore.recommendedMaxContext,
                promptCacheMode: .singlePrefix,
                runtimeConfiguration: .phone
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
            throw TurboFieldfareError.serverStartFailed(String(describing: error))
        }
    }

    func markHealthy() {}

    func markUnhealthy() {}

    //* returns once the memory is free, since the caller loads another model next
    func stop() async {
        letGo()
        await leaving?.value
    }

    //! a session stays in memory while a request runs on it, even a cancelled one, and a cancelled load still finishes
    private func letGo() {
        guard isLoaded else { return }
        let earlier = leaving, load = loading
        load?.cancel()
        // a task of its own, since holding on to the load would keep its session in memory
        let late = Task { LateSession(session: try? await load?.value) }
        leaving = Task { [weak session] in
            await earlier?.value
            let late = await late.value
            // an idle session is only held for a moment, so one that is never released can't block the next model
            var idleChecks = 0
            while let isIdle = (session ?? late.session)?.isIdle, idleChecks < 100 {
                idleChecks = isIdle ? idleChecks + 1 : 0
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        loading = nil
        session = nil
    }

    var isLoaded: Bool { session != nil || loading != nil }

    //* gives the memory back while nothing is being written or read
    func stopIfIdle() async -> Bool {
        guard await !InferenceActivityTracker.shared.isBusy else { return false }
        //! no await from here on, or a request could start on a session that is being dropped
        guard loading == nil, session?.isIdle == true else { return false }
        letGo()
        return true
    }
}

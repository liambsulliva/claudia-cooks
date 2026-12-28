//
//  EnginePause.swift
//  claudia-cooks-ios
//

import Observation
import TurboFieldfare
import UIKit

//* holds the engine between two GPU steps while the app is in the background or the phone is too hot
@MainActor
@Observable
final class EnginePause {
    static let shared = EnginePause()

    private(set) var isCoolingDown = false
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var isInactive = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var unloadTask: Task<Void, Never>?
    // iOS lets an app run for about 30 seconds after it leaves the screen
    private static let secondsKeptInBackground = 20

    var allowsWarmUps: Bool {
        let info = ProcessInfo.processInfo
        return !EngineTest.isRunning && !isInBackground && !info.isLowPowerModeEnabled && info.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    func start() {
        guard observers.isEmpty else { return }
        observe(UIApplication.willResignActiveNotification) { pause in
            pause.isInactive = true
            pause.update()
        }
        observe(UIApplication.didBecomeActiveNotification) { pause in
            pause.isInactive = false
            pause.update()
        }
        observe(UIApplication.didEnterBackgroundNotification) { pause in
            pause.isInBackground = true
            pause.update()
            TurboFieldfareBackend.shared.pauseWarmUps()
            pause.unloadSoon()
        }
        observe(UIApplication.willEnterForegroundNotification) { pause in
            pause.isInBackground = false
            pause.unloadTask?.cancel()
            pause.update()
            TurboFieldfareBackend.shared.resumeWarmUps()
        }
        observe(UIApplication.didReceiveMemoryWarningNotification) { _ in
            Task { await Self.freeMemoryIfIdle() }
        }
        observe(ProcessInfo.thermalStateDidChangeNotification) { $0.checkHeat() }
        checkHeat()
    }

    //* a quick look at another app keeps the model loaded
    private func unloadSoon() {
        unloadTask?.cancel()
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.secondsKeptInBackground))
            if !Task.isCancelled { await Self.freeMemoryIfIdle() }
            if !Task.isCancelled { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private static func freeMemoryIfIdle() async {
        //! a prompt held at the GPU gate keeps the engine alive, and unloading it now would load a second one next to it
        guard !TurboFieldfareBackend.shared.isReadingAhead else { return }
        if await TurboFieldfareServerController.shared.stopIfIdle() {
            TurboFieldfareBackend.shared.engineDidUnload()
        }
        guard await !InferenceActivityTracker.shared.isBusy else { return }
        await MLXModelCache.shared.unload()
    }

    private func checkHeat() {
        isCoolingDown = ProcessInfo.processInfo.thermalState == .critical
        update()
    }

    //! iOS refuses GPU work from the background, so this has to finish before the app is suspended
    private func update() {
        MLXPause.shared.isClosed = isInactive || isInBackground || isCoolingDown
        if isInBackground || isCoolingDown {
            _ = GPUGate.shared.close()
        } else {
            GPUGate.shared.open()
        }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (EnginePause) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        })
    }
}

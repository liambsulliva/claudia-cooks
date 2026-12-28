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

    var allowsWarmUps: Bool {
        let info = ProcessInfo.processInfo
        return !isInBackground && !info.isLowPowerModeEnabled && info.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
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
            Self.freeMemoryIfIdle()
        }
        observe(UIApplication.willEnterForegroundNotification) { pause in
            pause.isInBackground = false
            pause.update()
        }
        observe(UIApplication.didReceiveMemoryWarningNotification) { _ in
            Self.freeMemoryIfIdle()
        }
        observe(ProcessInfo.thermalStateDidChangeNotification) { $0.checkHeat() }
        checkHeat()
    }

    private static func freeMemoryIfIdle() {
        Task {
            await TurboFieldfareServerController.shared.stopIfIdle()
            guard await !InferenceActivityTracker.shared.isBusy else { return }
            await MLXModelCache.shared.unload()
        }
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

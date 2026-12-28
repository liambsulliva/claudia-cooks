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
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        observe(UIApplication.didEnterBackgroundNotification) { pause in
            pause.isInBackground = true
            pause.update()
            Task { await TurboFieldfareServerController.shared.stopIfIdle() }
        }
        observe(UIApplication.willEnterForegroundNotification) { pause in
            pause.isInBackground = false
            pause.update()
        }
        observe(UIApplication.didReceiveMemoryWarningNotification) { _ in
            Task { await TurboFieldfareServerController.shared.stopIfIdle() }
        }
        observe(ProcessInfo.thermalStateDidChangeNotification) { $0.checkHeat() }
        checkHeat()
    }

    private func checkHeat() {
        isCoolingDown = ProcessInfo.processInfo.thermalState == .critical
        update()
    }

    //! iOS refuses GPU work from the background, so this has to finish before the app is suspended
    private func update() {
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

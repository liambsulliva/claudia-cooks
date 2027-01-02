//
//  PowerSource.swift
//  claudia-cooks
//

import Foundation
#if os(iOS)
import UIKit
#else
import IOKit.ps
#endif

//* says whether the device runs on its battery, where the model does no work that can wait
@MainActor
enum PowerSource {
    static let didChange = Notification.Name("powerSourceDidChange")

    #if os(iOS)
    static var isOnBattery: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return UIDevice.current.batteryState == .unplugged
    }

    private static var observer: NSObjectProtocol?

    static func startWatching() {
        guard observer == nil else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        observer = NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { _ in
            NotificationCenter.default.post(name: PowerSource.didChange, object: nil)
        }
    }
    #else
    static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }

    private static var source: CFRunLoopSource?

    static func startWatching() {
        guard source == nil, let created = IOPSCreateLimitedPowerNotification({ _ in
            NotificationCenter.default.post(name: PowerSource.didChange, object: nil)
        }, nil)?.takeRetainedValue() else { return }
        source = created
        CFRunLoopAddSource(CFRunLoopGetMain(), created, .defaultMode)
    }
    #endif
}

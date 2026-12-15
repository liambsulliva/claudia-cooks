//
//  CookingMeasurementPreferenceStore.swift
//  claudia-cooks
//

import Foundation

enum CookingMeasurementPreferenceStore: Sendable {
    static let userDefaultsKey = "preferredCookingMeasurementSystem"

    static var preferredSystem: CookingMeasurementSystem? {
        guard let raw = UserDefaults.standard.string(forKey: userDefaultsKey) else {
            return nil
        }

        return CookingMeasurementSystem(rawValue: raw)
    }
}

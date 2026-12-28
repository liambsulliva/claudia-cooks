//
//  FastReadingPreferenceStore.swift
//  claudia-cooks
//

import Foundation

nonisolated enum FastReadingPreferenceStore {
    static let userDefaultsKey = "fastReadingEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: userDefaultsKey)
    }
}

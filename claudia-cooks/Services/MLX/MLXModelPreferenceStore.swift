//
//  MLXModelPreferenceStore.swift
//  claudia-cooks
//

import Foundation

enum MLXModelPreferenceStore: Sendable {
    private static let preferredModelNameKey = "mlxPreferredModelName"
    private static let customModelNamesKey = "mlxCustomModelNames"

    static var preferredModelName: String? {
        get {
            //! a stored name outside the catalog would run through MLX with no row in settings
            guard let modelName = normalizedModelName(UserDefaults.standard.string(forKey: preferredModelNameKey)),
                  TurboFieldfareModelStore.isTurboFieldfareModel(modelName) || customModelNames.contains(modelName) else {
                return nil
            }

            return modelName
        }
        set {
            guard let modelName = normalizedModelName(newValue) else {
                UserDefaults.standard.removeObject(forKey: preferredModelNameKey)
                return
            }

            UserDefaults.standard.set(modelName, forKey: preferredModelNameKey)
        }
    }

    static var customModelNames: [String] {
        get {
            guard let data = UserDefaults.standard.data(forKey: customModelNamesKey),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }

            return uniqueModelNames(decoded)
        }
        set {
            let normalized = uniqueModelNames(newValue)
            if normalized.isEmpty {
                UserDefaults.standard.removeObject(forKey: customModelNamesKey)
                return
            }

            if let data = try? JSONEncoder().encode(normalized) {
                UserDefaults.standard.set(data, forKey: customModelNamesKey)
            }
        }
    }

    @discardableResult
    static func addCustomModelName(_ modelName: String) -> String? {
        guard let normalized = normalizedModelName(modelName) else {
            return nil
        }

        var names = customModelNames
        if !names.contains(normalized) {
            names.append(normalized)
            customModelNames = names
        }
        return normalized
    }

    static func removeCustomModelName(_ modelName: String) {
        guard let normalized = normalizedModelName(modelName) else {
            return
        }

        if preferredModelName == normalized {
            preferredModelName = nil
        }
        customModelNames = customModelNames.filter { $0 != normalized }
    }

    static func normalizedModelName(_ modelName: String?) -> String? {
        guard let modelName else {
            return nil
        }

        let trimmed = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func uniqueModelNames(_ modelNames: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []

        for modelName in modelNames {
            guard let normalized = normalizedModelName(modelName),
                  !seen.contains(normalized),
                  !TurboFieldfareModelStore.isTurboFieldfareModel(normalized) else {
                continue
            }

            seen.insert(normalized)
            result.append(normalized)
        }

        return result
    }
}

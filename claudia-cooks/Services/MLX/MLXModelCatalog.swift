//
//  MLXModelCatalog.swift
//  claudia-cooks
//

import Foundation

struct MLXModelOption: Identifiable, Equatable, Sendable {
    let modelName: String
    let displayName: String
    let detail: String
    let isCustom: Bool

    var id: String { modelName }

    static var builtIn: MLXModelOption {
        MLXModelOption(
            modelName: TurboFieldfareModelStore.modelIdentifier,
            displayName: TurboFieldfareModelStore.displayName,
            detail: "26B MoE recipe model running in ~2 GB RAM with SSD expert streaming.",
            isCustom: false
        )
    }

    static func custom(modelName: String) -> MLXModelOption {
        MLXModelOption(
            modelName: modelName,
            displayName: customDisplayName(for: modelName),
            detail: "Custom Hugging Face model repository.",
            isCustom: true
        )
    }

    private static func customDisplayName(for modelName: String) -> String {
        let components = modelName.split(separator: "/")
        guard let last = components.last else {
            return modelName
        }
        return String(last)
    }
}

enum MLXModelCatalog {
    static var allOptions: [MLXModelOption] {
        [MLXModelOption.builtIn] + MLXModelPreferenceStore.customModelNames.map(MLXModelOption.custom)
    }

    static func option(for modelName: String) -> MLXModelOption {
        allOptions.first { $0.modelName == modelName }
            ?? MLXModelOption.custom(modelName: modelName)
    }
}

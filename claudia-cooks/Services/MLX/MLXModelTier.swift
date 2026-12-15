//
//  MLXModelTier.swift
//  claudia-cooks
//

import Foundation

enum MLXModelTier: String, CaseIterable, Codable, Identifiable, Sendable {
    case turboGemma4
    case fast
    case fastest

    var id: String { rawValue }

    var backendKind: ModelBackendKind {
        switch self {
        case .turboGemma4:
            .turboFieldfare
        case .fast, .fastest:
            .mlx
        }
    }

    var checkboxLabel: String {
        switch self {
        case .turboGemma4:
            "Gemma 4 26B via TurboFieldfare (default, best recipes)"
        case .fast:
            "Qwen3 1.7B via MLX (fast, ~1 GB)"
        case .fastest:
            "Qwen3 0.6B via MLX (fastest, <400 MB)"
        }
    }

    var checklistDetail: String {
        switch self {
        case .turboGemma4:
            "26B MoE model streamed from SSD in ~2 GB RAM; ~14.3 GB download with pause and resume."
        case .fast:
            "Smaller MLX model for quick updates when disk space is tight."
        case .fastest:
            "Smallest download and lowest latency for instant drafts."
        }
    }

    var settingsTitle: String {
        switch self {
        case .turboGemma4:
            TurboFieldfareModelStore.displayName
        case .fast:
            "Qwen3 1.7B"
        case .fastest:
            "Qwen3 0.6B"
        }
    }

    var settingsDetail: String {
        switch self {
        case .turboGemma4:
            "26B MoE recipe model running in ~2 GB RAM with SSD expert streaming."
        case .fast:
            "Lightweight MLX recipe model with a small 1 GB download."
        case .fastest:
            "Smallest MLX recipe model for the fastest local generation."
        }
    }

    var modelName: String {
        switch self {
        case .turboGemma4:
            TurboFieldfareModelStore.modelIdentifier
        case .fast:
            MLXConfiguration.shared.defaultModel
        case .fastest:
            MLXConfiguration.shared.lowMemoryModel
        }
    }

    static func tier(forModelName modelName: String) -> MLXModelTier? {
        allCases.first { $0.modelName == modelName }
    }
}

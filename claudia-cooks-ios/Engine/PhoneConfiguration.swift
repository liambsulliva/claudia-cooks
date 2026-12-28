//
//  PhoneConfiguration.swift
//  claudia-cooks-ios
//

import Foundation
import TurboFieldfare

//* ways to run Gemma on a phone, compared by the engine test
nonisolated enum EngineSetup: String, CaseIterable {
    case small
    case fast16
    case fast24
    case fast32

    //! count this up when a change to the engine makes the old results wrong
    private static let scoresKey = "engineScores1"

    //* the one under test, or the fastest one measured on this phone
    static let chosen: EngineSetup = {
        if let name = UserDefaults.standard.string(forKey: "engineSetup"), let setup = EngineSetup(rawValue: name) { return setup }
        let scores = UserDefaults.standard.dictionary(forKey: scoresKey) as? [String: Double] ?? [:]
        return scores.min { $0.value < $1.value }.flatMap { EngineSetup(rawValue: $0.key) } ?? .small
    }()

    //* nil for a setup that failed, so it is never chosen
    func save(recipeSeconds: Double?) {
        var scores = UserDefaults.standard.dictionary(forKey: Self.scoresKey) as? [String: Double] ?? [:]
        scores[rawValue] = recipeSeconds
        UserDefaults.standard.set(scores, forKey: Self.scoresKey)
    }

    var configuration: RuntimeConfiguration {
        switch self {
        case .small:
            //! without forceLogitsHead the engine refuses every request above temperature 0, which includes recipes
            RuntimeConfiguration(expertCacheSlots: 16, rdadvisePolicy: .bounded, prefillChunkTokens: 256, forceLogitsHead: true)
        case .fast16: Self.fast(slots: 16)
        case .fast24: Self.fast(slots: 24)
        case .fast32: Self.fast(slots: 32)
        }
    }

    private static func fast(slots: Int) -> RuntimeConfiguration {
        RuntimeConfiguration(
            expertCacheSlots: slots,
            rdadvisePolicy: .bounded,
            prefillChunkTokens: 1024,
            forceLogitsHead: true,
            earlyExpertRead: .router,
            fastPrefill: true,
            mapsExpertsWhileWriting: false
        )
    }
}

extension RuntimeConfiguration {
    nonisolated static let phone = EngineSetup.chosen.configuration
}

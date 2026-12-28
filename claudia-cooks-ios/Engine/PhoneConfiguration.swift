//
//  PhoneConfiguration.swift
//  claudia-cooks-ios
//

import Foundation
import TurboFieldfare

//* ways to run Gemma on a phone, compared by the engine test
nonisolated enum EngineSetup: String, CaseIterable {
    case small
    case fast24
    case direct24
    case direct32
    case direct40
    case early32

    //! count this up when a change to the engine makes the old results wrong
    private static let scoresKey = "engineScores1"

    //* the one under test, or the fastest one measured on this phone
    static let chosen: EngineSetup = {
        if let name = UserDefaults.standard.string(forKey: "engineSetup"), let setup = EngineSetup(rawValue: name) { return setup }
        let scores = UserDefaults.standard.dictionary(forKey: scoresKey) as? [String: Double] ?? [:]
        return allCases.filter { scores[$0.rawValue] != nil }.min { scores[$0.rawValue]! < scores[$1.rawValue]! } ?? .fast24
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
        case .fast24: Self.fast(slots: 24, isDirect: false)
        case .direct24: Self.fast(slots: 24)
        case .direct32: Self.fast(slots: 32)
        case .direct40: Self.fast(slots: 40)
        case .early32: Self.fast(slots: 32, earlyReads: 3)
        }
    }

    private static func fast(slots: Int, isDirect: Bool = true, earlyReads: Int = 1) -> RuntimeConfiguration {
        RuntimeConfiguration(
            expertCacheSlots: slots,
            // the advice loads the file cache, so direct reads would fetch everything twice
            rdadvisePolicy: isDirect ? .off : .bounded,
            prefillChunkTokens: 1024,
            forceLogitsHead: true,
            earlyExpertRead: .router,
            fastPrefill: true,
            mapsExpertsWhileWriting: false,
            readsExpertsDirectly: isDirect,
            readsLayersAhead: isDirect,
            earlyReadsPerLayer: earlyReads
        )
    }
}

extension RuntimeConfiguration {
    nonisolated static let phone = EngineSetup.chosen.configuration
}

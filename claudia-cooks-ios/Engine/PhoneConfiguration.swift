//
//  PhoneConfiguration.swift
//  claudia-cooks-ios
//

import TurboFieldfare

extension RuntimeConfiguration {
    nonisolated static let phone = RuntimeConfiguration(
        expertCacheSlots: 16,
        rdadvisePolicy: .bounded,
        prefillChunkTokens: 256,
        //! without this the engine refuses every request above temperature 0, which includes recipes
        forceLogitsHead: true
    )
}

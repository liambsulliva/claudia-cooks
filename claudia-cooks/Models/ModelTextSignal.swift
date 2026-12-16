//
//  ModelTextSignal.swift
//  claudia-cooks
//

import Foundation

//* tells whoever started a model request that its first text has arrived, even before that text reads as a recipe
nonisolated enum ModelTextSignal {
    @TaskLocal static var onFirstText: (@Sendable () -> Void)?
}

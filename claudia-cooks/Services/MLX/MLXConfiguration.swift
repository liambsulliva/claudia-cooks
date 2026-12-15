//
//  MLXConfiguration.swift
//  claudia-cooks
//

import Foundation
import HuggingFace

struct MLXConfiguration: Sendable {
    static let shared = MLXConfiguration()

    let downloadPatterns = ["*.safetensors", "*.json", "*.jinja"]

    func repoID(for modelName: String) throws -> Repo.ID {
        guard let repoID = Repo.ID(rawValue: modelName) else {
            throw MLXClientError.invalidModelIdentifier(modelName)
        }

        return repoID
    }
}

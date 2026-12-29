//
//  ModelSizes.swift
//  claudia-cooks-ios
//

import Foundation
import Observation

//* the download size of each custom model, and whether its weights fit in the app's memory
@MainActor
@Observable
final class ModelSizes {
    static let shared = ModelSizes()

    private(set) var bytes: [String: Int]
    private static let storageKey = "customModelSizes"

    //* what iOS lets the app use, read at launch before any model is loaded, or nil in the simulator
    private static let memoryLimit: Int? = {
        let available = os_proc_available_memory()
        return available > 0 ? available : nil
    }()

    private init() {
        bytes = UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: Int] ?? [:]
        _ = Self.memoryLimit
    }

    func load(_ modelNames: [String]) async {
        for name in modelNames where bytes[name] == nil {
            guard let size = await Self.fetch(name) else { continue }
            bytes[name] = size
        }
        UserDefaults.standard.set(bytes, forKey: Self.storageKey)
    }

    func isTooLarge(_ modelName: String) -> Bool {
        guard let limit = Self.memoryLimit, let size = bytes[modelName] else { return false }
        // the text being written takes room beside the weights
        return size + 700_000_000 > limit
    }

    private static func fetch(_ modelName: String) async -> Int? {
        struct Model: Decodable {
            struct File: Decodable {
                let rfilename: String
                let size: Int?
            }
            let siblings: [File]
        }

        guard let url = URL(string: "https://huggingface.co/api/models/\(modelName)?blobs=true"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let model = try? JSONDecoder().decode(Model.self, from: data) else { return nil }
        let size = model.siblings.filter { $0.rfilename.hasSuffix(".safetensors") }.compactMap(\.size).reduce(0, +)
        return size > 0 ? size : nil
    }
}

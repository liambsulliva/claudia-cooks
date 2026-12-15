//
//  IngredientContextArchive.swift
//  claudia-cooks
//

import Foundation

//* keeps each recipe's ingredient texts in a folder inside the library, one file per recipe and none of it in the markdown
nonisolated struct IngredientContextArchive: Sendable {
    static let folderName = "IngredientContext"

    let directory: URL

    func load(_ recipeID: UUID) -> IngredientContextRecord? {
        guard let data = try? Data(contentsOf: fileURL(for: recipeID)) else {
            return nil
        }
        return try? JSONDecoder().decode(IngredientContextRecord.self, from: data)
    }

    //* a failed write only costs the text a rewrite after the next launch
    func save(_ record: IngredientContextRecord, for recipeID: UUID) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(record) else {
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: recipeID), options: .atomic)
    }

    func remove(_ recipeID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: recipeID))
    }

    //* drops the files of recipes that have left the library
    func prune(keeping recipeIDs: Set<UUID>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasSuffix(".json") {
            guard let id = UUID(uuidString: String(name.dropLast(5))), !recipeIDs.contains(id) else {
                continue
            }
            remove(id)
        }
    }

    private func fileURL(for recipeID: UUID) -> URL {
        directory.appendingPathComponent("\(recipeID.uuidString).json", isDirectory: false)
    }
}

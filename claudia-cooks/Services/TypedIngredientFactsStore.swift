//
//  TypedIngredientFactsStore.swift
//  claudia-cooks
//

import Foundation
import Observation

//* keeps generated facts for typed ingredients in one JSON file inside the library
struct TypedIngredientFactsArchive: Sendable {
    static let fileName = "TypedIngredientFacts.json"

    let fileURL: URL

    func load() -> [String: IngredientFacts] {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(DecodedFile.self, from: data),
              file.version == IngredientFactsFile.supportedVersion else {
            return [:]
        }

        return file.ingredients.compactMapValues { entry -> IngredientFacts? in
            guard let record = entry.record else {
                return nil
            }
            return Self.withoutNumbers(record)
        }
    }

    //* writes explicit null numeric fields so vetted numbers are never invented on disk
    func save(_ records: [String: IngredientFacts]) {
        let encoded = EncodedFile(
            version: IngredientFactsFile.supportedVersion,
            ingredients: records.mapValues(EncodedRecord.init)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(encoded) else {
            return
        }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func withoutNumbers(_ record: IngredientFacts) -> IngredientFacts {
        IngredientFacts(
            name: record.name,
            flavour: record.flavour,
            storage: record.storage,
            prep: record.prep,
            per100g: nil,
            gramsPerCup: nil,
            fridgeDays: nil,
            sources: nil
        )
    }

    private struct DecodedFile: Decodable {
        let version: Int
        let ingredients: [String: DecodedEntry]
    }

    private struct DecodedEntry: Decodable {
        let record: IngredientFacts?

        init(from decoder: Decoder) {
            record = try? IngredientFacts(from: decoder)
        }
    }

    private struct EncodedFile: Encodable {
        let version: Int
        let ingredients: [String: EncodedRecord]
    }

    private struct EncodedRecord: Encodable {
        let name: String
        let flavour: String
        let storage: String
        let prep: String

        init(_ record: IngredientFacts) {
            name = record.name
            flavour = record.flavour
            storage = record.storage
            prep = record.prep
        }

        enum CodingKeys: String, CodingKey {
            case name, flavour, storage, prep, per100g, gramsPerCup, fridgeDays
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(flavour, forKey: .flavour)
            try container.encode(storage, forKey: .storage)
            try container.encode(prep, forKey: .prep)
            try container.encodeNil(forKey: .per100g)
            try container.encodeNil(forKey: .gramsPerCup)
            try container.encodeNil(forKey: .fridgeDays)
        }
    }
}

private enum TypedIngredientFactsError: Error {
    case unusableReply
}

/// Writes and caches flavour, storage and prep sentences for typed ingredients missing from the bundled table.
/// Requests run through the shared idle queue so any recipe generation or edit prompt stops them at once.
@MainActor
@Observable
final class TypedIngredientFactsStore: IngredientFactsSource {
    private var records: [String: IngredientFacts]
    private var inFlight: Set<String> = []

    @ObservationIgnored private let archive: TypedIngredientFactsArchive
    @ObservationIgnored private let queue: IngredientContextStore
    @ObservationIgnored private let library: IngredientFactsLibrary

    init(
        archive: TypedIngredientFactsArchive,
        queue: IngredientContextStore,
        library: IngredientFactsLibrary
    ) {
        self.archive = archive
        self.queue = queue
        self.library = library
        self.records = archive.load()
    }

    func facts(forKey key: String) -> IngredientFacts? {
        records[key]
    }

    func isWriting(_ ingredient: String) -> Bool {
        let key = Self.key(for: ingredient)
        return !key.isEmpty && inFlight.contains(key)
    }

    //* queues a write for an ingredient missing from every facts source, and does nothing once it has a record
    func ensureFacts(for ingredient: String, languageName: String? = nil) {
        let displayName = IngredientSelectionLabel.baseOption(from: ingredient)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = IngredientNameKey.key(displayName)
        guard !key.isEmpty,
              library.facts(for: displayName) == nil,
              records[key] == nil,
              !inFlight.contains(key) else {
            return
        }

        inFlight.insert(key)
        let request = TypedIngredientFactsRequest(ingredient: displayName, languageName: languageName).modelRequest
        queue.enqueue(
            IdleModelWork(
                id: "typed-facts:\(key)",
                run: { [weak self] write in
                    let raw = try await write(request) { _ in }
                    guard let parsed = TypedIngredientFactsText.parse(raw, name: displayName) else {
                        throw TypedIngredientFactsError.unusableReply
                    }
                    self?.save(parsed, forKey: key)
                },
                didDrop: { [weak self] in
                    self?.inFlight.remove(key)
                }
            )
        )
    }

    private func save(_ facts: IngredientFacts, forKey key: String) {
        inFlight.remove(key)
        guard library.facts(for: facts.name) == nil else {
            return
        }
        records[key] = facts
        archive.save(records)
    }

    private static func key(for ingredient: String) -> String {
        IngredientNameKey.key(IngredientSelectionLabel.baseOption(from: ingredient))
    }
}

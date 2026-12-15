//
//  IngredientFacts.swift
//  claudia-cooks
//

import Foundation

//* what the app knows about one catalogue item without asking a model
struct IngredientFacts: Codable, Equatable {
    struct Nutrition: Codable, Equatable {
        let kcal: Double
        let protein: Double
        let carbs: Double
        let fat: Double
    }

    struct Sources: Codable, Equatable {
        var nutrition: String?
        var fridgeDays: String?
    }

    let name: String
    let flavour: String
    let storage: String
    let prep: String
    var per100g: Nutrition?
    var gramsPerCup: Double?
    var fridgeDays: Double?
    var sources: Sources?
}

protocol IngredientFactsSource {
    //* takes an IngredientNameKey key, and returns nil when it has no record
    func facts(forKey key: String) -> IngredientFacts?
}

//* the records of one facts file, empty when the file is missing or unreadable
struct IngredientFactsFile: IngredientFactsSource {
    static let supportedVersion = 1

    private let records: [String: IngredientFacts]

    init(data: Data?) {
        guard let data,
              let file = try? JSONDecoder().decode(Contents.self, from: data),
              file.version == Self.supportedVersion else {
            records = [:]
            return
        }
        records = file.ingredients.compactMapValues(\.record)
    }

    init(url: URL?) {
        self.init(data: url.flatMap { try? Data(contentsOf: $0) })
    }

    var count: Int { records.count }

    func facts(forKey key: String) -> IngredientFacts? {
        records[key]
    }

    private struct Contents: Decodable {
        let version: Int
        let ingredients: [String: Entry]
    }

    // one broken record leaves the other records readable
    private struct Entry: Decodable {
        let record: IngredientFacts?

        init(from decoder: Decoder) {
            record = try? IngredientFacts(from: decoder)
        }
    }
}

final class IngredientFactsLibrary {
    static let shared = IngredientFactsLibrary(
        sources: [IngredientFactsFile(url: Bundle.main.url(forResource: "IngredientFacts", withExtension: "json"))]
    )

    private var sources: [any IngredientFactsSource]

    init(sources: [any IngredientFactsSource] = []) {
        self.sources = sources
    }

    //* later sources fill in what the earlier ones lack, such as typed ingredients
    func addSource(_ source: any IngredientFactsSource) {
        sources.append(source)
    }

    //* records are per catalogue item, so "Chicken · Thigh" reads the Chicken record
    func facts(for ingredient: String) -> IngredientFacts? {
        let key = IngredientNameKey.key(IngredientSelectionLabel.baseOption(from: ingredient))
        guard !key.isEmpty else {
            return nil
        }
        return sources.lazy.compactMap { $0.facts(forKey: key) }.first
    }
}

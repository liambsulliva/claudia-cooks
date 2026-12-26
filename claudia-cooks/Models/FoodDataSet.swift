//
//  FoodDataSet.swift
//  claudia-cooks
//

import Foundation

//* the figures the app downloads, each in its own file
nonisolated enum FoodDataSet: String, CaseIterable, Codable, Sendable {
    case nutrition
    case prices

    var fileName: String {
        switch self {
        case .nutrition: "FoodNutrition.json"
        case .prices: "FoodPrices.json"
        }
    }

    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("FoodData", isDirectory: true)
    }

    func url(in folder: URL = Self.folder) -> URL {
        folder.appendingPathComponent(fileName, isDirectory: false)
    }
}

//* the foods of each set, empty until the set is on this Mac
enum FoodTables {
    static var nutrition = FoodNutritionTable(url: FoodDataSet.nutrition.url())
    static var prices = FoodPriceTable(url: FoodDataSet.prices.url())
}

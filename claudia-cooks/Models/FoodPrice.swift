//
//  FoodPrice.swift
//  claudia-cooks
//

import Foundation

//* what a food costs in the US on average, and the package it is usually sold in
struct FoodPrice: WeighedFood, Equatable {
    struct Price: Decodable, Equatable {
        let dollars: Double
        let unit: String
        let gramsPerUnit: Double
        let package: String
        let gramsPerPackage: Double
        //* what to buy for each gram used, such as the lemons behind lemon juice
        var gramsBoughtPerGram: Double?
        //* the share left after peeling and trimming, which an amount in cups or pieces has already lost
        var edibleShare: Double?
        var source: String?

        var packageDollars: Double { dollars * gramsPerPackage / gramsPerUnit }
    }

    let names: [String]
    var gramsPerCup: Double?
    var gramsPerPiece: [String: Double]
    //* nil for a food no source has a price for, which is listed so it never takes the price of another kind
    var price: Price?
}

typealias FoodPriceTable = FoodTable<FoodPrice>

extension FoodTable where Food == FoodPrice {
    static var shared: FoodPriceTable { FoodTables.prices }
}

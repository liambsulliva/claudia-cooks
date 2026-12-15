//
//  IngredientFacts+Formatting.swift
//  claudia-cooks
//

import Foundation

extension IngredientFacts {
    //* formats fridge life in days up to 60 days, and in rounded whole months past 60 days
    static func formattedFridgeDuration(_ days: Double) -> String {
        if days > 60 {
            let months = Int((days / 30).rounded())
            return months == 1 ? "1 month" : "\(months) months"
        }
        if days == 1 {
            return "1 day"
        }
        let formatted = days.formatted(.number.precision(.fractionLength(0...1)))
        return "\(formatted) days"
    }
}

//
//  ChipInspector.swift
//  claudia-cooks
//

import Foundation
import Observation

struct InspectedChip: Equatable {
    enum Kind: String {
        case time, temp, measure
    }

    var kind: Kind
    // the chip's own text, as in "10 minutes" or "1/2 cup"
    var text: String
    // the step or ingredient line the chip sits in, as plain text
    var line: String
    // C or F from the rest of the recipe, for a temperature written without one
    var scale: String?
    // the recipe a timer was started from, once that may not be the open one
    var recipeID: UUID?
    // the language the recipe is written in, which the modal and the timer tags speak
    var language = RecipeGenerationLanguage.english
}

//* one per window, the paper opens the chip modal by setting the inspected chip
@Observable
final class ChipInspector {
    var inspected: InspectedChip?

    func inspect(_ chip: InspectedChip) {
        inspected = chip
    }

    func close() {
        inspected = nil
    }
}

//
//  IngredientInspector.swift
//  claudia-cooks
//

import Foundation
import Observation

struct InspectedIngredient: Equatable {
    // a catalogue item, a selection such as "Chicken · Thigh", a typed item or a name from a recipe
    var name: String
    var category: IngredientCategory?
}

//* one per window, any view under it opens the ingredient modal by setting the inspected ingredient
@Observable
final class IngredientInspector {
    var inspected: InspectedIngredient?
    // the ingredient the modal last sent to the graph, for the graph to bring into view
    var graphFocus: String?

    func inspect(_ name: String, category: IngredientCategory? = nil) {
        inspected = InspectedIngredient(name: name, category: category)
    }

    func close() {
        inspected = nil
    }
}

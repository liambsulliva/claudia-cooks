//
//  TypedIngredientFactsStore+Live.swift
//  claudia-cooks
//

import Foundation

extension TypedIngredientFactsStore {
    //* the app's typed-ingredient facts store, registered behind the bundled table
    static let shared: TypedIngredientFactsStore = {
        let store = TypedIngredientFactsStore(
            archive: .library,
            queue: .shared,
            library: .shared
        )
        IngredientFactsLibrary.shared.addSource(store)
        return store
    }()
}

extension TypedIngredientFactsArchive {
    static var library: TypedIngredientFactsArchive {
        TypedIngredientFactsArchive(
            fileURL: RecipePreferenceCache.defaultLibraryURL()
                .appendingPathComponent(fileName, isDirectory: false)
        )
    }
}

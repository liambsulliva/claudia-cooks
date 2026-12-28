//
//  ClaudiaCooksApp.swift
//  claudia-cooks-ios
//

import SwiftUI

@main
struct ClaudiaCooksApp: App {
    @State private var libraryStore = RecipeLibraryStore()
    @State private var ingredientCatalog = IngredientCatalogStore.shared

    init() {
        #if DEBUG
        StartScreen.prepare()
        #endif
        EnginePause.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView(libraryStore: libraryStore)
                .environment(libraryStore)
                .environment(ingredientCatalog)
                #if DEBUG
                .task { await EngineTest.runIfAsked() }
                #endif
        }
    }
}

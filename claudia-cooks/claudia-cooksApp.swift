//
//  claudia-cooksApp.swift
//  claudia-cooks
//

import SwiftUI

@main
struct ClaudiasCookingApp: App {
    @State private var libraryStore = RecipeLibraryStore()
    @State private var ingredientCatalog = IngredientCatalogStore.shared

    var body: some Scene {
        //! one window, since a second one would save its own copy of the same recipes
        Window("Claudia Cooks", id: "main") {
            ContentView(libraryStore: libraryStore)
                .environment(libraryStore)
                .environment(ingredientCatalog)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    libraryStore.flushPendingMarkdownSave()
                }
                .onAppear {
                    ClickAwayFocus.install()
                    _ = TypedIngredientFactsStore.shared
                    let isUpgrade = TurboFieldfareModelStore.isInstalled() || libraryStore.recipes.contains { !$0.isBlank }
                    Task {
                        await FoodDataStore.shared.downloadForUpgrade(isUpgrade: isUpgrade, usesNutrition: MacroCalculationsPreferenceStore.isEnabled)
                    }
                    // the Dock can keep a blank icon that macOS saved from an older build
                    NSApp.applicationIconImage = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
                        .flatMap(NSImage.init(contentsOf:))
                        ?? NSImage(named: "AppIcon")
                }
        }
        .defaultSize(
            width: AppWindowMetrics.builderDefaultSize.width,
            height: AppWindowMetrics.builderDefaultSize.height
        )
        .windowResizability(.contentMinSize)
        .commands { RecipeImportCommands() }

        Settings {
            AppSettingsView()
        }
    }
}

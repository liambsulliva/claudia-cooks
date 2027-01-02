//
//  IngredientContextStore+Live.swift
//  claudia-cooks
//

import Foundation

extension IngredientContextStore {
    //* the app's one store, which writes with the active model and keeps its files inside the recipe library
    static let shared = IngredientContextStore(archive: .library, backend: .live)
}

extension IngredientContextArchive {
    static var library: IngredientContextArchive {
        IngredientContextArchive(
            directory: RecipePreferenceCache.privateURL()
                .appendingPathComponent(folderName, isDirectory: true)
        )
    }
}

extension IngredientContextBackend {
    static var live: IngredientContextBackend {
        IngredientContextBackend(
            isReady: {
                await RecipeGenerationService.isReadyForBackgroundWriting()
            },
            write: { request, onPartialText in
                try await RecipeGenerationService.writeIdleText(request, onPartialText: onPartialText)
            },
            didDrain: {
                RecipeGenerationService.backgroundWritingDidDrain()
            },
            holdsBackground: { PowerSource.isOnBattery }
        )
    }
}

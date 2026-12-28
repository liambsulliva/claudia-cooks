//
//  ContentView.swift
//  claudia-cooks
//

import SwiftUI

struct ContentView: View {
    //* lives as long as the window, so a recipe goes on generating while others are opened or added
    @State private var session: RecipeSessionController

    init(libraryStore: RecipeLibraryStore) {
        _session = State(initialValue: RecipeSessionController(libraryStore: libraryStore, fileReader: RecipeFileReader()))
    }

    var body: some View {
        FrameworkDetailView(session: session)
            .modifier(BuilderMinimumWindowSize(mode: .builder))
            .windowChrome(mode: .builder)
            .foregroundStyle(Color.appText)
            .tint(.appControl)
    }
}

private struct BuilderMinimumWindowSize: ViewModifier {
    let mode: AppWindowMode

    //! one frame for both modes, since a branch here would build a second editor and lock the split view's width
    func body(content: Content) -> some View {
        let minimum = mode == .builder ? AppWindowMetrics.builderMinimumSize : nil

        content.frame(minWidth: minimum?.width, minHeight: minimum?.height)
    }
}

#Preview {
    let store = RecipeLibraryStore()
    ContentView(libraryStore: store)
        .environment(store)
        .environment(IngredientCatalogStore())
        .frame(width: 800, height: 700)
}

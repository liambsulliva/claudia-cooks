//
//  ContentView.swift
//  claudia-cooks
//

import SwiftUI

struct ContentView: View {
    @Environment(RecipeLibraryStore.self) private var libraryStore
    //* lives as long as the window, so a recipe goes on generating while others are opened or added
    @State private var session: RecipeSessionController?

    private var windowMode: AppWindowMode {
        session == nil ? .frameworkPicker : .builder
    }

    var body: some View {
        Group {
            if let session {
                FrameworkDetailView(session: session)
            } else {
                frameworkPickerRoot
            }
        }
        .modifier(BuilderMinimumWindowSize(mode: windowMode))
        .windowChrome(mode: windowMode)
        .onAppear(perform: openBuilderIfRecipesExist)
    }

    private func openBuilderIfRecipesExist() {
        guard session == nil, let mostRecent = libraryStore.recipes.first else {
            return
        }

        openBuilder(for: mostRecent.id, framework: mostRecent.framework)
    }

    private func openBuilder(for recipeID: UUID, framework: RecipeFramework) {
        session = RecipeSessionController(
            recipeID: recipeID,
            framework: framework,
            libraryStore: libraryStore
        )
    }

    private var frameworkPickerRoot: some View {
        RecipeFrameworksSection { framework in
            openBuilder(for: UUID(), framework: framework)
        }
        .padding(32)
        .frame(
            width: AppWindowMetrics.pickerSize.width,
            height: AppWindowMetrics.pickerSize.height,
            alignment: .top
        )
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.appBackground.ignoresSafeArea() }
        .containerBackground(Color.appBackground, for: .window)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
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
    ContentView()
        .environment(RecipeLibraryStore())
        .environment(IngredientCatalogStore())
        .frame(width: 800, height: 700)
}

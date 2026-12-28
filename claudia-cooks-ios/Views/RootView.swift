//
//  RootView.swift
//  claudia-cooks-ios
//

import SwiftUI

enum AppScreen: Hashable {
    case newRecipe
    case recipe
}

struct RootView: View {
    //* lives as long as the window, so a recipe goes on writing while others are opened
    @State private var session: RecipeSessionController
    @State private var path: [AppScreen] = []

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.scenePhase) private var scenePhase

    init(libraryStore: RecipeLibraryStore) {
        _session = State(initialValue: RecipeSessionController(libraryStore: libraryStore, fileReader: RecipeFileReader()))
    }

    var body: some View {
        NavigationStack(path: $path) {
            RecipeListView(session: session, path: $path)
                .navigationDestination(for: AppScreen.self) { screen in
                    switch screen {
                    case .newRecipe: NewRecipeView(session: session, path: $path)
                    case .recipe: RecipeView(session: session, path: $path)
                    }
                }
        }
        .foregroundStyle(Color.appText)
        .tint(.appText)
        #if DEBUG
        .task { path = StartScreen.chosen?.open(in: session, library: libraryStore) ?? path }
        #endif
        .onChange(of: libraryStore.recipes) { previous, _ in
            session.libraryDidChange(from: previous)
        }
        .onChange(of: libraryStore.externalEditRevisions) { previous, current in
            session.loadExternalEdits(to: Set(current.keys.filter { previous[$0] != current[$0] }))
        }
        .onChange(of: session.generatingRecipeIDs) {
            session.loadDeferredExternalEdits()
        }
        // the phone would lock before a recipe is done, and writing stops when it does
        .onChange(of: session.generatingRecipeIDs.isEmpty, initial: true) { _, isIdle in
            UIApplication.shared.isIdleTimerDisabled = !isIdle
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { libraryStore.flushPendingMarkdownSave() }
        }
    }
}

//* the swipe back that a hidden navigation bar turns off
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

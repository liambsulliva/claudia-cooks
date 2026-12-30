//
//  RootView.swift
//  claudia-cooks-ios
//

import SwiftUI

enum AppScreen: Hashable {
    case newRecipe
    case recipe
    case settings
    case model, theme, language, units, preferences, credits
}

struct RootView: View {
    //* lives as long as the window, so a recipe goes on writing while others are opened
    @State private var session: RecipeSessionController
    @State private var path: [AppScreen] = []
    @State private var hasSheet = false
    @State private var recipePages = RecipePages()

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    private let coordinator = ModelInstallCoordinator.shared

    init(libraryStore: RecipeLibraryStore) {
        let session = RecipeSessionController(libraryStore: libraryStore, fileReader: RecipeFileReader())
        _session = State(initialValue: session)
    }

    //* the phone would lock before a recipe or a download is done, and both stop when it does
    private var staysAwake: Bool {
        !session.generatingRecipeIDs.isEmpty || coordinator.isDownloading
    }

    var body: some View {
        screens
            .environment(\.recipePages, recipePages)
            .foregroundStyle(Color.appText)
            .tint(.appText)
            .modifier(ModelDownloadPage(session: session, setup: session.mlxSetup, isSheet: widthClass == .regular, waits: hasSheet))
            .task {
                ModelDownload.shared.attach(to: session.mlxSetup)
                #if DEBUG
                path = StartScreen.chosen?.open(in: session, library: libraryStore) ?? path
                #endif
            }
            .task {
                //! the first web view holds the main thread while WebKit sets itself up, so this waits until nobody is touching the screen
                guard (try? await Task.sleep(for: .seconds(1))) != nil, await TouchWatch.quietMoment() else { return }
                recipePages.fill(for: session.activeBuilder.framework)
            }
            .onAppear { KitchenTimers.shared.appDidOpen() }
            .onChange(of: libraryStore.recipes) { previous, _ in
                session.libraryDidChange(from: previous)
            }
            .onChange(of: libraryStore.externalEditRevisions) { previous, current in
                session.loadExternalEdits(to: Set(current.keys.filter { previous[$0] != current[$0] }))
            }
            .onChange(of: session.generatingRecipeIDs) {
                session.loadDeferredExternalEdits()
            }
            .onChange(of: session.activeBuilder.asksForModel, initial: true) { _, asks in
                guard asks else { return }
                session.activeBuilder.asksForModel = false
                #if DEBUG
                if StartScreen.chosen == .reading { return }
                #endif
                session.mlxSetup.presentModelSetup()
            }
            .onChange(of: staysAwake, initial: true) {
                UIApplication.shared.isIdleTimerDisabled = staysAwake
            }
            .onChange(of: coordinator.downloadProgress) { ModelDownload.shared.progressDidChange() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { libraryStore.flushPendingMarkdownSave() }
            }
    }

    @ViewBuilder
    private var screens: some View {
        if widthClass == .regular {
            PadView(session: session, hasSheet: $hasSheet)
        } else {
            NavigationStack(path: $path) {
                RecipeListView(session: session, path: $path)
                    .navigationDestination(for: AppScreen.self) { screen in
                        switch screen {
                        case .newRecipe: NewRecipeView(session: session) { path = [.recipe] }
                        case .recipe: RecipeView(session: session, path: $path)
                        default: SettingsDestination(screen: screen, session: session)
                        }
                    }
            }
        }
    }
}

//* covers the phone's screen, and sits in a sheet on the iPad
private struct ModelDownloadPage: ViewModifier {
    let session: RecipeSessionController
    let setup: MLXSetupViewModel
    let isSheet: Bool
    let waits: Bool

    private var isShown: Binding<Bool> {
        Binding { setup.showsDownloadPage && !waits } set: { setup.showModelSetupSheet = $0 }
    }

    func body(content: Content) -> some View {
        if isSheet {
            content.sheet(isPresented: isShown) { ModelDownloadView(session: session) }
        } else {
            content.fullScreenCover(isPresented: isShown) { ModelDownloadView(session: session) }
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

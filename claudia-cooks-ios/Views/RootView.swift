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
    //! one for every window, since iOS can bring back a second one from an older build
    private static var sharedSession: RecipeSessionController?
    //* lives as long as the app, so a recipe goes on writing while others are opened
    @State private var session: RecipeSessionController
    @State private var path: [AppScreen] = []
    @State private var hasSheet = false
    @State private var recipePages = RecipePages()

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    private let coordinator = ModelInstallCoordinator.shared

    init(libraryStore: RecipeLibraryStore) {
        let session = Self.sharedSession ?? RecipeSessionController(libraryStore: libraryStore, fileReader: RecipeFileReader())
        Self.sharedSession = session
        _session = State(initialValue: session)
    }

    //* the phone would lock before a recipe or a download is done, and both stop when it does. A recipe that waits for a hot phone to cool can wait with the screen off
    private var staysAwake: Bool {
        (!session.generatingRecipeIDs.isEmpty && !EnginePause.shared.isCoolingDown) || coordinator.isDownloading
    }

    var body: some View {
        screens
            .environment(\.recipePages, recipePages)
            .foregroundStyle(Color.appText)
            .tint(.appText)
            .modifier(ModelDownloadPage(session: session, setup: session.mlxSetup, isSheet: widthClass == .regular, waits: hasSheet))
            .task {
                ModelDownload.shared.attach(to: session.mlxSetup)
                UnfinishedPrompts.shared.follow(session)
                #if DEBUG
                path = StartScreen.chosen?.open(in: session, library: libraryStore) ?? path
                #endif
            }
            .task { await FirstUse.prepare(for: libraryStore) }
            .task {
                //! the first web view holds the main thread while WebKit sets itself up, so this waits until nobody is touching the screen
                guard (try? await Task.sleep(for: .seconds(1))) != nil, await TouchWatch.quietMoment() else { return }
                recipePages.fill(for: session.activeBuilder.framework)
            }
            .onAppear {
                PowerSource.startWatching()
                KitchenTimers.shared.appDidOpen()
            }
            .onReceive(NotificationCenter.default.publisher(for: PowerSource.didChange)) { _ in
                guard !PowerSource.isOnBattery, scenePhase == .active else { return }
                Task { await libraryStore.summarizePreferences() }
            }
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
            // one of two windows can leave the screen alone, which says nothing about the app
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                UnfinishedPrompts.shared.appDidLeave()
            }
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

//* the swipes back that a hidden navigation bar turns off, from the edge and from anywhere on the page
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    private static let firstPageSwipe = "first page swipe"

    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        interactiveContentPopGestureRecognizer?.delegate = self

        // one swipe too many would count as a tap on the row under it
        let swipe = UIPanGestureRecognizer()
        swipe.name = Self.firstPageSwipe
        swipe.maximumNumberOfTouches = 1
        swipe.delegate = self
        view.addGestureRecognizer(swipe)
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.name == Self.firstPageSwipe, let swipe = gestureRecognizer as? UIPanGestureRecognizer {
            let speed = swipe.velocity(in: view)
            return viewControllers.count == 1 && speed.x > abs(speed.y)
        }
        // a swipe during a push would leave the stack stuck
        return viewControllers.count > 1 && transitionCoordinator == nil
    }

    //* a switch and a text field keep their own drags
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer !== interactivePopGestureRecognizer else { return true }
        return !sequence(first: touch.view, next: { $0?.superview }).contains { $0 is UISwitch || $0 is UITextField || $0 is UITextView }
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer.name == Self.firstPageSwipe && other is UIPanGestureRecognizer
    }
}

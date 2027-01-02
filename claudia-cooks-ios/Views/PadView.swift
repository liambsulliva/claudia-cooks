//
//  PadView.swift
//  claudia-cooks-ios
//

import SwiftUI

//* recipes, ingredients and paper side by side, where the recipes slide over the rest on a narrow window
struct PadView: View {
    let session: RecipeSessionController
    //* true until a sheet is fully gone, since the download page can't open over one
    @Binding var hasSheet: Bool

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    //* nil until it is picked, so the list follows the width of the window
    @State private var showsRecipes: Bool?
    @State private var showsOriginal = false
    @State private var isStarting = false
    @State private var settings: [AppScreen]?

    private var sidebarWidth: CGFloat { textSize.isAccessibilitySize ? 410 : 268 }

    var body: some View {
        GeometryReader { window in
            let isWide = window.size.width >= 732 + sidebarWidth
            let isOpen = showsRecipes ?? isWide

            HStack(spacing: 0) {
                if isOpen, isWide {
                    sidebar(isWide: true)
                        .transition(.move(edge: .leading))
                }
                detail(isWide: isWide, showsSidebarButton: !isOpen || !isWide)
                    .motion(value: libraryStore.recipes.isEmpty)
                    .fixedBand(height: 150)
            }
            .overlay(alignment: .leading) {
                if isOpen, !isWide {
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                            .onTapGesture { toggleRecipes(false) }
                            .accessibilityLabel("Hide recipes")
                            .accessibilityAddTraits(.isButton)
                            .transition(.opacity)
                        sidebar(isWide: false)
                            .transition(.move(edge: .leading))
                    }
                }
            }
            .onChange(of: isWide) { showsRecipes = nil }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .sheet(isPresented: $isStarting, onDismiss: { hasSheet = false }) {
            NewRecipeView(session: session) {
                isStarting = false
                // a list that lies over the page closes, so the new recipe shows
                withAnimation(reduceMotion ? nil : .default) { showsRecipes = nil }
            }
            .environment(\.closesSheet, true)
            .sheetColors()
            .presentationSizing(.page)
        }
        .settingsSheet(path: $settings, session: session) { hasSheet = false }
        .onChange(of: isStarting || settings != nil) { _, opens in if opens { hasSheet = true } }
        .onChange(of: session.mlxSetup.showsDownloadPage) { _, shows in
            guard shows else { return }
            settings = nil
            isStarting = false
        }
        .onChange(of: session.activeRecipeID) { showsOriginal = false }
        #if DEBUG
        .onAppear {
            switch StartScreen.chosen {
            case .new: isStarting = true
            case .settings: settings = []
            case .list: showsRecipes = true
            case .original: showsOriginal = true
            default: break
            }
        }
        #endif
    }

    // MARK: - Recipes

    private func sidebar(isWide: Bool) -> some View {
        PadRecipeList(
            session: session,
            onHide: { toggleRecipes(false) },
            onSettings: { settings = [] },
            onStart: { isStarting = true },
            onOpen: { if !isWide { toggleRecipes(false) } }
        )
        .frame(width: sidebarWidth)
        .background(Color.appBand.ignoresSafeArea())
        .background(Color.appBackground.ignoresSafeArea())
    }

    private func toggleRecipes(_ shows: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.9)) { showsRecipes = shows }
    }

    // MARK: - Open recipe

    @ViewBuilder
    private func detail(isWide: Bool, showsSidebarButton: Bool) -> some View {
        VStack(spacing: 0) {
            header(showsSidebarButton: showsSidebarButton)
            if libraryStore.recipes.isEmpty {
                ScrollView {
                    FrameworkGrid(columns: 3, session: session, onStart: {})
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                }
            } else {
                HStack(spacing: 6) {
                    side
                        .frame(width: isWide ? 344 : 290)
                        .ignoresSafeArea(edges: .bottom)
                    PaperColumn(session: session, drawer: { originals in
                        originals.isEmpty ? nil : PromptBar.Drawer(isOriginal: !showsOriginal) {
                            withAnimation(reduceMotion ? nil : Motion.swap) { showsOriginal.toggle() }
                        }
                    })
                }
                .padding(.leading, 20)
                .padding(.trailing, 10)
            }
        }
    }

    @ViewBuilder
    private var side: some View {
        let originals = libraryStore.originals(for: session)

        if showsOriginal, !originals.isEmpty {
            OriginalView(files: originals)
        } else {
            IngredientPicker(viewModel: session.activeBuilder)
                .contentMargins(.bottom, 24, for: .scrollContent)
                .ingredientDetails(session: session)
        }
    }

    private func header(showsSidebarButton: Bool) -> some View {
        HStack(spacing: 8) {
            if showsSidebarButton {
                Button { toggleRecipes(true) } label: { TopButtonLabel(systemImage: "sidebar.leading") }
                    .buttonStyle(.press)
                    .accessibilityLabel("Show recipes")
            }
            Heading(libraryStore.recipes.isEmpty ? "New recipe" : session.activeBuilder.framework.title, size: 24, weight: 680)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 4)
            Spacer(minLength: 12)
            if !libraryStore.recipes.isEmpty {
                RecipeAmountMenus(viewModel: session.activeBuilder)
                RecipeMoreMenu(session: session)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private struct PadRecipeList: View {
    let session: RecipeSessionController
    let onHide: () -> Void
    let onSettings: () -> Void
    let onStart: () -> Void
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onHide) { TopButtonLabel(systemImage: "sidebar.leading") }
                    .accessibilityLabel("Hide recipes")
                Spacer()
                Button(action: onSettings) { SettingsLabel() }
                    .accessibilityLabel("Settings")
            }
            .buttonStyle(.press)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)

            RecipeRows(session: session, isSidebar: true, onOpen: onOpen, onStart: onStart)
        }
    }
}

extension View {
    //* the settings with their own pages, open while the path isn't nil
    func settingsSheet(path: Binding<[AppScreen]?>, session: RecipeSessionController, onDismiss: @escaping () -> Void = {}) -> some View {
        sheet(isPresented: Binding(get: { path.wrappedValue != nil }, set: { if !$0 { path.wrappedValue = nil } }), onDismiss: onDismiss) {
            NavigationStack(path: Binding(get: { path.wrappedValue ?? [] }, set: { if path.wrappedValue != nil { path.wrappedValue = $0 } })) {
                SettingsView()
                    .environment(\.closesSheet, true)
                    .navigationDestination(for: AppScreen.self) { SettingsDestination(screen: $0, session: session) }
            }
            .sheetColors()
        }
    }

    //* a sheet doesn't take these from the view that opens it
    func sheetColors() -> some View {
        foregroundStyle(Color.appText)
            .tint(.appText)
            .presentationBackground(Color.appBackground)
    }
}

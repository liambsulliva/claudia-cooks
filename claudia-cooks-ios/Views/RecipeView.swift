//
//  RecipeView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct RecipeView: View {
    let session: RecipeSessionController
    @Binding var path: [AppScreen]

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?
    @State private var showsIngredients = false
    @State private var isRenaming = false
    @State private var newTitle = ""
    @State private var deleted: SavedRecipe?

    private var viewModel: RecipeBuilderViewModel { session.activeBuilder }
    private var recipe: SavedRecipe? { libraryStore.recipe(for: session.activeRecipeID) }

    var body: some View {
        VStack(spacing: 0) {
            header
            RecipePaper(session: session)
            PromptBar(viewModel: viewModel, onShowIngredients: { showsIngredients = true })
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsIngredients) {
            IngredientSheet(viewModel: viewModel)
        }
        #if DEBUG
        .onAppear { if StartScreen.chosen == .ingredients { showsIngredients = true } }
        #endif
        .onChange(of: viewModel.isGenerating) { _, isGenerating in
            if isGenerating { showsIngredients = false }
        }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Title", text: $newTitle)
            Button("Save") { session.rename(session.activeRecipeID, to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
        .recipeDeletion(of: $deleted) { recipe in
            path = []
            session.delete(recipe)
        }
    }

    private var header: some View {
        HStack {
            BackButton(label: "Recipes")
            Spacer(minLength: 8)
            if let servings = viewModel.recipeServings {
                servingsMenu(servings)
                unitsMenu
            }
            Spacer(minLength: 8)
            moreMenu
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func servingsMenu(_ servings: Int) -> some View {
        Menu {
            Picker("Servings", selection: Binding(get: { servings }, set: scale)) {
                ForEach(ServingCounts.options(servings: servings, original: viewModel.originalRecipeServings), id: \.self) { count in
                    Text(ServingCounts.title(count)).tag(count)
                }
            }
        } label: {
            Text(ServingCounts.title(servings))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .disabled(!viewModel.canScaleRecipeServings)
        .accessibilityLabel("Servings")
        .accessibilityValue("\(servings)")
    }

    private var unitsMenu: some View {
        let system = viewModel.recipeMeasurementSystem ?? preferredMeasurementSystem

        return Menu {
            Picker("Units", selection: Binding(get: { system }, set: switchUnits)) {
                ForEach(CookingMeasurementSystem.allCases) { system in
                    Text(system.settingsTitle).tag(Optional(system))
                }
            }
        } label: {
            Text(viewModel.isRecipeInMixedUnits ? "Mixed" : system == .metric ? "Metric" : "US")
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .disabled(!viewModel.canSwitchRecipeUnits)
        .accessibilityLabel("Units")
        .accessibilityValue(system?.settingsTitle ?? "Mixed")
    }

    private var moreMenu: some View {
        Menu {
            if let recipe {
                if !recipe.isBlank, let file = libraryStore.fileURL(for: recipe) {
                    ShareLink(item: file)
                }
                Button("Rename", systemImage: "pencil") {
                    newTitle = recipe.title
                    isRenaming = true
                }
                .disabled(session.isBusy(recipe.id))
                Button("Delete", systemImage: "trash", role: .destructive) { deleted = recipe }
            }
        } label: {
            TopButtonLabel(systemImage: "ellipsis")
        }
        .accessibilityLabel("More")
    }

    private func scale(to servings: Int) {
        guard viewModel.canScaleRecipeServings else { return }
        // typed text still waiting on its save goes first, so it can't land on top of the scaled recipe
        libraryStore.flushPendingMarkdownSave()
        viewModel.scaleRecipeServings(to: servings)
    }

    private func switchUnits(to system: CookingMeasurementSystem?) {
        guard let system, viewModel.canSwitchRecipeUnits else { return }
        preferredMeasurementSystem = system
        libraryStore.flushPendingMarkdownSave()
        viewModel.switchRecipeUnits(to: system)
    }
}

enum ServingCounts {
    static func options(servings: Int, original: Int?) -> [Int] {
        Set([1, 2, 3, 4, 6, 8, 10, 12, servings, original ?? servings]).sorted()
    }

    static func title(_ count: Int) -> String {
        count == 1 ? "1 serving" : "\(count) servings"
    }
}

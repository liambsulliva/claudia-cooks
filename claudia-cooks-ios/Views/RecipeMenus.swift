//
//  RecipeMenus.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the servings and units of the open recipe
struct RecipeAmountMenus: View {
    let viewModel: RecipeBuilderViewModel

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?

    var body: some View {
        if let servings = viewModel.recipeServings {
            HStack(spacing: 0) {
                servingsMenu(servings)
                unitsMenu
            }
            .font(.subheadline.weight(.semibold))
        }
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
                .foregroundStyle(Color.appInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Color.appOn, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .disabled(!viewModel.canSwitchRecipeUnits)
        .accessibilityLabel("Units")
        .accessibilityValue(system?.settingsTitle ?? "Mixed")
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

//* sharing, sending, renaming and deleting the open recipe
struct RecipeMoreMenu: View {
    let session: RecipeSessionController
    var onDelete: () -> Void = {}

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @State private var isRenaming = false
    @State private var newTitle = ""
    @State private var deleted: SavedRecipe?
    @State private var diaryExport = DiaryExport()

    var body: some View {
        Menu {
            if let recipe = libraryStore.recipe(for: session.activeRecipeID) {
                if !recipe.isBlank, let file = libraryStore.fileURL(for: recipe) {
                    ShareLink(item: file)
                }
                Button("MyFitnessPal", image: .brandMyfitnesspal, action: sendToDiary)
                    .disabled(!session.activeBuilder.canSendToDiary)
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
        .sheet(isPresented: Binding(get: { diaryExport.isOpen }, set: { if !$0 { diaryExport.close() } })) {
            DiaryExportSheet(export: diaryExport)
        }
        #if DEBUG
        .onAppear { if StartScreen.chosen == .diary { sendToDiary() } }
        #endif
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Title", text: $newTitle)
            Button("Save") { session.rename(session.activeRecipeID, to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
        .recipeDeletion(of: $deleted) { recipe in
            onDelete()
            session.delete(recipe)
        }
    }

    private func sendToDiary() {
        // typed text still waiting on its save goes first, so the list has it
        libraryStore.flushPendingMarkdownSave()
        if let recipe = session.activeBuilder.currentRecipe { diaryExport.open(recipe) }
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

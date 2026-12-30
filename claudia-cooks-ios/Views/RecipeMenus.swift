//
//  RecipeMenus.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the servings and units of the open recipe
struct RecipeAmountMenus: View {
    let viewModel: RecipeBuilderViewModel

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?

    var body: some View {
        if let servings = viewModel.recipeServings {
            HStack(spacing: 0) {
                servingsMenu(servings)
                unitsMenu
            }
            .font(.subheadline.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .transition(fade)
            .onChange(of: preferredMeasurementSystem) { _, system in
                guard widthClass == .regular, let system, system != viewModel.recipeMeasurementSystem else { return }
                convert(to: system)
            }
        }
    }

    private var fade: AnyTransition { reduceMotion ? .identity : .opacity.animation(Motion.swap) }

    private func servingsMenu(_ servings: Int) -> some View {
        Menu {
            Picker("Servings", selection: Binding(get: { servings }, set: scale)) {
                ForEach(ServingCounts.options(servings: servings, original: viewModel.originalRecipeServings), id: \.self) { count in
                    Text(ServingCounts.title(count)).tag(count)
                }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                Text(ServingCounts.title(servings)).fixedSize()
                Label("\(servings)", systemImage: "person.2")
                    .labelStyle(.titleAndIcon)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .disabled(!viewModel.canScaleRecipeServings)
        .accessibilityLabel("Servings")
        .accessibilityValue("\(servings)")
        .accessibilityShowsLargeContentViewer { Text(ServingCounts.title(servings)) }
    }

    private var unitsMenu: some View {
        let fallback: CookingMeasurementSystem = Locale.current.measurementSystem == .us ? .usCustomary : .metric
        let system = viewModel.isRecipeInMixedUnits ? nil : viewModel.recipeMeasurementSystem ?? preferredMeasurementSystem ?? fallback

        return Menu {
            if let system {
                Picker("Units", selection: Binding(get: { system }, set: switchUnits)) {
                    ForEach(CookingMeasurementSystem.allCases) { unit in
                        Text(unit.settingsTitle).tag(unit)
                    }
                }
            } else {
                ForEach(CookingMeasurementSystem.allCases) { unit in
                    Button(unit.settingsTitle) { switchUnits(to: unit) }
                }
            }
        } label: {
            Text(system == nil ? "Mixed" : system == .metric ? "Metric" : "US")
                .foregroundStyle(Color.appInk)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Color.appOn, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .disabled(!viewModel.canSwitchRecipeUnits || viewModel.promptError != nil)
        .accessibilityLabel("Units")
        .accessibilityValue(system?.settingsTitle ?? "Mixed")
        .accessibilityShowsLargeContentViewer { Text(system?.settingsTitle ?? "Mixed") }
    }

    private func scale(to servings: Int) {
        guard viewModel.canScaleRecipeServings else { return }
        // typed text still waiting on its save goes first, so it can't land on top of the scaled recipe
        libraryStore.flushPendingMarkdownSave()
        viewModel.scaleRecipeServings(to: servings)
    }

    private func switchUnits(to system: CookingMeasurementSystem) {
        guard viewModel.canSwitchRecipeUnits, viewModel.promptError == nil else { return }
        preferredMeasurementSystem = system
        convert(to: system)
    }

    private func convert(to system: CookingMeasurementSystem) {
        guard viewModel.canSwitchRecipeUnits else { return }
        libraryStore.flushPendingMarkdownSave()
        viewModel.switchRecipeUnits(to: system)
    }
}

//* sharing, sending, renaming and deleting the open recipe
struct RecipeMoreMenu: View {
    let session: RecipeSessionController
    var onDelete: () -> Void = {}

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @State private var renamed: SavedRecipe?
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
                    newTitle = session.listTitle(for: recipe)
                    renamed = recipe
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
        .recipeRename(of: $renamed, title: $newTitle, session: session)
        .recipeDeletion(of: $deleted, session: session, onDelete: onDelete)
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

//
//  RecipeView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct RecipeView: View {
    let session: RecipeSessionController
    @Binding var path: [AppScreen]

    @State private var showsDrawer = false

    private var viewModel: RecipeBuilderViewModel { session.activeBuilder }

    var body: some View {
        VStack(spacing: 0) {
            header
            PaperColumn(session: session, drawer: { originals in
                PromptBar.Drawer(isOriginal: !originals.isEmpty) { showsDrawer = true }
            })
        }
        // the paper lies across the edge of the band
        .fixedBand(height: 150)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsDrawer) {
            RecipeDrawer(session: session, onClose: { showsDrawer = false })
        }
        #if DEBUG
        .onAppear { if StartScreen.opensDrawer { showsDrawer = true } }
        #endif
        .onChange(of: viewModel.isGenerating) { _, isGenerating in
            if isGenerating { showsDrawer = false }
        }
    }

    private var header: some View {
        HStack {
            BackButton(label: "Recipes")
            Spacer(minLength: 8)
            if viewModel.recipeMarkdown.isEmpty, viewModel.recipeImport == nil {
                // a blank page has no label to name its framework
                Heading(viewModel.framework.title, size: 20)
                    .accessibilityAddTraits(.isHeader)
            }
            RecipeAmountMenus(viewModel: viewModel)
            Spacer(minLength: 8)
            RecipeMoreMenu(session: session, onDelete: { path = [] })
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

private struct RecipeDrawer: View {
    let session: RecipeSessionController
    let onClose: () -> Void
    @Environment(RecipeLibraryStore.self) private var libraryStore

    var body: some View {
        let originals = libraryStore.originals(for: session)

        if originals.isEmpty {
            IngredientSheet(viewModel: session.activeBuilder, isModelInUse: !session.generatingRecipeIDs.isEmpty)
                .ingredientDetails(session: session, onOpenRecipe: onClose)
        } else {
            OriginalSheet(files: originals)
        }
    }
}

//* the paper with the timers and the prompt under it
struct PaperColumn: View {
    let session: RecipeSessionController
    //* what the prompt's left button opens, given the files an imported recipe came from
    var drawer: ([URL]) -> PromptBar.Drawer? = { _ in nil }

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @State private var tapped: TappedChip?

    var body: some View {
        VStack(spacing: 0) {
            RecipePaper(session: session, onInspectChip: open)
            VStack(spacing: 8) {
                TimerTags(onOpen: open)
                PromptBar(viewModel: session.activeBuilder, isModelInUse: !session.generatingRecipeIDs.isEmpty, drawer: drawer(libraryStore.originals(for: session)))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            // the paper gives way first, or large text would run over the dock's other rows
            .layoutPriority(1)
        }
        .sheet(item: $tapped) { tapped in
            ChipSheet(chip: tapped.chip, details: tapped.details)
        }
        .ingredientDetails(session: session)
        #if DEBUG
        .onAppear { if let chip = StartScreen.chip(in: session) { open(chip) } }
        #endif
    }

    private func open(_ chip: InspectedChip) {
        var chip = chip
        chip.recipeID = chip.recipeID ?? session.activeRecipeID
        tapped = TappedChip(chip: chip)
    }
}

extension RecipeLibraryStore {
    //* the files the open recipe was imported from, once it has been read
    func originals(for session: RecipeSessionController) -> [URL] {
        guard session.activeBuilder.recipeImport == nil else { return [] }
        return recipe(for: session.activeRecipeID).map(originals) ?? []
    }
}

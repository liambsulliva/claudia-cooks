//
//  RecipePaper.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the open recipe as a sheet of paper, with the edge of another one behind it
struct RecipePaper: View {
    let session: RecipeSessionController
    var onInspectChip: ((InspectedChip) -> Void)?

    @Environment(IngredientInspector.self) private var inspector: IngredientInspector?

    private static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    private var viewModel: RecipeBuilderViewModel { session.activeBuilder }

    var body: some View {
        ZStack {
            Self.shape
                .fill(Color(nsColor: ThemeColor.ink.mixed(0.1, over: .hex(0xFFFFFF)).nsColor))
                .rotationEffect(.degrees(-1.1))
                .padding(EdgeInsets(top: 4, leading: 14, bottom: 12, trailing: 18))
                .accessibilityHidden(true)

            page
                .motion(value: pageKind)
                .background(.white)
                .clipShape(Self.shape)
                .padding(EdgeInsets(top: 0, leading: 18, bottom: 18, trailing: 12))
        }
        #if DEBUG
        .onAppear { if StartScreen.chosen == .details { inspector?.inspect("Lean ground turkey", category: .protein) } }
        #endif
    }

    //* the edit under review, unless an error takes the page
    private var review: RecipeEditPendingDiff? {
        guard session.importFailures.isEmpty, viewModel.promptError == nil,
              let edit = viewModel.pendingRecipeEdit, edit.hasChanges else { return nil }
        return edit
    }

    //* leaves out which recipe is open, so one opens at once
    private var pageKind: [Bool] {
        [
            !session.importFailures.isEmpty, viewModel.promptError != nil,
            viewModel.recipeMarkdown.isEmpty, viewModel.recipeImport?.preview != nil, review == nil,
        ]
    }

    @ViewBuilder
    private var page: some View {
        if let failure = session.importFailures.first {
            PromptErrorPageView(title: failure.title, message: failure.error.localizedDescription) {
                session.dismissImportFailure()
            }
        } else if let error = viewModel.promptError {
            PromptErrorPageView(title: error.title, message: error.localizedDescription)
        } else if viewModel.recipeMarkdown.isEmpty, let file = viewModel.recipeImport?.preview {
            OriginalPage(file: file)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
        } else if viewModel.recipeMarkdown.isEmpty, review == nil {
            // scrolls like a recipe, so a drag down closes the keyboard
            ScrollView {
                BlankPageView(framework: viewModel.framework, style: .full)
                    .containerRelativeFrame([.horizontal, .vertical])
                    .onTapGesture(perform: closeKeyboard)
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            //! the same view shows every recipe, since taking the web view out of the window and back blocks the app
            recipe(reviewing: review)
        }
    }

    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func recipe(reviewing review: RecipeEditPendingDiff?) -> MarkdownRecipePreview {
        let recipeID = session.activeRecipeID
        let isWriting = viewModel.isGenerating
        var onMarkdownChange: ((String) -> Void)?
        if !isWriting, review == nil {
            onMarkdownChange = { session.updateMarkdown($0, for: recipeID) }
        }

        return MarkdownRecipePreview(
            markdown: viewModel.recipeMarkdown,
            framework: viewModel.framework,
            recipeID: recipeID,
            pendingDiff: review,
            isInteractive: !isWriting && review == nil,
            isReviewEnabled: false,
            onMarkdownChange: onMarkdownChange,
            recipeEditUndoManager: viewModel.recipeEditUndoManagerForPreview,
            recipeEditReviewUndoRevision: session.reviewUndoRevision,
            introRevision: viewModel.recipeIntroRevision,
            consumeIntro: { viewModel.consumeRecipeIntro() },
            onInspectIngredient: inspector?.inspect,
            onInspectChip: onInspectChip,
            onPickFramework: isWriting ? nil : { session.changeFramework(to: $0, for: recipeID) },
            focusedChangeID: review?.changes.first?.id
        )
    }
}

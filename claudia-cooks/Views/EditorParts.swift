//
//  EditorParts.swift
//  claudia-cooks
//

import SwiftUI

//* the recipe each part of the editor shows, which gets to a newly opened one a frame or more after the sidebar
@Observable
final class EditorParts {
    struct Recipe {
        let id: UUID
        let builder: RecipeBuilderViewModel
    }

    private(set) var paper: Recipe
    private(set) var panel: Recipe
    private(set) var dock: Recipe
    private(set) var title: Recipe
    //! only the parts that need the dock's size read it, since each recipe can change it and the whole window redrew with it
    var dockSize = CGSize(width: IngredientTagRows.baseWidth + 20, height: 108)
    @ObservationIgnored let pages = RecipePages()
    @ObservationIgnored private var lastSwitch = Date.distantPast

    init(session: RecipeSessionController) {
        let open = Recipe(id: session.activeRecipeID, builder: session.activeBuilder)
        (paper, panel, dock, title) = (open, open, open, open)
    }

    //* `isPaced` is false when the recipe before is gone or was made again, since then no part can go on showing it
    func show(_ id: UUID, _ builder: RecipeBuilderViewModel, isPaced: Bool, animation: Animation?) {
        let open = Recipe(id: id, builder: builder)
        // recipes going by this fast would each start an animation on top of the one before
        let animation = Date.now.timeIntervalSince(lastSwitch) < 0.12 ? nil : animation
        lastSwitch = .now
        let parts: [(String, (EditorParts) -> Void)] = [
            ("paper", { $0.paper = open }), ("dock", { $0.dock = open }), ("panel", { $0.panel = open }),
            ("title", { $0.title = open })
        ]
        for (name, show) in parts {
            if isPaced {
                pages.pacer.next(name) { [weak self] in
                    guard let self else { return }
                    withAnimation(animation) { show(self) }
                }
            } else {
                pages.pacer.cancel(name)
                show(self)
            }
        }
    }
}

//! these hold no closures made by the view around them, so SwiftUI can leave them alone when only that view changes
struct EditorPanel: View {
    let parts: EditorParts
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    let singleColumn: Bool

    var body: some View {
        FrameworkBuilderPanel(
            framework: parts.panel.builder.framework,
            viewModel: parts.panel.builder,
            openVariantMenu: $openVariantMenu,
            singleColumn: singleColumn,
            bottomClearance: FrameworkBuildScreenLayout.builderBottomClearance(dockHeight: parts.dockSize.height)
        )
    }
}

//* the name of the open recipe's kind, in the toolbar
//! a new width lays the whole toolbar out again, so this has a turn of its own
struct EditorTitle: View {
    let parts: EditorParts

    var body: some View {
        Heading(parts.title.builder.framework.title, size: 16)
            .fixedSize()
    }
}

struct EditorWindowTitle: ViewModifier {
    let parts: EditorParts
    let isLibraryEmpty: Bool

    func body(content: Content) -> some View {
        content.navigationTitle(isLibraryEmpty ? "" : parts.title.builder.framework.title)
    }
}

struct EditorDock: View {
    let session: RecipeSessionController
    let parts: EditorParts
    let heightLimit: CGFloat

    var body: some View {
        MiseEnPlaceDock(
            framework: parts.dock.builder.framework,
            viewModel: parts.dock.builder,
            isModelInUse: !session.generatingRecipeIDs.isEmpty,
            heightLimit: heightLimit
        )
        .equatable()
    }
}

struct EditorPaper: View {
    let session: RecipeSessionController
    let parts: EditorParts
    @Binding var showsOriginal: Bool
    //* the middle of the dock, from the paper's leading edge
    let dockCenter: CGFloat

    var body: some View {
        // the count goes through every builder, and opening a recipe can add one
        EditorPaperStack(
            session: session,
            parts: parts,
            showsOriginal: $showsOriginal,
            formattingBarLeadingClearance: max(0, dockCenter + parts.dockSize.width / 2 + 8),
            reviewUndoRevision: session.reviewUndoRevision
        )
        .equatable()
    }
}

private struct EditorPaperStack: View {
    let session: RecipeSessionController
    let parts: EditorParts
    @Binding var showsOriginal: Bool
    let formattingBarLeadingClearance: CGFloat
    let reviewUndoRevision: Int

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey)
    private var languageChoice = RecipeGenerationLanguagePreferenceStore.defaultChoice

    private var viewModel: RecipeBuilderViewModel { parts.paper.builder }

    var body: some View {
        let originals = libraryStore.recipe(for: parts.paper.id).map(libraryStore.originals) ?? []

        StackedPaperPreview(
            sheets: session.paperSheets(open: parts.paper.id, viewModel, depth: FrameworkBuildScreenLayout.maxStackDepth),
            selectedSheetID: parts.paper.id,
            isGenerating: viewModel.isGenerating,
            promptError: viewModel.promptError,
            pendingDiff: viewModel.promptError == nil && session.importFailures.isEmpty ? viewModel.pendingRecipeEdit : nil,
            onMarkdownChange: { recipeID, markdown in
                session.updateMarkdown(markdown, for: recipeID)
            },
            onAcceptPendingChange: { [viewModel] changeID in
                viewModel.acceptPendingRecipeEditChange(changeID)
            },
            onDenyPendingChange: { [viewModel] changeID in
                viewModel.denyPendingRecipeEditChange(changeID)
            },
            isReviewEnabled: viewModel.canReviewPendingRecipeEdit,
            recipeEditUndoManager: viewModel.recipeEditUndoManagerForPreview,
            recipeEditReviewUndoRevision: reviewUndoRevision,
            measurementSystem: shownMeasurementSystem,
            hasMixedUnits: viewModel.isRecipeInMixedUnits,
            canSwitchUnits: viewModel.canSwitchRecipeUnits,
            onSwitchUnits: { [viewModel] system in
                preferredMeasurementSystem = system
                viewModel.convertShownRecipe(to: system, savingTo: libraryStore)
            },
            servings: viewModel.recipeServings,
            originalServings: viewModel.originalRecipeServings,
            canScaleServings: viewModel.canScaleRecipeServings,
            onScaleServings: { [viewModel] servings in
                guard viewModel.canScaleRecipeServings else { return }
                libraryStore.flushPendingMarkdownSave()
                viewModel.scaleRecipeServings(to: servings)
            },
            isStreamingRecipe: viewModel.isGenerating && viewModel.activeEditPrompt == nil,
            sceneIntroRevision: viewModel.recipeIntroRevision,
            onConsumeSceneIntro: { [viewModel] in
                viewModel.consumeRecipeIntro()
            },
            formattingBarLeadingClearance: formattingBarLeadingClearance,
            importedFile: viewModel.recipeImport?.preview,
            importFailure: session.importFailures.first,
            onDismissImportFailure: session.dismissImportFailure,
            translationLanguage: translationLanguage,
            onTranslate: { [viewModel] language in
                libraryStore.flushPendingMarkdownSave()
                viewModel.translateRecipe(to: language)
            },
            isShowingOriginal: viewModel.recipeImport == nil && !originals.isEmpty ? showsOriginal : nil,
            onToggleOriginal: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showsOriginal.toggle() }
            },
            onPickFramework: { [recipeID = parts.paper.id] in session.changeFramework(to: $0, for: recipeID) }
        )
        .environment(\.recipePages, parts.pages)
        .background(Color.appBackground)
        .task {
            // the second web view waits for the window to settle, so the first switch doesn't have to
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            parts.pages.fill(for: viewModel.framework)
        }
    }

    //* the app's language, while the open recipe is written in another one
    private var translationLanguage: RecipeGenerationLanguage? {
        guard viewModel.canTranslateRecipe, let written = viewModel.recipeLanguage, written != languageChoice.language else {
            return nil
        }
        return languageChoice.language
    }

    //* the units the paper is in, then the stored setting, then the ones the Mac's region uses
    private var shownMeasurementSystem: CookingMeasurementSystem {
        viewModel.recipeMeasurementSystem
            ?? preferredMeasurementSystem
            ?? (Locale.current.measurementSystem == .us ? .usCustomary : .metric)
    }
}

extension EditorPaperStack: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.session === rhs.session
            && lhs.parts === rhs.parts
            && lhs.showsOriginal == rhs.showsOriginal
            && lhs.formattingBarLeadingClearance == rhs.formattingBarLeadingClearance
            && lhs.reviewUndoRevision == rhs.reviewUndoRevision
    }
}

extension RecipeBuilderViewModel {
    func convertShownRecipe(to system: CookingMeasurementSystem, savingTo libraryStore: RecipeLibraryStore) {
        guard canSwitchRecipeUnits else {
            return
        }

        // typed text still waiting on its save goes first, so it can't land on top of the converted recipe
        libraryStore.flushPendingMarkdownSave()
        switchRecipeUnits(to: system)
    }
}

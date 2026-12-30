//
//  FrameworkDetailView.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkDetailView: View {
    let session: RecipeSessionController

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didAutoCollapseSidebar = false
    @State private var isProgrammaticallyUpdatingSidebar = false
    @State private var lastSplitWidth: CGFloat?
    @State private var dockHeight: CGFloat = 108
    @State private var dockWidth: CGFloat = IngredientTagRows.baseWidth + 20
    @State private var editorSize = CGSize.zero
    @State private var showFrameworkPicker = false
    @State private var diaryExport = DiaryExport()
    //* the sidebar's recipes in the order it shows them, nil until the sidebar first reports
    @State private var visibleRecipeIDs: [UUID]?
    @State private var recipeHover = RecipeHover()
    @State private var screenMode: FrameworkDetailScreenMode = .editor
    @State private var openVariantMenu: (category: IngredientCategory, option: String)?
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @State private var nutritionFiller: RecipeNutritionFiller?
    @State private var isChoosingFiles = false
    @State private var showsOriginal = false
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey)
    private var languageChoice = RecipeGenerationLanguagePreferenceStore.defaultChoice

    private var viewModel: RecipeBuilderViewModel {
        session.activeBuilder
    }

    private var mlxSetup: MLXSetupViewModel {
        session.mlxSetup
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            fileSystemSection
                .background { Color.appSidebarTint.ignoresSafeArea() }
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    if columnVisibility != .detailOnly {
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) {
                            //* lines up with the search field below it
                            sidebarToggle.padding(.trailing, FrameworkBuildScreenLayout.sidebarToggleTrailing)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
                .disabled(showFrameworkPicker)
                //! stays last, since the split view ignores the width once a toolbar modifier follows it
                .navigationSplitViewColumnWidth(
                    min: FrameworkBuildScreenLayout.sidebarMinWidth,
                    ideal: FrameworkBuildScreenLayout.sidebarIdealWidth,
                    max: FrameworkBuildScreenLayout.sidebarMaxWidth
                )
        } detail: {
            detailContent
                .recipeDropZone(isEnabled: !showFrameworkPicker, onDrop: importFiles)
                .background { Color.appBackground.ignoresSafeArea() }
                .overlay(alignment: .top) {
                    Color.appBackground
                        .ignoresSafeArea(edges: .top)
                        .frame(height: 0)
                        .allowsHitTesting(false)
                }
                .navigationTitle(isLibraryEmpty ? "" : activeFramework.title)
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar {
                    if columnVisibility == .detailOnly {
                        ToolbarItem(placement: .navigation) { sidebarToggle }
                            .sharedBackgroundVisibility(.hidden)
                    }
                    if !isLibraryEmpty {
                        ToolbarItem(placement: .navigation) {
                            Heading(activeFramework.title, size: 16)
                                .fixedSize()
                                //* lines up with the heading below it, or stands clear of the sidebar button
                                .padding(.leading, columnVisibility == .detailOnly ? 10 : 24)
                                .padding(.trailing, 12)
                                .accessibilityAddTraits(.isHeader)
                        }
                        .sharedBackgroundVisibility(.hidden)

                        // the system title would push the switch to the far side
                        ToolbarSpacer(.flexible, placement: .primaryAction)

                        ToolbarItem(placement: .primaryAction) {
                            ScreenModePicker(selection: $screenMode)
                                .padding(.trailing, ScreenModePicker.trailingInset)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
                .disabled(showFrameworkPicker)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            handleSplitWidthChange(newWidth)
        }
        .onChange(of: columnVisibility) { _, newValue in
            recipeHover.recipeID = nil
            if isProgrammaticallyUpdatingSidebar {
                isProgrammaticallyUpdatingSidebar = false
            } else {
                didAutoCollapseSidebar = false
                if newValue != .detailOnly {
                    widenWindowForSidebar()
                }
            }
        }
        .background { recipeNumberShortcuts }
        .ingredientModalHost(
            viewModel: viewModel,
            recipes: libraryStore.recipes,
            onOpenRecipe: selectRecipe,
            onShowInGraph: graphOpener
        )
        .chipModalHost(timerClearHeight: timerClearHeight)
        .environment(\.ingredientContextRecipeID, editingRecipeID)
        .diaryExportHost(diaryExport, tint: activeFramework.accentColor)
        .overlay {
            if showFrameworkPicker {
                FrameworkPickerOverlay(
                    onSelect: selectFrameworkFromOverlay,
                    onClose: closeFrameworkPicker,
                    onChooseFile: { isChoosingFiles = true }
                )
                .recipeDropZone(onDrop: importFiles)
                .transition(.opacity)
            }
        }
        .disabled(mlxSetup.showModelSetupSheet)
        .overlay {
            if mlxSetup.showModelSetupSheet {
                ModelSetupOverlay {
                    MLXModelSetupSheet(
                        isDownloading: mlxSetup.isPullingModel,
                        downloadProgress: mlxSetup.modelPullProgress,
                        downloadError: mlxSetup.modelPullError,
                        onDownload: mlxSetup.downloadModel,
                        onCancel: mlxSetup.cancelModelSetup
                    )
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: mlxSetup.showModelSetupSheet)
        .focusedSceneValue(\.chooseRecipeFiles) { isChoosingFiles = true }
        .fileImporter(
            isPresented: $isChoosingFiles,
            allowedContentTypes: RecipeSourceKind.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            if let files = try? result.get(), !files.isEmpty { importFiles(files) }
        }
        .onChange(of: session.activeRecipeID) { showsOriginal = false }
        .onChange(of: viewModel.asksForModel, initial: true) { _, asks in
            guard asks else { return }
            viewModel.asksForModel = false
            mlxSetup.presentModelSetup()
        }
        .onDisappear(perform: libraryStore.flushPendingMarkdownSave)
        .onChange(of: libraryStore.recipes) { previousRecipes, _ in
            session.libraryDidChange(from: previousRecipes)
        }
        .onChange(of: libraryStore.externalEditRevisions) { previous, current in
            session.loadExternalEdits(to: Set(current.keys.filter { previous[$0] != current[$0] }))
        }
        .onChange(of: session.generatingRecipeIDs) {
            session.loadDeferredExternalEdits()
        }
        .task(id: ingredientContextKey) {
            settleIngredientContext()
        }
        .task(id: nutritionKey) {
            await fillMissingNutrition()
        }
        .onChange(of: preferredMeasurementSystem) { _, system in
            if let system {
                convertShownRecipe(to: system)
            }
        }
    }

    private var sidebarToggle: some View {
        let title = columnVisibility == .detailOnly ? "Show Sidebar" : "Hide Sidebar"

        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
            }
        } label: {
            Image(systemName: "sidebar.leading")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.appText)
                .frame(width: 36, height: 36)
                .background(Color.appSurface, in: .sidebarButton)
        }
        .buttonStyle(GhostButtonStyle(shape: .sidebarButton))
        .help(title)
        .accessibilityLabel(title)
    }

    private var timerClearHeight: CGFloat {
        guard screenMode == .editor, !isLibraryEmpty else { return 0 }
        return FrameworkBuildScreenLayout.clearHeightAbovePaper(
            editorSize: editorSize, dockHeight: dockHeight, sheets: session.paperSheets.count
        )
    }

    private var isLibraryEmpty: Bool {
        libraryStore.recipes.isEmpty
    }

    @ViewBuilder
    private var detailContent: some View {
        if isLibraryEmpty {
            starterScreen
        } else {
            switch screenMode {
            case .editor:
                editorScreen
            case .graph:
                IngredientGraphView(
                    recipes: libraryStore.recipes,
                    contentRefreshKey: viewModel.recipeMarkdown,
                    recipeHover: recipeHover
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    //* the frameworks to start the first recipe from, once the last one is deleted
    private var starterScreen: some View {
        RecipeFrameworksSection(
            onChooseFile: { isChoosingFiles = true },
            importFailure: session.importFailures.first.map { "\($0.title). \($0.error.localizedDescription)" },
            onSelect: startRecipe
        )
            .frame(maxWidth: 900)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color.appBackground.ignoresSafeArea() }
    }

    private var editorScreen: some View {
        GeometryReader { editor in
            let layout = FrameworkBuildScreenLayout(size: editor.size, dockHeight: dockHeight)

            FrameworkBuilderPanel(
                framework: activeFramework,
                viewModel: viewModel,
                openVariantMenu: $openVariantMenu,
                singleColumn: layout.singleColumn,
                bottomClearance: FrameworkBuildScreenLayout.builderBottomClearance(dockHeight: dockHeight)
            )
            .frame(width: layout.builder.width, height: layout.builder.height)
            .position(x: layout.builder.midX, y: layout.builder.midY)
            .opacity(showsOriginal ? 0 : 1)
            .disabled(showsOriginal)
            .accessibilityHidden(showsOriginal)
        }
        .background(Color.appBackground)
        .backgroundExtensionEffect(isEnabled: columnVisibility != .detailOnly)
        //! the extension effect's backdrop layer covers its content, so web views stay outside it
        .overlay {
            GeometryReader { editor in
                let layout = FrameworkBuildScreenLayout(size: editor.size, dockHeight: dockHeight)

                if showsOriginal {
                    let clearance = FrameworkBuildScreenLayout.builderBottomClearance(dockHeight: dockHeight)
                    let height = max(layout.builder.height - clearance, 0)
                    RecipeOriginalView(files: originals)
                        .frame(width: max(layout.builder.width - 32, 0), height: height)
                        .position(x: layout.builder.midX, y: layout.builder.minY + height / 2)
                        .transition(.opacity)
                }

                EditorPanelsLayout {
                    previewPanel(
                        formattingBarLeadingClearance: max(0, (editor.size.width + dockWidth) / 2 + 8 - layout.preview.minX)
                    )

                    MiseEnPlaceDock(
                        framework: activeFramework,
                        viewModel: viewModel,
                        isModelInUse: !session.generatingRecipeIDs.isEmpty,
                        heightLimit: FrameworkBuildScreenLayout.dockHeightLimit(editorHeight: editor.size.height)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                        dockHeight = size.height
                        dockWidth = size.width
                    }
                    .zIndex(2)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { editorSize = $0 }
        }
        .ingredientVariantMenuHost(
            selectionState: { option, category in
                viewModel.selections.selectionState(for: option, in: category)
            },
            canToggleVariant: { base, variant, category in
                viewModel.selections.canToggle(base: base, variant: variant, in: category)
            },
            onToggleVariant: { base, variant, category in
                viewModel.toggleVariant(variant, for: base, in: category)
            },
            onDismiss: { openVariantMenu = nil }
        )
        .onChange(of: session.activeRecipeID) { _, _ in
            openVariantMenu = nil
        }
        .onChange(of: screenMode) { _, _ in
            openVariantMenu = nil
        }
    }

    private func previewPanel(formattingBarLeadingClearance: CGFloat) -> some View {
        StackedPaperPreview(
            sheets: session.paperSheets,
            selectedSheetID: session.activeRecipeID,
            isGenerating: viewModel.isGenerating,
            promptError: viewModel.promptError,
            pendingDiff: viewModel.promptError == nil && session.importFailures.isEmpty ? viewModel.pendingRecipeEdit : nil,
            onMarkdownChange: { recipeID, markdown in
                session.updateMarkdown(markdown, for: recipeID)
            },
            onAcceptPendingChange: { changeID in
                viewModel.acceptPendingRecipeEditChange(changeID)
            },
            onDenyPendingChange: { changeID in
                viewModel.denyPendingRecipeEditChange(changeID)
            },
            isReviewEnabled: viewModel.canReviewPendingRecipeEdit,
            recipeEditUndoManager: viewModel.recipeEditUndoManagerForPreview,
            recipeEditReviewUndoRevision: session.reviewUndoRevision,
            measurementSystem: shownMeasurementSystem,
            hasMixedUnits: viewModel.isRecipeInMixedUnits,
            canSwitchUnits: viewModel.canSwitchRecipeUnits,
            onSwitchUnits: { system in
                preferredMeasurementSystem = system
                convertShownRecipe(to: system)
            },
            servings: viewModel.recipeServings,
            originalServings: viewModel.originalRecipeServings,
            canScaleServings: viewModel.canScaleRecipeServings,
            onScaleServings: scaleShownRecipe,
            isStreamingRecipe: viewModel.isGenerating && viewModel.activeEditPrompt == nil,
            sceneIntroRevision: viewModel.recipeIntroRevision,
            onConsumeSceneIntro: {
                viewModel.consumeRecipeIntro()
            },
            formattingBarLeadingClearance: formattingBarLeadingClearance,
            importedFile: viewModel.recipeImport?.preview,
            importFailure: session.importFailures.first,
            onDismissImportFailure: session.dismissImportFailure,
            translationLanguage: translationLanguage,
            onTranslate: translateShownRecipe,
            isShowingOriginal: viewModel.recipeImport == nil && !originals.isEmpty ? showsOriginal : nil,
            onToggleOriginal: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showsOriginal.toggle() }
            },
            onPickFramework: session.changeFramework
        )
        .background(Color.appBackground)
    }

    private var originals: [URL] {
        libraryStore.recipe(for: editingRecipeID).map(libraryStore.originals) ?? []
    }

    private func importFiles(_ files: [URL]) {
        closeFrameworkPicker()
        showEditor { session.importFiles(files) }
    }

    //* the app's language, while the open recipe is written in another one
    private var translationLanguage: RecipeGenerationLanguage? {
        guard viewModel.canTranslateRecipe, let written = viewModel.recipeLanguage, written != languageChoice.language else {
            return nil
        }
        return languageChoice.language
    }

    private func translateShownRecipe(to language: RecipeGenerationLanguage) {
        libraryStore.flushPendingMarkdownSave()
        viewModel.translateRecipe(to: language)
    }

    //* the units the paper is in, then the stored setting, then the ones the Mac's region uses
    private var shownMeasurementSystem: CookingMeasurementSystem {
        viewModel.recipeMeasurementSystem
            ?? preferredMeasurementSystem
            ?? (Locale.current.measurementSystem == .us ? .usCustomary : .metric)
    }

    private func convertShownRecipe(to system: CookingMeasurementSystem) {
        guard viewModel.canSwitchRecipeUnits else {
            return
        }

        // typed text still waiting on its save goes first, so it can't land on top of the converted recipe
        libraryStore.flushPendingMarkdownSave()
        viewModel.switchRecipeUnits(to: system)
    }

    private func scaleShownRecipe(to servings: Int) {
        guard viewModel.canScaleRecipeServings else {
            return
        }

        libraryStore.flushPendingMarkdownSave()
        viewModel.scaleRecipeServings(to: servings)
    }

    private var fileSystemSection: some View {
        FileSystemSection(
            recipes: libraryStore.recipes,
            selectedRecipeID: editingRecipeID,
            generatingRecipeIDs: session.generatingRecipeIDs,
            waitingRecipeIDs: session.waitingRecipeIDs,
            accentColor: activeFramework.accentColor,
            activeModelDisplayName: viewModel.activeModelDisplayName,
            isModelReady: mlxSetup.modelAvailability == nil,
            recipeMarkdown: session.markdown,
            isBlank: session.isBlankSheet,
            listTitle: session.listTitle,
            fileURL: { recipe in
                libraryStore.fileURL(for: recipe)
            },
            libraryFolderURL: libraryStore.libraryFolderURL,
            onSelectRecipe: selectRecipe,
            onMoveRecipe: libraryStore.moveRecipe,
            isBusy: session.isBusy,
            onRenameRecipe: session.rename,
            onPasteRecipe: { source, markdown in
                let id = UUID()
                libraryStore.upsert(
                    sessionID: id,
                    title: source.title + " copy",
                    framework: source.framework,
                    recipeMarkdown: markdown,
                    selections: RecipeSelections(stored: source.selections),
                    ingredientEntries: source.ingredientEntries
                )
                if libraryStore.errorMessage == nil, let copy = libraryStore.recipe(for: id) {
                    selectRecipe(copy)
                }
            },
            onDeleteRecipes: { session.delete($0) },
            onAddMore: {
                guard !isLibraryEmpty else { return }
                recipeHover.recipeID = nil
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    showFrameworkPicker = true
                }
            },
            onOpenModelSetup: {
                mlxSetup.presentModelSetup()
            },
            onSendToMyFitnessPal: isLibraryEmpty || !viewModel.canSendToDiary ? nil : {
                libraryStore.flushPendingMarkdownSave()
                if let recipe = viewModel.currentRecipe { diaryExport.open(recipe) }
            },
            allowsKeyboardNavigation: !showFrameworkPicker && !mlxSetup.showModelSetupSheet && !diaryExport.isOpen,
            reservesCommandDelete: viewModel.hasPendingRecipeEdit,
            recipeHover: recipeHover,
            onVisibleRecipesChange: { visibleRecipeIDs = $0 }
        )
    }

    //* ⌘1 to ⌘9 open the first nine recipes the sidebar lists, and work while it is closed
    private var recipeNumberShortcuts: some View {
        ForEach(FileSystemSection.shortcutNumbers, id: \.self) { number in
            Button("") {
                selectRecipe(atSidebarPosition: number - 1)
            }
            .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
        }
        .disabled(showFrameworkPicker || mlxSetup.showModelSetupSheet || diaryExport.isOpen)
        .hidden()
    }

    private func selectRecipe(atSidebarPosition position: Int) {
        let order = visibleRecipeIDs ?? libraryStore.recipes.map(\.id)
        guard order.indices.contains(position),
              let recipe = libraryStore.recipes.first(where: { $0.id == order[position] }) else {
            return
        }

        selectRecipe(recipe)
    }

    private var editingRecipeID: UUID {
        session.activeRecipeID
    }

    private var activeFramework: RecipeFramework {
        viewModel.framework
    }

    //* changes when the open recipe is saved, which a streaming generation never does until it finishes
    private var ingredientContextKey: String {
        let saved = libraryStore.recipe(for: editingRecipeID)?.updatedAt.timeIntervalSinceReferenceDate ?? 0
        let externalEdits = libraryStore.externalEditRevisions[editingRecipeID] ?? 0
        return "\(editingRecipeID.uuidString)|\(saved)|\(externalEdits)"
    }

    //* hands the open recipe to the background writer, which keeps the texts that still match its saved text
    private func settleIngredientContext() {
        let contextStore = IngredientContextStore.shared
        contextStore.prune(keeping: Set(libraryStore.recipes.map(\.id)))

        guard let recipe = libraryStore.recipe(for: editingRecipeID) else {
            return
        }
        guard let markdown = libraryStore.recipeMarkdown(for: recipe),
              let subject = IngredientContextSubject(
                  recipeID: recipe.id,
                  markdown: markdown,
                  framework: recipe.framework,
                  ingredientEntries: recipe.ingredientEntries,
                  selections: viewModel.selections,
                  language: RecipeGenerationLanguagePreferenceStore.preferredLanguage
              ) else {
            contextStore.forget(recipe.id)
            return
        }

        contextStore.recipeDidSettle(subject)
    }

    //* changes when a recipe is opened, saved, finished or done with its review, and when the macro button is clicked
    private var nutritionKey: String {
        "\(ingredientContextKey)|\(macroCalculationsEnabled)|\(session.generatingRecipeIDs.count)|\(viewModel.hasPendingRecipeEdit)"
    }

    private func fillMissingNutrition() async {
        // typing saves the page again and again, so the last save is the one to read
        try? await Task.sleep(for: .seconds(2))
        guard macroCalculationsEnabled, !Task.isCancelled else {
            return
        }

        let filler = nutritionFiller ?? RecipeNutritionFiller(libraryStore: libraryStore, queue: .shared) { [session] page, original, recipeID in
            guard session.addNutrition(page: page, replacing: original, for: recipeID) else {
                return false
            }
            IngredientContextStore.shared.nutritionWasAdded(to: recipeID, from: original, page: page)
            return true
        }
        nutritionFiller = filler
        await filler.fill(openRecipeID: editingRecipeID, isBusy: session.isBusy)
    }

    private func selectRecipe(_ recipe: SavedRecipe) {
        showEditor {
            session.open(recipe.id)
        }
    }

    private func showEditor(after change: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
            change()
            if screenMode != .editor {
                screenMode = .editor
            }
        }
    }

    // nil while the graph is open, which hides the button that opens it
    private var graphOpener: (() -> Void)? {
        guard screenMode != .graph else { return nil }
        return { showGraph() }
    }

    private func showGraph() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
            screenMode = .graph
        }
    }

    private func handleSplitWidthChange(_ newWidth: CGFloat) {
        guard newWidth > 0 else { return }
        lastSplitWidth = newWidth

        if newWidth < FrameworkBuildScreenLayout.sidebarAutoCollapseWidth, columnVisibility != .detailOnly {
            didAutoCollapseSidebar = true
            setSidebarVisibilityProgrammatically(.detailOnly)
        } else if newWidth >= FrameworkBuildScreenLayout.sidebarAutoExpandWidth,
                  didAutoCollapseSidebar,
                  columnVisibility == .detailOnly {
            didAutoCollapseSidebar = false
            setSidebarVisibilityProgrammatically(.all)
        }
    }

    //* grows the window so the editor keeps its minimum width beside a sidebar opened by hand
    private func widenWindowForSidebar() {
        let fitWidth = FrameworkBuildScreenLayout.sidebarAutoCollapseWidth
        guard let lastSplitWidth, lastSplitWidth < fitWidth else { return }

        guard let window = NSApp.keyWindow, let visibleFrame = window.screen?.visibleFrame,
              window.frame.width + fitWidth - lastSplitWidth <= visibleFrame.width else {
            setSidebarVisibilityProgrammatically(.detailOnly)
            return
        }

        var frame = window.frame
        frame.size.width += fitWidth - lastSplitWidth
        frame.origin.x = max(visibleFrame.minX, min(frame.minX, visibleFrame.maxX - frame.width))
        window.setFrame(frame, display: true)
    }

    private func setSidebarVisibilityProgrammatically(_ visibility: NavigationSplitViewVisibility) {
        guard columnVisibility != visibility else { return }
        isProgrammaticallyUpdatingSidebar = true
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            columnVisibility = visibility
        }
    }

    private func selectFrameworkFromOverlay(_ selectedFramework: RecipeFramework) {
        closeFrameworkPicker()
        startRecipe(with: selectedFramework)
    }

    private func startRecipe(with framework: RecipeFramework) {
        showEditor {
            session.startRecipe(with: framework)
        }
    }

    private func closeFrameworkPicker() {
        withAnimation(.easeInOut(duration: 0.18)) {
            showFrameworkPicker = false
        }
    }
}

//* holds the window until the download is started or put off, so a click outside does nothing
private struct ModelSetupOverlay<Card: View>: View {
    @ViewBuilder let card: Card

    var body: some View {
        ZStack {
            ZStack {
                Rectangle().fill(.ultraThinMaterial).opacity(0.55)
                Rectangle().fill(.black.opacity(0.22))
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {}
            .accessibilityHidden(true)

            card
                .padding(24)
        }
    }
}

#Preview {
    @Previewable @State var libraryStore = RecipeLibraryStore()

    FrameworkDetailView(
        session: RecipeSessionController(recipeID: UUID(), framework: .bowls, libraryStore: libraryStore)
    )
    .frame(
        width: AppWindowMetrics.builderMinimumSize.width,
        height: AppWindowMetrics.builderMinimumSize.height
    )
    .environment(libraryStore)
    .environment(IngredientCatalogStore())
}

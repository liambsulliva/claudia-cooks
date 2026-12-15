//
//  FrameworkDetailView.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkDetailView: View {
    let framework: RecipeFramework
    let initialSelectedRecipeID: UUID?
    let onSelectFramework: (RecipeFramework) -> Void

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: RecipeBuilderViewModel
    @State private var pendingMarkdown: (id: UUID, text: String)?
    @State private var session: RecipeSessionController
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didAutoCollapseSidebar = false
    @State private var isProgrammaticallyUpdatingSidebar = false
    @State private var lastSplitWidth: CGFloat?
    @State private var dockHeight: CGFloat = 108
    @State private var showFrameworkPicker = false
    //* the sidebar's recipes in the order it shows them, nil until the sidebar first reports
    @State private var visibleRecipeIDs: [UUID]?
    @State private var recipeHover = RecipeHover()
    @State private var screenMode: FrameworkDetailScreenMode = .editor
    @State private var openVariantMenu: (category: IngredientCategory, option: String)?
    @State private var didConfigureSession = false
    @State private var markdownSaveTask: Task<Void, Never>?
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?

    init(
        framework: RecipeFramework,
        sessionRecipeID: UUID,
        libraryStore: RecipeLibraryStore,
        initialSelectedRecipeID: UUID? = nil,
        onSelectFramework: @escaping (RecipeFramework) -> Void = { _ in }
    ) {
        self.framework = framework
        self.initialSelectedRecipeID = initialSelectedRecipeID
        self.onSelectFramework = onSelectFramework

        let savedRecipe = libraryStore.recipe(for: sessionRecipeID)
        let initialSelections = RecipeSelections(stored: savedRecipe?.selections ?? StoredRecipeSelections())
        let hadPersistedGeneratedRecipe = savedRecipe.map { !$0.isBlank && !$0.fileName.isEmpty } ?? false
        let initialMarkdown = savedRecipe.flatMap { libraryStore.recipeMarkdown(for: $0) }

        let viewModel = RecipeBuilderViewModel(
            framework: framework,
            initialSelections: initialSelections,
            initialMarkdown: initialMarkdown,
            hadPersistedGeneratedRecipe: hadPersistedGeneratedRecipe
        )
        _viewModel = State(initialValue: viewModel)
        _session = State(
            initialValue: RecipeSessionController(
                sessionID: sessionRecipeID,
                framework: framework,
                liveRecipeMarkdown: viewModel.recipeMarkdown
            )
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            fileSystemSection
                .background { Color.appSidebarTint.ignoresSafeArea() }
                .navigationSplitViewColumnWidth(
                    min: FrameworkBuildScreenLayout.sidebarMinWidth,
                    ideal: FrameworkBuildScreenLayout.sidebarIdealWidth,
                    max: FrameworkBuildScreenLayout.sidebarMaxWidth
                )
                .disabled(showFrameworkPicker)
        } detail: {
            detailContent
                .overlay(alignment: .top) {
                    Color.appBackground
                        .ignoresSafeArea(edges: .top)
                        .frame(height: 0)
                        .allowsHitTesting(false)
                }
                .navigationTitle(activeFramework.title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        ScreenModePicker(selection: $screenMode)
                    }
                    .sharedBackgroundVisibility(.hidden)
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
            onShowInGraph: showGraph
        )
        .environment(\.ingredientContextRecipeID, editingRecipeID)
        .overlay {
            if showFrameworkPicker {
                FrameworkPickerOverlay(
                    onSelect: selectFrameworkFromOverlay,
                    onClose: closeFrameworkPicker
                )
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $viewModel.mlxSetup.showModelSetupSheet) {
            MLXModelSetupSheet(
                isDownloading: viewModel.mlxSetup.isPullingModel,
                downloadProgress: viewModel.mlxSetup.modelPullProgress,
                downloadError: viewModel.mlxSetup.modelPullError,
                onDownload: viewModel.mlxSetup.downloadModel,
                onCancel: viewModel.mlxSetup.cancelModelSetup
            )
        }
        .interactiveDismissDisabled(viewModel.mlxSetup.isPullingModel)
        .onAppear(perform: configureSession)
        .onChange(of: activeFramework) { _, newFramework in
            viewModel.prewarmActiveFramework(newFramework)
        }
        .onChange(of: libraryStore.recipes) { _, _ in
            reconcileWithLibraryOnDisk()
        }
        .task(id: ingredientContextKey) {
            settleIngredientContext()
        }
        .onChange(of: preferredMeasurementSystem) { _, system in
            if let system {
                convertShownRecipe(to: system)
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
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
        }
        .background(Color.appBackground)
        .backgroundExtensionEffect(isEnabled: columnVisibility != .detailOnly)
        //! the extension effect's backdrop layer covers its content, so web views stay outside it
        .overlay {
            GeometryReader { editor in
                EditorPanelsLayout {
                    previewPanel

                    MiseEnPlaceDock(
                        framework: activeFramework,
                        viewModel: viewModel,
                        heightLimit: FrameworkBuildScreenLayout.dockHeightLimit(editorHeight: editor.size.height)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
                    .zIndex(2)
                }
            }
        }
        .ingredientVariantMenuHost(
            selectionState: { option, category in
                viewModel.selections.selectionState(for: option, in: category)
            },
            onToggleVariant: { base, variant, category in
                viewModel.toggleVariant(variant, for: base, in: category)
            },
            onDismiss: { openVariantMenu = nil }
        )
        .onChange(of: session.activeSheetID) { _, _ in
            openVariantMenu = nil
        }
        .onChange(of: screenMode) { _, _ in
            openVariantMenu = nil
        }
    }

    private var previewPanel: some View {
        StackedPaperPreview(
            sheets: session.paperSheets(
                libraryStore: libraryStore,
                sessionMarkdown: viewModel.recipeMarkdown
            ),
            selectedSheetID: session.activeSheetID,
            isGenerating: (session.selectedRecipe == nil && viewModel.isGenerating) || viewModel.activeEditPrompt != nil,
            hasStaleSelections: viewModel.promptError == nil && viewModel.hasStaleSelections
                && !viewModel.isEditSessionActive,
            promptError: viewModel.promptError,
            pendingDiff: viewModel.promptError == nil ? viewModel.pendingRecipeEdit : nil,
            onMarkdownChange: { recipeID, markdown in
                updateMarkdown(markdown, for: recipeID)
            },
            onAcceptPendingChange: { changeID in
                viewModel.acceptPendingRecipeEditChange(changeID)
            },
            onDenyPendingChange: { changeID in
                viewModel.denyPendingRecipeEditChange(changeID)
            },
            isReviewEnabled: viewModel.canReviewPendingRecipeEdit,
            recipeEditUndoManager: viewModel.recipeEditUndoManagerForPreview,
            recipeEditReviewUndoRevision: viewModel.recipeEditReviewUndoRevision,
            onResetStaleSelections: {
                viewModel.resetSelectionsToGeneratedRecipe()
            },
            measurementSystem: shownMeasurementSystem,
            canSwitchUnits: viewModel.canSwitchRecipeUnits,
            onSwitchUnits: { system in
                preferredMeasurementSystem = system
                convertShownRecipe(to: system)
            },
            isStreamingRecipe: viewModel.isGenerating && viewModel.activeEditPrompt == nil,
            sceneIntroRevision: viewModel.recipeIntroRevision,
            onConsumeSceneIntro: {
                viewModel.consumeRecipeIntro()
            }
        )
        .background(Color.appBackground)
    }

    private func updateMarkdown(_ markdown: String, for recipeID: UUID) {
        if recipeID == session.sessionID {
            viewModel.updateRecipeMarkdown(markdown)
            session.liveRecipeMarkdown = markdown
        }

        markdownSaveTask?.cancel()
        pendingMarkdown = (recipeID, markdown)
        markdownSaveTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }

            savePendingMarkdown()
        }
    }

    private func savePendingMarkdown() {
        guard let (recipeID, markdown) = pendingMarkdown else {
            return
        }

        markdownSaveTask?.cancel()
        pendingMarkdown = nil
        let libraryEntries = libraryStore.recipe(for: recipeID)?.ingredientEntries ?? []
        let liveEntries = recipeID == session.sessionID
            ? (viewModel.currentRecipe?.ingredientEntries ?? [])
            : []
        let structuredEntries = !GeneratedIngredient.sanitized(liveEntries).isEmpty
            ? liveEntries
            : libraryEntries
        libraryStore.updateRecipeMarkdown(
            markdown,
            for: recipeID,
            ingredientEntries: structuredEntries
        )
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
        savePendingMarkdown()
        viewModel.switchRecipeUnits(to: system)
    }

    private var fileSystemSection: some View {
        FileSystemSection(
            recipes: libraryStore.recipes,
            selectedRecipeID: editingRecipeID,
            generatingRecipeID: viewModel.isGenerating ? editingRecipeID : nil,
            accentColor: activeFramework.accentColor,
            activeModelDisplayName: viewModel.activeModelDisplayName,
            isModelReady: viewModel.mlxSetup.modelAvailability == nil,
            recipeMarkdown: { recipe in
                if let pendingMarkdown, pendingMarkdown.id == recipe.id { return pendingMarkdown.text }
                return session.recipeMarkdown(for: recipe, libraryStore: libraryStore)
            },
            isBlank: { recipe in
                session.isBlankSheet(recipe, libraryStore: libraryStore)
            },
            fileURL: { recipe in
                libraryStore.fileURL(for: recipe)
            },
            libraryFolderURL: libraryStore.libraryFolderURL,
            onSelectRecipe: selectRecipe,
            onMoveRecipe: libraryStore.moveRecipe,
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
            canPasteRecipe: !viewModel.isGenerating,
            onDeleteRecipe: { recipe in
                let affectedCurrentRecipe = recipe.id == editingRecipeID
                libraryStore.updateSelections(viewModel.selections, for: editingRecipeID)
                session.deleteRecipe(recipe, libraryStore: libraryStore)
                handleRecipeDeleted(affectedCurrentRecipe: affectedCurrentRecipe)
            },
            onAddMore: {
                recipeHover.recipeID = nil
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    showFrameworkPicker = true
                }
            },
            onOpenModelSetup: {
                viewModel.mlxSetup.presentModelSetup()
            },
            allowsKeyboardNavigation: !showFrameworkPicker && !viewModel.mlxSetup.showModelSetupSheet,
            recipeHover: recipeHover,
            onVisibleRecipesChange: { visibleRecipeIDs = $0 }
        )
    }

    //* ⌘1 to ⌘9 open the first nine recipes the sidebar lists, and work while it is closed
    private var recipeNumberShortcuts: some View {
        ForEach(1...9, id: \.self) { number in
            Button("") {
                selectRecipe(atSidebarPosition: number - 1)
            }
            .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
        }
        .disabled(showFrameworkPicker || viewModel.mlxSetup.showModelSetupSheet)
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
        session.selectedRecipe?.id ?? session.sessionID
    }

    private var activeFramework: RecipeFramework {
        libraryStore.recipe(for: editingRecipeID)?.framework ?? framework
    }

    //* changes when the open recipe is saved, which a streaming generation never does until it finishes
    private var ingredientContextKey: String {
        let saved = libraryStore.recipe(for: editingRecipeID)?.updatedAt.timeIntervalSinceReferenceDate ?? 0
        return "\(editingRecipeID.uuidString)|\(saved)"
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

    private func reconcileWithLibraryOnDisk() {
        guard let selectedID = session.selectedRecipe?.id else {
            return
        }

        guard let updatedRecipe = libraryStore.recipe(for: selectedID) else {
            session.selectedRecipe = nil
            handleRecipeDeleted(affectedCurrentRecipe: true)
            return
        }

        let diskSelections = RecipeSelections(stored: updatedRecipe.selections)
        let selectionsChanged = diskSelections != viewModel.selections
        session.selectedRecipe = updatedRecipe

        if selectionsChanged {
            applyBuilderState(for: updatedRecipe)
            return
        }

        guard updatedRecipe.id == session.sessionID,
              let markdown = libraryStore.recipeMarkdown(for: updatedRecipe),
              !markdown.isEmpty,
              viewModel.recipeMarkdown != markdown else {
            return
        }

        viewModel.updateRecipeMarkdown(markdown)
        session.liveRecipeMarkdown = markdown
    }

    private func handleRecipeDeleted(affectedCurrentRecipe: Bool) {
        guard affectedCurrentRecipe else {
            return
        }

        if libraryStore.recipes.isEmpty {
            resetBuilderToEmptyState()
            return
        }

        if let sessionRecipe = libraryStore.recipe(for: session.sessionID) {
            applyBuilderState(for: sessionRecipe)
            return
        }

        if let nextRecipe = libraryStore.recipes.first {
            selectRecipe(nextRecipe)
        }
    }

    private func resetBuilderToEmptyState() {
        session.selectedRecipe = nil
        session.liveRecipeMarkdown = ""
        viewModel.loadRecipeState(
            selections: RecipeSelections(),
            hadPersistedGeneratedRecipe: false
        )
    }

    private func selectRecipe(_ recipe: SavedRecipe) {
        let isNewSelection = session.selectedRecipe?.id != recipe.id

        if isNewSelection {
            libraryStore.updateSelections(viewModel.selections, for: editingRecipeID)
        }

        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
            session.selectedRecipe = recipe
            if screenMode != .editor {
                screenMode = .editor
            }
        }

        if isNewSelection {
            applyBuilderState(for: recipe)
        }
    }

    private func showGraph() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
            screenMode = .graph
        }
    }

    private func applyBuilderState(for recipe: SavedRecipe) {
        let hadPersistedGeneratedRecipe = !recipe.isBlank && !recipe.fileName.isEmpty

        viewModel.loadRecipeState(
            selections: RecipeSelections(stored: recipe.selections),
            hadPersistedGeneratedRecipe: hadPersistedGeneratedRecipe
        )

        if let markdown = libraryStore.recipeMarkdown(for: recipe), !markdown.isEmpty {
            viewModel.updateRecipeMarkdown(
                markdown,
                preservedIngredientEntries: recipe.ingredientEntries
            )

            if recipe.id == session.sessionID {
                session.liveRecipeMarkdown = markdown
            }
        }
    }

    private func configureSession() {
        guard !didConfigureSession else {
            return
        }
        didConfigureSession = true

        if session.selectedRecipe == nil,
           let initialSelectedRecipeID,
           let recipe = libraryStore.recipe(for: initialSelectedRecipeID) {
            session.selectedRecipe = recipe
        }

        session.ensureBlankSession(
            libraryStore: libraryStore,
            selections: viewModel.selections
        )
        session.liveRecipeMarkdown = viewModel.recipeMarkdown

        if let selectedRecipe = session.selectedRecipe {
            applyBuilderState(for: selectedRecipe)
        }

        viewModel.onRecipeMarkdownChanged = { markdown in
            guard editingRecipeID == session.sessionID else {
                return
            }

            session.liveRecipeMarkdown = markdown
        }

        viewModel.onSelectionsChanged = { selections in
            libraryStore.updateSelections(selections, for: editingRecipeID)
        }

        viewModel.onRecipeDocumentCleared = {
            let recipeID = session.selectedRecipe?.id ?? session.sessionID
            libraryStore.clearRecipeDocument(for: recipeID)
            if recipeID == session.sessionID {
                session.liveRecipeMarkdown = ""
            }
        }

        viewModel.onRecipeGenerated = { recipe, recipeMarkdown in
            session.upsertGeneratedRecipe(
                recipe,
                recipeMarkdown: recipeMarkdown,
                selections: viewModel.selections,
                recipeID: editingRecipeID,
                framework: activeFramework,
                libraryStore: libraryStore
            )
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
        onSelectFramework(selectedFramework)
    }

    private func closeFrameworkPicker() {
        withAnimation(.easeInOut(duration: 0.18)) {
            showFrameworkPicker = false
        }
    }
}

#Preview {
    @Previewable @State var libraryStore = RecipeLibraryStore()

    FrameworkDetailView(
        framework: .bowls,
        sessionRecipeID: UUID(),
        libraryStore: libraryStore
    )
    .frame(
        width: AppWindowMetrics.builderMinimumSize.width,
        height: AppWindowMetrics.builderMinimumSize.height
    )
    .environment(libraryStore)
    .environment(IngredientCatalogStore())
}

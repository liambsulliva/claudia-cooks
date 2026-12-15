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
    @Namespace private var modeSwitcherNamespace
    @State private var viewModel: RecipeBuilderViewModel
    @State private var pendingMarkdown: (id: UUID, text: String)?
    @State private var session: RecipeSessionController
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didAutoCollapseSidebar = false
    @State private var isProgrammaticallyUpdatingSidebar = false
    @State private var lastSplitWidth: CGFloat?
    @State private var sidebarManualOpenWidth: CGFloat?
    @State private var detailSize = CGSize(width: 960, height: 680)
    @State private var showFrameworkPicker = false
    @State private var builderPanelWidth = FrameworkBuildScreenLayout.defaultBuilderPanelWidth
    @State private var previewPanelWidth = FrameworkBuildScreenLayout.defaultPreviewPanelWidth
    @State private var dockHeight: CGFloat = 108
    @State private var screenMode: FrameworkDetailScreenMode = .editor
    @State private var hoveredScreenMode: FrameworkDetailScreenMode?
    @State private var openVariantMenu: (category: IngredientCategory, option: String)?
    @State private var didConfigureSession = false
    @State private var markdownSaveTask: Task<Void, Never>?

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
                .navigationSplitViewColumnWidth(
                    min: FrameworkBuildScreenLayout.sidebarMinWidth,
                    ideal: FrameworkBuildScreenLayout.sidebarIdealWidth,
                    max: FrameworkBuildScreenLayout.sidebarMaxWidth
                )
                .disabled(showFrameworkPicker)
        } detail: {
            detailContent
                .navigationTitle(activeFramework.title)
                .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
                .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        screenModePicker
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
            if isProgrammaticallyUpdatingSidebar {
                isProgrammaticallyUpdatingSidebar = false
            } else {
                didAutoCollapseSidebar = false
                sidebarManualOpenWidth = newValue == .detailOnly ? nil : lastSplitWidth
            }
        }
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
                selectedTier: $viewModel.mlxSetup.modelSetupTier,
                isDownloading: viewModel.mlxSetup.isPullingModel,
                downloadProgress: viewModel.mlxSetup.modelPullProgress,
                downloadError: viewModel.mlxSetup.modelPullError,
                onDownload: viewModel.mlxSetup.downloadSelectedModel,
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
    }

    private var detailContent: some View {
        let useCenterStage = detailSize.width > FrameworkBuildScreenLayout.centerStageBreakpoint
        let dockScrollClearance = dockHeight + 34
        let topInset = FrameworkBuildScreenLayout.editorContentTopInset
            + (useCenterStage ? FrameworkBuildScreenLayout.centerStageTopInset : 0)
        let paperSink: CGFloat = 18
        let availablePreviewHeight = max(detailSize.height - topInset + paperSink, 180)
        let maxPaperHeight = max(
            min(
                detailSize.height * 0.96,
                availablePreviewHeight - FrameworkBuildScreenLayout.paperStackTopInset
            ),
            180
        )

        return Group {
            switch screenMode {
            case .editor:
                editorScreen(
                    maxPaperHeight: maxPaperHeight,
                    availablePreviewHeight: availablePreviewHeight,
                    dockScrollClearance: dockScrollClearance,
                    topInset: topInset,
                    paperSink: paperSink,
                    useCenterStage: useCenterStage
                )
                .transition(.opacity)

            case .graph:
                IngredientGraphView(
                    recipes: libraryStore.recipes,
                    contentRefreshKey: viewModel.recipeMarkdown
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if abs(detailSize.width - newSize.width) > 1 || abs(detailSize.height - newSize.height) > 1 {
                detailSize = newSize
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: useCenterStage)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: screenMode)
    }

    private func editorScreen(
        maxPaperHeight: CGFloat,
        availablePreviewHeight: CGFloat,
        dockScrollClearance: CGFloat,
        topInset: CGFloat,
        paperSink: CGFloat,
        useCenterStage: Bool
    ) -> some View {
        ZStack(alignment: .bottom) {
            buildScreen(
                maxPaperHeight: maxPaperHeight,
                availablePaperHeight: availablePreviewHeight,
                dockScrollClearance: dockScrollClearance,
                topInset: topInset,
                paperSink: paperSink
            )
            .frame(maxWidth: useCenterStage ? FrameworkBuildScreenLayout.centerStageMaxWidth : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, useCenterStage ? FrameworkBuildScreenLayout.centerStageHorizontalInset : 0)
            .background(Color(nsColor: .windowBackgroundColor))
            .backgroundExtensionEffect(isEnabled: columnVisibility != .detailOnly)

            MiseEnPlaceDock(
                framework: activeFramework,
                viewModel: viewModel
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if abs(dockHeight - newHeight) > 1 {
                    dockHeight = newHeight
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 14)
            .zIndex(15)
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

    private func buildScreen(
        maxPaperHeight: CGFloat,
        availablePaperHeight: CGFloat,
        dockScrollClearance: CGFloat,
        topInset: CGFloat,
        paperSink: CGFloat
    ) -> some View {
        let sheetCount = libraryStore.recipes.count

        return HoverSplitView(
            leadingWidth: $builderPanelWidth,
            trailingWidth: $previewPanelWidth,
            panelSpacing: FrameworkBuildScreenLayout.builderPaperSpacing,
            minLeadingWidth: FrameworkBuildScreenLayout.minBuilderPanelWidth,
            maxLeadingWidth: FrameworkBuildScreenLayout.maxBuilderPanelWidth,
            minTrailingWidth: FrameworkBuildScreenLayout.minPreviewPanelWidth,
            strategicLeadingWidth: { totalWidth, totalHeight in
                FrameworkBuildScreenLayout.strategicLeadingWidth(
                    totalWidth: totalWidth,
                    availablePaperHeight: max(totalHeight - topInset + paperSink, 180),
                    maxPaperHeight: maxPaperHeight,
                    sheetCount: sheetCount
                )
            },
            strategicLayoutDependency: sheetCount
        ) {
            FrameworkBuilderPanel(
                framework: activeFramework,
                viewModel: viewModel,
                openVariantMenu: $openVariantMenu,
                bottomScrollClearance: dockScrollClearance
            )
            .padding(.top, topInset)
        } trailing: {
            previewPanel(
                maxPaperHeight: maxPaperHeight,
                topInset: topInset,
                paperSink: paperSink
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, FrameworkBuildScreenLayout.paperStackTrailingMargin)
            .padding(.bottom, -paperSink)
            .zIndex(1)
        }
    }

    private func previewPanel(
        maxPaperHeight: CGFloat,
        topInset: CGFloat,
        paperSink: CGFloat
    ) -> some View {
        StackedPaperPreview(
            sheets: session.paperSheets(
                libraryStore: libraryStore,
                sessionMarkdown: viewModel.recipeMarkdown
            ),
            selectedSheetID: session.activeSheetID,
            isGenerating: session.selectedRecipe == nil && viewModel.isGenerating,
            maxPaperHeight: maxPaperHeight,
            hasStaleSelections: viewModel.promptError == nil && viewModel.hasStaleSelections,
            promptError: viewModel.promptError,
            pendingDiff: viewModel.promptError == nil ? viewModel.pendingRecipeEdit : nil,
            menuOverlap: 0,
            topInset: FrameworkBuildScreenLayout.paperStackTopInset + topInset,
            containerWidth: previewPanelWidth,
            onMarkdownChange: { recipeID, markdown in
                updateMarkdown(markdown, for: recipeID)
            },
            onAcceptPendingChange: { changeID in
                viewModel.acceptPendingRecipeEditChange(changeID)
            },
            onDenyPendingChange: { changeID in
                viewModel.denyPendingRecipeEditChange(changeID)
            },
            onPendingDiffMarkdownChange: { update in
                viewModel.updateRecipeDuringPendingEdit(update)
            },
            recipeEditUndoManager: viewModel.recipeEditUndoManagerForPreview,
            recipeEditReviewUndoRevision: viewModel.recipeEditReviewUndoRevision,
            onAcceptAllPendingChanges: {
                viewModel.acceptAllPendingRecipeEditChanges()
            },
            onRegenerateStale: {
                viewModel.regenerateFromCurrentSelections()
            }
        )
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var screenModePicker: some View {
        let outerRadius: CGFloat = 18
        let inset: CGFloat = 3
        let innerRadius = outerRadius - inset

        return HStack(spacing: 0) {
            ForEach(FrameworkDetailScreenMode.allCases) { mode in
                let isSelected = screenMode == mode
                let isHovered = hoveredScreenMode == mode

                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0.08)) {
                        screenMode = mode
                    }
                } label: {
                    SolarIcon(mode.solarIcon, size: 16)
                        .foregroundStyle(
                            Color.primary.opacity(isSelected ? 1.0 : (isHovered ? 0.92 : 0.58))
                        )
                        .frame(width: 64, height: innerRadius * 2)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.primary.opacity(isHovered ? 0.24 : 0.16))
                                    .matchedGeometryEffect(id: "modeSelection", in: modeSwitcherNamespace)
                            } else if isHovered {
                                Capsule()
                                    .fill(Color.primary.opacity(0.09))
                            }
                        }
                        .brightness(isHovered ? 0.06 : 0)
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
                .onHover { hovering in
                    if hovering {
                        hoveredScreenMode = mode
                    } else if hoveredScreenMode == mode {
                        hoveredScreenMode = nil
                    }
                }
                .help(mode.title)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(inset)
        .fixedSize()
        .glassEffect(.regular, in: Capsule())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoveredScreenMode)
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
    }

    private var fileSystemSection: some View {
        FileSystemSection(
            recipes: libraryStore.recipes,
            selectedRecipeID: editingRecipeID,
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
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    showFrameworkPicker = true
                }
            },
            onOpenModelSetup: {
                viewModel.mlxSetup.presentModelSetup()
            },
            allowsKeyboardNavigation: !showFrameworkPicker && !viewModel.mlxSetup.showModelSetupSheet
        )
    }

    private var editingRecipeID: UUID {
        session.selectedRecipe?.id ?? session.sessionID
    }

    private var activeFramework: RecipeFramework {
        libraryStore.recipe(for: editingRecipeID)?.framework ?? framework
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
        let previousWidth = lastSplitWidth
        lastSplitWidth = newWidth

        let isTooNarrow = newWidth < FrameworkBuildScreenLayout.sidebarAutoCollapseWidth
        let crossedBelowCollapse = isTooNarrow
            && (previousWidth == nil || previousWidth! >= FrameworkBuildScreenLayout.sidebarAutoCollapseWidth)
        let shrankPastManualOpen = isTooNarrow
            && sidebarManualOpenWidth.map { newWidth <= $0 - 40 } == true

        if (crossedBelowCollapse || shrankPastManualOpen), columnVisibility != .detailOnly {
            sidebarManualOpenWidth = nil
            didAutoCollapseSidebar = true
            setSidebarVisibilityProgrammatically(.detailOnly)
        } else if newWidth >= FrameworkBuildScreenLayout.sidebarAutoExpandWidth,
                  didAutoCollapseSidebar,
                  columnVisibility == .detailOnly {
            didAutoCollapseSidebar = false
            setSidebarVisibilityProgrammatically(.all)
        }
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

private enum FrameworkDetailScreenMode: String, CaseIterable, Identifiable {
    case editor
    case graph

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: "Editor"
        case .graph: "Graph"
        }
    }

    var solarIcon: String {
        switch self {
        case .editor: "solar-document-text"
        case .graph: "solar-graph"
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

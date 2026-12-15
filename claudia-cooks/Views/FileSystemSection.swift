//
//  FileSystemSection.swift
//  claudia-cooks
//
//

import AppKit
import SwiftUI

@Observable
final class RecipeHover {
    var recipeID: UUID?
}

struct FileSystemSection: View {
    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    let recipes: [SavedRecipe]
    let selectedRecipeID: UUID?
    let generatingRecipeIDs: Set<UUID>
    let accentColor: Color
    let activeModelDisplayName: String
    let isModelReady: Bool
    let recipeMarkdown: (SavedRecipe) -> String?
    let isBlank: (SavedRecipe) -> Bool
    let fileURL: (SavedRecipe) -> URL?
    let libraryFolderURL: URL
    let onSelectRecipe: (SavedRecipe) -> Void
    let onMoveRecipe: (UUID, UUID) -> Void
    //* true while a prompt is running, queued or in review on the recipe
    let isBusy: (UUID) -> Bool
    let onRenameRecipe: (UUID, String) -> Void
    let onPasteRecipe: (SavedRecipe, String) -> Void
    let onDeleteRecipes: ([SavedRecipe]) -> Void
    let onAddMore: () -> Void
    let onOpenModelSetup: () -> Void
    var allowsKeyboardNavigation = true
    //* true while ⌘⌫ rejects the changes in review on the open recipe
    var reservesCommandDelete = false
    var recipeHover = RecipeHover()
    var onVisibleRecipesChange: ([UUID]) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @FocusState private var isSearchFocused: Bool
    @State private var searchQuery = ""
    @State private var selection = SidebarRecipeSelection()
    @State private var recipesPendingDeletion: [SavedRecipe] = []
    @State private var isConfirmingDeletion = false
    @State private var draggedRecipeID: UUID?
    @State private var dropPlacement: SidebarRecipeReorder.DropPlacement?
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var renamingRecipeID: UUID?
    //* the row a plain click landed on last, which a double-click has to hit twice
    @State private var lastClickedRecipeID: UUID?

    private var searchTerms: [String] {
        searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private var isSearchActive: Bool {
        !searchTerms.isEmpty
    }

    private var filteredRecipes: [SavedRecipe] {
        let terms = searchTerms
        guard !terms.isEmpty else {
            return recipes
        }

        return recipes.filter { recipe in
            let haystack = searchableText(for: recipe)
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            sidebarTopBar

            if filteredRecipes.isEmpty {
                emptyState
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredRecipes) { recipe in
                                recipeRow(recipe)
                                    .id(recipe.id)
                            }

                            if !isSearchActive, let lastRecipe = recipes.last, recipes.count > 1 {
                                Color.clear
                                    .frame(height: 36)
                                    .contentShape(Rectangle())
                                    .onDrop(
                                        of: [Self.dragType],
                                        delegate: SidebarTrailingDropDelegate(
                                            lastRecipeID: lastRecipe.id,
                                            recipeIDs: recipes.map(\.id),
                                            isFiltering: isSearchActive,
                                            draggedRecipeID: $draggedRecipeID,
                                            dropPlacement: $dropPlacement,
                                            onMove: move
                                        )
                                    )
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 2.5)
                        .padding(.bottom, 12)
                    }
                    .onChange(of: selectedRecipeID) { _, recipeID in
                        // a clicked row stays under the pointer, so a second click lands on it too
                        guard let recipeID, recipeID != lastClickedRecipeID else {
                            return
                        }
                        lastClickedRecipeID = nil

                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            scrollProxy.scrollTo(recipeID, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .scrollContentBackground(.hidden)
        .onChange(of: filteredRecipes.map(\.id), initial: true) { _, recipeIDs in
            selection.prune(openID: selectedRecipeID, visibleIDs: recipeIDs)
            onVisibleRecipesChange(recipeIDs)
        }
        .onChange(of: selectedRecipeID) { _, recipeID in
            guard let recipeID else {
                return
            }
            selection.select(recipeID)
            selection.prune(openID: recipeID, visibleIDs: filteredRecipes.map(\.id))
        }
        .onChange(of: isSearchActive) { _, active in
            if active {
                dropPlacement = nil
                draggedRecipeID = nil
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarFooter
        }
        .background {
            HorizontalArrowKeyMonitor(
                isEnabled: allowsKeyboardNavigation,
                onCommand: handleRecipeCommand,
                onDelete: handleDeleteKey,
                onUpArrow: { navigateSelection(by: -1) },
                onDownArrow: { navigateSelection(by: 1) }
            )
        }
        .contextMenu { pasteButton }
        .alert(
            recipesPendingDeletion.count > 1 ? "Delete \(recipesPendingDeletion.count) Recipes?" : "Delete Recipe?",
            isPresented: $isConfirmingDeletion,
            presenting: recipesPendingDeletion
        ) { recipes in
            Button("Delete", role: .destructive) {
                onDeleteRecipes(recipes)
            }
            Button("Cancel", role: .cancel) {}
        } message: { recipes in
            let subject = recipes.count == 1 ? "\"\(recipes[0].title)\"" : "\(recipes.count) recipes"
            Text("Are you sure you want to delete \(subject)? This cannot be undone.")
        }
    }

    private var sidebarTopBar: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                Text("Cabinet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                if !recipes.isEmpty {
                    Text("\(recipes.count)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 4)

                SidebarIconButton(
                    iconName: "solar-add-circle",
                    iconTint: .primary,
                    helpText: "New Recipe (⌘N)",
                    accessibilityLabel: "New Recipe",
                    action: onAddMore
                )
                .keyboardShortcut("n", modifiers: .command)
            }

            searchField
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        return HStack(spacing: 7) {
            SolarIcon("solar-magnifer", size: 14)
                .foregroundStyle(isSearchFocused ? Color.primary : Color.appSecondaryText)

            TextField("Search recipes, ingredients…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($isSearchFocused)
                .onExitCommand {
                    if !searchQuery.isEmpty {
                        searchQuery = ""
                    } else {
                        isSearchFocused = false
                    }
                }

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.appSecondaryText)
                }
                .buttonStyle(.plain)
                .clickablePointer()
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .contentShape(shape)
        .simultaneousGesture(TapGesture().onEnded { isSearchFocused = true })
        .keepsTextFocus()
        .background(Color.primary.opacity(isSearchFocused ? 0.09 : 0.055), in: shape)
        .overlay {
            shape.strokeBorder(
                isSearchFocused ? accentColor.opacity(0.85) : Color.primary.opacity(0.09),
                lineWidth: isSearchFocused ? 1 : 0.5
            )
        }
        .background {
            Button("") {
                isSearchFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 24)

            SolarIcon(searchQuery.isEmpty ? "solar-document-text" : "solar-magnifer", size: 22)
                .foregroundStyle(Color.appSecondaryText)

            Text(searchQuery.isEmpty ? "No recipes yet" : "No matching recipes")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.appSecondaryText)

            Text(
                searchQuery.isEmpty
                    ? "Generate a recipe or tap New Recipe to start another page."
                    : "Try a different recipe name, framework, or ingredient."
            )
            .font(.caption)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func recipeRow(_ recipe: SavedRecipe) -> some View {
        let isOpen = selectedRecipeID == recipe.id
        let isSelected = selection.contains(recipe.id)
        let isInMultipleSelection = isSelected && selection.hasMultiple
        let isHovered = recipeHover.recipeID == recipe.id
        let isRenaming = renamingRecipeID == recipe.id
        let isDraggedInList = draggedRecipeID == recipe.id && dropPlacement != nil
        let rowDropEdge = dropPlacement?.recipeID == recipe.id ? dropPlacement?.edge : nil
        let rowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let thumbShape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        return HStack(spacing: 10) {
            RecipePageThumbnail(
                framework: recipe.framework,
                isBlank: isBlank(recipe) && !generatingRecipeIDs.contains(recipe.id)
            )
            .frame(width: 28, height: 36)
            .clipShape(thumbShape)
            .overlay {
                thumbShape.strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.14), radius: 2, x: 0, y: 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: recipe.framework.icon)
                        .font(.system(size: 10, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.primary, Color.appSecondaryText)

                    Text(recipe.framework.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.appSecondaryText)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if generatingRecipeIDs.contains(recipe.id) {
                        Text("Working...")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.blue)
                    } else {
                        Text(relativeDate(for: recipe.createdAt))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                Group {
                    if isRenaming {
                        RecipeTitleField(title: recipe.title) { title in
                            finishRenaming(recipe, to: title)
                        }
                    } else {
                        Text(recipe.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .onTapGesture { handleTap(on: recipe, isOnTitle: true) }
                    }
                }
                .font(.subheadline.weight(isSelected || isOpen ? .semibold : .medium))
                .foregroundStyle(.primary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowFill(for: recipe, isSelected: isSelected, isHighlighted: isHovered || isOpen), in: rowShape)
        .overlay {
            rowShape.strokeBorder(
                isSelected ? recipe.framework.accentColor.opacity(0.85) : Color.clear,
                lineWidth: 1.25
            )
        }
        .opacity(isDraggedInList ? 0.45 : 1)
        .padding(.vertical, 1.5)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            rowHeights[recipe.id] = height
        }
        .overlay(alignment: .top) {
            if rowDropEdge == .before {
                dropIndicator
            }
        }
        .overlay(alignment: .bottom) {
            if rowDropEdge == .after {
                dropIndicator
            }
        }
        .onHover { hovering in
            if hovering {
                recipeHover.recipeID = recipe.id
            } else {
                clearHover(for: recipe)
            }
        }
        .onDisappear {
            clearHover(for: recipe)
            rowHeights.removeValue(forKey: recipe.id)
        }
        .pointerStyle(.link)
        .onTapGesture { handleTap(on: recipe, isOnTitle: false) }
        .accessibilityElement(children: isRenaming ? .contain : .combine)
        .accessibilityLabel("\(recipe.title), \(recipe.framework.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .onDrag {
            clearHover(for: recipe)
            let provider = fileURL(recipe).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
            // keep Finder file drag working during search, while turning off list reorder
            if !isSearchActive {
                draggedRecipeID = recipe.id
                let data = Data(recipe.id.uuidString.utf8)
                provider.registerDataRepresentation(forTypeIdentifier: Self.dragType, visibility: .ownProcess) { completion in
                    completion(data, nil)
                    return nil
                }
            } else {
                draggedRecipeID = nil
                dropPlacement = nil
            }
            return provider
        }
        .onDrop(
            of: [Self.dragType],
            delegate: SidebarRecipeDropDelegate(
                targetRecipeID: recipe.id,
                rowHeight: rowHeights[recipe.id] ?? 53,
                recipeIDs: recipes.map(\.id),
                isFiltering: isSearchActive,
                draggedRecipeID: $draggedRecipeID,
                dropPlacement: $dropPlacement,
                onMove: move
            )
        )
        .contextMenu {
            Button("Copy Recipe", systemImage: "doc.on.doc") { _ = copyRecipe(recipe) }
                .disabled(isBlank(recipe) || isInMultipleSelection)
            pasteButton
            Divider()
            Button("Rename", systemImage: "pencil") { startRenaming(recipe) }
                .disabled(!canRename(recipe))
            Group {
                moveButton(recipe, offset: -1)
                moveButton(recipe, offset: 1)
            }
            .disabled(isInMultipleSelection)
            Divider()
            Button {
                showInFinder(recipe)
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            .disabled(isInMultipleSelection)

            Button(role: .destructive) {
                confirmDeletion(of: selection.contextMenuTargets(for: recipe.id, visibleIDs: filteredRecipes.map(\.id)))
            } label: {
                Label(
                    isInMultipleSelection ? "Delete \(selection.selectedRecipeIDs.count) Recipes…" : "Delete…",
                    systemImage: "trash"
                )
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: rowDropEdge)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isDraggedInList)
    }

    private var dropIndicator: some View {
        HStack(spacing: 0) {
            Circle()
                .fill(accentColor)
                .frame(width: 6, height: 6)

            Capsule()
                .fill(accentColor)
                .frame(height: 2)
        }
        .padding(.horizontal, 4)
        .allowsHitTesting(false)
    }

    private func clearHover(for recipe: SavedRecipe) {
        if recipeHover.recipeID == recipe.id {
            recipeHover.recipeID = nil
        }
    }

    private var sidebarFooter: some View {
        HStack(spacing: 4) {
            SettingsLink {
                SolarIcon("solar-settings", size: 17)
                    .foregroundStyle(.primary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(GhostButtonStyle(activeTint: accentColor))
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")

            SidebarIconButton(
                iconName: "solar-cpu",
                iconTint: .primary,
                helpText: "Model: \(activeModelDisplayName)",
                accessibilityLabel: "Model Setup",
                statusDotColor: isModelReady ? .green : .orange,
                action: onOpenModelSetup
            )

            SidebarIconButton(
                iconName: "solar-fire",
                iconTint: macroCalculationsEnabled ? .primary : .appSecondaryText,
                isActive: macroCalculationsEnabled,
                activeTint: accentColor,
                helpText: macroCalculationsEnabled ? "Macros: On (click to turn off)" : "Macros: Off (click to turn on)",
                accessibilityLabel: "Macro Calculations",
                action: {
                    macroCalculationsEnabled.toggle()
                }
            )

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 0.5)
                .allowsHitTesting(false)
        }
    }

    private func rowFill(for recipe: SavedRecipe, isSelected: Bool, isHighlighted: Bool) -> Color {
        if isSelected {
            return recipe.framework.surfaceTint.opacity(0.15)
        }
        if isHighlighted {
            return Color.primary.opacity(0.065)
        }
        return .clear
    }

    private func searchableText(for recipe: SavedRecipe) -> String {
        var parts: [String] = [
            recipe.title,
            recipe.framework.title,
            recipe.framework.tagline
        ]

        for options in recipe.selections.selectedOptions.values {
            parts.append(contentsOf: options)
        }
        for custom in recipe.selections.otherText.values where !custom.isEmpty {
            parts.append(custom)
        }
        for entry in recipe.ingredientEntries {
            parts.append(entry.name)
            if let variant = entry.variant, !variant.isEmpty {
                parts.append(variant)
            }
            if let quantity = entry.quantity, !quantity.isEmpty {
                parts.append(quantity)
            }
        }
        if let markdown = recipeMarkdown(recipe), !markdown.isEmpty {
            parts.append(markdown)
        }

        return parts.joined(separator: " ").lowercased()
    }

    fileprivate static let dragType = "com.claudia-cooks.recipe-id"
    @Observable
    fileprivate final class RecipeClipboard {
        var contents: (recipe: SavedRecipe, markdown: String, change: Int)?
    }

    private static let clipboard = RecipeClipboard()

    private var pasteButton: some View {
        Button("Paste Recipe", systemImage: "doc.on.clipboard") { _ = pasteRecipe() }
            .disabled(Self.clipboard.contents?.change != NSPasteboard.general.changeCount)
    }

    private func handleRecipeCommand(_ key: String) -> Bool {
        if key == "v" { return pasteRecipe() }
        let copiedID = selection.selectedRecipeIDs.first ?? selectedRecipeID
        guard key == "c", !selection.hasMultiple,
              let recipe = recipes.first(where: { $0.id == copiedID }) else { return false }
        return copyRecipe(recipe)
    }

    private func handleTap(on recipe: SavedRecipe, isOnTitle: Bool) {
        // a click inside the title field belongs to the field
        guard renamingRecipeID != recipe.id else {
            return
        }

        draggedRecipeID = nil
        dropPlacement = nil
        NSApp.keyWindow?.makeFirstResponder(nil)

        // the click count comes from the event, because a double-tap gesture would hold back every single click
        let event = NSApp.currentEvent
        let modifiers = event?.modifierFlags ?? NSEvent.modifierFlags
        let isDoubleClick = event?.type == .leftMouseUp && event?.clickCount == 2
            && modifiers.isDisjoint(with: [.command, .shift, .option, .control])
        if isOnTitle, isDoubleClick, lastClickedRecipeID == recipe.id, canRename(recipe) {
            startRenaming(recipe)
        } else {
            handleClick(on: recipe, modifiers: modifiers)
        }
    }

    private func canRename(_ recipe: SavedRecipe) -> Bool {
        SidebarRecipeRename.isAllowed(for: recipe.id, in: selection, isBusy: isBusy(recipe.id))
    }

    private func startRenaming(_ recipe: SavedRecipe) {
        renamingRecipeID = recipe.id
    }

    private func finishRenaming(_ recipe: SavedRecipe, to title: String?) {
        if renamingRecipeID == recipe.id {
            renamingRecipeID = nil
        }
        if let title {
            onRenameRecipe(recipe.id, title)
        }
    }

    private func handleClick(on recipe: SavedRecipe, modifiers: NSEvent.ModifierFlags) {
        let click = SidebarRecipeSelection.Click(
            command: modifiers.contains(.command),
            shift: modifiers.contains(.shift)
        )
        selection.click(recipe.id, click, openID: selectedRecipeID, visibleIDs: filteredRecipes.map(\.id))
        lastClickedRecipeID = click == .plain ? recipe.id : nil
        if click == .plain {
            onSelectRecipe(recipe)
        }
    }

    private func handleDeleteKey(withCommand: Bool) -> Bool {
        guard !(withCommand && reservesCommandDelete) else {
            return false
        }
        return confirmDeletion(of: selection.deleteKeyTargets(visibleIDs: filteredRecipes.map(\.id)))
    }

    @discardableResult
    private func confirmDeletion(of recipeIDs: [UUID]) -> Bool {
        let targets = recipes.filter { recipeIDs.contains($0.id) }
        guard !targets.isEmpty else {
            return false
        }
        recipesPendingDeletion = targets
        isConfirmingDeletion = true
        return true
    }

    private func copyRecipe(_ recipe: SavedRecipe) -> Bool {
        guard !isBlank(recipe), let markdown = recipeMarkdown(recipe) else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(markdown, forType: .string) else { return false }
        Self.clipboard.contents = (recipe, markdown, board.changeCount)
        return true
    }

    private func pasteRecipe() -> Bool {
        guard let copy = Self.clipboard.contents,
              copy.change == NSPasteboard.general.changeCount else { return false }
        searchQuery = ""
        onPasteRecipe(copy.recipe, copy.markdown)
        return true
    }

    private func moveButton(_ recipe: SavedRecipe, offset: Int) -> some View {
        let targetID = SidebarRecipeReorder.stepTarget(for: recipe.id, offset: offset, in: filteredRecipes.map(\.id))
        return Button(offset < 0 ? "Move Up" : "Move Down", systemImage: offset < 0 ? "arrow.up" : "arrow.down") {
            if let targetID { move(recipe.id, to: targetID) }
        }
        .disabled(targetID == nil)
    }

    private func move(_ id: UUID, to target: UUID) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16)) {
            onMoveRecipe(id, target)
        }
    }

    private func navigateSelection(by offset: Int) {
        let visible = filteredRecipes
        guard !visible.isEmpty else {
            return
        }

        let currentIndex = visible.firstIndex { $0.id == selectedRecipeID }
        let baseIndex = currentIndex ?? 0
        let newIndex = min(max(0, baseIndex + offset), visible.count - 1)
        selection.select(visible[newIndex].id)

        if currentIndex == newIndex, currentIndex != nil {
            return
        }

        onSelectRecipe(visible[newIndex])
    }

    private func showInFinder(_ recipe: SavedRecipe) {
        let url = fileURL(recipe) ?? libraryFolderURL
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func relativeDate(for date: Date) -> String {
        Self.relativeDateFormatter.localizedString(for: date, relativeTo: Date())
    }
}

//* edits a title in place, and ends once with the new title or with nil to keep the old one
private struct RecipeTitleField: View {
    let onEnd: (String?) -> Void

    @State private var title: String
    @State private var text: String
    @State private var didEnd = false
    @FocusState private var isFocused: Bool

    init(title: String, onEnd: @escaping (String?) -> Void) {
        self.onEnd = onEnd
        _title = State(initialValue: title)
        _text = State(initialValue: title)
    }

    var body: some View {
        TextField("Recipe title", text: $text)
            .textFieldStyle(.plain)
            .labelsHidden()
            .focused($isFocused)
            .pointerStyle(.horizontalText)
            .onSubmit(commit)
            .onExitCommand { end(with: nil) }
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onAppear { isFocused = true }
            .onDisappear(perform: commit)
    }

    private func commit() {
        end(with: SidebarRecipeRename.newTitle(from: text, replacing: title))
    }

    private func end(with newTitle: String?) {
        guard !didEnd else {
            return
        }
        didEnd = true
        onEnd(newTitle)
    }
}

private struct SidebarRecipeDropDelegate: DropDelegate {
    let targetRecipeID: UUID
    let rowHeight: CGFloat
    let recipeIDs: [UUID]
    let isFiltering: Bool
    @Binding var draggedRecipeID: UUID?
    @Binding var dropPlacement: SidebarRecipeReorder.DropPlacement?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        !isFiltering && info.hasItemsConforming(to: [FileSystemSection.dragType])
    }

    func dropEntered(info: DropInfo) {
        updatePlacement(for: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard !isFiltering else {
            dropPlacement = nil
            return DropProposal(operation: .cancel)
        }
        updatePlacement(for: info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropPlacement?.recipeID == targetRecipeID {
            dropPlacement = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard !isFiltering else {
            dropPlacement = nil
            draggedRecipeID = nil
            return false
        }

        let edge = SidebarRecipeReorder.edge(forLocationY: info.location.y, rowHeight: rowHeight)
        let sourceID = draggedRecipeID
        dropPlacement = nil
        draggedRecipeID = nil

        if let sourceID {
            guard let destinationID = SidebarRecipeReorder.targetRecipeID(
                moving: sourceID,
                toHovered: targetRecipeID,
                edge: edge,
                in: recipeIDs,
                isFiltering: isFiltering
            ) else {
                return false
            }
            onMove(sourceID, destinationID)
            return true
        }

        guard let provider = info.itemProviders(for: [FileSystemSection.dragType]).first else {
            return false
        }
        let ids = recipeIDs
        let targetID = targetRecipeID
        let move = onMove
        provider.loadDataRepresentation(forTypeIdentifier: FileSystemSection.dragType) { data, _ in
            guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else {
                return
            }
            Task { @MainActor in
                if let destinationID = SidebarRecipeReorder.targetRecipeID(
                    moving: id,
                    toHovered: targetID,
                    edge: edge,
                    in: ids,
                    isFiltering: false
                ) {
                    move(id, destinationID)
                }
            }
        }
        return true
    }

    private func updatePlacement(for info: DropInfo) {
        guard !isFiltering, let sourceID = draggedRecipeID else {
            dropPlacement = nil
            return
        }
        let edge = SidebarRecipeReorder.edge(forLocationY: info.location.y, rowHeight: rowHeight)
        dropPlacement = SidebarRecipeReorder.dropPlacement(
            moving: sourceID,
            toHovered: targetRecipeID,
            edge: edge,
            in: recipeIDs,
            isFiltering: isFiltering
        )
    }
}

private struct SidebarTrailingDropDelegate: DropDelegate {
    let lastRecipeID: UUID
    let recipeIDs: [UUID]
    let isFiltering: Bool
    @Binding var draggedRecipeID: UUID?
    @Binding var dropPlacement: SidebarRecipeReorder.DropPlacement?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        !isFiltering && info.hasItemsConforming(to: [FileSystemSection.dragType])
    }

    func dropEntered(info: DropInfo) {
        updatePlacement()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard !isFiltering else {
            dropPlacement = nil
            return DropProposal(operation: .cancel)
        }
        updatePlacement()
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropPlacement == SidebarRecipeReorder.DropPlacement(recipeID: lastRecipeID, edge: .after) {
            dropPlacement = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard !isFiltering else {
            dropPlacement = nil
            draggedRecipeID = nil
            return false
        }

        let sourceID = draggedRecipeID
        dropPlacement = nil
        draggedRecipeID = nil

        if let sourceID {
            guard let destinationID = SidebarRecipeReorder.targetRecipeID(
                moving: sourceID,
                toHovered: lastRecipeID,
                edge: .after,
                in: recipeIDs,
                isFiltering: isFiltering
            ) else {
                return false
            }
            onMove(sourceID, destinationID)
            return true
        }

        guard let provider = info.itemProviders(for: [FileSystemSection.dragType]).first else {
            return false
        }
        let ids = recipeIDs
        let lastID = lastRecipeID
        let move = onMove
        provider.loadDataRepresentation(forTypeIdentifier: FileSystemSection.dragType) { data, _ in
            guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else {
                return
            }
            Task { @MainActor in
                if let destinationID = SidebarRecipeReorder.targetRecipeID(
                    moving: id,
                    toHovered: lastID,
                    edge: .after,
                    in: ids,
                    isFiltering: false
                ) {
                    move(id, destinationID)
                }
            }
        }
        return true
    }

    private func updatePlacement() {
        guard !isFiltering, let sourceID = draggedRecipeID else {
            dropPlacement = nil
            return
        }
        dropPlacement = SidebarRecipeReorder.dropPlacement(
            moving: sourceID,
            toHovered: lastRecipeID,
            edge: .after,
            in: recipeIDs,
            isFiltering: isFiltering
        )
    }
}

private struct SidebarIconButton: View {
    let iconName: String
    var iconTint: Color = .appSecondaryText
    var isActive: Bool = false
    var activeTint: Color = .accentColor
    let helpText: String
    let accessibilityLabel: String
    var statusDotColor: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                SolarIcon(iconName, size: 17)
                    .foregroundStyle(iconTint)
                    .frame(width: 28, height: 28)

                if let statusDotColor {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: -4, y: 4)
                }
            }
        }
        .buttonStyle(GhostButtonStyle(isActive: isActive, activeTint: activeTint))
        .help(helpText)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

private struct RecipePageThumbnail: View {
    let framework: RecipeFramework
    let isBlank: Bool

    var body: some View {
        if isBlank {
            BlankPageView(framework: framework, style: .thumbnail)
        } else {
            Image(systemName: framework.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(framework.accentColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
        }
    }
}

#Preview {
    FileSystemSection(
        recipes: [],
        selectedRecipeID: nil,
        generatingRecipeIDs: [],
        accentColor: RecipeFramework.bowls.accentColor,
        activeModelDisplayName: "Gemma 4 26B",
        isModelReady: true,
        recipeMarkdown: { _ in nil },
        isBlank: { _ in true },
        fileURL: { _ in nil },
        libraryFolderURL: FileManager.default.temporaryDirectory,
        onSelectRecipe: { _ in },
        onMoveRecipe: { _, _ in },
        isBusy: { _ in false },
        onRenameRecipe: { _, _ in },
        onPasteRecipe: { _, _ in },
        onDeleteRecipes: { _ in },
        onAddMore: {},
        onOpenModelSetup: {}
    )
    .frame(width: 248, height: 600)
}

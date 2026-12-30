//
//  FileSystemSection.swift
//  claudia-cooks
//
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class RecipeHover {
    var recipeID: UUID?
}

struct FileSystemSection: View {
    //* the rows ⌘ and a number open, counted from the top of the list
    static let shortcutNumbers = 1...9

    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    let recipes: [SavedRecipe]
    let selectedRecipeID: UUID?
    let generatingRecipeIDs: Set<UUID>
    var waitingRecipeIDs: Set<UUID> = []
    let accentColor: Color
    let activeModelDisplayName: String
    let isModelReady: Bool
    let recipeMarkdown: (SavedRecipe) -> String?
    let isBlank: (SavedRecipe) -> Bool
    var listTitle: (SavedRecipe) -> String = { $0.title }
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
    //* nil while the open recipe can't be sent
    var onSendToMyFitnessPal: (() -> Void)? = nil
    var allowsKeyboardNavigation = true
    //* true while ⌘⌫ rejects the changes in review on the open recipe
    var reservesCommandDelete = false
    var recipeHover = RecipeHover()
    var pacer: SwitchPacer?
    @State private var pressedRecipeID: UUID?
    var onVisibleRecipesChange: ([UUID]) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isSearchFocused: Bool
    @State private var searchQuery = ""
    @State private var selection = SidebarRecipeSelection()
    @State private var recipesPendingDeletion: [SavedRecipe] = []
    @State private var isConfirmingDeletion = false
    @State private var draggedRecipeID: UUID?
    @State private var dropPlacement: SidebarRecipeReorder.DropPlacement?
    @State private var renamingRecipeID: UUID?
    //* the row a plain click landed on last, which a double-click has to hit twice
    @State private var lastClickedRecipeID: UUID?
    @State private var commandKeyHold = CommandKeyHold()
    @State private var latest = LatestOpenRecipe()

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

        latest.searchTexts.keep(recipes)
        let needles = terms.map(RecipeSearchTexts.bytes)
        return recipes.filter { recipe in
            let markdown = recipeMarkdown(recipe)
            let text = latest.searchTexts.text(for: recipe, markdown: markdown) { searchableText(for: recipe, markdown: markdown) }
            return needles.allSatisfy { RecipeSearchTexts.contains($0, in: text) }
        }
    }

    var body: some View {
        let filteredRecipes = filteredRecipes
        let isSearchActive = isSearchActive

        return VStack(spacing: 0) {
            sidebarTopBar

            if filteredRecipes.isEmpty {
                emptyState
            } else {
                let order = filteredRecipes.map(\.id)
                let numberedIDs = order.prefix(Self.shortcutNumbers.count)
                let _ = latest.openID = selectedRecipeID

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredRecipes) { recipe in
                                let number: Int? = numberedIDs.firstIndex(of: recipe.id).map { $0 + 1 }
                                let key: SidebarRowKey = rowKey(for: recipe, shortcutNumber: number, order: order)
                                SidebarRow(key: key) { recipeRow(recipe, key) }
                                    .equatable()
                                    .id(recipe.id)
                            }

                            if !isSearchActive, let lastRecipe = recipes.last, recipes.count > 1 {
                                Color.clear
                                    .frame(height: 36)
                                    .contentShape(Rectangle())
                                    .onDrop(of: Self.dragTypes, delegate: dropDelegate(targetRecipeID: lastRecipe.id) { nil })
                            }
                        }
                        // a search changes the rows at once, so they keep up with typing
                        .motion(value: recipes.map(\.id))
                        .padding(.horizontal, 10)
                        .padding(.top, 2.5)
                        .padding(.bottom, 12)
                    }
                    .modifier(PointerPress { isDown in pressedRecipeID = isDown ? recipeHover.recipeID : nil })
                    .onChange(of: selectedRecipeID) { _, recipeID in
                        pacer?.cancel("list")
                        // a clicked row stays under the pointer, so a second click lands on it too
                        guard let recipeID, recipeID != lastClickedRecipeID else {
                            return
                        }
                        lastClickedRecipeID = nil

                        // a list still moving to the recipe before would start over with each one that goes by
                        let isRushed = Date.now.timeIntervalSince(latest.openedAt) < 0.12
                        latest.openedAt = .now
                        let scroll = {
                            withAnimation(reduceMotion || isRushed ? nil : .easeOut(duration: 0.18)) {
                                scrollProxy.scrollTo(recipeID, anchor: .center)
                            }
                        }
                        if let pacer { pacer.next("list", scroll) } else { scroll() }
                    }
                }
            }

            sidebarFooter
        }
        .motion(value: filteredRecipes.isEmpty)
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
        .background {
            HorizontalArrowKeyMonitor(
                isEnabled: allowsKeyboardNavigation,
                onCommand: handleRecipeCommand,
                onDelete: handleDeleteKey,
                onUpArrow: { navigateSelection(by: -1) },
                onDownArrow: { navigateSelection(by: 1) }
            )
        }
        .background { CommandKeyMonitor(hold: commandKeyHold, isEnabled: allowsKeyboardNavigation) }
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
            let subject = recipes.count == 1 ? "\"\(listTitle(recipes[0]))\"" : "\(recipes.count) recipes"
            Text("Deleting \(subject) is permanent.")
        }
    }

    private var sidebarTopBar: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                Heading("Cabinet", size: 15)

                if !recipes.isEmpty {
                    Text("\(recipes.count)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.appSecondaryText)
                }

                Spacer(minLength: 4)

                SidebarIconButton(
                    iconName: "solar-add-circle",
                    iconTint: recipes.isEmpty ? .appSecondaryText : .primary,
                    helpText: "New Recipe (⌘N)",
                    accessibilityLabel: "New Recipe",
                    action: onAddMore
                )
                .dimmed(recipes.isEmpty, to: 0.35)
                .disabled(recipes.isEmpty)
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
                .foregroundStyle(isSearchFocused ? Color.appText : Color.appSecondaryText)

            TextField(
                "Search recipes, ingredients…",
                text: $searchQuery,
                prompt: Text("Search recipes, ingredients…").foregroundStyle(Color.appSecondaryText)
            )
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
                        .modifier(HoverInk())
                }
                .buttonStyle(.press)
                .clickablePointer()
                .accessibilityLabel("Clear search")
            }
        }
        .motion(Motion.color, value: searchQuery.isEmpty)
        .motion(Motion.color, value: isSearchFocused)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .contentShape(shape)
        .simultaneousGesture(TapGesture().onEnded { isSearchFocused = true })
        .keepsTextFocus()
        .background(Color.appBackground.opacity(isSearchFocused ? 0.85 : 0.62), in: shape)
        .overlay {
            shape.strokeBorder(
                isSearchFocused ? accentColor : Color.clear,
                lineWidth: 1
            )
            .motion(Motion.color, value: isSearchFocused)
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

            if !searchQuery.isEmpty {
                Text("Try a different recipe name, framework, or ingredient.")
                    .font(.caption)
                    .foregroundStyle(Color.appSecondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    //! everything a row shows has to be in here, since a row with the same key isn't drawn again
    private func rowKey(for recipe: SavedRecipe, shortcutNumber: Int?, order: [UUID]) -> SidebarRowKey {
        let isSelected = selection.contains(recipe.id)
        return SidebarRowKey(
            recipe: recipe,
            order: order,
            isFiltered: isSearchActive,
            shortcutNumber: shortcutNumber,
            date: relativeDate(for: recipe.createdAt),
            isOpen: selectedRecipeID == recipe.id,
            isSelected: isSelected,
            selectionCount: isSelected ? selection.selectedRecipeIDs.count : 0,
            isHovered: recipeHover.recipeID == recipe.id,
            isPressed: pressedRecipeID == recipe.id,
            isRenaming: renamingRecipeID == recipe.id,
            isAnyRenaming: renamingRecipeID != nil,
            isDragged: draggedRecipeID == recipe.id && dropPlacement != nil,
            dropEdge: dropPlacement?.recipeID == recipe.id ? dropPlacement?.edge : nil,
            dropColor: dropPlacement?.recipeID == recipe.id ? accentColor : nil,
            isBlank: isBlank(recipe),
            isGenerating: generatingRecipeIDs.contains(recipe.id),
            isWaiting: waitingRecipeIDs.contains(recipe.id),
            canRename: canRename(recipe),
            reduceMotion: reduceMotion
        )
    }

    //! reads what can change from the key, since reading the open recipe here would redraw every row when it changes
    private func recipeRow(_ recipe: SavedRecipe, _ key: SidebarRowKey) -> some View {
        let isOpen = key.isOpen
        let isSelected = key.isSelected
        let isInMultipleSelection = key.selectionCount > 1
        let isHovered = key.isHovered
        let isRenaming = key.isRenaming
        let isDraggedInList = key.isDragged
        let rowDropEdge = key.dropEdge
        let rowShape = UnevenRoundedRectangle.leafRow
        let secondary = isSelected ? Color.appInk : Color.appSecondaryText
        let thumbShape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        return HStack(spacing: 10) {
            RecipePageThumbnail(
                framework: recipe.framework,
                isBlank: key.isBlank && !key.isGenerating
            )
            .frame(width: 28, height: 36)
            .clipShape(thumbShape)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    // the model picks the framework, so a file that is still being read has none
                    let kind = recipe.isImporting ? recipe.source?.kind : nil
                    if kind != nil {
                        SolarIcon("solar-document-text", size: 11)
                    } else {
                        SolarIcon(recipe.framework.icon, size: 11)
                    }

                    Text(kind?.title ?? recipe.framework.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    RecipeRowCorner(
                        isSelected: isSelected,
                        shortcutNumber: key.shortcutNumber,
                        commandKeyHold: commandKeyHold,
                        isGenerating: key.isGenerating && !key.isWaiting,
                        isWaiting: key.isWaiting,
                        reviewCount: recipe.review?.changes.count ?? 0,
                        date: key.date
                    )
                }

                Group {
                    if isRenaming {
                        RecipeTitleField(title: listTitle(recipe)) { title in
                            finishRenaming(recipe, to: title)
                        }
                    } else {
                        Text(listTitle(recipe))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .onTapGesture { handleTap(on: recipe, isOnTitle: true) }
                    }
                }
                .font(.subheadline.weight(isSelected || isOpen ? .semibold : .medium))
            }
        }
        .foregroundStyle(isSelected ? Color.appInk : Color.appText)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowFill(for: recipe, isSelected: isSelected, isHighlighted: isHovered || isOpen), in: rowShape)
        .opacity(isDraggedInList ? 0.45 : 1)
        .modifier(PressScale(isPressed: key.isPressed, isResponsive: !isRenaming))
        .padding(.vertical, 1.5)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            latest.rowHeights[recipe.id] = height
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
            latest.rowHeights.removeValue(forKey: recipe.id)
        }
        .pointerStyle(.link)
        .onTapGesture { handleTap(on: recipe, isOnTitle: false) }
        .accessibilityElement(children: isRenaming ? .contain : .combine)
        .accessibilityLabel("\(listTitle(recipe)), \(recipe.framework.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .onDrag {
            clearHover(for: recipe)
            pressedRecipeID = nil
            draggedRecipeID = canDragToReorder ? recipe.id : nil
            dropPlacement = nil
            return dragProvider(for: recipe)
        }
        .onDragSessionUpdated { session in
            if case .ended = session.phase {
                draggedRecipeID = nil
                dropPlacement = nil
            }
        }
        .onDrop(
            of: Self.dragTypes,
            delegate: dropDelegate(targetRecipeID: recipe.id) { [latest] in latest.rowHeights[recipe.id] ?? 53 }
        )
        .contextMenu {
            Button("Copy Recipe", systemImage: "doc.on.doc") { _ = copyRecipe(recipe) }
                .disabled(key.isBlank || isInMultipleSelection)
            pasteButton
            Divider()
            Button("Rename", systemImage: "pencil") { startRenaming(recipe) }
                .disabled(!key.canRename)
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
                    isInMultipleSelection ? "Delete \(key.selectionCount) Recipes…" : "Delete…",
                    systemImage: "trash"
                )
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .animation(reduceMotion ? nil : Motion.color, value: isHovered || isOpen)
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
            .buttonStyle(GhostButtonStyle())
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")

            SidebarIconButton(
                iconName: "solar-cpu",
                iconTint: .appText,
                helpText: "Model: \(activeModelDisplayName)",
                accessibilityLabel: "Model Setup",
                statusDotColor: isModelReady ? .appGood : .appWarning,
                action: onOpenModelSetup
            )

            DonationButton()

            SidebarIconButton(
                iconName: "brand-myfitnesspal",
                iconSize: 20,
                iconTint: .appText,
                helpText: "Send to MyFitnessPal",
                accessibilityLabel: "Send to MyFitnessPal",
                action: { onSendToMyFitnessPal?() }
            )
            .disabled(onSendToMyFitnessPal == nil)
            .dimmed(onSendToMyFitnessPal == nil, to: 0.35)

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
            return .appSelectedRow
        }
        if isHighlighted {
            return .appFaint
        }
        return .clear
    }

    private func searchableText(for recipe: SavedRecipe, markdown: String?) -> String {
        var parts: [String] = [
            recipe.title,
            listTitle(recipe),
            recipe.framework.title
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
        if let markdown, !markdown.isEmpty {
            parts.append(markdown)
        }

        return parts.joined(separator: " ").lowercased()
    }

    //! SwiftUI drops undeclared types from onDrop, so keep these to types macOS declares
    fileprivate static let dragTypes: [UTType] = [.fileURL, .plainText]

    private var canDragToReorder: Bool {
        !isSearchActive && renamingRecipeID == nil
    }

    private func dragProvider(for recipe: SavedRecipe) -> NSItemProvider {
        if let file = fileURL(recipe).flatMap({ NSItemProvider(contentsOf: $0) }) {
            return file
        }
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .utf8PlainText, visibility: .ownProcess) { completion in
            completion(Data(), nil)
            return nil
        }
        return provider
    }

    private func dropDelegate(targetRecipeID: UUID, rowHeight: @escaping () -> CGFloat?) -> SidebarRecipeDropDelegate {
        SidebarRecipeDropDelegate(
            targetRecipeID: targetRecipeID,
            rowHeight: rowHeight,
            recipeIDs: recipes.map(\.id),
            isLocked: !canDragToReorder,
            draggedRecipeID: $draggedRecipeID,
            dropPlacement: $dropPlacement,
            onMove: move
        )
    }

    @Observable
    fileprivate final class RecipeClipboard {
        var contents: (recipe: SavedRecipe, markdown: String, change: Int)?
    }

    private static let clipboard = RecipeClipboard()

    private var pasteButton: some View {
        Button("Paste Recipe", systemImage: "doc.on.clipboard") { _ = pasteRecipe() }
            // the clipboard is only asked once a recipe was copied, since each menu here asks on every redraw
            .disabled(Self.clipboard.contents.map { $0.change != NSPasteboard.general.changeCount } ?? true)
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
        selection.click(recipe.id, click, openID: latest.openID, visibleIDs: filteredRecipes.map(\.id))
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

    //* every row asks on each redraw, and the text only changes with the minute
    private static var relativeDates: (minute: Int, texts: [Date: String]) = (0, [:])

    private func relativeDate(for date: Date) -> String {
        let minute = Int(Date.now.timeIntervalSinceReferenceDate / 60)
        // the first minute counts in seconds
        guard Date.now.timeIntervalSince(date) >= 60 else {
            return Self.relativeDateFormatter.localizedString(for: date, relativeTo: Date())
        }
        if Self.relativeDates.minute != minute { Self.relativeDates = (minute, [:]) }
        if let known = Self.relativeDates.texts[date] { return known }
        let text = Self.relativeDateFormatter.localizedString(for: date, relativeTo: Date())
        Self.relativeDates.texts[date] = text
        return text
    }
}

//* the open recipe for a row's click, since a row that wasn't drawn again still has the one from before
private final class LatestOpenRecipe {
    let searchTexts = RecipeSearchTexts()
    var openID: UUID?
    var openedAt = Date.distantPast
    //* only a drop asks for these, so a row scrolling in doesn't redraw the list
    var rowHeights: [UUID: CGFloat] = [:]
}

//* what the search looks through in each recipe, made again only for a recipe that changed
private final class RecipeSearchTexts {
    private var known: [UUID: (recipe: SavedRecipe, markdown: String?, text: [UInt8])] = [:]

    func text(for recipe: SavedRecipe, markdown: String?, make: () -> String) -> [UInt8] {
        if let entry = known[recipe.id], entry.markdown == markdown, entry.recipe == recipe { return entry.text }
        let text = Self.bytes(make())
        known[recipe.id] = (recipe, markdown, text)
        return text
    }

    func keep(_ recipes: [SavedRecipe]) {
        guard known.count > recipes.count else { return }
        let ids = Set(recipes.map(\.id))
        known = known.filter { ids.contains($0.key) }
    }

    //! comparing letter by letter took longer than a frame, and in this form the same letters are always the same bytes
    static func bytes(_ text: String) -> [UInt8] { Array(text.precomposedStringWithCanonicalMapping.utf8) }

    static func contains(_ needle: [UInt8], in text: [UInt8]) -> Bool {
        memmem(text, text.count, needle, needle.count) != nil
    }
}

private struct SidebarRowKey: Equatable {
    let recipe: SavedRecipe
    let order: [UUID]
    let isFiltered: Bool
    let shortcutNumber: Int?
    let date: String
    let isOpen: Bool
    let isSelected: Bool
    let selectionCount: Int
    let isHovered: Bool
    let isPressed: Bool
    let isRenaming: Bool
    let isAnyRenaming: Bool
    let isDragged: Bool
    let dropEdge: SidebarRecipeReorder.Edge?
    let dropColor: Color?
    let isBlank: Bool
    let isGenerating: Bool
    let isWaiting: Bool
    let canRename: Bool
    let reduceMotion: Bool
}

//* one row, which is only drawn again when something it shows has changed
private struct SidebarRow<Content: View>: View, Equatable {
    let key: SidebarRowKey
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
}

//* a row's age or progress, or its shortcut while ⌘ is held
private struct RecipeRowCorner: View {
    let isSelected: Bool
    let shortcutNumber: Int?
    let commandKeyHold: CommandKeyHold
    let isGenerating: Bool
    let isWaiting: Bool
    let reviewCount: Int
    let date: String

    private var state: (text: String, ink: Color, weight: Font.Weight) {
        if let shortcutNumber, commandKeyHold.isHeld { return ("⌘\(shortcutNumber)", .appSecondaryText, .medium) }
        if isGenerating { return ("Working...", .appWorking, .medium) }
        if isWaiting { return ("Waiting", .appSecondaryText, .medium) }
        if reviewCount > 0 { return ("\(reviewCount) to review", .appWarning, .medium) }
        return (date, .appSecondaryText, .regular)
    }

    var body: some View {
        let state = state

        Text(state.text)
            .font(.caption2.weight(state.weight).monospacedDigit())
            .foregroundStyle(isSelected ? .appInk : state.ink)
            .contentTransition(.opacity)
            .motion(Motion.color, value: state.text)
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
    let rowHeight: () -> CGFloat? // nil below the last row
    let recipeIDs: [UUID]
    let isLocked: Bool
    @Binding var draggedRecipeID: UUID?
    @Binding var dropPlacement: SidebarRecipeReorder.DropPlacement?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        !isLocked && draggedRecipeID != nil && info.hasItemsConforming(to: FileSystemSection.dragTypes)
    }

    func dropEntered(info: DropInfo) {
        updatePlacement(for: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updatePlacement(for: info)
        return DropProposal(operation: isLocked ? .cancel : .move)
    }

    func dropExited(info: DropInfo) {
        if dropPlacement?.recipeID == targetRecipeID {
            dropPlacement = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggedRecipeID = nil
            dropPlacement = nil
        }
        guard let draggedRecipeID, let destinationID = SidebarRecipeReorder.targetRecipeID(
            moving: draggedRecipeID,
            toHovered: targetRecipeID,
            edge: edge(for: info),
            in: recipeIDs,
            isFiltering: isLocked
        ) else {
            return false
        }
        onMove(draggedRecipeID, destinationID)
        return true
    }

    private func edge(for info: DropInfo) -> SidebarRecipeReorder.Edge {
        rowHeight().map { SidebarRecipeReorder.edge(forLocationY: info.location.y, rowHeight: $0) } ?? .after
    }

    private func updatePlacement(for info: DropInfo) {
        dropPlacement = draggedRecipeID.flatMap {
            SidebarRecipeReorder.dropPlacement(
                moving: $0,
                toHovered: targetRecipeID,
                edge: edge(for: info),
                in: recipeIDs,
                isFiltering: isLocked
            )
        }
    }
}

struct SidebarIconButton: View {
    let iconName: String
    var iconSize: CGFloat = 17
    var iconTint: Color = .appSecondaryText
    var isActive: Bool = false
    var activeTint: Color = .appOn
    let helpText: String
    let accessibilityLabel: String
    var statusDotColor: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                SolarIcon(iconName, size: iconSize)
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
            SolarIcon(framework.icon, size: 14)
                .foregroundStyle(framework.deepColor)
                .padding(.bottom, 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Ellipse()
                        .fill(framework.accentColor)
                        .frame(width: 41, height: 24)
                        .offset(y: 13)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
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

//* watches the mouse button without taking the click, since a gesture on a row would hold up its drag
private struct PointerPress: ViewModifier {
    let onChange: (Bool) -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
                    onChange(event.type == .leftMouseDown)
                    return event
                }
            }
            .onDisappear {
                monitor.map(NSEvent.removeMonitor)
                monitor = nil
            }
    }
}

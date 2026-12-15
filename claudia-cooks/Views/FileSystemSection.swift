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
    let generatingRecipeID: UUID?
    let accentColor: Color
    let activeModelDisplayName: String
    let isModelReady: Bool
    let recipeMarkdown: (SavedRecipe) -> String?
    let isBlank: (SavedRecipe) -> Bool
    let fileURL: (SavedRecipe) -> URL?
    let libraryFolderURL: URL
    let onSelectRecipe: (SavedRecipe) -> Void
    let onMoveRecipe: (UUID, UUID) -> Void
    let onPasteRecipe: (SavedRecipe, String) -> Void
    let canPasteRecipe: Bool
    let onDeleteRecipe: (SavedRecipe) -> Void
    let onAddMore: () -> Void
    let onOpenModelSetup: () -> Void
    var allowsKeyboardNavigation = true
    var recipeHover = RecipeHover()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @FocusState private var isSearchFocused: Bool
    @State private var searchQuery = ""
    @State private var recipePendingDeletion: SavedRecipe?
    @State private var dropTarget: UUID?

    private var filteredRecipes: [SavedRecipe] {
        let terms = searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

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
                        LazyVStack(spacing: 3) {
                            ForEach(filteredRecipes) { recipe in
                                recipeRow(recipe)
                                    .id(recipe.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 12)
                    }
                    .onChange(of: selectedRecipeID) { _, recipeID in
                        guard let recipeID else {
                            return
                        }

                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            scrollProxy.scrollTo(recipeID, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarFooter
        }
        .background {
            HorizontalArrowKeyMonitor(
                isEnabled: allowsKeyboardNavigation,
                onCommand: handleRecipeCommand,
                onUpArrow: { navigateSelection(by: -1) },
                onDownArrow: { navigateSelection(by: 1) }
            )
        }
        .contextMenu { pasteButton }
        .alert(
            "Delete Recipe?",
            isPresented: deleteConfirmationIsPresented,
            presenting: recipePendingDeletion
        ) { recipe in
            Button("Delete", role: .destructive) {
                onDeleteRecipe(recipe)
                recipePendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                recipePendingDeletion = nil
            }
        } message: { recipe in
            Text("Are you sure you want to delete \"\(recipe.title)\"? This cannot be undone.")
        }
    }

    private var deleteConfirmationIsPresented: Binding<Bool> {
        Binding(
            get: { recipePendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    recipePendingDeletion = nil
                }
            }
        )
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
                .foregroundStyle(isSearchFocused ? Color.primary : Color.secondary)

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
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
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
                .foregroundStyle(.secondary)

            Text(searchQuery.isEmpty ? "No recipes yet" : "No matching recipes")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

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
        let isSelected = selectedRecipeID == recipe.id
        let isHovered = recipeHover.recipeID == recipe.id
        let rowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let thumbShape = RoundedRectangle(cornerRadius: 4, style: .continuous)

        return HStack(spacing: 10) {
            MarkdownThumbnailView(
                markdown: recipeMarkdown(recipe),
                framework: recipe.framework,
                isBlank: isBlank(recipe)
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
                        .foregroundStyle(.primary, .secondary)

                    Text(recipe.framework.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if generatingRecipeID == recipe.id {
                        Text("Working...")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.blue)
                    } else {
                        Text(relativeDate(for: recipe.createdAt))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(recipe.title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowFill(for: recipe, isSelected: isSelected, isHovered: isHovered), in: rowShape)
        .overlay {
            rowShape.strokeBorder(
                isSelected ? recipe.framework.accentColor.opacity(0.85) : Color.clear,
                lineWidth: 1.25
            )
        }
        .contentShape(rowShape)
        .onHover { hovering in
            if hovering {
                recipeHover.recipeID = recipe.id
            } else {
                clearHover(for: recipe)
            }
        }
        .onDisappear { clearHover(for: recipe) }
        .onTapGesture {
            NSApp.keyWindow?.makeFirstResponder(nil)
            onSelectRecipe(recipe)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(recipe.title), \(recipe.framework.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .onDrag {
            let provider = fileURL(recipe).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
            let data = Data(recipe.id.uuidString.utf8)
            provider.registerDataRepresentation(forTypeIdentifier: Self.dragType, visibility: .ownProcess) { completion in
                completion(data, nil)
                return nil
            }
            return provider
        }
        .overlay {
            if dropTarget == recipe.id {
                rowShape.strokeBorder(Color.primary.opacity(0.5), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [Self.dragType], isTargeted: Binding(
            get: { dropTarget == recipe.id },
            set: { targeted in
                if targeted { dropTarget = recipe.id }
                else if dropTarget == recipe.id { dropTarget = nil }
            }
        )) { providers in
            guard let provider = providers.first else { return false }
            provider.loadDataRepresentation(forTypeIdentifier: Self.dragType) { data, _ in
                guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in move(id, to: recipe.id) }
            }
            return true
        }
        .contextMenu {
            Button("Copy Recipe", systemImage: "doc.on.doc") { _ = copyRecipe(recipe) }
                .disabled(isBlank(recipe))
            pasteButton
            Divider()
            moveButton(recipe, offset: -1)
            moveButton(recipe, offset: 1)
            Divider()
            Button {
                showInFinder(recipe)
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }

            Button(role: .destructive) {
                recipePendingDeletion = recipe
            } label: {
                Label("Delete…", systemImage: "trash")
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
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
            .buttonStyle(SidebarFooterButtonStyle(activeTint: accentColor))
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
                iconTint: macroCalculationsEnabled ? .primary : .secondary,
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

    private func rowFill(for recipe: SavedRecipe, isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return recipe.framework.accentColor.opacity(0.15)
        }
        if isHovered {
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

    private static let dragType = "com.claudia-cooks.recipe-id"
    @Observable
    fileprivate final class RecipeClipboard {
        var contents: (recipe: SavedRecipe, markdown: String, change: Int)?
    }

    private static let clipboard = RecipeClipboard()

    private var pasteButton: some View {
        Button("Paste Recipe", systemImage: "doc.on.clipboard") { _ = pasteRecipe() }
            .disabled(!canPasteRecipe || Self.clipboard.contents?.change != NSPasteboard.general.changeCount)
    }

    private func handleRecipeCommand(_ key: String) -> Bool {
        if key == "v" { return pasteRecipe() }
        guard key == "c", let recipe = recipes.first(where: { $0.id == selectedRecipeID }) else { return false }
        return copyRecipe(recipe)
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
        guard canPasteRecipe, let copy = Self.clipboard.contents,
              copy.change == NSPasteboard.general.changeCount else { return false }
        searchQuery = ""
        onPasteRecipe(copy.recipe, copy.markdown)
        return true
    }

    private func moveButton(_ recipe: SavedRecipe, offset: Int) -> some View {
        let visible = filteredRecipes
        let index = visible.firstIndex { $0.id == recipe.id }.map { $0 + offset }
        let target = index.flatMap { visible.indices.contains($0) ? visible[$0] : nil }
        return Button(offset < 0 ? "Move Up" : "Move Down", systemImage: offset < 0 ? "arrow.up" : "arrow.down") {
            if let target { move(recipe.id, to: target.id) }
        }
        .disabled(target == nil)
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

private struct SidebarIconButton: View {
    let iconName: String
    var iconTint: Color = .secondary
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
        .buttonStyle(SidebarFooterButtonStyle(isActive: isActive, activeTint: activeTint))
        .help(helpText)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

private struct SidebarFooterButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var activeTint: Color = .accentColor
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return configuration.label
            .background(restingFill(isPressed: configuration.isPressed), in: shape)
            .ghostGlassHover(isHovered, tint: hoverTint(isPressed: configuration.isPressed), in: shape)
            .contentShape(shape)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private func restingFill(isPressed: Bool) -> Color {
        if isHovered {
            return .clear
        }
        if isPressed {
            return Color.primary.opacity(0.14)
        }
        return isActive ? activeTint.opacity(0.14) : .clear
    }

    private func hoverTint(isPressed: Bool) -> Color {
        if isPressed {
            return Color.primary.opacity(0.18)
        }
        return isActive ? activeTint.opacity(0.24) : Color.primary.opacity(0.1)
    }
}

private struct MarkdownThumbnailView: View {
    let markdown: String?
    let framework: RecipeFramework
    var isBlank: Bool = false

    var body: some View {
        Group {
            if isBlank {
                BlankPageView(framework: framework, style: .thumbnail)
            } else if let markdown {
                MarkdownRecipePreview(
                    markdown: markdown,
                    framework: framework,
                    isInteractive: false
                )
                .allowsHitTesting(false)
            } else {
                Image(systemName: "doc.richtext")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white)
            }
        }
    }
}

#Preview {
    FileSystemSection(
        recipes: [],
        selectedRecipeID: nil,
        generatingRecipeID: nil,
        accentColor: RecipeFramework.bowls.accentColor,
        activeModelDisplayName: "Gemma 4 26B",
        isModelReady: true,
        recipeMarkdown: { _ in nil },
        isBlank: { _ in true },
        fileURL: { _ in nil },
        libraryFolderURL: FileManager.default.temporaryDirectory,
        onSelectRecipe: { _ in },
        onMoveRecipe: { _, _ in },
        onPasteRecipe: { _, _ in },
        canPasteRecipe: true,
        onDeleteRecipe: { _ in },
        onAddMore: {},
        onOpenModelSetup: {}
    )
    .frame(width: 248, height: 600)
}

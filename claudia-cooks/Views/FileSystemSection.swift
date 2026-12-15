//
//  FileSystemSection.swift
//  claudia-cooks
//
//

import AppKit
import SwiftUI

struct FileSystemSection: View {
    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    let recipes: [SavedRecipe]
    let selectedRecipeID: UUID?
    let accentColor: Color
    let activeModelDisplayName: String
    let isModelReady: Bool
    let recipeMarkdown: (SavedRecipe) -> String?
    let isBlank: (SavedRecipe) -> Bool
    let fileURL: (SavedRecipe) -> URL?
    let libraryFolderURL: URL
    let onSelectRecipe: (SavedRecipe) -> Void
    let onDeleteRecipe: (SavedRecipe) -> Void
    let onAddMore: () -> Void
    let onOpenModelSetup: () -> Void
    var allowsKeyboardNavigation = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @FocusState private var isSearchFocused: Bool
    @State private var searchQuery = ""
    @State private var recipePendingDeletion: SavedRecipe?
    @State private var hoveredRecipeID: UUID?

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
                isEnabled: allowsKeyboardNavigation && !filteredRecipes.isEmpty,
                onUpArrow: { navigateSelection(by: -1) },
                onDownArrow: { navigateSelection(by: 1) }
            )
        }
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
                    iconTint: accentColor,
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
                .foregroundStyle(isSearchFocused ? accentColor : accentColor.opacity(0.72))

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
                .foregroundStyle(accentColor.opacity(0.65))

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
        let isHovered = hoveredRecipeID == recipe.id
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
                        .foregroundStyle(recipe.framework.accentColor)

                    Text(recipe.framework.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(relativeDate(for: recipe.createdAt))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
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
                hoveredRecipeID = recipe.id
            } else if hoveredRecipeID == recipe.id {
                hoveredRecipeID = nil
            }
        }
        .onTapGesture {
            onSelectRecipe(recipe)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(recipe.title), \(recipe.framework.title)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .recipeFileDragSource(fileURL: fileURL(recipe), isEnabled: !isBlank(recipe))
        .contextMenu {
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

    private var sidebarFooter: some View {
        HStack(spacing: 4) {
            SettingsLink {
                SolarIcon("solar-settings", size: 17)
                    .foregroundStyle(accentColor)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(SidebarFooterButtonStyle(activeTint: accentColor))
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")

            SidebarIconButton(
                iconName: "solar-cpu",
                iconTint: accentColor,
                helpText: "Model: \(activeModelDisplayName)",
                accessibilityLabel: "Model Setup",
                statusDotColor: isModelReady ? .green : .orange,
                action: onOpenModelSetup
            )

            SidebarIconButton(
                iconName: "solar-fire",
                iconTint: macroCalculationsEnabled ? accentColor : accentColor.opacity(0.38),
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
            .background(backgroundFill(isPressed: configuration.isPressed), in: shape)
            .contentShape(shape)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private func backgroundFill(isPressed: Bool) -> Color {
        if isPressed {
            return Color.primary.opacity(0.14)
        }
        if isActive {
            return activeTint.opacity(isHovered ? 0.22 : 0.14)
        }
        if isHovered {
            return Color.primary.opacity(0.08)
        }
        return .clear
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

private extension View {
    @ViewBuilder
    func recipeFileDragSource(fileURL: URL?, isEnabled: Bool) -> some View {
        if isEnabled, let fileURL {
            onDrag {
                NSItemProvider(contentsOf: fileURL) ?? NSItemProvider()
            }
        } else {
            self
        }
    }
}

#Preview {
    FileSystemSection(
        recipes: [],
        selectedRecipeID: nil,
        accentColor: RecipeFramework.bowls.accentColor,
        activeModelDisplayName: "Gemma 4 26B",
        isModelReady: true,
        recipeMarkdown: { _ in nil },
        isBlank: { _ in true },
        fileURL: { _ in nil },
        libraryFolderURL: FileManager.default.temporaryDirectory,
        onSelectRecipe: { _ in },
        onDeleteRecipe: { _ in },
        onAddMore: {},
        onOpenModelSetup: {}
    )
    .frame(width: 248, height: 600)
}

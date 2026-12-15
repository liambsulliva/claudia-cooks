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
    let recipeMarkdown: (SavedRecipe) -> String?
    let isBlank: (SavedRecipe) -> Bool
    let fileURL: (SavedRecipe) -> URL?
    let libraryFolderURL: URL
    let onSelectRecipe: (SavedRecipe) -> Void
    let onDeleteRecipe: (SavedRecipe) -> Void
    let onAddMore: () -> Void
    var allowsKeyboardNavigation = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recipePendingDeletion: SavedRecipe?
    @State private var hoveredRecipeID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if recipes.isEmpty {
                emptyState
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(recipes) { recipe in
                                recipeCard(recipe)
                                    .id(recipe.id)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 2)
                    }
                    .contentMargins(.horizontal, 0, for: .scrollContent)
                    .onChange(of: selectedRecipeID) { _, recipeID in
                        guard let recipeID else {
                            return
                        }

                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            scrollProxy.scrollTo(recipeID, anchor: .center)
                        }
                    }
                }
            }
        }
        .background {
            HorizontalArrowKeyMonitor(
                isEnabled: allowsKeyboardNavigation && !recipes.isEmpty,
                onLeftArrow: { navigateSelection(by: -1) },
                onRightArrow: { navigateSelection(by: 1) }
            )
        }
        .padding(.vertical, 12)
        .background {
            SidebarVibrancyBackground()
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 0.5)
                .allowsHitTesting(false)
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

    private var header: some View {
        HStack(spacing: 10) {
            Label("Cabinet", systemImage: "folder.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                onAddMore()
            } label: {
                Label("New Recipe", systemImage: "plus")
                    .font(.callout.weight(.medium))
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .help("Start a new recipe framework")
        }
        .padding(.horizontal, 20)
    }

    private var emptyState: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        return HStack(spacing: 12) {
            Image(systemName: "doc.richtext")
                .font(.title3)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("Recipes you generate will appear here.")
                    .font(.subheadline.weight(.semibold))

                Text("Use New Recipe to start another framework when you are ready.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: shape)
        .overlay {
            shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        }
        .padding(.horizontal, 20)
    }

    private func recipeCard(_ recipe: SavedRecipe) -> some View {
        let isSelected = selectedRecipeID == recipe.id
        let isHovered = hoveredRecipeID == recipe.id
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let thumbShape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        return HStack(spacing: 10) {
            MarkdownThumbnailView(
                markdown: recipeMarkdown(recipe),
                framework: recipe.framework,
                isBlank: isBlank(recipe)
            )
            .frame(width: 54, height: 72)
            .clipShape(thumbShape)
            .overlay {
                thumbShape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: recipe.framework.icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(recipe.framework.accentColor)

                    Text(recipe.framework.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(recipe.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                Text(relativeDate(for: recipe.createdAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(width: 226, height: 92, alignment: .leading)
        .background(cardFill(for: recipe, isSelected: isSelected, isHovered: isHovered), in: cardShape)
        .overlay {
            cardShape
                .strokeBorder(
                    isSelected ? recipe.framework.accentColor : Color.primary.opacity(isHovered ? 0.18 : 0.10),
                    lineWidth: isSelected ? 1.5 : 0.5
                )
        }
        .contentShape(cardShape)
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
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isSelected)
    }

    private func cardFill(for recipe: SavedRecipe, isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return recipe.framework.accentColor.opacity(0.16)
        }
        if isHovered {
            return Color.primary.opacity(0.08)
        }
        return Color.primary.opacity(0.045)
    }

    private func navigateSelection(by offset: Int) {
        guard !recipes.isEmpty else {
            return
        }

        let currentIndex = recipes.firstIndex { $0.id == selectedRecipeID }
        let baseIndex = currentIndex ?? 0
        let newIndex = min(max(0, baseIndex + offset), recipes.count - 1)

        if currentIndex == newIndex, currentIndex != nil {
            return
        }

        onSelectRecipe(recipes[newIndex])
    }

    private func showInFinder(_ recipe: SavedRecipe) {
        let url = fileURL(recipe) ?? libraryFolderURL
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func relativeDate(for date: Date) -> String {
        Self.relativeDateFormatter.localizedString(for: date, relativeTo: Date())
    }
}

//* matches native macOS sidebar vibrancy with behind-window frosted glass
private struct SidebarVibrancyBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .sidebar
        nsView.blendingMode = .behindWindow
        nsView.state = .followsWindowActiveState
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
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background.opacity(0.65))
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
        recipeMarkdown: { _ in nil },
        isBlank: { _ in true },
        fileURL: { _ in nil },
        libraryFolderURL: FileManager.default.temporaryDirectory,
        onSelectRecipe: { _ in },
        onDeleteRecipe: { _ in },
        onAddMore: {}
    )
    .frame(width: 900)
}

//
//  RecipeListView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct RecipeListView: View {
    let session: RecipeSessionController
    @Binding var path: [AppScreen]

    var body: some View {
        RecipeRows(
            session: session,
            onSettings: { path.append(.settings) },
            onOpen: { path.append(.recipe) },
            onStart: { path.append(.newRecipe) }
        )
        .toolbar(.hidden, for: .navigationBar)
    }
}

//* the search field, the recipes and the button for a new one
struct RecipeRows: View {
    let session: RecipeSessionController
    //* the iPad's column, where the open recipe stays marked
    var isSidebar = false
    //* nil where the button for settings is already above the list
    var onSettings: (() -> Void)?
    let onOpen: () -> Void
    let onStart: () -> Void

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var search = ""
    @State private var renamed: SavedRecipe?
    @State private var newTitle = ""
    @State private var deleted: SavedRecipe?
    @State private var editMode = EditMode.inactive
    @State private var picked: Set<UUID> = []
    @State private var deletesPicked = false
    @State private var bandHeight: CGFloat = 0

    private var isDownloading: Bool { ModelInstallCoordinator.shared.isDownloading }
    private var margin: CGFloat { isSidebar ? 12 : 16 }

    private var isPicking: Bool { editMode.isEditing }
    private var pickedRecipes: [SavedRecipe] { libraryStore.recipes.filter { picked.contains($0.id) } }

    private var recipes: [SavedRecipe] {
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return libraryStore.recipes }
        return libraryStore.recipes.filter {
            session.listTitle(for: $0).localizedStandardContains(words) || $0.framework.title.localizedStandardContains(words)
        }
    }

    var body: some View {
        list
            // a search changes the rows at once, so they keep up with typing
            .motion(.default, value: libraryStore.recipes.map(\.id))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isPicking {
                    addButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 4)
                        .background {
                            let color = isSidebar ? Color.appBand : .appBackground
                            LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .center)
                                .ignoresSafeArea(edges: .bottom)
                                .allowsHitTesting(false)
                        }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isPicking {
                    pickedBar
                } else if isDownloading {
                    DownloadBar(onOpen: session.mlxSetup.presentModelSetup)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background((isSidebar ? Color.clear : .appBackground).ignoresSafeArea())
                }
            }
            .motion(value: isDownloading)
            .recipeRename(of: $renamed, title: $newTitle, session: session)
            .recipeDeletion(of: $deleted, session: session)
            .alert(
                pickedRecipes.count == 1 ? "Delete Recipe?" : "Delete \(pickedRecipes.count) Recipes?",
                isPresented: $deletesPicked, presenting: pickedRecipes
            ) { recipes in
                Button("Delete", role: .destructive) {
                    session.delete(recipes)
                    stopPicking()
                }
                Button("Cancel", role: .cancel) {}
            } message: { recipes in
                let subject = recipes.count == 1 ? "\"\(session.listTitle(for: recipes[0]))\"" : "\(recipes.count) recipes"
                Text("Deleting \(subject) is permanent.")
            }
            .onChange(of: isPicking) { if !isPicking { picked = [] } }
            // a recipe that a search hides isn't deleted by surprise
            .onChange(of: recipes.map(\.id)) { _, shown in picked.formIntersection(shown) }
    }

    private var list: some View {
        List(selection: $picked) {
            VStack(alignment: .leading, spacing: 6) {
                if let onSettings {
                    Button(action: onSettings) { SettingsLabel() }
                        .buttonStyle(.press)
                        .accessibilityLabel("Settings")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Heading("Recipes", size: isSidebar ? 28 : 36, weight: 720)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, isSidebar ? 8 : 0)
                SearchField(text: $search, fill: .appBandControl)
                    .padding(.top, 8)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bandHeight = $0 + 8 + 16 }
            .plainRow(EdgeInsets(top: isSidebar ? 4 : 8, leading: margin, bottom: isSidebar ? 10 : 26, trailing: margin))

            ForEach(recipes) { recipe in
                row(recipe)
                    .moveDisabled(!search.isEmpty || isPicking)
                    .plainRow(EdgeInsets(top: 1, leading: margin, bottom: 1, trailing: margin))
            }
            .onMove { move(from: $0, to: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            libraryStore.syncFromDisk()
            // the rows are already up to date, this keeps the spinner from flickering
            try? await Task.sleep(for: .milliseconds(400))
        }
        .environment(\.defaultMinListRowHeight, 1)
        // two fingers dragged over the rows turn this on and pick them
        .environment(\.editMode, $editMode)
        // the tick in a picked row's circle is always white
        .tint(.appControl)
        .modifier(ListBand(height: isSidebar ? nil : bandHeight))
    }

    @ViewBuilder
    private func row(_ recipe: SavedRecipe) -> some View {
        if isPicking {
            // the list takes the tap, which a button would keep for itself
            label(recipe)
        } else {
            let isOpen = isSidebar && recipe.id == session.activeRecipeID

            Button { open(recipe) } label: { label(recipe, isOpen: isOpen) }
                .buttonStyle(.press)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
                .contextMenu {
                    Button("Select", systemImage: "checkmark.circle") {
                        picked = [recipe.id]
                        withAnimation(reduceMotion ? nil : .default) { editMode = .active }
                    }
                    Button("Rename", systemImage: "pencil") {
                        newTitle = session.listTitle(for: recipe)
                        renamed = recipe
                    }
                    .disabled(session.isBusy(recipe.id))
                    Button("Delete", systemImage: "trash", role: .destructive) { deleted = recipe }
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash") { deleted = recipe }
                        .tint(.red)
                }
        }
    }

    private func label(_ recipe: SavedRecipe, isOpen: Bool = false) -> some View {
        HStack(spacing: isSidebar ? 11 : 14) {
            RecipeThumbnail(framework: recipe.framework)
            VStack(alignment: .leading, spacing: 1) {
                // the model picks the framework, so a file that is still being read has none
                Text((recipe.isImporting ? recipe.source?.kind.title : nil) ?? recipe.framework.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isOpen ? Color.appInk : .appSecondaryText)
                Text(session.listTitle(for: recipe))
                    .font((isSidebar ? Font.subheadline : .body).weight(.semibold))
                    .multilineTextAlignment(.leading)
                Text(recipe.updatedAt, format: .relative(presentation: .named))
                    .font(isSidebar ? .footnote : .subheadline)
                    .foregroundStyle(isOpen ? Color.appInk : .appSecondaryText)
            }
            Spacer(minLength: 0)
            if session.generatingRecipeIDs.contains(recipe.id) {
                ProgressView()
                    .tint(isOpen ? .appInk : .appText)
                    .accessibilityLabel("Writing")
            }
        }
        .foregroundStyle(isOpen ? Color.appInk : .appText)
        .padding(.horizontal, isSidebar ? 9 : 0)
        .padding(.vertical, isSidebar ? 9 : 10)
        .background(isOpen ? Color.appSelectedRow : .clear, in: .leaf(7, 20))
        .motion(Motion.color, value: isOpen)
        .motion(value: session.generatingRecipeIDs.contains(recipe.id))
        .contentShape(.leaf(7, 20))
    }

    private var pickedBar: some View {
        let files = pickedRecipes.filter { !$0.isBlank }.compactMap(libraryStore.fileURL)

        return HStack(spacing: 8) {
            Button("Done", action: stopPicking)
                .buttonStyle(.slim())
                .accessibilityShowsLargeContentViewer()
            Spacer(minLength: 0)
            ShareLink(items: files) {
                Image(systemName: "square.and.arrow.up")
                    .accessibilityLabel("Share")
            }
            .buttonStyle(.slim())
            .disabled(files.isEmpty)
            Button(picked.isEmpty ? "Delete" : "Delete \(picked.count)") { deletesPicked = true }
                .buttonStyle(.slim(.destructive))
                .monospacedDigit()
                .disabled(picked.isEmpty)
                .accessibilityShowsLargeContentViewer()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, margin)
        .padding(.vertical, 12)
        .background((isSidebar ? Color.appBand : .appBackground).ignoresSafeArea())
        .overlay(alignment: .top) { Color.appText.opacity(0.09).frame(height: 1) }
    }

    private var addButton: some View {
        Button(action: onStart) {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.appMainButtonText)
                .frame(width: 60, height: 60)
                .background(Color.appMainButton, in: .leaf(10, 30))
                .contentShape(.leaf(10, 30))
        }
        .buttonStyle(.press)
        .accessibilityLabel("New recipe")
        .padding(.trailing, 14)
        .padding(.bottom, 4)
    }

    private func stopPicking() {
        withAnimation(reduceMotion ? nil : .default) { editMode = .inactive }
    }

    private func open(_ recipe: SavedRecipe) {
        session.open(recipe.id)
        onOpen()
    }

    private func move(from source: IndexSet, to destination: Int) {
        let recipes = libraryStore.recipes
        guard let from = source.first else { return }
        let to = destination > from ? destination - 1 : destination
        guard recipes.indices.contains(from), recipes.indices.contains(to) else { return }
        libraryStore.moveRecipe(recipes[from].id, to: recipes[to].id)
    }
}

//* the iPad's column is one green area already
private struct ListBand: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if let height { content.scrollingBand(height: height) } else { content }
    }
}

struct SettingsLabel: View {
    var body: some View {
        SolarIcon("solar-settings", size: 22)
            .topButtonShape()
    }
}

struct RecipeThumbnail: View {
    let framework: RecipeFramework

    var body: some View {
        SolarIcon(framework.icon, size: 22)
            .foregroundStyle(Color.appInk)
            .padding(.bottom, 10)
            .frame(width: 44, height: 57)
            .background {
                Ellipse()
                    .fill(framework.accentColor)
                    .frame(width: 60, height: 38)
                    .offset(y: 20)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .background(.white)
            .clipShape(.leaf(3, 8))
            .accessibilityHidden(true)
    }
}

extension View {
    func recipeRename(of recipe: Binding<SavedRecipe?>, title: Binding<String>, session: RecipeSessionController) -> some View {
        alert(
            "Rename",
            isPresented: Binding(get: { recipe.wrappedValue != nil }, set: { if !$0 { recipe.wrappedValue = nil } }),
            presenting: recipe.wrappedValue
        ) { recipe in
            let changed = SidebarRecipeRename.newTitle(from: title.wrappedValue, replacing: session.listTitle(for: recipe))
            TextField("Title", text: title)
            Button("Save") { session.rename(recipe.id, to: title.wrappedValue) }
                .disabled(changed == nil || changed == recipe.title)
            Button("Cancel", role: .cancel) {}
        }
    }

    func recipeDeletion(of recipe: Binding<SavedRecipe?>, session: RecipeSessionController, onDelete: @escaping () -> Void = {}) -> some View {
        alert(
            "Delete Recipe?",
            isPresented: Binding(get: { recipe.wrappedValue != nil }, set: { if !$0 { recipe.wrappedValue = nil } }),
            presenting: recipe.wrappedValue
        ) { recipe in
            Button("Delete", role: .destructive) {
                onDelete()
                session.delete(recipe)
            }
            Button("Cancel", role: .cancel) {}
        } message: { recipe in
            Text("Deleting \"\(session.listTitle(for: recipe))\" is permanent.")
        }
    }

    fileprivate func plainRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

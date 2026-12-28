//
//  RecipeListView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct RecipeListView: View {
    let session: RecipeSessionController
    @Binding var path: [AppScreen]

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @State private var search = ""
    @State private var renamed: SavedRecipe?
    @State private var newTitle = ""
    @State private var deleted: SavedRecipe?

    private var recipes: [SavedRecipe] {
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return libraryStore.recipes }
        return libraryStore.recipes.filter {
            $0.title.localizedStandardContains(words) || $0.framework.title.localizedStandardContains(words)
        }
    }

    var body: some View {
        list
            .alert("Rename", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { recipe in
                TextField("Title", text: $newTitle)
                Button("Save") { session.rename(recipe.id, to: newTitle) }
                Button("Cancel", role: .cancel) {}
            }
            .recipeDeletion(of: $deleted) { session.delete($0) }
    }

    private var list: some View {
        List {
            Heading("Recipes", size: 36, weight: 720)
                .accessibilityAddTraits(.isHeader)
                .plainRow(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))

            searchField
                .plainRow(EdgeInsets(top: 0, leading: 16, bottom: 10, trailing: 16))

            ForEach(recipes) { recipe in
                row(recipe)
                    .moveDisabled(!search.isEmpty)
                    .plainRow(EdgeInsets(top: 1, leading: 16, bottom: 1, trailing: 16))
            }
            .onMove { move(from: $0, to: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.bottom, 96)
        .background(Color.appBackground.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) { addButton }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            SolarIcon("solar-magnifer", size: 18)
                .accessibilityHidden(true)
            TextField("Search", text: $search, prompt: Text("Search").foregroundStyle(Color.appSecondaryText))
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 32, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .foregroundStyle(Color.appSecondaryText)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background(Color.appSidebarTint, in: .capsule)
    }

    private func row(_ recipe: SavedRecipe) -> some View {
        Button { open(recipe) } label: {
            HStack(spacing: 14) {
                RecipeThumbnail(framework: recipe.framework)
                VStack(alignment: .leading, spacing: 1) {
                    Text(recipe.title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Text(recipe.updatedAt, format: .relative(presentation: .named))
                        .font(.subheadline)
                        .foregroundStyle(Color.appSecondaryText)
                }
                Spacer(minLength: 0)
                if session.generatingRecipeIDs.contains(recipe.id) {
                    ProgressView()
                        .accessibilityLabel("Writing")
                }
            }
            .padding(10)
            .contentShape(.leaf(7, 20))
        }
        .buttonStyle(.press)
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                newTitle = recipe.title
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

    private var addButton: some View {
        Button { path.append(.newRecipe) } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.appMainButtonText)
                .frame(width: 60, height: 60)
                .background(Color.appMainButton, in: .leaf(10, 30))
                .contentShape(.leaf(10, 30))
        }
        .buttonStyle(.press)
        .padding(.trailing, 14)
        .padding(.bottom, 4)
        .accessibilityLabel("New recipe")
    }

    private func open(_ recipe: SavedRecipe) {
        session.open(recipe.id)
        path.append(.recipe)
    }

    private func move(from source: IndexSet, to destination: Int) {
        let recipes = libraryStore.recipes
        guard let from = source.first else { return }
        let to = destination > from ? destination - 1 : destination
        guard recipes.indices.contains(from), recipes.indices.contains(to) else { return }
        libraryStore.moveRecipe(recipes[from].id, to: recipes[to].id)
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
    func recipeDeletion(of recipe: Binding<SavedRecipe?>, onDelete: @escaping (SavedRecipe) -> Void) -> some View {
        alert(
            "Delete Recipe?",
            isPresented: Binding(get: { recipe.wrappedValue != nil }, set: { if !$0 { recipe.wrappedValue = nil } }),
            presenting: recipe.wrappedValue
        ) { recipe in
            Button("Delete", role: .destructive) { onDelete(recipe) }
            Button("Cancel", role: .cancel) {}
        } message: { recipe in
            Text("Are you sure you want to delete \"\(recipe.title)\"? This cannot be undone.")
        }
    }

    fileprivate func plainRow(_ insets: EdgeInsets) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

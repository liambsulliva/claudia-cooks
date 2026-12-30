//
//  FrameworkBuilderPanel.swift
//  claudia-cooks
//
//

import SwiftUI

struct FrameworkBuilderPanel: View {
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog

    let framework: RecipeFramework
    @Bindable var viewModel: RecipeBuilderViewModel
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    let singleColumn: Bool
    let bottomClearance: CGFloat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    // fades in its own place, since sliding the grid under it would move every chip
                    ZStack { statusBanner }
                        .motion(value: viewModel.errorMessage ?? viewModel.mlxSetup.modelAvailability)
                }

                IngredientBentoGrid(
                    categories: framework.applicableCategories,
                    singleColumn: singleColumn,
                    selections: viewModel.selections,
                    openVariantMenu: $openVariantMenu,
                    onToggle: { option, category in
                        viewModel.toggle(option, in: category)
                    },
                    onToggleVariant: { base, variant, category in
                        viewModel.toggleVariant(variant, for: base, in: category)
                    },
                    onAddCustomItem: { text, category in
                        viewModel.addCustomIngredient(
                            text, in: category, keeping: ingredientCatalog.keptItems(for: category)
                        )
                    },
                    onToggleKeptItem: { item, category in
                        viewModel.toggleKeptIngredient(item, in: category)
                    },
                    onRemoveCustomItem: { item, category in
                        viewModel.removeCustomIngredient(item, in: category)
                    }
                )
            }
            .padding(.horizontal, FrameworkBuildScreenLayout.builderPanelContentPadding)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .contentMargins(.bottom, bottomClearance)
        .clipped()
        .background(Color.appBackground)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            SolarIcon(framework.icon, size: 20)
                .foregroundStyle(Color.appInk)
                .frame(width: 34, height: 34)
                .background(framework.accentColor, in: .leafTile)
                .accessibilityHidden(true)

            // both lines fit between the top and bottom edges of the icon tile
            VStack(alignment: .leading, spacing: 0) {
                Heading(framework.title, size: 19)

                Text(framework.dishExamples)
                    .font(.caption)
                    .foregroundStyle(Color.appSecondaryText)
            }
            .lineLimit(1)
            .frame(height: 34)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let message = viewModel.errorMessage ?? viewModel.mlxSetup.modelAvailability {
            HStack(alignment: .center, spacing: 10) {
                Label(message, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(Color.appSecondaryText)

                Spacer(minLength: 8)

                if viewModel.mlxSetup.modelAvailability != nil, !viewModel.mlxSetup.showModelSetupSheet {
                    Button("Choose Model…", action: viewModel.mlxSetup.presentModelSetup)
                        .buttonStyle(.leaf)
                        .clickablePointer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurface, in: .leafAction)
            .padding(.top, 14)
        }
    }
}

//
//  FrameworkBuilderPanel.swift
//  claudia-cooks
//
//

import SwiftUI

struct FrameworkBuilderPanel: View {
    let framework: RecipeFramework
    @Bindable var viewModel: RecipeBuilderViewModel
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    let singleColumn: Bool
    let isDrawer: Bool
    let showsHeader: Bool
    let bottomClearance: CGFloat

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isDrawer ? 20 : 0,
            topTrailingRadius: isDrawer ? 20 : 0,
            style: .continuous
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if showsHeader { header }
                statusBanner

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
                        viewModel.addCustomIngredient(text, in: category)
                    },
                    onRemoveCustomItem: { item, category in
                        viewModel.removeCustomIngredient(item, in: category)
                    }
                )
            }
            .padding(.horizontal, FrameworkBuildScreenLayout.builderPanelContentPadding)
            .padding(.top, 12)
            .padding(.bottom, bottomClearance)
        }
        .clipShape(shape)
        .background {
            shape
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(isDrawer ? 0.22 : 0), radius: 16, y: -4)
        }
        .overlay {
            shape
                .strokeBorder(Color.primary.opacity(isDrawer ? 0.14 : 0), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: framework.icon)
                .font(.system(size: 16, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.primary, .secondary)
                .frame(width: 34, height: 34)
                .background(
                    framework.accentColor.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(framework.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(framework.tagline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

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
                    .foregroundStyle(.secondary)

                Spacer(minLength: 8)

                if viewModel.mlxSetup.modelAvailability != nil, !viewModel.mlxSetup.showModelSetupSheet {
                    Button("Choose Model…", action: viewModel.mlxSetup.presentModelSetup)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.6),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        }
    }
}

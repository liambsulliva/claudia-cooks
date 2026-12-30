//
//  IngredientDetails.swift
//  claudia-cooks-ios
//

import SwiftUI

extension View {
    //* gives the views inside an IngredientInspector, and opens a sheet for the ingredient they inspect
    func ingredientDetails(session: RecipeSessionController, onOpenRecipe: @escaping () -> Void = {}) -> some View {
        modifier(IngredientDetailsHost(session: session, onOpenRecipe: onOpenRecipe))
    }
}

private struct IngredientDetailsHost: ViewModifier {
    let session: RecipeSessionController
    let onOpenRecipe: () -> Void

    @State private var inspector = IngredientInspector()

    func body(content: Content) -> some View {
        content
            .environment(inspector)
            .sheet(isPresented: Binding(get: { inspector.inspected != nil }, set: { if !$0 { inspector.close() } })) {
                IngredientDetails(viewModel: session.activeBuilder, inspector: inspector) { recipe in
                    inspector.close()
                    session.open(recipe.id)
                    onOpenRecipe()
                }
            }
    }
}

private struct IngredientDetails: View {
    let viewModel: RecipeBuilderViewModel
    let inspector: IngredientInspector
    let onOpenRecipe: (SavedRecipe) -> Void

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @Environment(\.dynamicTypeSize) private var textSize
    //* what the sheet shows, which stays while it slides away
    @State private var shown: InspectedIngredient?
    @State private var usage: IngredientLibraryUsage?

    private var source: IngredientUsageSource? {
        (inspector.inspected ?? shown).map {
            IngredientUsageSource(inspected: $0, recipes: libraryStore.recipes, catalog: ingredientCatalog)
        }
    }

    var body: some View {
        Group {
            if let usage, let shown {
                details(usage, of: shown)
            } else {
                Color.clear
            }
        }
        .onChange(of: source, initial: true) { _, source in
            guard let source else { return }
            shown = source.inspected
            usage = IngredientLibraryUsage(source: source)
        }
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .presentationDetents(UIDevice.current.userInterfaceIdiom == .pad || textSize.isAccessibilitySize ? [.large] : [.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.appBackground)
    }

    private func details(_ usage: IngredientLibraryUsage, of shown: InspectedIngredient) -> some View {
        let identity = usage.identity
        let accent = identity.category?.accentColor ?? .appOn
        let picked = viewModel.pickedItem(for: identity, inspected: shown)

        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if textSize.isAccessibilitySize, let subtitle = subtitle(identity, recipeCount: usage.recipes.count) {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.appSecondaryText)
                }
                if let facts = facts(of: shown, identity: identity) {
                    FactRows(facts: facts)
                }
                recipeSection(usage, accent: accent)
                if !usage.kinds.isEmpty {
                    section("Kinds in your recipes") {
                        FlowLayout {
                            ForEach(usage.kinds, id: \.name) { kind in
                                Text(kind.name)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(Color.appFaint, in: .leaf(4, 16))
                            }
                        }
                    }
                }
                if !usage.partners.isEmpty {
                    section("Goes well with") {
                        FlowLayout {
                            ForEach(usage.partners, id: \.option) { partner in
                                PartnerChip(partner: partner) {
                                    inspector.inspect(partner.option, category: partner.category)
                                }
                            }
                        }
                    }
                }
                if !usage.recipes.isEmpty {
                    section("In your recipes") {
                        VStack(spacing: 2) {
                            ForEach(usage.recipes) { recipe in
                                recipeRow(recipe)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        // another ingredient starts at the top again
        .id(identity.name)
        .transition(.opacity)
        .safeAreaInset(edge: .top, spacing: 0) {
            header(identity, icon: shown.name, recipeCount: usage.recipes.count, accent: accent)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let picked { footer(picked, identity: identity) }
        }
        .motion(value: identity.name)
    }

    //* a name the catalogue doesn't have gets the facts of its food, without the numbers, which differ between kinds
    private func facts(of shown: InspectedIngredient, identity: IngredientIdentity) -> IngredientFacts? {
        if let facts = IngredientFactsLibrary.shared.facts(for: shown.name) { return facts }
        var facts = IngredientFactsLibrary.shared.facts(for: identity.key)
        facts?.per100g = nil
        facts?.gramsPerCup = nil
        return facts
    }

    // MARK: - Header

    private func header(_ identity: IngredientIdentity, icon: String, recipeCount: Int, accent: Color) -> some View {
        HStack(spacing: 12) {
            IngredientIconView(ingredient: icon, size: 32)
                .foregroundStyle(Color.appInk)
                .frame(width: 56, height: 56)
                .background(accent, in: .leaf(5, 18))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Heading(identity.name, size: 26, weight: 680)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityAddTraits(.isHeader)
                if !textSize.isAccessibilitySize, let subtitle = subtitle(identity, recipeCount: recipeCount) {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.appSecondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: inspector.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Close")
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.top, 26)
        .padding(.bottom, 12)
        .background(Color.appBackground)
    }

    private func subtitle(_ identity: IngredientIdentity, recipeCount: Int) -> String? {
        let use = recipeCount == 1 ? "used in 1 recipe" : "used in \(recipeCount) recipes"
        let parts = [identity.category?.title, identity.variant?.lowercased(), recipeCount > 0 ? use : nil].compactMap(\.self)
        guard let first = parts.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }

    // MARK: - Sections

    @ViewBuilder
    private func recipeSection(_ usage: IngredientLibraryUsage, accent: Color) -> some View {
        let recipe = viewModel.currentRecipe
        let lines = usage.inspection.recipeLines(for: usage.identity, in: recipe?.ingredientEntries ?? [])
        let steps = usage.inspection.steps(mentioning: usage.identity, in: recipe?.steps ?? [])

        if !lines.isEmpty || !steps.isEmpty {
            section("In this recipe") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text("\(Text(line.amount.map { "\($0) " } ?? "").fontWeight(.semibold))\(line.name)")
                    }
                    ForEach(steps, id: \.number) { step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(step.number)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.appInk)
                                .frame(minWidth: 24, minHeight: 24)
                                .background(accent, in: .stepTile)
                                .accessibilityLabel("Step \(step.number)")
                            Text(step.text)
                                .lineSpacing(3)
                        }
                    }
                }
            }
        }
    }

    private func recipeRow(_ recipe: SavedRecipe) -> some View {
        Button { onOpenRecipe(recipe) } label: {
            HStack(spacing: 14) {
                RecipeThumbnail(framework: recipe.framework)
                Text(recipe.title)
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.appSecondaryText)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(title, size: 19)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Footer

    private func footer(_ picked: ActiveIngredientItem, identity: IngredientIdentity) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout())
        return layout {
            if !picked.isCustom, let base = identity.catalogueOption,
               let variants = ingredientCatalog.variants(for: base), !variants.isEmpty {
                typeMenu(variants, base: base, picked: picked)
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
            Button("Remove") {
                viewModel.removeActiveIngredient(picked)
                inspector.close()
            }
            .buttonStyle(.slim(.destructive))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.appBackground, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Color.appText.opacity(0.09).frame(height: 1) }
    }

    private func typeMenu(_ variants: [String], base: String, picked: ActiveIngredientItem) -> some View {
        let current = IngredientSelectionLabel.variantLabel(from: picked.rawValue) ?? ""

        return Menu {
            Picker("Type", selection: Binding(get: { current }, set: { variant in
                guard variant != current else { return }
                let entry = IngredientVariantChange.apply(to: viewModel, selected: picked, base: base, variant: variant)
                inspector.inspect(entry, category: picked.category)
            })) {
                Text("Any type").tag("")
                ForEach(variants, id: \.self) { Text($0).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(current.isEmpty ? "Any type" : current)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .bold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.slim())
        .accessibilityLabel("Type")
        .accessibilityValue(current.isEmpty ? "Any type" : current)
    }
}

private struct FactRows: View {
    let facts: IngredientFacts

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
            ForEach(facts.rows, id: \.label) { row in
                DetailRow {
                    Text(row.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.appSecondaryText)
                    Text(row.text)
                        .lineSpacing(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct DetailRow<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 2) { content }
            } else {
                GridRow { content }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

//* an ingredient that goes with the open one, which opens its own details
private struct PartnerChip: View {
    let partner: IngredientPartner
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 7) {
                IngredientIconView(ingredient: partner.option, size: 20)
                Text(partner.option)
                    .font(.subheadline.weight(.medium))
            }
            .padding(.leading, 10)
            .padding(.trailing, 13)
            .frame(minHeight: 44)
            .background(partner.category.accentColor.opacity(0.32), in: .leaf(4, 16))
            .contentShape(.leaf(4, 16))
        }
        .buttonStyle(.press)
    }
}

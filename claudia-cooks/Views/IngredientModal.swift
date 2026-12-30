//
//  IngredientModal.swift
//  claudia-cooks
//

import SwiftUI

extension View {
    //* gives the views inside an IngredientInspector, and shows the modal over them for whatever they inspect
    //* leave out onShowInGraph where the graph is already on screen
    func ingredientModalHost(
        viewModel: RecipeBuilderViewModel,
        recipes: [SavedRecipe],
        recipeID: UUID? = nil,
        onOpenRecipe: @escaping (SavedRecipe) -> Void,
        onShowInGraph: (() -> Void)? = nil
    ) -> some View {
        modifier(
            IngredientModalHost(
                viewModel: viewModel,
                recipes: recipes,
                recipeID: recipeID,
                onOpenRecipe: onOpenRecipe,
                onShowInGraph: onShowInGraph
            )
        )
    }
}

private struct IngredientModalHost: ViewModifier {
    let viewModel: RecipeBuilderViewModel
    let recipes: [SavedRecipe]
    let recipeID: UUID?
    let onOpenRecipe: (SavedRecipe) -> Void
    let onShowInGraph: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inspector = IngredientInspector()

    func body(content: Content) -> some View {
        content
            .environment(inspector)
            .overlay {
                if let inspected = inspector.inspected {
                    IngredientModal(
                        inspected: inspected,
                        viewModel: viewModel,
                        recipes: recipes,
                        inspector: inspector,
                        onOpenRecipe: onOpenRecipe,
                        onShowInGraph: onShowInGraph
                    )
                    //! only on the modal, since around the window a new recipe made every chip check its environment again
                    .transformEnvironment(\.ingredientContextRecipeID) { if let recipeID { $0 = recipeID } }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: inspector.inspected != nil)
    }
}

private struct IngredientModal: View {
    let inspected: InspectedIngredient
    let viewModel: RecipeBuilderViewModel
    let recipes: [SavedRecipe]
    let inspector: IngredientInspector
    let onOpenRecipe: (SavedRecipe) -> Void
    let onShowInGraph: (() -> Void)?

    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    private let typedFacts = TypedIngredientFactsStore.shared
    @State private var usage: IngredientLibraryUsage?
    @State private var isVariantMenuOpen = false
    @FocusState private var isFocused: Bool

    private var usageSource: IngredientUsageSource {
        IngredientUsageSource(inspected: inspected, recipes: recipes, catalog: ingredientCatalog)
    }

    var body: some View {
        ZStack {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(0.55)

                Rectangle()
                    .fill(.black.opacity(0.22))
            }
            .ignoresSafeArea()
            .onTapGesture(perform: inspector.close)
            .accessibilityHidden(true)

            if let usage {
                card(usage)
                    .padding(24)
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            inspector.close()
            return .handled
        }
        .onExitCommand(perform: inspector.close)
        .onChange(of: usageSource, initial: true) { _, source in
            usage = IngredientLibraryUsage(source: source)
        }
        .onChange(of: inspected) {
            isVariantMenuOpen = false
            // the chip that had focus goes away with the old ingredient, and Escape needs focus in the modal
            isFocused = true
        }
        .task(id: inspected.name) {
            let language = RecipeGenerationLanguagePreferenceStore.preferredLanguage
            typedFacts.ensureFacts(
                for: inspected.name,
                languageName: language == .english ? nil : language.promptLanguageName
            )
        }
        .onAppear {
            DispatchQueue.main.async {
                isFocused = true
            }
        }
    }

    private func card(_ usage: IngredientLibraryUsage) -> some View {
        let identity = usage.identity
        let accent = identity.category?.accentColor ?? Color.appOn
        let selected = viewModel.pickedItem(for: identity, inspected: inspected)
        let shape = UnevenRoundedRectangle.leafDialog

        return VStack(alignment: .leading, spacing: 0) {
            header(identity, recipeCount: usage.recipes.count, accent: accent)
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 16)

            ZStack(alignment: .top) {
                ViewThatFits(in: .vertical) {
                    details(usage, accent: accent)

                    ScrollView {
                        details(usage, accent: accent)
                    }
                }
                // a new identity puts the next ingredient's details back at the top
                .id(identity.name)
                .transition(.opacity)
            }
            // longer details on their way out would hang over the edge of a shorter card
            .clipped()

            if selected != nil || onShowInGraph != nil {
                Divider()
                    .opacity(0.6)

                actions(identity, selected: selected, accent: accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        .frame(width: 440)
        .background(Color.appRaised, in: shape)
        .overlay {
            shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(identity.name)
        .accessibilityAddTraits(.isModal)
        .frame(maxHeight: 620)
        .motion(value: identity.name)
        .motion(value: selected == nil)
    }

    private func details(_ usage: IngredientLibraryUsage, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let facts = IngredientFactsLibrary.shared.facts(for: inspected.name) {
                IngredientFactsBlock(facts: facts)
            } else if typedFacts.isWriting(inspected.name) {
                WritingMark()
                    .accessibilityLabel("Writing")
            }

            inThisRecipe(usage, accent: accent)

            IngredientContextSection(identity: usage.identity)

            if !usage.kinds.isEmpty {
                section("Kinds in your recipes") {
                    IngredientFlowLayout(spacing: 6) {
                        ForEach(usage.kinds, id: \.name) { kind in
                            Text(kind.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.appFaint, in: .leafPill)
                        }
                    }
                }
            }

            if !usage.partners.isEmpty {
                section("Goes well with") {
                    IngredientFlowLayout(spacing: 6) {
                        ForEach(usage.partners, id: \.option) { partner in
                            PartnerPill(partner: partner) {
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
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func header(_ identity: IngredientIdentity, recipeCount: Int, accent: Color) -> some View {
        HStack(alignment: .center, spacing: 12) {
            IngredientIconView(ingredient: inspected.name, size: 26)
                .foregroundStyle(Color.appInk)
                .frame(width: 46, height: 46)
                .background(accent, in: .leafAction)

            VStack(alignment: .leading, spacing: 2) {
                Heading(identity.name, size: 21)
                    .lineLimit(2)

                let use = recipeCount == 1 ? "Used in 1 recipe" : "Used in \(recipeCount) recipes"
                let details = [identity.category?.title, identity.variant, recipeCount > 0 ? use : nil].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(Color.appSecondaryText)
                }
            }

            Spacer(minLength: 8)

            Button(action: inspector.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.appSecondaryText)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(GhostButtonStyle())
            .accessibilityLabel("Close")
        }
    }

    @ViewBuilder
    private func inThisRecipe(_ usage: IngredientLibraryUsage, accent: Color) -> some View {
        let recipe = viewModel.currentRecipe
        let lines = usage.inspection.recipeLines(for: usage.identity, in: recipe?.ingredientEntries ?? [])
        let steps = usage.inspection.steps(mentioning: usage.identity, in: recipe?.steps ?? [])

        if !lines.isEmpty || !steps.isEmpty {
            section("In this recipe") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        (Text(line.amount.map { "\($0) " } ?? "").fontWeight(.semibold) + Text(line.name))
                            .font(.callout)
                            .foregroundStyle(.primary)
                    }

                    ForEach(steps, id: \.number) { step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(step.number)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.appInk)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(accent, in: .stepTile)
                                .accessibilityLabel("Step \(step.number)")

                            Text(step.text)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func recipeRow(_ recipe: SavedRecipe) -> some View {
        Button {
            inspector.close()
            onOpenRecipe(recipe)
        } label: {
            HStack(spacing: 8) {
                SolarIcon(recipe.framework.icon, size: 14)
                    .foregroundStyle(recipe.framework.signColor)
                    .frame(width: 18)

                Text(recipe.title)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.appSecondaryText)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
        }
        .buttonStyle(GhostButtonStyle())
        .accessibilityHint("Opens this recipe.")
    }

    private func actions(_ identity: IngredientIdentity, selected: ActiveIngredientItem?, accent: Color) -> some View {
        HStack(spacing: 6) {
            if let selected, !selected.isCustom, let base = identity.catalogueOption,
               let variants = ingredientCatalog.variants(for: base), !variants.isEmpty {
                variantMenu(variants, base: base, selected: selected, accent: accent)
            }

            Spacer(minLength: 8)

            if let selected {
                Button {
                    viewModel.removeActiveIngredient(selected)
                } label: {
                    Text("Remove")
                        .foregroundStyle(Color.appBad)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                }
                .buttonStyle(GhostButtonStyle())
            }

            if let onShowInGraph {
                Button {
                    inspector.graphFocus = identity.name
                    inspector.close()
                    onShowInGraph()
                } label: {
                    Label("Show in graph", systemImage: "circle.hexagongrid")
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .font(.callout.weight(.medium))
    }

    private func variantMenu(
        _ variants: [String],
        base: String,
        selected: ActiveIngredientItem,
        accent: Color
    ) -> some View {
        let current = IngredientSelectionLabel.variantLabel(from: selected.rawValue) ?? ""
        let items = [PopupMenuItem(value: "", title: "Any type")] + variants.map { PopupMenuItem(value: $0, title: $0) }

        return PopupMenuButton(
            items: items,
            selection: Binding(
                get: { current },
                set: { changeVariant(of: selected, base: base, to: $0) }
            ),
            isPresented: $isVariantMenuOpen,
            tint: accent,
            edge: .top
        ) {
            HStack(spacing: 5) {
                Text(current.isEmpty ? "Any type" : current)
                    .lineLimit(1)
                    .foregroundStyle(isVariantMenuOpen ? Color.appInk : Color.appText)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isVariantMenuOpen ? Color.appInk : Color.appSecondaryText)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 28)
        }
        .buttonStyle(GhostButtonStyle(isActive: isVariantMenuOpen))
        .accessibilityLabel("Type")
        .accessibilityValue(current.isEmpty ? "Any type" : current)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appSecondaryText)
                .accessibilityAddTraits(.isHeader)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func changeVariant(of selected: ActiveIngredientItem, base: String, to variant: String) {
        let newValue = IngredientVariantChange.apply(to: viewModel, selected: selected, base: base, variant: variant)
        inspector.inspect(newValue, category: selected.category)
    }
}

private struct PartnerPill: View {
    let partner: IngredientPartner
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var sharedRecipesText: String {
        partner.sharedRecipes > 0 ? "Together in \(partner.sharedRecipes) of your recipes." : ""
    }

    var body: some View {
        let accent = partner.category.accentColor

        Button(action: action) {
            HStack(spacing: 4) {
                IngredientIconView(ingredient: partner.option)

                Text(partner.option)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.leading, 7)
            .padding(.trailing, 9)
            .padding(.vertical, 5)
            .background(accent.opacity(isHovered ? 0.5 : 0.32), in: .leafPill)
            .contentShape(.leafPill)
        }
        .buttonStyle(.press)
        .clickablePointer()
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .help(sharedRecipesText)
        .accessibilityLabel(partner.option)
        .accessibilityHint(sharedRecipesText.isEmpty ? "Opens this ingredient." : "\(sharedRecipesText) Opens this ingredient.")
        .accessibilityAddTraits(.isButton)
    }
}

private struct IngredientFactsBlock: View {
    let facts: IngredientFacts

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(facts.rows, id: \.label) { row in
                GridRow {
                    Text(row.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appSecondaryText)
                        .gridColumnAlignment(.leading)

                    Text(row.text)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .help(row.source.map { $0.isEmpty ? "" : "Source: \($0)" } ?? "")
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct IngredientFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [(indices: Range<Int>, width: CGFloat, height: CGFloat)] {
        var rows: [(indices: Range<Int>, width: CGFloat, height: CGFloat)] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (
                    last.indices.lowerBound..<(index + 1),
                    last.width + spacing + size.width,
                    max(last.height, size.height)
                )
            } else {
                rows.append((index..<(index + 1), size.width, size.height))
            }
        }
        return rows
    }
}

//
//  MiseEnPlaceDock.swift
//  claudia-cooks
//
//

import SwiftUI

struct MiseEnPlaceDock: View {
    let framework: RecipeFramework
    @Bindable var viewModel: RecipeBuilderViewModel

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let models = MLXModelSettingsViewModel.shared
    @State private var draftPrompt = ""
    @State private var draftEditPrompt = ""
    @State private var isModelMenuHovered = false
    @State private var isModelMenuOpen = false
    @FocusState private var isPromptFocused: Bool

    var body: some View {
        let shouldReduceMotion = reduceMotion
        let dockShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        let ingredients = viewModel.selections.activeIngredients(for: framework.applicableCategories)
        let isModelMenuDisabled = viewModel.isGenerating || models.isBusy || models.modelItems.isEmpty
        let showsModelMenuHover = (isModelMenuHovered || isModelMenuOpen) && !isModelMenuDisabled
        let modelMenuShape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        PromptDockLayout(hasTags: !ingredients.isEmpty) {
            if !ingredients.isEmpty {
                ingredientTags(ingredients)
                    .transition(.offset(y: 6).combined(with: .opacity))
            }

            TextField(promptPlaceholder, text: promptBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...4)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
                .padding(.horizontal, 7)
                .padding(.top, ingredients.isEmpty ? 6 : 0)
                .contentShape(Rectangle())
                .focused($isPromptFocused)
                .simultaneousGesture(TapGesture().onEnded { isPromptFocused = true })
                .pointerStyle(viewModel.isGenerating ? .default : .horizontalText)
                .disabled(viewModel.isGenerating)
                .onKeyPress(.return, phases: .down) { _ in
                    submitPrompt()
                    return .handled
                }

            HStack(spacing: 12) {
                Spacer(minLength: 0)
                PopupMenuButton(
                    items: models.modelItems.map { PopupMenuItem(value: $0.modelName, title: $0.displayName) },
                    selection: Binding(
                        get: { models.selectedModelName },
                        set: { models.selectModel(named: $0) }
                    ),
                    isPresented: $isModelMenuOpen,
                    tint: framework.accentColor,
                    edge: .top
                ) {
                    Text(models.selectedItem?.displayName ?? models.selectedModelName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(showsModelMenuHover ? .primary : .secondary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .contentShape(modelMenuShape)
                }
                .buttonStyle(.plain)
                .clickablePointer()
                .fixedSize(horizontal: false, vertical: true)
                .background(Color.primary.opacity(showsModelMenuHover ? 0.08 : 0), in: modelMenuShape)
                .onHover { isModelMenuHovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: showsModelMenuHover)
                .frame(maxWidth: 240, alignment: .trailing)
                .disabled(isModelMenuDisabled)
                .accessibilityLabel("Model")
                .accessibilityValue(models.selectedModelName)
                .help(models.selectedModelName)

                if viewModel.isGenerating {
                    Button(action: stopGeneration) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(.white)
                            .frame(width: 8, height: 8)
                            .frame(width: 32, height: 32)
                            .background(Color(red: 0.824, green: 0.29, blue: 0.294), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .clickablePointer()
                    .keyboardShortcut(".", modifiers: .command)
                    .accessibilityLabel("Stop")
                    .help("Stop (⌘.)")
                } else {
                    Button(action: submitPrompt) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(framework.accentColor, in: Circle())
                            .opacity(canSubmitPrompt ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .clickablePointer()
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSubmitPrompt)
                    .accessibilityLabel(promptButtonTitle)
                    .help("\(promptButtonTitle) (⌘↩)")
                }
            }
        }
        .padding(10)
        .background {
            dockShape.fill((colorScheme == .dark
                ? Color.appRaised
                : Color(red: 0.99, green: 0.97, blue: 0.92)).opacity(0.97))
                .onTapGesture { isPromptFocused = true }
        }
        .keepsTextFocus()
        .task { await models.refreshAvailability() }
        .onReceive(NotificationCenter.default.publisher(for: .activeModelSelectionDidChange)) { notification in
            if let name = notification.object as? String {
                models.selectedModelName = name
            }
        }
        .overlay {
            dockShape
                .strokeBorder(Color.primary.opacity(0.17), lineWidth: 1)
                .overlay {
                    dockShape.strokeBorder(Color.red, lineWidth: 2)
                        .keyframeAnimator(initialValue: 0.0, trigger: viewModel.rejectedTag) { border, opacity in
                            border.opacity(opacity)
                        } keyframes: { _ in
                            LinearKeyframe(1.0, duration: 0.04)
                            LinearKeyframe(1.0, duration: 0.6)
                            LinearKeyframe(0.0, duration: 0.16)
                        }
                }
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.16), value: ingredients)
        .keyframeAnimator(initialValue: CGFloat(1), trigger: viewModel.rejectedTag) { content, stretch in
            content.scaleEffect(x: shouldReduceMotion ? 1 : stretch, y: 1, anchor: .bottom)
        } keyframes: { _ in
            CubicKeyframe(1.024, duration: 0.09)
            CubicKeyframe(0.996, duration: 0.06)
            CubicKeyframe(1.014, duration: 0.07)
            SpringKeyframe(1, spring: Spring(duration: 0.2, bounce: 0.3))
        }
        .shadow(color: .black.opacity(0.22), radius: 20, x: 0, y: 8)
        .onAppear {
            draftPrompt = String(viewModel.selections.customPrompt.prefix(RecipeSelections.maxGenerationPromptLength))
        }
        .onChange(of: viewModel.selections.customPrompt) { _, newValue in
            draftPrompt = String(newValue.prefix(RecipeSelections.maxGenerationPromptLength))
        }
        .onChange(of: draftPrompt) { _, newValue in
            viewModel.promptError = nil
            if newValue.count > RecipeSelections.maxGenerationPromptLength {
                draftPrompt = String(newValue.prefix(RecipeSelections.maxGenerationPromptLength))
            }
        }
        .onChange(of: draftEditPrompt) { _, newValue in
            viewModel.promptError = nil
            if newValue.count > RecipeSelections.maxEditPromptLength {
                draftEditPrompt = String(newValue.prefix(RecipeSelections.maxEditPromptLength))
            }
        }
    }

    private func ingredientTags(_ ingredients: [ActiveIngredientItem]) -> some View {
        IngredientTagLayout {
            ForEach(ingredients) { item in
                activeIngredientPill(item)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
    }

    private func activeIngredientPill(_ item: ActiveIngredientItem) -> some View {
        HStack(spacing: 4) {
            IngredientIconView(ingredient: item.rawValue)

            Text(item.label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Button {
                viewModel.removeActiveIngredient(item)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .clickablePointer()
            .accessibilityLabel("Remove \(item.label)")
        }
        .help(item.label)
        .padding(.leading, 7)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(item.category.accentColor.opacity(0.16), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(item.category.accentColor.opacity(0.45), lineWidth: 0.5)
        }
    }

    private var isEditingGeneratedRecipe: Bool {
        viewModel.canEditGeneratedRecipe && !viewModel.hasStaleSelections
    }

    private var promptButtonTitle: String {
        if isEditingGeneratedRecipe {
            return "Apply Edit"
        }
        return viewModel.hasStaleSelections ? "Regenerate" : "Generate"
    }

    private var promptPlaceholder: String {
        if isEditingGeneratedRecipe {
            return "Describe a change to the recipe…"
        }

        return "What would you like to cook?"
    }

    private var promptBinding: Binding<String> {
        if isEditingGeneratedRecipe {
            return $draftEditPrompt
        }

        return $draftPrompt
    }

    private var canSubmitPrompt: Bool {
        guard !viewModel.isGenerating else {
            return false
        }

        if isEditingGeneratedRecipe {
            return !draftEditPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        return !draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || viewModel.selections.hasGenerationInput
    }

    private func stopGeneration() {
        if let editPrompt = viewModel.stopGeneration() {
            draftEditPrompt = editPrompt
        }
    }

    private func submitPrompt() {
        guard canSubmitPrompt else {
            return
        }

        if isEditingGeneratedRecipe {
            viewModel.submitRecipeEditPrompt(draftEditPrompt)
            if viewModel.promptError == nil { draftEditPrompt = "" }
            return
        }

        viewModel.submitRecipePrompt(draftPrompt)
    }
}

private struct PromptDockLayout: Layout {
    let hasTags: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let tagWidth = hasTags ? subviews.first?.sizeThatFits(.unspecified).width ?? 0 : 0
        let width = min(proposal.width ?? .infinity, max(IngredientTagRows.baseWidth, tagWidth))
        let height = arrange(subviews, width: width)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }

    private func arrange(_ subviews: Subviews, width: CGFloat, origin: CGPoint? = nil) -> CGFloat {
        let proposal = ProposedViewSize(width: width, height: nil)
        var y: CGFloat = 0
        for view in subviews {
            if y > 0 { y += 12 }
            if let origin {
                view.place(at: CGPoint(x: origin.x, y: origin.y + y), anchor: .topLeading, proposal: proposal)
            }
            y += view.sizeThatFits(proposal).height
        }
        return y
    }
}

private struct IngredientTagLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }

    private func arrange(_ subviews: Subviews, width: CGFloat?, origin: CGPoint? = nil) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let plan = IngredientTagRows(widths: sizes.map(\.width), limit: width)
        let height = sizes.map(\.height).max() ?? 0
        let spacing = IngredientTagRows.spacing
        if let origin {
            for (row, indices) in plan.rows.enumerated() {
                var x = origin.x
                for index in indices {
                    let point = CGPoint(x: x, y: origin.y + CGFloat(row) * (height + spacing))
                    subviews[index].place(
                        at: point, anchor: .topLeading,
                        proposal: ProposedViewSize(width: plan.widths[index], height: height)
                    )
                    x += plan.widths[index] + spacing
                }
            }
        }
        return CGSize(width: plan.width, height: plan.rows.count == 2 ? height * 2 + spacing : height)
    }
}

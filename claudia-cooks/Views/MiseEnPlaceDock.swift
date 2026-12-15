//
//  MiseEnPlaceDock.swift
//  claudia-cooks
//
//

import SwiftUI

struct MiseEnPlaceDock: View {
    let framework: RecipeFramework
    @Bindable var viewModel: RecipeBuilderViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var activeTrayNamespace
    @FocusState private var isPromptFocused: Bool
    @State private var draftPrompt = ""
    @State private var draftEditPrompt = ""

    private var activeIngredients: [ActiveIngredientItem] {
        viewModel.selections.activeIngredients(for: framework.applicableCategories)
    }

    var body: some View {
        let dockShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let promptWellShape = RoundedRectangle(cornerRadius: 17, style: .continuous)

        VStack(alignment: .leading, spacing: 7) {
            if !activeIngredients.isEmpty {
                activeIngredientTray
            }

            HStack(alignment: .bottom, spacing: 6) {
                TextField(
                    promptPlaceholder,
                    text: promptBinding,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.callout)
                .lineLimit(1...3)
                .focused($isPromptFocused)
                .onSubmit(submitPrompt)
                .onKeyPress(.return, phases: .down) { _ in
                    submitPrompt()
                    return .handled
                }
                .padding(.leading, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .disabled(viewModel.isGenerating)

                Button(action: submitPrompt) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glassProminent)
                .tint(framework.accentColor)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .padding(.trailing, 4)
                .padding(.bottom, 4)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSubmitPrompt)
                .accessibilityLabel(promptButtonTitle)
                .help("\(promptButtonTitle) (⌘↩)")
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: promptWellShape)
            .overlay {
                promptWellShape.strokeBorder(
                    isPromptFocused ? framework.accentColor : Color.primary.opacity(0.12),
                    lineWidth: isPromptFocused ? 1.5 : 0.5
                )
            }

            dockFooterRow
                .padding(.horizontal, 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: 460)
        .glassEffect(.regular, in: dockShape)
        .overlay {
            dockShape
                .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.22), radius: 20, x: 0, y: 8)
        .onAppear {
            draftPrompt = String(viewModel.selections.customPrompt.prefix(RecipeSelections.maxGenerationPromptLength))
        }
        .onChange(of: viewModel.selections.customPrompt) { _, newValue in
            draftPrompt = String(newValue.prefix(RecipeSelections.maxGenerationPromptLength))
        }
        .onChange(of: draftPrompt) { _, newValue in
            if newValue.count > RecipeSelections.maxGenerationPromptLength {
                draftPrompt = String(newValue.prefix(RecipeSelections.maxGenerationPromptLength))
            }
        }
        .onChange(of: draftEditPrompt) { _, newValue in
            if newValue.count > RecipeSelections.maxEditPromptLength {
                draftEditPrompt = String(newValue.prefix(RecipeSelections.maxEditPromptLength))
            }
        }
    }

    private var activeIngredientTray: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(activeIngredients) { item in
                        activeIngredientPill(item)
                            .matchedGeometryEffect(id: item.id, in: activeTrayNamespace)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                }
                .padding(.vertical, 1)
            }

            Button("Clear") {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    viewModel.clearAllIngredients()
                }
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .help("Clear all selected ingredients")
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.06), value: activeIngredients)
    }

    private func activeIngredientPill(_ item: ActiveIngredientItem) -> some View {
        HStack(spacing: 4) {
            Text(item.label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    viewModel.removeActiveIngredient(item)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.label)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(item.category.accentColor.opacity(0.16), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(item.category.accentColor.opacity(0.45), lineWidth: 0.5)
        }
    }

    private var dockFooterRow: some View {
        let selections = viewModel.selections
        let loadColor = dishLoadColor(for: selections.dishFocusState)

        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))

                    Capsule()
                        .fill(loadColor)
                        .frame(
                            width: max(
                                proxy.size.width * selections.dishLoadFraction,
                                selections.totalSelectionCount > 0 ? 4 : 0
                            )
                        )
                }
            }
            .frame(height: 2.5)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selections.dishLoadFraction)
            .accessibilityHidden(true)

            HStack(spacing: 8) {
                Text(selections.dishFocusState.label)
                    .font(.caption2)
                    .foregroundStyle(selections.dishFocusState == .comfortable ? .secondary : loadColor)

                if selections.totalSelectionCount > 0 {
                    Text("\(selections.totalSelectionCount) / \(RecipeSelections.maxTotalIngredients)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if shouldShowCharacterCounter {
                    Text("\(currentPromptLength) / \(currentPromptLimit)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(currentPromptLength >= currentPromptLimit ? Color.orange : .secondary)
                } else if viewModel.hasPendingRecipeEdit {
                    Text("Pending edits visible on sheet")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func dishLoadColor(for state: DishFocusState) -> Color {
        switch state {
        case .comfortable: .green
        case .busy: .orange
        case .atLimit: .red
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

        return "Add a note or style (optional), or pick ingredients above…"
    }

    private var currentPromptLimit: Int {
        isEditingGeneratedRecipe
            ? RecipeSelections.maxEditPromptLength
            : RecipeSelections.maxGenerationPromptLength
    }

    private var currentPromptLength: Int {
        (isEditingGeneratedRecipe ? draftEditPrompt : draftPrompt).count
    }

    private var shouldShowCharacterCounter: Bool {
        Double(currentPromptLength) >= Double(currentPromptLimit) * 0.75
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

    private func submitPrompt() {
        guard canSubmitPrompt else {
            return
        }

        if isEditingGeneratedRecipe {
            viewModel.submitRecipeEditPrompt(draftEditPrompt)
            draftEditPrompt = ""
            return
        }

        viewModel.submitRecipePrompt(draftPrompt)
    }
}

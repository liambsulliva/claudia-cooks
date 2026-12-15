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
    private let models = MLXModelSettingsViewModel.shared
    @State private var draftPrompt = ""
    @State private var draftEditPrompt = ""

    var body: some View {
        let dockShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        VStack(spacing: 12) {
            TextField(promptPlaceholder, text: promptBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...4)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
                .padding(.horizontal, 7)
                .padding(.top, 6)
                .disabled(viewModel.isGenerating)
                .onKeyPress(.return, phases: .down) { _ in
                    submitPrompt()
                    return .handled
                }

            HStack(spacing: 12) {
                Spacer(minLength: 0)
                Menu {
                    Picker("Model", selection: Binding(
                        get: { models.selectedModelName },
                        set: { models.selectModel(named: $0) }
                    )) {
                        ForEach(models.modelItems) { item in
                            Text(item.displayName).tag(item.modelName)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(models.selectedItem?.displayName ?? models.selectedModelName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 240, alignment: .trailing)
                .disabled(viewModel.isGenerating || models.isBusy || models.modelItems.isEmpty)
                .accessibilityLabel("Model")
                .accessibilityValue(models.selectedModelName)
                .help(models.selectedModelName)

                Button(action: submitPrompt) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(framework.accentColor, in: Circle())
                        .opacity(canSubmitPrompt ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSubmitPrompt)
                .accessibilityLabel(promptButtonTitle)
                .help("\(promptButtonTitle) (⌘↩)")
            }
        }
        .padding(10)
        .frame(maxWidth: 460)
        .background {
            dockShape.fill((colorScheme == .dark
                ? Color(red: 0.16, green: 0.155, blue: 0.15)
                : Color(red: 0.99, green: 0.97, blue: 0.92)).opacity(0.97))
        }
        .task { await models.refreshAvailability() }
        .onReceive(NotificationCenter.default.publisher(for: .activeModelSelectionDidChange)) { notification in
            if let name = notification.object as? String {
                models.selectedModelName = name
            }
        }
        .overlay {
            dockShape
                .strokeBorder(Color.primary.opacity(0.17), lineWidth: 1)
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

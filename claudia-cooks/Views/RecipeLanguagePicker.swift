//
//  RecipeLanguagePicker.swift
//  claudia-cooks
//

import SwiftUI

struct RecipeLanguagePicker: View {
    @Binding var selection: RecipeLanguageChoice
    @State private var isListOpen = false

    private static let title = "Recipe language"

    var body: some View {
        let selectedTitle = switch selection {
        case .mac: "Same as this Mac (\(selection.language.nativeName))"
        case .language(let language): language.nativeName
        }

        LabeledContent(Self.title) {
            Button {
                isListOpen.toggle()
            } label: {
                SettingsMenuLabel(title: selectedTitle)
            }
            .buttonStyle(GhostButtonStyle(isActive: isListOpen, activeTint: .primary))
            .accessibilityLabel(Self.title)
            .accessibilityValue(selectedTitle)
            .popover(isPresented: $isListOpen, arrowEdge: .bottom) {
                RecipeLanguageList(selection: selection) { choice in
                    selection = choice
                    isListOpen = false
                }
            }
        }
    }
}

private struct RecipeLanguageList: View {
    let selection: RecipeLanguageChoice
    let onSelect: (RecipeLanguageChoice) -> Void

    @State private var query = ""
    @State private var highlighted: RecipeLanguageChoice?
    @State private var keyboardMoves = 0
    @FocusState private var isSearchFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var choices: [RecipeLanguageChoice] {
        let languages = RecipeGenerationLanguage.menuOrder.filter { $0.matches(query) }.map(RecipeLanguageChoice.language)
        return query.isEmpty ? [.mac] + languages : languages
    }

    var body: some View {
        VStack(spacing: 8) {
            searchField
                .padding(.horizontal, 8)

            if choices.isEmpty {
                Text("No matching languages")
                    .font(.callout)
                    .foregroundStyle(Color.appSecondaryText)
                    .frame(maxHeight: .infinity)
            } else {
                list
            }
        }
        .padding(.top, 8)
        .frame(width: 300, height: 340)
        .onAppear {
            highlighted = selection
            isSearchFocused = true
        }
        .onChange(of: query) {
            highlighted = query.isEmpty ? selection : choices.first
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            SolarIcon("solar-magnifer", size: 14)
                .foregroundStyle(Color.appSecondaryText)

            TextField("Search languages", text: $query)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($isSearchFocused)
                .onSubmit {
                    if let highlighted, choices.contains(highlighted) {
                        onSelect(highlighted)
                    }
                }
                .onKeyPress(.upArrow) { moveHighlight(by: -1) }
                .onKeyPress(.downArrow) { moveHighlight(by: 1) }
                .onExitCommand {
                    if query.isEmpty {
                        dismiss()
                    } else {
                        query = ""
                    }
                }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(choices, id: \.self) { choice in
                        Button {
                            onSelect(choice)
                        } label: {
                            row(choice)
                        }
                        .buttonStyle(.plain)
                        .clickablePointer()
                        .accessibilityAddTraits(choice == selection ? .isSelected : [])
                        .id(choice)
                    }
                }
                .padding(.bottom, 4)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: query) {
                if let first = choices.first {
                    proxy.scrollTo(query.isEmpty ? selection : first, anchor: .center)
                }
            }
            .onChange(of: keyboardMoves) {
                if let highlighted {
                    proxy.scrollTo(highlighted)
                }
            }
        }
    }

    private func row(_ choice: RecipeLanguageChoice) -> some View {
        let isSelected = choice == selection
        let (title, detail): (String, String) = switch choice {
        case .mac: ("Same as this Mac", choice.language.nativeName)
        case .language(let language):
            (language.nativeName, language.nativeName == language.promptLanguageName ? "" : language.promptLanguageName)
        }

        return HStack(spacing: 8) {
            Text(title)
                .font(.callout.weight(isSelected ? .semibold : .regular))

            Text(detail)
                .font(.callout)
                .foregroundStyle(Color.appSecondaryText)

            Spacer(minLength: 8)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.callout)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: PopupMenuPlacement.rowHeight)
        .contentShape(Rectangle())
        .background {
            if choice == highlighted {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.1))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
            }
        }
        // fires on pointer moves only, so keyboard scrolling keeps its own highlight
        .onContinuousHover { phase in
            if case .active = phase, highlighted != choice {
                highlighted = choice
            }
        }
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        let choices = choices
        guard !choices.isEmpty else { return .handled }
        let current = highlighted.flatMap(choices.firstIndex) ?? (step > 0 ? -1 : choices.count)
        highlighted = choices[min(max(current + step, 0), choices.count - 1)]
        keyboardMoves += 1
        return .handled
    }
}

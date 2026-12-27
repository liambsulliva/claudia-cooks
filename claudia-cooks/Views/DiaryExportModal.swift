//
//  DiaryExportModal.swift
//  claudia-cooks
//

import SwiftUI

extension View {
    func diaryExportHost(_ export: DiaryExport, tint: Color) -> some View {
        modifier(DiaryExportHost(export: export, tint: tint))
    }
}

private struct DiaryExportHost: ViewModifier {
    let export: DiaryExport
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .disabled(export.isOpen)
            .overlay {
                if export.isOpen {
                    DiaryExportModal(export: export, tint: tint)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: export.isOpen)
    }
}

private struct DiaryExportModal: View {
    let export: DiaryExport
    let tint: Color
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            ZStack {
                Rectangle().fill(.ultraThinMaterial).opacity(0.55)
                Rectangle().fill(.black.opacity(0.22))
            }
            .ignoresSafeArea()
            .onTapGesture(perform: export.close)
            .accessibilityHidden(true)

            DiaryExportCard(export: export, tint: tint)
                .padding(24)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            export.close()
            return .handled
        }
        .onExitCommand(perform: export.close)
        // typing would otherwise still go to the paper behind the card
        .onAppear { DispatchQueue.main.async { isFocused = true } }
    }
}

struct DiaryExportCard: View {
    @Bindable var export: DiaryExport
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Send to MyFitnessPal")
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 8)
                Button(action: export.close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.appSecondaryText)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(GhostButtonStyle())
                .accessibilityLabel("Close")
            }

            HStack(spacing: 10) {
                DiaryCopyField(title: "Recipe name", text: $export.name, field: .name, export: export)
                Text("Servings")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.leading, 6)
                    .accessibilityHidden(true)
                DiaryCopyField(title: "Servings", text: $export.servings, field: .servings, export: export)
                    .frame(width: 76)
            }

            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }

            Text("On MyFitnessPal, click Add Recipe Manually, then paste the ingredients.")
                .font(.system(size: 12))
                .foregroundStyle(Color.appSecondaryText)

            HStack {
                Spacer()
                Button(action: export.copyAndOpenSite) {
                    Text("Copy and Open MyFitnessPal")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.85))
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .clickablePointer()
                .keyboardShortcut(.defaultAction)
                .disabled(!export.canCopy)
                .opacity(export.canCopy ? 1 : 0.45)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            shape.fill(Color.appRaised)
                .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Send to MyFitnessPal")
        .accessibilityAddTraits(.isModal)
    }

    private var rows: some View {
        VStack(spacing: 6) {
            ForEach($export.lines) { $line in
                DiaryLineRow(line: $line, tint: tint) { export.edit(line.id, to: $0) }
            }
        }
    }
}

private struct DiaryCopyField: View {
    let title: String
    @Binding var text: String
    let field: DiaryExport.Field
    let export: DiaryExport

    var body: some View {
        let isCopied = export.isCopied(field)

        TextField(title, text: $text)
            .modifier(DiaryFieldStyle(trailingInset: 32))
            .overlay(alignment: .trailing) {
                Button { export.copy(field) } label: {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.appSecondaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(GhostButtonStyle())
                .padding(.trailing, 4)
                .disabled(export.text(of: field).isEmpty)
                .help("Copy")
                .accessibilityLabel("\(isCopied ? "Copied" : "Copy") \(title.lowercased())")
            }
    }
}

private struct DiaryLineRow: View {
    @Binding var line: DiaryLine
    let tint: Color
    let onEdit: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(line.original, isOn: $line.isIncluded)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .tint(tint)

            TextField("Ingredient", text: Binding(get: { line.text }, set: onEdit))
                .modifier(DiaryFieldStyle(outline: line.doubt == nil ? nil : .orange))
                .opacity(line.isIncluded ? 1 : 0.45)

            Text(line.doubt?.label ?? line.original)
                .font(.system(size: 11))
                .foregroundStyle(line.doubt == nil ? Color.appSecondaryText : .orange)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 160, alignment: .leading)
                .help(line.original)
        }
    }
}

private struct DiaryFieldStyle: ViewModifier {
    var outline: Color?
    var trailingInset: CGFloat = 10

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        content
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.leading, 10)
            .padding(.trailing, trailingInset)
            .frame(height: 32)
            .background(Color.primary.opacity(0.07), in: shape)
            .overlay {
                if let outline { shape.strokeBorder(outline.opacity(0.7), lineWidth: 1) }
            }
    }
}

private extension DiaryLine.Doubt {
    var label: String {
        switch self {
        case .tooSmall: "This looks too small"
        case .tooLarge: "This looks too large"
        case .fryingOil: "Only the oil the food absorbs"
        }
    }
}

#Preview {
    let export = DiaryExport()
    export.open(GeneratedRecipe(
        title: "Chicken and Vegetable Rice Stir-fry", summary: "",
        ingredients: ["1 lb breast or thigh chicken", "1.5 cups cold cooked rice", "1 florets broccoli", "2 tbsp water"], steps: [], tips: []
    ))
    return DiaryExportCard(export: export, tint: .orange).padding(40)
}

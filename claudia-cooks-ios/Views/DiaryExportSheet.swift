//
//  DiaryExportSheet.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the recipe as MyFitnessPal takes it, a list of weights and plain foods to paste
struct DiaryExportSheet: View {
    @Bindable var export: DiaryExport
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var heightClass

    private var scrollsFooter: Bool { textSize >= .xxLarge || heightClass == .compact }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Card {
                    CopyRow(title: "Recipe name", text: $export.name, field: .name, export: export)
                    CopyRow(title: "Servings", text: $export.servings, field: .servings, export: export)
                        .keyboardType(.numberPad)
                }
                Heading("Ingredients", size: 19)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                Card {
                    ForEach($export.lines) { $line in
                        LineRow(line: $line) { export.edit(line.id, to: $0) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            if scrollsFooter { footer }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetTitle(title: "Send to MyFitnessPal", onDone: export.close)
                .background(Color.appBackground)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scrollsFooter { footer }
        }
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.appBackground)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("In MyFitnessPal, add a recipe manually, then paste the ingredients.")
                .font(.subheadline)
                .foregroundStyle(Color.appSecondaryText)
            Button("Copy and open MyFitnessPal", action: export.copyAndOpenSite)
                .buttonStyle(.wide(.main))
                .disabled(!export.canCopy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.appBackground, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Color.appText.opacity(0.09).frame(height: 1) }
    }
}

private struct CopyRow: View {
    let title: String
    @Binding var text: String
    let field: DiaryExport.Field
    let export: DiaryExport

    var body: some View {
        let isCopied = export.isCopied(field)

        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Color.appSecondaryText)
                    .accessibilityHidden(true)
                TextField(title, text: $text, axis: field == .name ? .vertical : .horizontal)
            }
            Button { export.copy(field) } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isCopied ? Color.appGood : .appSecondaryText)
                    .motion(value: isCopied)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .disabled(export.text(of: field).isEmpty)
            .accessibilityLabel("\(isCopied ? "Copied" : "Copy") \(title.lowercased())")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 9)
        // the check goes back to the copy icon after a second
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { export.forgetCopy() }
        }
    }
}

private struct LineRow: View {
    @Binding var line: DiaryLine
    let onEdit: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button { line.isIncluded.toggle() } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(line.isIncluded ? Color.appInk : .clear)
                    .frame(width: 26, height: 26)
                    .background(line.isIncluded ? Color.appOn : .clear, in: .leaf(3, 9))
                    .overlay {
                        if !line.isIncluded {
                            UnevenRoundedRectangle.leaf(3, 9).strokeBorder(Color.appText.opacity(0.4), lineWidth: 1.5)
                        }
                    }
                    .motion(Motion.color, value: line.isIncluded)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel(line.original)
            .accessibilityValue(line.isIncluded ? "Included" : "Left out")
            .accessibilityAddTraits(line.isIncluded ? .isSelected : [])

            VStack(alignment: .leading, spacing: 1) {
                TextField("Ingredient", text: Binding(get: { line.text }, set: onEdit), axis: .vertical)
                    .submitLabel(.done)
                Text(line.doubt?.label ?? line.original)
                    .font(.subheadline)
                    .foregroundStyle(line.doubt == nil ? Color.appSecondaryText : .appWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dimmed(!line.isIncluded, to: 0.5)
        }
        .padding(.leading, 6)
        .padding(.trailing, 16)
        .padding(.vertical, 9)
    }
}

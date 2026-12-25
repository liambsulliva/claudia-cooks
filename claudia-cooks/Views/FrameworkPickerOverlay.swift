//
//  FrameworkPickerOverlay.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkPickerOverlay: View {
    let onSelect: (RecipeFramework) -> Void
    let onClose: () -> Void
    var onChooseFile: (() -> Void)?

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
            .onTapGesture(perform: onClose)

            pickerPane
                .padding(24)
        }
        .onExitCommand(perform: onClose)
    }

    private var pickerPane: some View {
        RecipeFrameworksSection(onClose: onClose, onChooseFile: onChooseFile, onSelect: onSelect)
            .padding(28)
            .frame(maxWidth: 900)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.appRaised)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            }
            .accessibilityAddTraits(.isModal)
            .transition(.scale(scale: 0.98).combined(with: .opacity))
    }
}

#Preview {
    FrameworkPickerOverlay(
        onSelect: { _ in },
        onClose: {}
    )
    .frame(width: 900, height: 700)
}

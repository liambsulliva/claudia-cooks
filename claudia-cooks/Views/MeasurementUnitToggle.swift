//
//  MeasurementUnitToggle.swift
//  claudia-cooks
//

import SwiftUI

struct MeasurementUnitToggle: View {
    let system: CookingMeasurementSystem?
    let onSelect: (CookingMeasurementSystem) -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CookingMeasurementSystem.allCases) { option in
                Button {
                    onSelect(option)
                } label: {
                    Text(option.toggleTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(option == system ? Color.primary : Color.appSecondaryText)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                }
                .buttonStyle(GhostButtonStyle(isActive: option == system, activeTint: .primary))
                .help(option.toggleHelp)
                .accessibilityLabel("\(option.settingsTitle) units")
                .accessibilityAddTraits(option == system ? .isSelected : [])
            }
        }
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Measurement units")
    }
}

private extension CookingMeasurementSystem {
    var toggleTitle: String {
        switch self {
        case .metric: "Metric"
        case .usCustomary: "US"
        }
    }

    var toggleHelp: String {
        switch self {
        case .metric: "Show the recipe in metric units"
        case .usCustomary: "Show the recipe in US customary units"
        }
    }
}

#Preview {
    MeasurementUnitToggle(system: .metric) { _ in }
        .padding()
}

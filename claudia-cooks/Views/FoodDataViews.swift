//
//  FoodDataViews.swift
//  claudia-cooks
//

import SwiftUI

//* turns price estimates on and off, and offers the data when this Mac has none
struct PriceEstimatesButton: View {
    let tint: Color

    @AppStorage(PriceEstimatesPreferenceStore.userDefaultsKey) private var isEnabled = false
    @State private var isOfferingData = false
    private let foodData = FoodDataStore.shared

    var body: some View {
        let hasData = foodData.has(.prices)
        let isOn = isEnabled && hasData

        SidebarIconButton(
            iconName: "solar-tag-price",
            iconTint: isOn ? .primary : .appSecondaryText,
            isActive: isOn,
            activeTint: tint,
            helpText: isOn ? "Prices: On (click to turn off)" : "Prices: Off (click to turn on)",
            accessibilityLabel: "Price Estimates",
            action: {
                if hasData {
                    isEnabled.toggle()
                } else {
                    foodData.clearResults()
                    isOfferingData = true
                }
            }
        )
        .popover(isPresented: $isOfferingData, arrowEdge: .top) { offer }
        .onChange(of: hasData) { isOfferingData = false }
    }

    private var offer: some View {
        let status = foodData.status(of: .prices)

        return HStack(spacing: 10) {
            Group {
                if case .failed(let message) = status {
                    Text(message)
                } else {
                    Text("Prices aren't on this Mac yet.")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(status == .working ? "Downloading..." : "Download") {
                Task { await foodData.download(.prices) }
            }
            .buttonStyle(.borderedProminent)
            .clickablePointer()
            .disabled(status == .working)
        }
        .font(.callout)
        .padding(12)
        .frame(width: 300)
    }
}

//* a downloaded set in Settings, with its buttons
struct FoodDataRow: View {
    let set: FoodDataSet

    private let store = FoodDataStore.shared

    private var detail: String {
        guard store.has(set) else { return "Not downloaded" }
        return switch set {
        case .nutrition: "SR Legacy and Foundation Foods"
        case .prices: store.priceMonth ?? "US average prices"
        }
    }

    var body: some View {
        let status = store.status(of: set)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(set == .nutrition ? "Nutrition data" : "Price data")
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.appSecondaryText)
                }

                Spacer(minLength: 8)

                Button(title(for: status)) {
                    Task { await store.download(set) }
                }
                .clickablePointer()
                .disabled(status == .working || status == .upToDate)

                if store.has(set) {
                    Button("Remove") { store.remove(set) }
                        .clickablePointer()
                        .disabled(status == .working)
                }
            }

            if case .failed(let message) = status {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func title(for status: FoodDataStore.Status) -> String {
        guard store.has(set) else { return status == .working ? "Downloading..." : "Download" }
        return switch status {
        case .working: "Checking..."
        case .upToDate: "Up to Date"
        case .idle, .failed: "Check for Updates"
        }
    }
}

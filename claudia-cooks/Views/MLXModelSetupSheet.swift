//
//  MLXModelSetupSheet.swift
//  claudia-cooks
//

import SwiftUI

struct MLXModelSetupSheet: View {
    let isDownloading: Bool
    let downloadProgress: MLXModelDownloadProgress?
    let downloadError: String?
    let onDownload: () -> Void
    let onCancel: () -> Void

    private let foodData = FoodDataStore.shared
    @State private var wantsNutrition = true
    @State private var wantsPrices = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up Claudia Cooks")
                .font(.title2.weight(.semibold))

            VStack(spacing: 0) {
                row("Gemma 4 26B", note: "Writes your recipes on this Mac.", size: "14.3 GB", isOn: .constant(true), isLocked: true) {
                    if isDownloading { modelProgress }
                }
                Divider()
                dataRow(.nutrition, "Nutrition data", note: "USDA figures for calories and macros.", isOn: $wantsNutrition)
                Divider()
                dataRow(.prices, "Price data", note: "US average prices for cost estimates.", isOn: $wantsPrices)
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let downloadError {
                warning(downloadError)
            }

            HStack {
                Spacer()
                Button(isDownloading ? "Pause & Close" : "Cancel", action: onCancel)
                    .clickablePointer()
                    .keyboardShortcut(.cancelAction)

                Button(downloadButtonTitle, action: download)
                    .clickablePointer()
                    .keyboardShortcut(.defaultAction)
                    .disabled(isDownloading)
            }
        }
        .padding(28)
        .frame(width: 500)
    }

    private var downloadButtonTitle: String {
        if isDownloading {
            return "Downloading..."
        }

        return TurboFieldfareModelStore.hasResumableDownload() ? "Resume Download" : "Download"
    }

    private func download() {
        for (set, isWanted) in [(FoodDataSet.nutrition, wantsNutrition), (.prices, wantsPrices)] where isWanted && !foodData.has(set) {
            Task { await foodData.download(set) }
        }
        onDownload()
    }

    private func dataRow(_ set: FoodDataSet, _ title: String, note: String, isOn: Binding<Bool>) -> some View {
        let status = foodData.status(of: set), isInstalled = foodData.has(set)

        return row(
            title, note: note, size: "0.1 MB", isOn: isInstalled ? .constant(true) : isOn,
            isLocked: isDownloading || isInstalled || status == .working
        ) {
            if status == .working {
                ProgressView()
                    .progressViewStyle(.linear)
            } else if case .failed(let message) = status {
                warning(message)
            }
        }
    }

    private func row<Detail: View>(
        _ title: String, note: String, size: String, isOn: Binding<Bool>, isLocked: Bool, @ViewBuilder detail: () -> Detail
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: isOn) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.body.weight(.medium))
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(Color.appSecondaryText)
                    }

                    Spacer(minLength: 8)

                    Text(size)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(Color.appSecondaryText)
                }
                .padding(.leading, 4)
            }
            .toggleStyle(.checkbox)
            .disabled(isLocked)

            detail()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var modelProgress: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let fraction = downloadProgress?.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }

            HStack {
                Text(downloadProgress?.status ?? "Starting download...")
                Spacer(minLength: 8)
                if let percent = downloadProgress?.percentComplete {
                    Text("\(percent)%")
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(Color.appSecondaryText)
        }
    }
}

#Preview("Choosing model") {
    MLXModelSetupSheet(
        isDownloading: false,
        downloadProgress: nil,
        downloadError: nil,
        onDownload: {},
        onCancel: {}
    )
}

#Preview("Downloading") {
    MLXModelSetupSheet(
        isDownloading: true,
        downloadProgress: MLXModelDownloadProgress(
            status: "Downloading Gemma 4 26B (6.0 / 14.3 GB)...",
            fraction: 0.42
        ),
        downloadError: nil,
        onDownload: {},
        onCancel: {}
    )
}

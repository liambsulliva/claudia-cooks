//
//  MLXModelSetupSheet.swift
//  claudia-cooks
//

import SwiftUI

struct MLXModelSetupSheet: View {
    @Binding var selectedTier: MLXModelTier
    let isDownloading: Bool
    let downloadProgress: MLXModelDownloadProgress?
    let downloadError: String?
    let onDownload: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Download a Local Recipe Model")
                .font(.title2.weight(.semibold))

            Text(
                """
                Claudia runs local inference on Apple Silicon. Choose Gemma 4 26B via TurboFieldfare \
                for the strongest recipes, or a smaller Qwen3 MLX model for a lighter download.
                """
            )
            .font(.body)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text(
                """
                Gemma 4 26B streams routed experts from SSD in about 2 GB of RAM. Qwen3 1.7B and \
                0.6B stay in your local Hugging Face cache.
                """
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if isDownloading {
                downloadingSection
            } else {
                longDownloadNotice
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(MLXModelTier.allCases) { tier in
                    Toggle(isOn: isSelected(tier)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tier.checkboxLabel)
                            Text(tier.checklistDetail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isDownloading)
                }
            }
            .padding(.leading, 4)

            if let downloadError {
                Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button(isDownloading ? "Pause & Close" : "Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Button(downloadButtonTitle, action: onDownload)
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

        if selectedTier == .turboGemma4, TurboFieldfareModelStore.hasResumableDownload() {
            return "Resume Download"
        }

        return "Download"
    }

    private var longDownloadNotice: some View {
        Label {
            Text(downloadNoticeText)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(.orange)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var downloadNoticeText: String {
        switch selectedTier {
        case .turboGemma4:
            return "Gemma 4 26B streams about 14.3 GB directly into the .gturbo layout and runs in ~2 GB of RAM. You can pause and resume the download anytime."
        case .fast:
            return "Qwen3 1.7B is about 1 GB. Leave this window open until the model finishes downloading and loading."
        case .fastest:
            return "Qwen3 0.6B is under 400 MB. Leave this window open until the model finishes downloading and loading."
        }
    }

    @ViewBuilder
    private var downloadingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(
                    selectedTier == .turboGemma4
                        ? "Streaming Gemma 4 26B directly into local .gturbo storage for on-device generation."
                        : "Downloading MLX model files from Hugging Face, then loading the model into memory."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.tint)
            }

            if let downloadProgress {
                if let fraction = downloadProgress.fraction {
                    ProgressView(value: fraction) {
                        Text(downloadProgress.status)
                            .font(.callout.weight(.medium))
                    } currentValueLabel: {
                        if let percent = downloadProgress.percentComplete {
                            Text("\(percent)%")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .progressViewStyle(.linear)
                } else {
                    ProgressView(downloadProgress.status)
                        .progressViewStyle(.linear)
                }

                HStack {
                    Text(downloadProgress.detailLine)
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if downloadProgress.fraction == nil {
                        Text("Preparing...")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                ProgressView("Starting download...")
                    .progressViewStyle(.linear)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func isSelected(_ tier: MLXModelTier) -> Binding<Bool> {
        Binding(
            get: { selectedTier == tier },
            set: { isOn in
                if isOn {
                    selectedTier = tier
                }
            }
        )
    }
}

#Preview("Choosing model") {
    MLXModelSetupSheet(
        selectedTier: .constant(.fast),
        isDownloading: false,
        downloadProgress: nil,
        downloadError: nil,
        onDownload: {},
        onCancel: {}
    )
}

#Preview("Downloading") {
    MLXModelSetupSheet(
        selectedTier: .constant(.fast),
        isDownloading: true,
        downloadProgress: MLXModelDownloadProgress(
            status: "Downloading MLX model files...",
            fraction: 0.42
        ),
        downloadError: nil,
        onDownload: {},
        onCancel: {}
    )
}

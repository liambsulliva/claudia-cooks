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

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Heading("Download Gemma 4 26B", size: 23)
                .accessibilityAddTraits(.isHeader)

            Text("Claudia writes recipes on this Mac with Gemma 4 26B, which streams from the SSD in about 2 GB of RAM.")
                .font(.body)
                .foregroundStyle(Color.appSecondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if isDownloading {
                downloadingSection
            } else {
                longDownloadNotice
            }

            if let downloadError {
                Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.appWarning)
            }

            HStack {
                Spacer()
                Button(isDownloading ? "Pause & Close" : "Cancel", action: onCancel)
                    .buttonStyle(.leaf)
                    .clickablePointer()
                    .keyboardShortcut(.cancelAction)

                Button(downloadButtonTitle, action: onDownload)
                    .buttonStyle(.leaf(.main))
                    .clickablePointer()
                    .keyboardShortcut(.defaultAction)
                    .disabled(isDownloading)
            }
        }
        .padding(28)
        .frame(width: 500)
        .background {
            UnevenRoundedRectangle.leafDialog
                .fill(Color.appBackground)
                .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
        }
        .motion(value: isDownloading)
        .motion(value: downloadError)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var downloadButtonTitle: String {
        if isDownloading {
            return "Downloading..."
        }

        return TurboFieldfareModelStore.hasResumableDownload() ? "Resume Download" : "Download"
    }

    private var longDownloadNotice: some View {
        Label {
            Text("The download is about 14.6 GB, and you can pause and resume it anytime.")
                .font(.callout)
                .foregroundStyle(Color.appSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(Color.appWarning)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appWarning.opacity(0.1), in: .leafAction)
    }

    @ViewBuilder
    private var downloadingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text("Streaming Gemma 4 26B directly into local .gturbo storage for on-device generation.")
                    .font(.callout)
                    .foregroundStyle(Color.appSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(Color.appText)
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
                                .foregroundStyle(Color.appSecondaryText)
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
                        .foregroundStyle(Color.appSecondaryText)

                    Spacer()

                    if downloadProgress.fraction == nil {
                        Text("Preparing...")
                            .font(.caption)
                            .foregroundStyle(Color.appSecondaryText)
                    }
                }
            } else {
                ProgressView("Starting download...")
                    .progressViewStyle(.linear)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appFaint, in: .leafAction)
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
            status: "Downloading Gemma 4 26B (6.0 / 14.6 GB)...",
            fraction: 0.42
        ),
        downloadError: nil,
        onDownload: {},
        onCancel: {}
    )
}

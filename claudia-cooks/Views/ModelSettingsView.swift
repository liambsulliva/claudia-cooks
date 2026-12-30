//
//  ModelSettingsView.swift
//  claudia-cooks
//

import SwiftUI

struct ModelSettingsView: View {
    @State private var viewModel = MLXModelSettingsViewModel.shared
    @AppStorage(FastReadingPreferenceStore.userDefaultsKey) private var isFastReadingEnabled = false

    var body: some View {
        @Bindable var viewModel = viewModel

        SettingsPage {
            SettingsSection("Active Model") {
                Text("Choose the local model Claudia uses for on-device recipe generation.")
                    .foregroundStyle(Color.appSecondaryText)

                SettingsMenuPicker(
                    title: "Use model",
                    items: viewModel.modelItems.map { PopupMenuItem(value: $0.modelName, title: $0.displayName) },
                    selection: selectedModelBinding,
                    fallbackTitle: viewModel.selectedModelName
                )
                .disabled(viewModel.isBusy || viewModel.modelItems.isEmpty)

                if let selectedItem = viewModel.selectedItem {
                    modelSummary(selectedItem)
                }
            }

            SettingsSection("Installed Models") {
                Text("Download missing models or remove local model files. Claudia keeps at least one downloaded model available.")
                    .foregroundStyle(Color.appSecondaryText)

                if viewModel.isRefreshing && viewModel.modelItems.isEmpty {
                    ProgressView("Checking installed models...")
                } else {
                    ForEach(viewModel.modelItems) { item in
                        modelRow(item)
                    }
                }
            }

            SettingsSection("Fast Reading (Experimental)") {
                Text("Gemma 4 26B reads your ingredients and recipes faster, so the first words appear sooner. A recipe can come out slightly different.")
                    .foregroundStyle(Color.appSecondaryText)

                Toggle("Fast reading", isOn: $isFastReadingEnabled)
                    .onChange(of: isFastReadingEnabled) {
                        RecipeGenerationService.fastReadingDidChange()
                    }
            }

            SettingsSection("Custom Hugging Face Models") {
                Text("Add MLX-compatible Hugging Face repositories, then download and select them like the built-in models.")
                    .foregroundStyle(Color.appSecondaryText)

                HStack(spacing: 10) {
                    TextField("organization/model-name", text: $viewModel.customModelDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(viewModel.addCustomModel)

                    Button("Add Model", action: viewModel.addCustomModel)
                        .clickablePointer()
                        .disabled(
                            viewModel.customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || viewModel.isBusy
                        )
                }
            }

            if let modelActionError = viewModel.displayedError {
                Section {
                    Label(modelActionError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.appWarning)
                }
            }
        }
        .motion(value: viewModel.modelItems)
        .motion(value: viewModel.selectedModelName)
        .motion(value: viewModel.activeDownloadModelName)
        .motion(value: viewModel.displayedError)
        .task {
            await viewModel.refreshAvailability()
        }
    }

    private var selectedModelBinding: Binding<String> {
        Binding(
            get: { viewModel.selectedModelName },
            set: { viewModel.selectModel(named: $0) }
        )
    }

    private func modelSummary(_ item: MLXModelSettingsItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.modelName)
                .font(.caption.monospaced())
                .foregroundStyle(Color.appSecondaryText)
                .textSelection(.enabled)

            if item.isDownloaded {
                Label("Downloaded and ready to use", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(Color.appGood)
            } else {
                Label("Download this model before generating recipes with it", systemImage: "arrow.down.circle")
                    .font(.callout)
                    .foregroundStyle(Color.appWarning)
            }
        }
    }

    private func modelRow(_ item: MLXModelSettingsItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(item.displayName)
                            .font(.headline)

                        if item.modelName == viewModel.selectedModelName {
                            Text("Selected")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.appHighlight.opacity(0.38), in: .leafBadge)
                                .foregroundStyle(Color.appText)
                        }

                        if item.isCustom {
                            Text("Custom")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.appFaint, in: .leafBadge)
                                .foregroundStyle(Color.appSecondaryText)
                        }
                    }

                    Text(item.detail)
                        .font(.callout)
                        .foregroundStyle(Color.appSecondaryText)

                    Text(item.modelName)
                        .font(.caption.monospaced())
                        .foregroundStyle(Color.appSecondaryText)
                        .textSelection(.enabled)

                    modelStatus(item)
                }

                Spacer(minLength: 16)

                modelActions(item)
            }

            if viewModel.activeDownloadModelName == item.modelName {
                downloadProgressView
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func modelStatus(_ item: MLXModelSettingsItem) -> some View {
        if item.isDownloaded {
            Label("Downloaded", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Color.appGood)
        } else {
            Label("Not downloaded", systemImage: "icloud.and.arrow.down")
                .font(.callout)
                .foregroundStyle(Color.appSecondaryText)
        }
    }

    private func modelActions(_ item: MLXModelSettingsItem) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            if viewModel.activeDownloadModelName == item.modelName {
                Button("Pause") {
                    viewModel.cancelDownload()
                }
                .clickablePointer()
            } else if item.isDownloaded {
                Button("Remove", role: .destructive) {
                    viewModel.removeDownloadedModel(named: item.modelName)
                }
                .buttonStyle(.leaf(.destructive))
                .clickablePointer()
                .disabled(!viewModel.canRemoveDownloadedModel(named: item.modelName) || viewModel.isBusy)
            } else {
                Button(item.hasResumableDownload ? "Resume" : "Download") {
                    viewModel.downloadModel(named: item.modelName)
                }
                .clickablePointer()
                .disabled(viewModel.isBusy)
            }

            if item.isCustom && !item.isDownloaded {
                Button("Forget") {
                    viewModel.forgetCustomModel(named: item.modelName)
                }
                .clickablePointer()
                .disabled(viewModel.isBusy)
            }
        }
    }

    @ViewBuilder
    private var downloadProgressView: some View {
        if let downloadProgress = viewModel.downloadProgress {
            if let fraction = downloadProgress.fraction {
                ProgressView(value: fraction) {
                    Text(downloadProgress.status)
                } currentValueLabel: {
                    if let percent = downloadProgress.percentComplete {
                        Text("\(percent)%")
                            .monospacedDigit()
                            .foregroundStyle(Color.appSecondaryText)
                    }
                }
            } else {
                ProgressView(downloadProgress.status)
            }

            Text(downloadProgress.detailLine)
                .font(.caption)
                .foregroundStyle(Color.appSecondaryText)
        } else {
            ProgressView("Starting download...")
        }
    }
}

#Preview {
    ModelSettingsView()
}

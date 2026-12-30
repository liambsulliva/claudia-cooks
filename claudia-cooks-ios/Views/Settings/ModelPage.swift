//
//  ModelPage.swift
//  claudia-cooks-ios
//

import SwiftUI

struct ModelPage: View {
    let setup: MLXSetupViewModel

    @State private var models = MLXModelSettingsViewModel.shared
    @State private var removed: MLXModelSettingsItem?
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(TurboFieldfareModelStore.cellularDownloadsKey) private var usesCellular = false
    private let sizes = ModelSizes.shared
    private let download = ModelDownload.shared

    private var rowLayout: AnyLayout {
        textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        Page(title: "Model", back: "Settings") {
            Card {
                ForEach(models.modelItems) { row($0) }
            }

            Heading("Add from Hugging Face", size: 20, weight: 680)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
                .padding(.bottom, 10)
            Card {
                rowLayout {
                    TextField(
                        "Model", text: $models.customModelDraft,
                        prompt: Text(textSize.isAccessibilitySize ? "Org/model" : "organization/model-name").foregroundStyle(Color.appSecondaryText)
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(models.addCustomModel)
                    .frame(minHeight: 44)
                    Button("Add", action: models.addCustomModel)
                        .buttonStyle(.slim())
                        .disabled(models.customModelDraft.allSatisfy(\.isWhitespace) || models.isBusy)
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
            }
            Card {
                CardToggle(title: "Download over cellular", isOn: $usesCellular)
            }

            if let error = models.displayedError {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(Color.appWarning)
                    .padding(.horizontal, 16)
            }
        }
        .motion(value: models.modelItems)
        .motion(value: models.selectedModelName)
        .motion(value: models.activeDownloadModelName)
        .motion(value: models.displayedError)
        .task { await models.refreshAvailability() }
        .task(id: models.modelItems.map(\.modelName)) {
            await sizes.load(models.modelItems.filter(\.isCustom).map(\.modelName))
        }
        .onChange(of: usesCellular) { download.cellularRuleDidChange() }
        .onChange(of: models.activeRemovalModelName) { _, name in
            guard name == nil else { return }
            // the page for a missing model waits for the next recipe, since this one was removed on purpose
            setup.leaveModelSetup()
            Task { await setup.refreshAvailability() }
        }
        .alert("Remove \(removed?.option.shortName ?? "")?", isPresented: Binding(get: { removed != nil }, set: { if !$0 { removed = nil } }), presenting: removed) { item in
            Button("Remove", role: .destructive) { models.removeDownloadedModel(named: item.modelName) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(models.installedModelCount > 1 ? "You can download it again later." : "Claudia can't write recipes until you download a model again.")
        }
    }

    private func row(_ item: MLXModelSettingsItem) -> some View {
        rowLayout {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.option.shortName)
                status(item)
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            actions(item)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }

    @ViewBuilder
    private func status(_ item: MLXModelSettingsItem) -> some View {
        let size = item.isCustom ? sizes.bytes[item.modelName].map { $0.gigabytes + " GB" } : "14.6 GB"

        if models.activeDownloadModelName == item.modelName {
            Text(download.fraction > 0 ? "\(Int(download.fraction * 100))% downloaded" : "Starting the download")
                .foregroundStyle(Color.appSecondaryText)
                .monospacedDigit()
        } else if item.isDownloaded, item.modelName == models.selectedModelName {
            Label("In use", systemImage: "checkmark")
                .labelIconToTitleSpacing(5)
                .foregroundStyle(Color.appGood)
        } else if !item.isDownloaded, sizes.isTooLarge(item.modelName) {
            Text("Needs more memory than this \(UIDevice.current.model) has")
                .foregroundStyle(Color.appWarning)
        } else if let size {
            Text(size)
                .foregroundStyle(Color.appSecondaryText)
        }
    }

    @ViewBuilder
    private func actions(_ item: MLXModelSettingsItem) -> some View {
        if models.activeDownloadModelName == item.modelName {
            Button("Pause") { download.pause() }
                .buttonStyle(.slim())
        } else if item.isDownloaded {
            if item.modelName != models.selectedModelName {
                Button("Use") { models.selectModel(named: item.modelName) }
                    .buttonStyle(.slim())
            }
            Button("Remove") { removed = item }
                .buttonStyle(.slim(.destructive))
                .disabled(models.isBusy)
        } else {
            if !sizes.isTooLarge(item.modelName) {
                Button(item.hasResumableDownload ? "Resume" : "Download") {
                    // under the download page there is no page left to open
                    if item.isCustom || setup.showModelSetupSheet { download.start(item.modelName) } else { setup.presentModelSetup() }
                }
                .buttonStyle(.slim())
                .disabled(models.isBusy)
            }
            if item.isCustom {
                Button("Forget") { models.forgetCustomModel(named: item.modelName) }
                    .buttonStyle(.slim())
                    .disabled(models.isBusy)
            }
        }
    }
}

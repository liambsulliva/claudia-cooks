//
//  ImportButton.swift
//  claudia-cooks-ios
//

import PhotosUI
import SwiftUI
import VisionKit

//* the dashed button that takes a recipe from the camera, the photo library or Files
struct ImportButton: View {
    let onImport: ([URL]) -> Void

    @State private var isScanning = false
    @State private var isChoosingPhotos = false
    @State private var isChoosingFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        let shape = UnevenRoundedRectangle.leaf(8, 26)

        VStack(alignment: .leading, spacing: 8) {
            Menu {
                if VNDocumentCameraViewController.isSupported {
                    Button("Take photos", systemImage: "camera") { isScanning = true }
                }
                Button("Choose photos", systemImage: "photo") { isChoosingPhotos = true }
                Button("Choose files", systemImage: "doc") { isChoosingFiles = true }
            } label: {
                HStack {
                    Text("Import a photo or file")
                        .font(.body.weight(.semibold))
                    Spacer()
                    if isLoading { ProgressView() }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 58)
                .overlay {
                    shape.strokeBorder(Color.appText.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                .contentShape(shape)
            }
            .menuOrder(.fixed)
            .buttonStyle(.press)
            .disabled(isLoading)

            if let error {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(Color.appWarning)
            }
        }
        .motion(value: isLoading)
        .motion(value: error)
        .fullScreenCover(isPresented: $isScanning) {
            DocumentCamera { scan, failure in
                isScanning = false
                error = failure?.localizedDescription
                guard let scan else { return }
                Task {
                    await importPictures(count: scan.pageCount) { index in
                        ("jpg", scan.imageOfPage(at: index).jpegData(compressionQuality: 0.85))
                    }
                }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $isChoosingPhotos, selection: $photos, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, picked in
            guard !picked.isEmpty else { return }
            photos = []
            Task {
                await importPictures(count: picked.count) { index in
                    let item = picked[index]
                    let data = try await item.loadTransferable(type: Data.self)
                    return (item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg", data)
                }
            }
        }
        .fileImporter(
            isPresented: $isChoosingFiles,
            allowedContentTypes: RecipeSourceKind.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let files):
                guard !files.isEmpty else { return }
                error = nil
                onImport(files)
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    private func importPictures(count: Int, load: (Int) async throws -> (String, Data?)) async {
        guard count > 0 else { return }
        error = nil
        isLoading = true
        defer { isLoading = false }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files: [URL] = []
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for index in 0..<count {
                let (ext, data) = try await load(index)
                guard let data, !data.isEmpty, RecipeSourceKind(fileExtension: ext) == .photo else {
                    throw RecipeImportError.unreadable
                }
                let file = folder.appending(path: "Photo \(index + 1).\(ext)")
                try data.write(to: file)
                files.append(file)
            }
            onImport(files)
        } catch {
            self.error = "Claudia couldn't load photo \(files.count + 1) of \(count), so the import stopped."
        }
    }
}

//* Apple's document camera, which finds the edges of a page and takes several
private struct DocumentCamera: UIViewControllerRepresentable {
    let onFinish: (VNDocumentCameraScan?, Error?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (VNDocumentCameraScan?, Error?) -> Void

        init(onFinish: @escaping (VNDocumentCameraScan?, Error?) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(scan, nil)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(nil, nil)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(nil, error)
        }
    }
}

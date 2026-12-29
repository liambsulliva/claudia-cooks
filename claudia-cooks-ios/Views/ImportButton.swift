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
        .fullScreenCover(isPresented: $isScanning) {
            DocumentCamera { pages in
                isScanning = false
                importPictures(pages.map { (nil, $0) })
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $isChoosingPhotos, selection: $photos, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, picked in
            guard !picked.isEmpty else { return }
            photos = []
            Task { await load(picked) }
        }
        .fileImporter(
            isPresented: $isChoosingFiles,
            allowedContentTypes: RecipeSourceKind.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            guard let files = try? result.get(), !files.isEmpty else { return }
            onImport(files)
        }
    }

    private func load(_ picked: [PhotosPickerItem]) async {
        isLoading = true
        defer { isLoading = false }
        var pictures: [(String?, Data)] = []
        for item in picked {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            pictures.append((item.supportedContentTypes.first?.preferredFilenameExtension, data))
        }
        importPictures(pictures)
    }

    //* the library keeps its own copy of each picture, so these files only live until it has them
    private func importPictures(_ pictures: [(fileExtension: String?, data: Data)]) {
        error = nil
        guard !pictures.isEmpty else { return }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = try pictures.enumerated().map { index, picture in
                let file = folder.appending(path: "Photo \(index + 1).\(picture.fileExtension ?? "jpg")")
                try picture.data.write(to: file)
                return file
            }
            onImport(files)
        } catch {
            self.error = "The photos couldn't be saved. \(error.localizedDescription)"
        }
    }
}

//* Apple's document camera, which finds the edges of a page and takes several
private struct DocumentCamera: UIViewControllerRepresentable {
    //* the pages as JPEG, or none when it was closed
    let onFinish: ([Data]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([Data]) -> Void

        init(onFinish: @escaping ([Data]) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.85) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish([])
        }
    }
}

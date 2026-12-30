//
//  OriginalView.swift
//  claudia-cooks-ios
//

import PDFKit
import SwiftUI

//* the file a recipe was imported from, in the drawer that holds ingredients for other recipes
struct OriginalSheet: View {
    let files: [URL]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Original", onDone: { dismiss() })
            OriginalView(files: files)
                .padding(.horizontal, 16)
                .ignoresSafeArea(edges: .bottom)
        }
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .presentationDetents([.fraction(0.7), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.appBackground)
    }
}

struct SheetTitle: View {
    let title: String
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack {
            Heading(title, size: 22, weight: 680)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onDone) {
                if textSize.isAccessibilitySize {
                    TopButtonLabel(systemImage: "checkmark")
                } else {
                    Text("Done")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .accessibilityLabel("Done")
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 2)
    }
}

struct OriginalView: View {
    let files: [URL]

    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        Group {
            if let file = files.first, RecipeSourceKind(fileExtension: file.pathExtension) == .pdf {
                OriginalPDF(file: file)
                    .clipShape(Self.shape)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(files, id: \.self) { file in
                            OriginalPage(file: file)
                                .background(.white)
                                .clipShape(Self.shape)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .accessibilityLabel("Original file")
    }
}

//* a photo, the first page of a PDF, or the text of a Markdown file
struct OriginalPage: View {
    let file: URL

    @State private var image: UIImage?
    @State private var text: String?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else if let text {
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.black)
                    .textSelection(.enabled)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            } else if failed {
                Text("Claudia couldn't open \(file.lastPathComponent).")
                    .foregroundStyle(.black)
                    .padding(20)
            } else {
                ProgressView().tint(.black).padding()
            }
        }
        .motion(value: image == nil && text == nil && !failed)
        .task(id: file) {
            failed = false
            image = nil
            text = nil
            switch RecipeSourceKind(fileExtension: file.pathExtension) {
            case .pdf:
                image = PDFDocument(url: file)?.page(at: 0)?.thumbnail(of: CGSize(width: 1400, height: 1800), for: .cropBox)
            case .photo:
                // a photo at full size takes over 100 MB, which the model needs
                if let photo = UIImage(contentsOfFile: file.path) {
                    let preview = await photo.byPreparingThumbnail(ofSize: size(of: photo))
                    guard !Task.isCancelled else { return }
                    image = preview
                }
            default:
                text = try? String(contentsOf: file, encoding: .utf8)
            }
            failed = image == nil && text == nil
        }
    }

    private func size(of photo: UIImage) -> CGSize {
        let size = photo.size
        guard size.width > 0, size.height > 0 else { return CGSize(width: 1, height: 1) }
        let scale = min(1600 / max(size.width, size.height), 1)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

private struct OriginalPDF: UIViewRepresentable {
    let file: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .white
        view.document = PDFDocument(url: file)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != file { view.document = PDFDocument(url: file) }
    }
}

//
//  RecipeOriginalView.swift
//  claudia-cooks
//

import AppKit
import PDFKit
import SwiftUI

//* the file a recipe was imported from, which takes the place of the ingredient picker
struct RecipeOriginalView: View {
    let files: [URL]

    var body: some View {
        Group {
            if let file = files.first, RecipeSourceKind(fileExtension: file.pathExtension) == .pdf {
                OriginalPDF(file: file)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(files, id: \.self) { OriginalPage(file: $0) }
                    }
                }
            }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.appText.opacity(0.14), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .accessibilityLabel("Original file")
    }
}

//* a photo, the first page of a PDF, or the text of a Markdown file
struct OriginalPage: View {
    let file: URL

    @State private var image: NSImage?
    @State private var text: String?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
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
                image = NSImage(contentsOf: file)
            default:
                text = try? String(contentsOf: file, encoding: .utf8)
            }
            failed = image == nil && text == nil
        }
    }
}

private struct OriginalPDF: NSViewRepresentable {
    let file: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .white
        view.document = PDFDocument(url: file)
        // the drop zone over the window takes files, so the page under it never does
        view.unregisterDraggedTypes()
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != file { view.document = PDFDocument(url: file) }
    }
}

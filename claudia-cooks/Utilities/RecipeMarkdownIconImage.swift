//
//  RecipeMarkdownIconImage.swift
//  claudia-cooks
//

#if os(iOS)
import UIKit
#else
import AppKit
#endif

//* an icon from the asset catalogue as PNG data for the recipe page
enum RecipeMarkdownIconImage {
    static func png(ofAsset asset: String, side: Int, isSquare: Bool = false) -> Data? {
        #if os(iOS)
        let image = UIImage(named: asset)
        #else
        let image = NSImage(named: asset)
        #endif
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }

        let scale = CGFloat(side) / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let width = isSquare ? side : max(1, Int(size.width.rounded()))
        let height = isSquare ? side : max(1, Int(size.height.rounded()))
        let frame = isSquare
            ? CGRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height)
            : CGRect(x: 0, y: 0, width: width, height: height)

        #if os(iOS)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { _ in image.draw(in: frame) }
        #else
        guard let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: frame)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
        #endif
    }
}

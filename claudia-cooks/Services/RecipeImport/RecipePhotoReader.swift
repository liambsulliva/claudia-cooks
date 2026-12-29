//
//  RecipePhotoReader.swift
//  claudia-cooks
//

import CoreImage
import Foundation
import ImageIO
import Vision

//* reads the text off a photo, and tries again with a cleaner picture when the first reading is poor
nonisolated enum RecipePhotoReader {
    struct Reading {
        var lines: [String] = []
        //* the letters Vision read, each counted by how sure it was
        var weight = 0.0
        var letters = 0

        var isPoor: Bool { letters < 120 || weight / Double(max(letters, 1)) < 0.6 }
    }

    private static let maximumSide = 5000
    //* a picture from a website can be too small for a clean first reading
    private static let smallSide = 800
    //* Vision shrinks a long screenshot until its text is gone, so it is read in parts of this height to its width
    private static let partHeight = 1.8
    private static let overlap = 0.15

    static func lines(in file: URL) throws -> [String] {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(source) > 0 else { throw RecipeImportError.unreadable }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let sides = [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight].compactMap { properties?[$0] as? Int }
        let (short, long) = (sides.min() ?? maximumSide, sides.max() ?? maximumSide)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: long > short * 2 ? min(long, maximumSide * 5) : min(long, maximumSide)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { throw RecipeImportError.unreadable }
        return try lines(in: image)
    }

    static func lines(in image: CGImage) throws -> [String] {
        guard let flat = flattened(image, on: 1) else { throw RecipeImportError.unreadable }
        let isSmall = min(flat.width, flat.height) < smallSide
        let page = isSmall ? enlarged(flat) ?? flat : flat
        var best = try reading(of: page)
        // each picture is made only when the ones before it read poorly
        let retries: [() -> CGImage?] = [
            { hasAlpha(image) ? flattened(image, on: 0) : nil },
            { isSmall ? nil : enlarged(page) },
            { evened(page) },
            { isSmall ? nil : enlarged(page).flatMap(evened) }
        ]
        for retry in retries where best.isPoor {
            try Task.checkCancellation()
            guard let picture = retry() else { continue }
            let next = try reading(of: picture)
            if next.weight > best.weight { best = next }
        }
        return best.lines.map(mendedFractions)
    }

    // MARK: - Reading

    private static func reading(of image: CGImage) throws -> Reading {
        let height = Int(Double(image.width) * partHeight)
        guard image.height > height * 3 / 2 else { return try recognize(image) { _ in true } }
        let step = Int(Double(height) * (1 - overlap))
        let margin = (height - step) / 2
        var whole = Reading()
        for top in stride(from: 0, to: image.height, by: step) {
            try Task.checkCancellation()
            let bottom = min(top + height, image.height)
            guard let part = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: bottom - top)) else { continue }
            // a line in the overlap belongs to the part whose half it is in
            let isFirst = top == 0, isLast = bottom == image.height
            let next = try recognize(part) { y in
                let place = Int(y * Double(bottom - top))
                return (isFirst || place >= margin) && (isLast || place < step + margin)
            }
            whole.lines += next.lines
            whole.weight += next.weight
            whole.letters += next.letters
            if isLast { break }
        }
        return whole
    }

    //* isKept gets the middle of each line, from 0 at the top to 1 at the bottom
    private static func recognize(_ image: CGImage, isKept: (Double) -> Bool) throws -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            throw RecipeImportError.unreadable
        }
        return (request.results ?? []).reduce(into: Reading()) { reading, line in
            guard isKept(1 - line.boundingBox.midY), let text = line.topCandidates(1).first else { return }
            let letters = text.string.count(where: \.isLetter)
            reading.lines.append(text.string)
            reading.letters += letters
            reading.weight += Double(letters) * Double(text.confidence)
        }
    }

    private static let joinedFraction = ModelPattern(#"(?<![\d/.,])([1-9])([1-7])/([2-8])(?![\d/])"#)

    //* Vision drops the space in 1 1/2, and 11/2 is no amount a recipe asks for
    static func mendedFractions(in line: String) -> String {
        joinedFraction.allGroups(in: line).reversed().reduce(into: line) { line, match in
            guard let whole = match.texts[1], let top = match.texts[2], let bottom = match.texts[3], top < bottom else { return }
            line.replaceSubrange(match.range, with: "\(whole) \(top)/\(bottom)")
        }
    }

    // MARK: - Pictures

    private static let context = CIContext()

    private static func hasAlpha(_ image: CGImage) -> Bool {
        ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    }

    //* a see-through picture reads as black on black, so it goes on plain paper first
    private static func flattened(_ image: CGImage, on paper: CGFloat) -> CGImage? {
        guard hasAlpha(image) || image.colorSpace?.model != .rgb || image.bitsPerComponent != 8 else { return image }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let canvas = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        canvas.setFillColor(CGColor(gray: paper, alpha: 1))
        canvas.fill(bounds)
        canvas.draw(image, in: bounds)
        return canvas.makeImage()
    }

    private static func enlarged(_ image: CGImage) -> CGImage? {
        let short = min(image.width, image.height)
        guard short < 1600, max(image.width, image.height) < maximumSide else { return nil }
        let picture = CIImage(cgImage: image).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: min(3, 2400 / Double(short))])
        return context.createCGImage(picture, from: picture.extent.integral)
    }

    //* divides a page by its own lighting, which takes shadows out and makes faint ink darker
    private static func evened(_ image: CGImage) -> CGImage? {
        let page = CIImage(cgImage: image)
        let reach = Double(min(image.width, image.height)) / 60
        let light = page.clampedToExtent()
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: reach])
            .applyingGaussianBlur(sigma: reach * 2)
            .cropped(to: page.extent)
        let even = light
            .applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: page])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.2])
            .cropped(to: page.extent)
        return context.createCGImage(even, from: page.extent)
    }
}

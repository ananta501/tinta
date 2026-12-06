import AppKit
import CoreGraphics

struct ImageAnalysisResult {
    let dominantEdgeColor: NSColor
    let isUniformEdgeBackground: Bool
    /// Tight content bounding box in CGImage pixel coordinates (origin at top-left).
    let contentCropRect: CGRect
    let originalPixelSize: CGSize
    var hasAlphaTransparency: Bool = false

    var isLightBackground: Bool {
        guard let rgb = dominantEdgeColor.usingColorSpace(.sRGB) else { return true }
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luminance > 0.55
    }
}

enum ImageAnalyzer {
    /// Analyzes a screenshot's perimeter pixels to infer its background fill color and tight content bounds for Auto-Balance.
    static func analyze(_ image: NSImage) -> ImageAnalysisResult {
        guard let cgImage = cgImage(from: image) else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: CGRect(origin: .zero, size: image.size),
                originalPixelSize: image.size
            )
        }

        let width = cgImage.width
        let height = cgImage.height
        let fullRect = CGRect(x: 0, y: 0, width: width, height: height)

        guard width >= 8, height >= 8 else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Note: In a standard unflipped CGBitmapContext, row 0 in memory corresponds to the TOP row of cgImage.
        // Inset slightly (2px) from absolute outer border in case window capture caught a 1px OS border ring.
        let insetSample = min(3, min(width, height) / 8)
        var buckets: [Int: (count: Int, rSum: Int, gSum: Int, bSum: Int)] = [:]
        var perimeterSamples: [(r: Int, g: Int, b: Int)] = []

        func recordPixel(x: Int, y: Int) {
            let idx = y * bytesPerRow + x * bytesPerPixel
            let a = Int(pixels[idx + 3])
            guard a > 200 else { return }
            let r = Int(pixels[idx])
            let g = Int(pixels[idx + 1])
            let b = Int(pixels[idx + 2])
            perimeterSamples.append((r, g, b))
            // Quantize to 5 bits per channel (8-unit bins) to group near-identical tones
            let key = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
            var entry = buckets[key] ?? (0, 0, 0, 0)
            entry.count += 1
            entry.rSum += r
            entry.gSum += g
            entry.bSum += b
            buckets[key] = entry
        }

        let xStep = max(1, width / 200)
        let yStep = max(1, height / 200)

        for x in stride(from: insetSample, to: width - insetSample, by: xStep) {
            recordPixel(x: x, y: insetSample)
            recordPixel(x: x, y: height - 1 - insetSample)
        }
        for y in stride(from: insetSample, to: height - insetSample, by: yStep) {
            recordPixel(x: insetSample, y: y)
            recordPixel(x: width - 1 - insetSample, y: y)
        }

        guard let bestBucket = buckets.values.max(by: { $0.count < $1.count }),
              bestBucket.count > 0,
              !perimeterSamples.isEmpty else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        let bgR = bestBucket.rSum / bestBucket.count
        let bgG = bestBucket.gSum / bestBucket.count
        let bgB = bestBucket.bSum / bestBucket.count

        let dominantColor = NSColor(
            srgbRed: CGFloat(bgR) / 255.0,
            green: CGFloat(bgG) / 255.0,
            blue: CGFloat(bgB) / 255.0,
            alpha: 1.0
        )

        // Check how uniform the perimeter is relative to the dominant edge color
        let toleranceSq = 26 * 26 * 3
        let matchingPerimeter = perimeterSamples.filter { s in
            let dr = s.r - bgR
            let dg = s.g - bgG
            let db = s.b - bgB
            return (dr * dr + dg * dg + db * db) <= toleranceSq
        }.count

        let uniformity = Double(matchingPerimeter) / Double(perimeterSamples.count)
        let isUniform = uniformity >= 0.62

        guard isUniform else {
            return ImageAnalysisResult(
                dominantEdgeColor: dominantColor,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        // Scan for tight content bounding box (ignoring up to 2px outer frame artifact)
        let borderSkip = min(2, min(width, height) / 16)
        let diffThresholdSq = 22 * 22 * 3

        func isForeground(x: Int, y: Int) -> Bool {
            let idx = y * bytesPerRow + x * bytesPerPixel
            let a = Int(pixels[idx + 3])
            if a < 200 { return false }
            let dr = Int(pixels[idx]) - bgR
            let dg = Int(pixels[idx + 1]) - bgG
            let db = Int(pixels[idx + 2]) - bgB
            return (dr * dr + dg * dg + db * db) > diffThresholdSq
        }

        var minX = width
        var maxX = 0
        var minY = height
        var maxY = 0

        // Require at least 2 foreground pixels in a row/col scan or check every pixel cleanly
        for y in borderSkip..<(height - borderSkip) {
            var rowHits = 0
            var rowMinX = width
            var rowMaxX = 0
            for x in borderSkip..<(width - borderSkip) {
                if isForeground(x: x, y: y) {
                    rowHits += 1
                    if x < rowMinX { rowMinX = x }
                    if x > rowMaxX { rowMaxX = x }
                }
            }
            if rowHits >= 2 {
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if rowMinX < minX { minX = rowMinX }
                if rowMaxX > maxX { maxX = rowMaxX }
            }
        }

        guard minX < maxX, minY < maxY else {
            return ImageAnalysisResult(
                dominantEdgeColor: dominantColor,
                isUniformEdgeBackground: true,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        let cropW = maxX - minX + 1
        let cropH = maxY - minY + 1

        // Sanity guard: don't collapse tiny flecks (< 15% of image area)
        if Double(cropW * cropH) < Double(width * height) * 0.06 {
            return ImageAnalysisResult(
                dominantEdgeColor: dominantColor,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: width, height: height)
            )
        }

        let cropRect = CGRect(x: minX, y: minY, width: cropW, height: cropH)
        return ImageAnalysisResult(
            dominantEdgeColor: dominantColor,
            isUniformEdgeBackground: true,
            contentCropRect: cropRect,
            originalPixelSize: CGSize(width: width, height: height)
        )
    }

    static func cgImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return cg
        }
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.cgImage
    }

    /// Generates a crisp 2x Retina sample screenshot with generous outer breathing room baked directly into the base image
    /// so it looks balanced even in Flush (`0px`) default mode with zero app padding.
    static func makeWelcomeSampleImage() -> NSImage {
        let width = 1320
        let height = 800
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        // Uniform soft Paper (#F1F2FF) outer backdrop so Auto-Balance detects uniform edge color cleanly
        ctx.setFillColor(NSColor(srgbRed: 0.945, green: 0.949, blue: 1.000, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let graphicsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsCtx

        // Spacious crisp-edge white card baked right into the base image (zero rounding, generous breathing room)
        let cardInsetX: CGFloat = 56
        let cardInsetY: CGFloat = 52
        let cardRect = NSRect(
            x: cardInsetX,
            y: cardInsetY,
            width: CGFloat(width) - cardInsetX * 2,
            height: CGFloat(height) - cardInsetY * 2
        )
        let cardPath = NSBezierPath(rect: cardRect)
        NSColor.white.setFill()
        cardPath.fill()
        NSColor(srgbRed: 0.83, green: 0.85, blue: 0.96, alpha: 1.0).setStroke()
        cardPath.lineWidth = 2.0
        cardPath.stroke()

        // Inner content block centered symmetrically inside the spacious white card
        let originX: CGFloat = cardRect.minX + 138
        let topY: CGFloat = cardRect.maxY - 96

        // Official tinta squircle icon avatar
        let avatarRect = NSRect(x: originX, y: topY - 84, width: 84, height: 84)
        let avatarClip = NSBezierPath(roundedRect: avatarRect, xRadius: 22, yRadius: 22)
        NSColor.white.setFill()
        avatarClip.fill()
        if let officialIcon = TintaBrandAssets.appIcon {
            NSGraphicsContext.saveGraphicsState()
            avatarClip.addClip()
            officialIcon.draw(in: avatarRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
        }
        NSColor(srgbRed: 0.549, green: 0.588, blue: 1.00, alpha: 0.35).setStroke()
        avatarClip.lineWidth = 2.0
        avatarClip.stroke()

        // Header title & handle
        let nameAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 31, weight: .heavy),
            .foregroundColor: NSColor(srgbRed: 0.043, green: 0.071, blue: 0.251, alpha: 1.0)
        ]
        ("tinta for macOS" as NSString).draw(at: NSPoint(x: originX + 106, y: topY - 46), withAttributes: nameAttr)

        let subAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 21, weight: .medium),
            .foregroundColor: NSColor(srgbRed: 0.36, green: 0.40, blue: 0.54, alpha: 1.0)
        ]
        ("@tinta · 100% Free · Zero Watermark" as NSString).draw(at: NSPoint(x: originX + 106, y: topY - 78), withAttributes: subAttr)

        // Body text
        let bodyAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 27, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.043, green: 0.071, blue: 0.251, alpha: 0.88)
        ]
        let line1 = "Point, click, mark it up — style any screenshot in seconds."
        let line2 = "Combine multiple captures in Paint Mode or draw solid shapes."
        (line1 as NSString).draw(at: NSPoint(x: originX, y: topY - 150), withAttributes: bodyAttr)
        (line2 as NSString).draw(at: NSPoint(x: originX, y: topY - 192), withAttributes: bodyAttr)

        // Code / Metrics preview pill box (Navy #0B1240)
        let codeBox = NSRect(x: originX, y: topY - 430, width: 930, height: 196)
        let codePath = NSBezierPath(roundedRect: codeBox, xRadius: 22, yRadius: 22)
        NSColor(srgbRed: 0.043, green: 0.071, blue: 0.251, alpha: 1.0).setFill()
        codePath.fill()

        let monoGreen: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.549, green: 0.588, blue: 1.00, alpha: 1.0)
        ]
        let monoLight: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 21, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.90, green: 0.92, blue: 1.00, alpha: 1.0)
        ]
        ("✓ Native Swift + CoreGraphics + VisionKit OCR" as NSString).draw(at: NSPoint(x: originX + 34, y: topY - 284), withAttributes: monoGreen)
        ("Contact: demo@tinta.app   IP: 192.168.1.42" as NSString).draw(at: NSPoint(x: originX + 34, y: topY - 334), withAttributes: monoLight)
        ("API_KEY: sk-live-9f8a7b6c5d4e3f2a1b0c9d8e" as NSString).draw(at: NSPoint(x: originX + 34, y: topY - 384), withAttributes: monoLight)

        // Subtle footer stats (Ink Blue #2B3BFF)
        let statAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.169, green: 0.231, blue: 1.00, alpha: 1.0)
        ]
        ("★ Try 'Auto-Redact' (⌘R), 'Copy Text OCR' (⇧⌘C), or draw Solid Shapes!" as NSString)
            .draw(at: NSPoint(x: originX, y: topY - 486), withAttributes: statAttr)

        NSGraphicsContext.restoreGraphicsState()

        let cgImg = ctx.makeImage()!
        let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: width / 2, height: height / 2))
        return nsImg
    }
}

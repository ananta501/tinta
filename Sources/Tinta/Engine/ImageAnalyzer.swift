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
    static let sharedSRGBColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Generates a lightweight thumbnail `NSImage` for UI lists (Recent Snaps) to avoid decoding 5K bitmaps in SwiftUI thumbnails.
    static func makeThumbnail(from image: NSImage, maxDimension: CGFloat = 140) -> NSImage {
        guard let cg = cgImage(from: image) else { return image }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let longest = max(w, h)
        guard longest > maxDimension, longest > 1 else { return image }
        let scale = maxDimension / longest
        let tw = max(1, Int((w * scale).rounded()))
        let th = max(1, Int((h * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: tw,
            height: th,
            bitsPerComponent: 8,
            bytesPerRow: tw * 4,
            space: sharedSRGBColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: tw, height: th))
        guard let thumbCG = ctx.makeImage() else { return image }
        return NSImage(cgImage: thumbCG, size: NSSize(width: CGFloat(tw) / 2.0, height: CGFloat(th) / 2.0))
    }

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

        let fullWidth = cgImage.width
        let fullHeight = cgImage.height
        let fullRect = CGRect(x: 0, y: 0, width: fullWidth, height: fullHeight)

        guard fullWidth >= 8, fullHeight >= 8 else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight)
            )
        }

        // Downsample oversized 4K/5K screenshots to <= 1280px before pixel scanning (<4 MB vs ~59 MB on 5K)
        // while keeping 1-2px UI card borders crisp so Auto-Balance never clips past subtle card frames.
        let maxSampleDim = 1280
        let longest = max(fullWidth, fullHeight)
        let sampleScale: CGFloat = (longest > maxSampleDim) ? (CGFloat(maxSampleDim) / CGFloat(longest)) : 1.0
        let width = max(8, Int((CGFloat(fullWidth) * sampleScale).rounded()))
        let height = max(8, Int((CGFloat(fullHeight) * sampleScale).rounded()))

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let ctx = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: sharedSRGBColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight)
            )
        }

        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Note: In a standard unflipped CGBitmapContext, row 0 in memory corresponds to the TOP row of cgImage.
        // Inset slightly from absolute outer border in case window capture caught a 1px OS border ring.
        let insetSample = min(2, min(width, height) / 8)
        var buckets: [Int: (count: Int, rSum: Int, gSum: Int, bSum: Int)] = [:]
        var perimeterSamples: [(r: Int, g: Int, b: Int)] = []
        var transparentSampleCount = 0

        pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }

            func recordPixel(x: Int, y: Int) {
                let idx = y * bytesPerRow + x * bytesPerPixel
                let a = Int(base[idx + 3])
                guard a > 200 else {
                    transparentSampleCount += 1
                    return
                }
                let r = Int(base[idx])
                let g = Int(base[idx + 1])
                let b = Int(base[idx + 2])
                perimeterSamples.append((r, g, b))
                let key = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
                var entry = buckets[key] ?? (0, 0, 0, 0)
                entry.count += 1
                entry.rSum += r
                entry.gSum += g
                entry.bSum += b
                buckets[key] = entry
            }

            let xStep = max(1, width / 160)
            let yStep = max(1, height / 160)

            for x in stride(from: insetSample, to: width - insetSample, by: xStep) {
                recordPixel(x: x, y: insetSample)
                recordPixel(x: x, y: height - 1 - insetSample)
            }
            for y in stride(from: insetSample, to: height - insetSample, by: yStep) {
                recordPixel(x: insetSample, y: y)
                recordPixel(x: width - 1 - insetSample, y: y)
            }
        }

        let hasAlphaTransparency = transparentSampleCount > 0

        guard let bestBucket = buckets.values.max(by: { $0.count < $1.count }),
              bestBucket.count > 0,
              !perimeterSamples.isEmpty else {
            return ImageAnalysisResult(
                dominantEdgeColor: .white,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight),
                hasAlphaTransparency: hasAlphaTransparency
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
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight),
                hasAlphaTransparency: hasAlphaTransparency
            )
        }

        // Scan inward from all 4 edges using unsafe buffer access so the entire interior is skipped.
        let borderSkip = min(2, min(width, height) / 16)
        // Use slightly tighter color sensitivity when downsampled so subtle 1-2px card borders are never washed out.
        let diffThresholdSq = (sampleScale < 0.99) ? (15 * 15 * 3) : (20 * 20 * 3)

        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1

        pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }

            @inline(__always)
            func isForeground(_ x: Int, _ y: Int) -> Bool {
                let idx = y * bytesPerRow + x * bytesPerPixel
                if Int(base[idx + 3]) < 200 { return false }
                let dr = Int(base[idx]) - bgR
                let dg = Int(base[idx + 1]) - bgG
                let db = Int(base[idx + 2]) - bgB
                return (dr * dr + dg * dg + db * db) > diffThresholdSq
            }

            // 1. Top-down for minY
            for y in borderSkip..<(height - borderSkip) {
                var hits = 0
                for x in borderSkip..<(width - borderSkip) {
                    if isForeground(x, y) {
                        hits += 1
                        if hits >= 2 { minY = y; break }
                    }
                }
                if minY < height { break }
            }
            guard minY < height else { return }

            // 2. Bottom-up for maxY
            for y in stride(from: height - 1 - borderSkip, through: minY, by: -1) {
                var hits = 0
                for x in borderSkip..<(width - borderSkip) {
                    if isForeground(x, y) {
                        hits += 1
                        if hits >= 2 { maxY = y; break }
                    }
                }
                if maxY >= 0 { break }
            }
            guard maxY >= minY else { return }

            // 3. Left-to-right within minY...maxY for minX
            for x in borderSkip..<(width - borderSkip) {
                var hits = 0
                for y in minY...maxY {
                    if isForeground(x, y) {
                        hits += 1
                        if hits >= 2 { minX = x; break }
                    }
                }
                if minX < width { break }
            }
            guard minX < width else { return }

            // 4. Right-to-left within minY...maxY for maxX
            for x in stride(from: width - 1 - borderSkip, through: minX, by: -1) {
                var hits = 0
                for y in minY...maxY {
                    if isForeground(x, y) {
                        hits += 1
                        if hits >= 2 { maxX = x; break }
                    }
                }
                if maxX >= 0 { break }
            }
        }

        guard minX < maxX, minY < maxY else {
            return ImageAnalysisResult(
                dominantEdgeColor: dominantColor,
                isUniformEdgeBackground: true,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight),
                hasAlphaTransparency: hasAlphaTransparency
            )
        }

        let cropW = maxX - minX + 1
        let cropH = maxY - minY + 1

        // Sanity guard: don't collapse tiny flecks (< 6% of image area)
        if Double(cropW * cropH) < Double(width * height) * 0.06 {
            return ImageAnalysisResult(
                dominantEdgeColor: dominantColor,
                isUniformEdgeBackground: false,
                contentCropRect: fullRect,
                originalPixelSize: CGSize(width: fullWidth, height: fullHeight),
                hasAlphaTransparency: hasAlphaTransparency
            )
        }

        let invScaleX = CGFloat(fullWidth) / CGFloat(width)
        let invScaleY = CGFloat(fullHeight) / CGFloat(height)
        let fullMinX = max(0, floor(CGFloat(minX) * invScaleX))
        let fullMinY = max(0, floor(CGFloat(minY) * invScaleY))
        let fullCropW = min(CGFloat(fullWidth) - fullMinX, ceil(CGFloat(cropW) * invScaleX))
        let fullCropH = min(CGFloat(fullHeight) - fullMinY, ceil(CGFloat(cropH) * invScaleY))
        let cropRect = CGRect(x: fullMinX, y: fullMinY, width: max(1, fullCropW), height: max(1, fullCropH))

        return ImageAnalysisResult(
            dominantEdgeColor: dominantColor,
            isUniformEdgeBackground: true,
            contentCropRect: cropRect,
            originalPixelSize: CGSize(width: fullWidth, height: fullHeight),
            hasAlphaTransparency: hasAlphaTransparency
        )
    }

    static func cgImage(from image: NSImage) -> CGImage? {
        if image.representations.count == 1,
           let bitmap = image.representations.first as? NSBitmapImageRep,
           let cg = bitmap.cgImage {
            return cg
        }
        var rect = CGRect(origin: .zero, size: image.size)
        if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return cg
        }
        let pxW = max(1, Int(image.size.width.rounded()))
        let pxH = max(1, Int(image.size.height.rounded()))
        if let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: pxW * 4,
            space: sharedSRGBColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            let gCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gCtx
            image.draw(in: NSRect(x: 0, y: 0, width: pxW, height: pxH))
            NSGraphicsContext.restoreGraphicsState()
            if let cg = ctx.makeImage() {
                return cg
            }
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

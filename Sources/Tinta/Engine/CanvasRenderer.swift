import AppKit
import CoreGraphics
import SwiftUI

struct PreviewCoordinateMapper {
    let fittedCanvasFrame: CGRect
    let canvasSize: CGSize
    let imageDrawRectQuartz: CGRect
    let cropRectPixels: CGRect
    let originalPixelSize: CGSize

    func sourceNormalized(fromLocalCanvasPoint pt: CGPoint) -> CGPoint {
        guard fittedCanvasFrame.width > 1, fittedCanvasFrame.height > 1,
              imageDrawRectQuartz.width > 1, imageDrawRectQuartz.height > 1,
              originalPixelSize.width > 1, originalPixelSize.height > 1 else {
            return CGPoint(x: 0.5, y: 0.5)
        }

        let scaleX = canvasSize.width / fittedCanvasFrame.width
        let scaleY = canvasSize.height / fittedCanvasFrame.height

        let canvasTopLeftX = pt.x * scaleX
        let canvasTopLeftY = pt.y * scaleY

        let imgTopLeftX = imageDrawRectQuartz.minX
        let imgTopLeftY = canvasSize.height - imageDrawRectQuartz.maxY

        let relX = (canvasTopLeftX - imgTopLeftX) / imageDrawRectQuartz.width
        let relY = (canvasTopLeftY - imgTopLeftY) / imageDrawRectQuartz.height

        let clampedRelX = min(1.0, max(0.0, relX))
        let clampedRelY = min(1.0, max(0.0, relY))

        let u = (cropRectPixels.minX + clampedRelX * cropRectPixels.width) / originalPixelSize.width
        let v = (cropRectPixels.minY + clampedRelY * cropRectPixels.height) / originalPixelSize.height
        return CGPoint(x: min(1.0, max(0.0, u)), y: min(1.0, max(0.0, v)))
    }

    func localCanvasPoint(fromSourceNormalized uv: CGPoint) -> CGPoint {
        guard canvasSize.width > 1, canvasSize.height > 1,
              cropRectPixels.width > 1, cropRectPixels.height > 1 else {
            return .zero
        }

        let relX = (uv.x * originalPixelSize.width - cropRectPixels.minX) / cropRectPixels.width
        let relY = (uv.y * originalPixelSize.height - cropRectPixels.minY) / cropRectPixels.height

        let imgTopLeftX = imageDrawRectQuartz.minX
        let imgTopLeftY = canvasSize.height - imageDrawRectQuartz.maxY

        let canvasX = imgTopLeftX + relX * imageDrawRectQuartz.width
        let canvasY = imgTopLeftY + relY * imageDrawRectQuartz.height

        let scaleX = fittedCanvasFrame.width / canvasSize.width
        let scaleY = fittedCanvasFrame.height / canvasSize.height
        return CGPoint(x: canvasX * scaleX, y: canvasY * scaleY)
    }
}

private final class WallpaperBlurCache: @unchecked Sendable {
    static let shared = WallpaperBlurCache()
    private let lock = NSLock()
    private weak var cachedNSImage: NSImage?
    private var cachedBlurKey: Int = -1
    private var cachedCGImage: CGImage?

    func blurredImage(for nsImage: NSImage, sourceCG: CGImage, blurKey: Int, builder: () -> CGImage?) -> CGImage {
        lock.lock()
        if cachedNSImage == nil {
            cachedCGImage = nil
        }
        if let cached = cachedNSImage, cached === nsImage, cachedBlurKey == blurKey, let hit = cachedCGImage {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let built = builder() ?? sourceCG
        lock.lock()
        cachedNSImage = nsImage
        cachedBlurKey = blurKey
        cachedCGImage = built
        lock.unlock()
        return built
    }

    func clear() {
        lock.lock()
        cachedNSImage = nil
        cachedBlurKey = -1
        cachedCGImage = nil
        lock.unlock()
    }
}

private struct BaseCardCacheKey: Equatable {
    let outW: Int
    let outH: Int
    let ignoreCropForEditing: Bool
    let forceOpaqueForJPEG: Bool
    let hasAlphaTransparency: Bool
    let isUniformEdgeBackground: Bool
    let dominantEdgeRGBA: UInt32
    let contentCropRect: CGRect
    let manualCropRect: CGRect?
    let backgroundMode: BackgroundMode
    let presetID: String
    let customAngle: Double
    let customStartRGBA: UInt32
    let customEndRGBA: UInt32
    let solidRGBA: UInt32
    let manualInsetRGBA: UInt32
    let wallpaperBlur: Double
    let wallpaperDim: Double
    let hasWallpaperImage: Bool
    let padding: Double
    let inset: Double
    let cornerRadius: Double
    let shadowIntensity: Double
    let imageScale: Double
    let autoBalance: Bool
    let useAutoInsetColor: Bool
    let aspectRatio: AspectRatioOption
    let windowChrome: WindowChromeStyle

    static func packNSColor(_ nsColor: NSColor) -> UInt32 {
        let ns = nsColor.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let r = UInt32(max(0, min(255, Int((ns.redComponent * 255).rounded()))))
        let g = UInt32(max(0, min(255, Int((ns.greenComponent * 255).rounded()))))
        let b = UInt32(max(0, min(255, Int((ns.blueComponent * 255).rounded()))))
        let a = UInt32(max(0, min(255, Int((ns.alphaComponent * 255).rounded()))))
        return (r << 24) | (g << 16) | (b << 8) | a
    }

    static func packColor(_ color: Color) -> UInt32 {
        packNSColor(NSColor(color))
    }

    init(
        outW: Int,
        outH: Int,
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        ignoreCropForEditing: Bool,
        forceOpaqueForJPEG: Bool
    ) {
        self.outW = outW
        self.outH = outH
        self.ignoreCropForEditing = ignoreCropForEditing
        self.forceOpaqueForJPEG = forceOpaqueForJPEG
        self.hasAlphaTransparency = analysis.hasAlphaTransparency
        self.isUniformEdgeBackground = analysis.isUniformEdgeBackground
        self.dominantEdgeRGBA = Self.packNSColor(analysis.dominantEdgeColor)
        self.contentCropRect = analysis.contentCropRect
        self.manualCropRect = settings.manualCropRectNormalized
        self.backgroundMode = settings.backgroundMode
        self.presetID = settings.selectedPreset.id
        self.customAngle = settings.customAngle
        self.customStartRGBA = Self.packColor(settings.customStartColor)
        self.customEndRGBA = Self.packColor(settings.customEndColor)
        self.solidRGBA = Self.packColor(settings.solidColor)
        self.manualInsetRGBA = Self.packColor(settings.manualInsetColor)
        self.wallpaperBlur = settings.wallpaperBlur
        self.wallpaperDim = settings.wallpaperDim
        self.hasWallpaperImage = (settings.wallpaperImage != nil)
        self.padding = settings.padding
        self.inset = settings.inset
        self.cornerRadius = settings.cornerRadius
        self.shadowIntensity = settings.shadowIntensity
        self.imageScale = settings.imageScale
        self.autoBalance = settings.autoBalance
        self.useAutoInsetColor = settings.useAutoInsetColor
        self.aspectRatio = settings.aspectRatio
        self.windowChrome = settings.windowChrome
    }
}

private final class StyledBaseCardCache: @unchecked Sendable {
    static let shared = StyledBaseCardCache()
    private let lock = NSLock()
    private weak var cachedSourceImage: NSImage?
    private weak var cachedWallpaperImage: NSImage?
    private var cachedKey: BaseCardCacheKey?
    private var cachedCGImage: CGImage?

    func lookup(sourceImage: NSImage, wallpaperImage: NSImage?, key: BaseCardCacheKey) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        if cachedSourceImage == nil {
            cachedCGImage = nil
            cachedKey = nil
            cachedWallpaperImage = nil
            return nil
        }
        guard let src = cachedSourceImage, src === sourceImage, cachedKey == key else { return nil }
        if key.hasWallpaperImage {
            guard let wp = wallpaperImage, let cachedWP = cachedWallpaperImage, cachedWP === wp else { return nil }
        }
        return cachedCGImage
    }

    func store(sourceImage: NSImage, wallpaperImage: NSImage?, key: BaseCardCacheKey, image: CGImage) {
        lock.lock()
        cachedSourceImage = sourceImage
        cachedWallpaperImage = wallpaperImage
        cachedKey = key
        cachedCGImage = image
        lock.unlock()
    }
}

private struct RedactionPatchKey: Hashable {
    let baseCropX: Int
    let baseCropY: Int
    let baseCropW: Int
    let baseCropH: Int
    let cropX: Int
    let cropY: Int
    let cropW: Int
    let cropH: Int
    let style: RedactStyle
    let strokeTenths: Int
    let cols: Int
    let rows: Int
}

private final class RedactionPatchCache: @unchecked Sendable {
    static let shared = RedactionPatchCache()
    private let lock = NSLock()
    private weak var cachedSourceImage: NSImage?
    private var entries: [RedactionPatchKey: CGImage] = [:]

    func lookup(sourceImage: NSImage, key: RedactionPatchKey) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let src = cachedSourceImage, src === sourceImage else {
            entries.removeAll()
            cachedSourceImage = nil
            return nil
        }
        return entries[key]
    }

    func store(sourceImage: NSImage, key: RedactionPatchKey, image: CGImage) {
        lock.lock()
        defer { lock.unlock() }
        if cachedSourceImage !== sourceImage {
            entries.removeAll()
            cachedSourceImage = sourceImage
        }
        if entries.count >= 24 {
            entries.removeAll()
        }
        entries[key] = image
    }
}

enum CanvasRenderer {
    static func render(
        sourceImage: NSImage,
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        annotations: [AnnotationItem] = [],
        ignoreCropForEditing: Bool = false,
        maxDimension: CGFloat? = nil
    ) -> NSImage? {
        guard let cgOutput = renderCGImage(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations,
            ignoreCropForEditing: ignoreCropForEditing,
            explicitScale: nil,
            maxDimension: maxDimension,
            forceOpaqueForJPEG: false
        ) else {
            return nil
        }
        return NSImage(
            cgImage: cgOutput,
            size: NSSize(width: cgOutput.width / 2, height: cgOutput.height / 2)
        )
    }

    static func renderPNGData(
        sourceImage: NSImage,
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        annotations: [AnnotationItem] = []
    ) -> Data? {
        guard let cgOutput = renderCGImage(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations,
            ignoreCropForEditing: false,
            explicitScale: settings.exportScale.factor,
            maxDimension: nil,
            forceOpaqueForJPEG: false
        ) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgOutput)
        let dpiDivisor: CGFloat = (settings.exportScale == .twoX) ? 2.0 : 1.0
        rep.size = NSSize(width: CGFloat(cgOutput.width) / dpiDivisor, height: CGFloat(cgOutput.height) / dpiDivisor)
        return rep.representation(using: .png, properties: [:])
    }

    static func renderExportData(
        sourceImage: NSImage,
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        annotations: [AnnotationItem] = []
    ) -> Data? {
        let isJPEG = (settings.exportFormat == .jpeg)
        guard let cgOutput = renderCGImage(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations,
            ignoreCropForEditing: false,
            explicitScale: settings.exportScale.factor,
            maxDimension: nil,
            forceOpaqueForJPEG: isJPEG
        ) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgOutput)
        let dpiDivisor: CGFloat = (settings.exportScale == .twoX) ? 2.0 : 1.0
        rep.size = NSSize(width: CGFloat(cgOutput.width) / dpiDivisor, height: CGFloat(cgOutput.height) / dpiDivisor)
        switch settings.exportFormat {
        case .png:
            return rep.representation(using: .png, properties: [:])
        case .jpeg:
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
        }
    }

    static func outputPixelDimensions(
        analysis: ImageAnalysisResult,
        settings: StyleSettings
    ) -> (width: Int, height: Int) {
        let geom = computeGeometry(
            analysis: analysis,
            settings: settings,
            ignoreCropForEditing: false,
            renderScale: settings.exportScale.factor
        )
        return (Int(geom.canvasSize.width.rounded()), Int(geom.canvasSize.height.rounded()))
    }

    static func coordinateMapper(
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        availableViewport: CGSize,
        zoomLevel: Double = 1.0,
        ignoreCropForEditing: Bool = false
    ) -> PreviewCoordinateMapper {
        let geom = computeGeometry(
            analysis: analysis,
            settings: settings,
            ignoreCropForEditing: ignoreCropForEditing,
            renderScale: 1.0
        )
        let maxW = max(120, availableViewport.width - 56)
        let maxH = max(120, availableViewport.height - 48)
        let baseScale = min(maxW / max(1, geom.canvasSize.width), maxH / max(1, geom.canvasSize.height))
        let zoomedScale = baseScale * CGFloat(max(0.4, min(4.0, zoomLevel)))
        let fitW = geom.canvasSize.width * zoomedScale
        let fitH = geom.canvasSize.height * zoomedScale
        let fitRect = CGRect(
            x: (availableViewport.width - fitW) / 2.0,
            y: (availableViewport.height - fitH) / 2.0,
            width: fitW,
            height: fitH
        )
        return PreviewCoordinateMapper(
            fittedCanvasFrame: fitRect,
            canvasSize: geom.canvasSize,
            imageDrawRectQuartz: geom.imageDrawRect,
            cropRectPixels: geom.cropRect,
            originalPixelSize: analysis.originalPixelSize
        )
    }

    /// Computes exact normalized [0...1] bounding box on `sourceImage` for a multi-line `.text` annotation
    /// (centered around `item.start`) using `item.fontSize`.
    static func textNormalizedBoundingBox(
        for item: AnnotationItem,
        analysis: ImageAnalysisResult,
        settings: StyleSettings
    ) -> CGRect {
        guard case .text(let content, let bgStyle) = item.kind else {
            return item.normalizedBoundingBox
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              analysis.originalPixelSize.width > 1,
              analysis.originalPixelSize.height > 1 else {
            return CGRect(x: item.start.x - 0.035, y: item.start.y - 0.022, width: 0.07, height: 0.044)
        }

        let userScale = max(0.25, min(2.0, CGFloat(settings.imageScale) / 100.0))
        let pxFactor = 2.0 * userScale
        let fontPx = max(12.0, CGFloat(item.fontSize) * pxFactor)
        let sz = measureTextBlock(trimmed, fontPx: fontPx)

        let hasPill = (bgStyle != .transparent)
        let padX = hasPill ? fontPx * 0.54 : fontPx * 0.20
        let padY = hasPill ? fontPx * 0.28 : fontPx * 0.14
        let totalPxW = (sz.width + padX * 2.0) / userScale
        let totalPxH = (sz.height + padY * 2.0) / userScale

        let normW = totalPxW / analysis.originalPixelSize.width
        let normH = totalPxH / analysis.originalPixelSize.height
        return CGRect(
            x: item.start.x - normW / 2.0,
            y: item.start.y - normH / 2.0,
            width: normW,
            height: normH
        )
    }

    /// Logical radius (in points) for a `.counter` Step badge given `strokeWidth` (`1...12`).
    /// Scales from a compact `8.5pt` radius (`17pt` diameter at `Size = 1`) up to `30.5pt` (`61pt` diameter at `Size = 12`).
    static func counterRadiusPoints(for strokeWidth: Double) -> CGFloat {
        let clamped = min(12.0, max(1.0, strokeWidth))
        return 6.5 + CGFloat(clamped) * 2.0
    }

    /// Exact normalized [0...1] bounding box on `sourceImage` for a `.counter` Step badge across all crops, scales & zoom levels.
    static func counterNormalizedBoundingBox(
        for item: AnnotationItem,
        analysis: ImageAnalysisResult,
        settings: StyleSettings
    ) -> CGRect {
        guard analysis.originalPixelSize.width > 1,
              analysis.originalPixelSize.height > 1 else {
            return CGRect(x: item.start.x - 0.02, y: item.start.y - 0.02, width: 0.04, height: 0.04)
        }
        let radiusSourcePx = counterRadiusPoints(for: item.strokeWidth) * 2.0
        let normRx = radiusSourcePx / analysis.originalPixelSize.width
        let normRy = radiusSourcePx / analysis.originalPixelSize.height
        return CGRect(
            x: item.start.x - normRx,
            y: item.start.y - normRy,
            width: normRx * 2.0,
            height: normRy * 2.0
        )
    }

    private static func measureTextBlock(_ text: String, fontPx: CGFloat) -> CGSize {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = fontPx * 0.10
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontPx, weight: .bold),
            .paragraphStyle: paragraph
        ]
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: 8000, height: 8000),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
        return CGSize(width: ceil(rect.width), height: ceil(rect.height))
    }

    // MARK: - CoreGraphics Pipeline

    private struct LayoutGeometry {
        let canvasSize: CGSize
        let cardRect: CGRect
        let imageDrawRect: CGRect
        let headerHeight: CGFloat
        let cornerRadius: CGFloat
        let shadowBlur: CGFloat
        let shadowOffsetY: CGFloat
        let shadowAlpha: CGFloat
        let cropRect: CGRect
    }

    private static func resolveCropRect(
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        ignoreCropForEditing: Bool
    ) -> CGRect {
        let full = CGRect(origin: .zero, size: analysis.originalPixelSize)
        if ignoreCropForEditing {
            return full
        }
        if let manual = settings.manualCropRectNormalized,
           manual.width > 0.02, manual.height > 0.02 {
            let origW = analysis.originalPixelSize.width
            let origH = analysis.originalPixelSize.height
            let pxRect = CGRect(
                x: floor(manual.minX * origW),
                y: floor(manual.minY * origH),
                width: max(8, ceil(manual.width * origW)),
                height: max(8, ceil(manual.height * origH))
            ).intersection(full)
            if !pxRect.isNull && pxRect.width >= 8 && pxRect.height >= 8 {
                return pxRect
            }
        }
        if settings.autoBalance && analysis.isUniformEdgeBackground {
            return analysis.contentCropRect
        }
        return full
    }

    private static func computeGeometry(
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        ignoreCropForEditing: Bool,
        renderScale: CGFloat
    ) -> LayoutGeometry {
        let cropRect = resolveCropRect(
            analysis: analysis,
            settings: settings,
            ignoreCropForEditing: ignoreCropForEditing
        )

        let pxPerPt: CGFloat = 2.0 * renderScale
        let contentW = cropRect.width * renderScale
        let contentH = cropRect.height * renderScale

        let innerInset = CGFloat(settings.inset) * pxPerPt
        let outerPadding = CGFloat(settings.padding) * pxPerPt
        let headerH: CGFloat = (settings.windowChrome == .none) ? 0 : (36.0 * pxPerPt)

        let unscaledCardW = contentW + innerInset * 2.0
        let unscaledCardH = contentH + innerInset * 2.0 + headerH

        let userScale = max(0.25, min(2.0, CGFloat(settings.imageScale) / 100.0))
        let cardW = unscaledCardW * userScale
        let cardH = unscaledCardH * userScale

        var canvasW = max(cardW + outerPadding * 2.0, cardW, 64)
        var canvasH = max(cardH + outerPadding * 2.0, cardH, 64)

        if let targetRatio = settings.aspectRatio.ratio {
            let currentRatio = canvasW / canvasH
            if currentRatio < targetRatio {
                canvasW = canvasH * targetRatio
            } else if currentRatio > targetRatio {
                canvasH = canvasW / targetRatio
            }
        }

        let cardX = (canvasW - cardW) / 2.0
        let cardY = (canvasH - cardH) / 2.0
        let cardRect = CGRect(x: cardX, y: cardY, width: cardW, height: cardH)

        let scaledInset = innerInset * userScale
        let scaledHeaderH = headerH * userScale

        let imgRect = CGRect(
            x: cardX + scaledInset,
            y: cardY + scaledInset,
            width: contentW * userScale,
            height: contentH * userScale
        )

        let maxRadius = min(cardW, cardH) / 2.0
        let radius = min(maxRadius, CGFloat(settings.cornerRadius) * pxPerPt * userScale)

        let normShadow = CGFloat(settings.shadowIntensity) / 100.0
        let shadowBlur = normShadow * 56.0 * pxPerPt
        let shadowOffsetY = -normShadow * 18.0 * pxPerPt
        let shadowAlpha = min(0.68, normShadow * 0.62)

        return LayoutGeometry(
            canvasSize: CGSize(width: ceil(canvasW), height: ceil(canvasH)),
            cardRect: cardRect,
            imageDrawRect: imgRect,
            headerHeight: scaledHeaderH,
            cornerRadius: radius,
            shadowBlur: shadowBlur,
            shadowOffsetY: shadowOffsetY,
            shadowAlpha: shadowAlpha,
            cropRect: cropRect
        )
    }

    private static func renderCGImage(
        sourceImage: NSImage,
        analysis: ImageAnalysisResult,
        settings: StyleSettings,
        annotations: [AnnotationItem],
        ignoreCropForEditing: Bool,
        explicitScale: CGFloat?,
        maxDimension: CGFloat?,
        forceOpaqueForJPEG: Bool
    ) -> CGImage? {
        guard let fullCG = ImageAnalyzer.cgImage(from: sourceImage) else { return nil }

        var renderScale: CGFloat = explicitScale ?? 1.0
        var geom = computeGeometry(
            analysis: analysis,
            settings: settings,
            ignoreCropForEditing: ignoreCropForEditing,
            renderScale: renderScale
        )
        if let cap = maxDimension {
            let longest = max(geom.canvasSize.width, geom.canvasSize.height)
            if longest > cap {
                renderScale *= (cap / longest)
                geom = computeGeometry(
                    analysis: analysis,
                    settings: settings,
                    ignoreCropForEditing: ignoreCropForEditing,
                    renderScale: renderScale
                )
            }
        }

        let outW = max(1, Int(geom.canvasSize.width))
        let outH = max(1, Int(geom.canvasSize.height))

        guard let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: outW * 4,
                space: ImageAnalyzer.sharedSRGBColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(outW), height: CGFloat(outH))
        let userScale = max(0.25, min(2.0, CGFloat(settings.imageScale) / 100.0))

        // Fast path: if no card-clipped annotations (redactions/spotlights) exist, reuse cached base card (Background + Shadow + Card + Chrome)
        // so dragging arrows/shapes/text or drawing freehand strokes skips shadow & background passes completely.
        let hasCardClippedAnnotations = !ignoreCropForEditing && annotations.contains { item in
            switch item.kind {
            case .redact, .spotlight: return true
            default: return false
            }
        }
        let baseCacheKey = BaseCardCacheKey(
            outW: outW,
            outH: outH,
            analysis: analysis,
            settings: settings,
            ignoreCropForEditing: ignoreCropForEditing,
            forceOpaqueForJPEG: forceOpaqueForJPEG
        )
        if !hasCardClippedAnnotations,
           let cachedBase = StyledBaseCardCache.shared.lookup(
               sourceImage: sourceImage,
               wallpaperImage: settings.wallpaperImage,
               key: baseCacheKey
           ) {
            ctx.clear(canvasRect)
            ctx.draw(cachedBase, in: canvasRect)
            if !annotations.isEmpty && !ignoreCropForEditing {
                drawVectorAnnotations(
                    annotations,
                    in: ctx,
                    geom: geom,
                    originalPixelSize: analysis.originalPixelSize,
                    userScale: userScale,
                    renderScale: renderScale
                )
            }
            return ctx.makeImage()
        }

        // Start completely transparent (`alpha = 0`)
        ctx.clear(canvasRect)

        // 1. Background (leaves alpha = 0 when `settings.backgroundMode == .transparent` unless JPEG requires opaque backdrop)
        drawBackground(
            in: ctx,
            rect: canvasRect,
            settings: settings,
            colorSpace: ImageAnalyzer.sharedSRGBColorSpace,
            renderScale: renderScale,
            forceOpaqueForJPEG: forceOpaqueForJPEG
        )

        // 2. Crop & Card Fill
        let fullPixelBounds = CGRect(origin: .zero, size: analysis.originalPixelSize)
        let croppedCG: CGImage
        if geom.cropRect != fullPixelBounds,
           let sub = fullCG.cropping(to: geom.cropRect) {
            croppedCG = sub
        } else {
            croppedCG = fullCG
        }

        let cardFillNSColor: NSColor = settings.useAutoInsetColor
            ? analysis.dominantEdgeColor
            : (NSColor(settings.manualInsetColor).usingColorSpace(.sRGB) ?? .white)

        let cardPath = CGPath(
            roundedRect: geom.cardRect,
            cornerWidth: geom.cornerRadius,
            cornerHeight: geom.cornerRadius,
            transform: nil
        )

        // When rendering a transparent Paint Board (`hasAlphaTransparency == true` with 0px inset & no window chrome),
        // preserve internal alpha (`alpha = 0`) between placed screenshots so Clear & Gradient backgrounds shine through!
        let preserveInternalAlpha = analysis.hasAlphaTransparency && settings.inset <= 0.5 && settings.windowChrome == .none

        // 3. Multi-pass Drop Shadow (renders clean RGBA alpha shadow even on transparent canvas!)
        let drewImageWithAlphaShadow = preserveInternalAlpha && geom.shadowAlpha > 0.005
        if geom.shadowAlpha > 0.005 {
            if preserveInternalAlpha {
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: geom.shadowOffsetY),
                    blur: geom.shadowBlur,
                    color: NSColor(calibratedWhite: 0.0, alpha: geom.shadowAlpha).cgColor
                )
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.addPath(cardPath)
                ctx.clip()
                ctx.draw(croppedCG, in: geom.imageDrawRect)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            } else {
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: geom.shadowOffsetY),
                    blur: geom.shadowBlur,
                    color: NSColor(calibratedWhite: 0.0, alpha: geom.shadowAlpha).cgColor
                )
                ctx.addPath(cardPath)
                ctx.setFillColor(cardFillNSColor.cgColor)
                ctx.fillPath()
                ctx.restoreGState()

                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: geom.shadowOffsetY * 0.28),
                    blur: max(2.0, geom.shadowBlur * 0.22),
                    color: NSColor(calibratedWhite: 0.0, alpha: geom.shadowAlpha * 0.45).cgColor
                )
                ctx.addPath(cardPath)
                ctx.setFillColor(cardFillNSColor.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // 4. Card Content + Redactions + Spotlight + Optional Window Chrome
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()

        if !preserveInternalAlpha {
            ctx.setFillColor(cardFillNSColor.cgColor)
            ctx.fill(geom.cardRect)
        }

        if !drewImageWithAlphaShadow {
            ctx.draw(croppedCG, in: geom.imageDrawRect)
        }

        if hasCardClippedAnnotations {
            drawRedactions(
                annotations,
                sourceImage: sourceImage,
                in: ctx,
                croppedCG: croppedCG,
                geom: geom,
                originalPixelSize: analysis.originalPixelSize,
                userScale: userScale,
                renderScale: renderScale
            )

            drawSpotlights(
                annotations,
                in: ctx,
                geom: geom,
                originalPixelSize: analysis.originalPixelSize,
                userScale: userScale,
                renderScale: renderScale
            )
        }

        if settings.windowChrome != .none && geom.headerHeight > 0 {
            drawWindowChrome(
                in: ctx,
                cardRect: geom.cardRect,
                headerHeight: geom.headerHeight,
                style: settings.windowChrome
            )
        }

        ctx.restoreGState()

        // 5. Crisp Hairline Rim
        if geom.cornerRadius > 0 || settings.padding > 0 {
            ctx.saveGState()
            ctx.addPath(cardPath)
            ctx.setLineWidth(max(1.0, 1.2 * renderScale))
            let rimColor = (settings.backgroundMode == .transparent)
                ? NSColor(calibratedWhite: 0.5, alpha: 0.24).cgColor
                : NSColor(calibratedWhite: 1.0, alpha: 0.18).cgColor
            ctx.setStrokeColor(rimColor)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Snapshot pre-annotation base card for instant reuse on subsequent vector annotation edits.
        if !hasCardClippedAnnotations, let baseSnapshot = ctx.makeImage() {
            StyledBaseCardCache.shared.store(
                sourceImage: sourceImage,
                wallpaperImage: settings.wallpaperImage,
                key: baseCacheKey,
                image: baseSnapshot
            )
        }

        // 6. Vector Callouts (Arrows, Shapes, Step Counters, Multi-line Text) above card
        if !annotations.isEmpty && !ignoreCropForEditing {
            drawVectorAnnotations(
                annotations,
                in: ctx,
                geom: geom,
                originalPixelSize: analysis.originalPixelSize,
                userScale: userScale,
                renderScale: renderScale
            )
        }

        return ctx.makeImage()
    }

    // MARK: - Coordinate Mapping Helpers

    private static func quartzPoint(
        from uv: CGPoint,
        geom: LayoutGeometry,
        originalPixelSize: CGSize
    ) -> CGPoint {
        let relX = (uv.x * originalPixelSize.width - geom.cropRect.minX) / max(1.0, geom.cropRect.width)
        let relY = (uv.y * originalPixelSize.height - geom.cropRect.minY) / max(1.0, geom.cropRect.height)
        return CGPoint(
            x: geom.imageDrawRect.minX + relX * geom.imageDrawRect.width,
            y: geom.imageDrawRect.maxY - relY * geom.imageDrawRect.height
        )
    }

    private static func quartzRect(
        from a: CGPoint,
        _ b: CGPoint,
        geom: LayoutGeometry,
        originalPixelSize: CGSize
    ) -> CGRect {
        let p1 = quartzPoint(from: a, geom: geom, originalPixelSize: originalPixelSize)
        let p2 = quartzPoint(from: b, geom: geom, originalPixelSize: originalPixelSize)
        return CGRect(
            x: min(p1.x, p2.x),
            y: min(p1.y, p2.y),
            width: abs(p2.x - p1.x),
            height: abs(p2.y - p1.y)
        )
    }

    // MARK: - Spotlight / Focus Overlay

    private static func drawSpotlights(
        _ annotations: [AnnotationItem],
        in ctx: CGContext,
        geom: LayoutGeometry,
        originalPixelSize: CGSize,
        userScale: CGFloat,
        renderScale: CGFloat
    ) {
        let spotlights = annotations.filter {
            if case .spotlight = $0.kind { return true }
            return false
        }
        guard !spotlights.isEmpty else { return }
        let pxFactor = 2.0 * renderScale * userScale

        var validPaths: [CGPath] = []
        for item in spotlights {
            let box = quartzRect(from: item.start, item.end, geom: geom, originalPixelSize: originalPixelSize)
            guard box.width >= 4, box.height >= 4 else { continue }
            let corner = min(min(box.width, box.height) * 0.18, 12.0 * pxFactor)
            validPaths.append(CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil))
        }
        guard !validPaths.isEmpty else { return }

        // Dim everything inside `cardRect` OUTSIDE the union of spotlight cutouts
        // (uses a transparency layer with `.clear` punch-out so overlapping spotlights never cancel each other out).
        ctx.saveGState()
        ctx.beginTransparencyLayer(in: geom.cardRect, auxiliaryInfo: nil)
        ctx.setFillColor(NSColor(calibratedWhite: 0.0, alpha: 0.52).cgColor)
        ctx.fill(geom.cardRect)
        ctx.setBlendMode(.clear)
        for sp in validPaths {
            ctx.addPath(sp)
            ctx.fillPath()
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()

        // Crisp subtle highlight ring around each spotlight window
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.78).cgColor)
        ctx.setLineWidth(max(1.5, 1.8 * pxFactor))
        for sp in validPaths {
            ctx.addPath(sp)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: - Secure High-Contrast Redaction Engine (Pixelate, Blur, Solid)

    private static func drawRedactions(
        _ annotations: [AnnotationItem],
        sourceImage: NSImage,
        in ctx: CGContext,
        croppedCG: CGImage,
        geom: LayoutGeometry,
        originalPixelSize: CGSize,
        userScale: CGFloat,
        renderScale: CGFloat
    ) {
        let pxFactor = 2.0 * renderScale * userScale

        for item in annotations {
            guard case .redact(let style) = item.kind else { continue }
            let rRect = quartzRect(from: item.start, item.end, geom: geom, originalPixelSize: originalPixelSize)
            guard rRect.width >= 3, rRect.height >= 3 else { continue }
            let corner = min(min(rRect.width, rRect.height) * 0.22, 7.0 * pxFactor)
            let path = CGPath(roundedRect: rRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

            let visibleRect = rRect.intersection(geom.imageDrawRect)
            let hasVisibleImageSlice = !visibleRect.isNull && visibleRect.width >= 2.0 && visibleRect.height >= 2.0
            let subCropRect: CGRect
            if hasVisibleImageSlice {
                let normMinX = max(0.0, min(1.0, (visibleRect.minX - geom.imageDrawRect.minX) / max(1.0, geom.imageDrawRect.width)))
                let normMaxX = max(0.0, min(1.0, (visibleRect.maxX - geom.imageDrawRect.minX) / max(1.0, geom.imageDrawRect.width)))
                let normMinYTop = max(0.0, min(1.0, (geom.imageDrawRect.maxY - visibleRect.maxY) / max(1.0, geom.imageDrawRect.height)))
                let normMaxYTop = max(0.0, min(1.0, (geom.imageDrawRect.maxY - visibleRect.minY) / max(1.0, geom.imageDrawRect.height)))
                subCropRect = CGRect(
                    x: floor(normMinX * CGFloat(croppedCG.width)),
                    y: floor(normMinYTop * CGFloat(croppedCG.height)),
                    width: max(2.0, ceil((normMaxX - normMinX) * CGFloat(croppedCG.width))),
                    height: max(2.0, ceil((normMaxYTop - normMinYTop) * CGFloat(croppedCG.height)))
                ).intersection(CGRect(x: 0, y: 0, width: croppedCG.width, height: croppedCG.height))
            } else {
                subCropRect = .null
            }

            switch style {
            case .pixelate:
                let tileLogicalPt = max(6.0, 3.5 + CGFloat(item.strokeWidth) * 1.8)
                let tileSourcePx = max(6.0, tileLogicalPt * 2.0)
                let cols = max(2, Int(ceil(max(1.0, subCropRect.width) / tileSourcePx)))
                let rows = max(1, Int(ceil(max(1.0, subCropRect.height) / tileSourcePx)))

                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()

                if hasVisibleImageSlice,
                   !subCropRect.isNull,
                   subCropRect.width >= 2,
                   subCropRect.height >= 2 {
                    let patchKey = RedactionPatchKey(
                        baseCropX: Int(geom.cropRect.origin.x.rounded()),
                        baseCropY: Int(geom.cropRect.origin.y.rounded()),
                        baseCropW: Int(geom.cropRect.width.rounded()),
                        baseCropH: Int(geom.cropRect.height.rounded()),
                        cropX: Int(subCropRect.origin.x),
                        cropY: Int(subCropRect.origin.y),
                        cropW: Int(subCropRect.width),
                        cropH: Int(subCropRect.height),
                        style: .pixelate,
                        strokeTenths: Int((item.strokeWidth * 10.0).rounded()),
                        cols: cols,
                        rows: rows
                    )
                    let mosaicCG: CGImage?
                    if let hit = RedactionPatchCache.shared.lookup(sourceImage: sourceImage, key: patchKey) {
                        mosaicCG = hit
                    } else if let patchCG = croppedCG.cropping(to: subCropRect),
                              let built = makeScrambledMosaicCGImage(patchCG, cols: cols, rows: rows) {
                        RedactionPatchCache.shared.store(sourceImage: sourceImage, key: patchKey, image: built)
                        mosaicCG = built
                    } else {
                        mosaicCG = nil
                    }
                    if let mosaicCG {
                        ctx.interpolationQuality = .none
                        ctx.draw(mosaicCG, in: visibleRect)
                        ctx.interpolationQuality = .high
                    }
                }
                ctx.restoreGState()

                if hasVisibleImageSlice {
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.setLineWidth(max(1.0, 1.0 * renderScale))
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.5, alpha: 0.28).cgColor)
                    ctx.strokePath()
                    ctx.restoreGState()
                }

            case .blur:
                let strength = max(2.0, CGFloat(item.strokeWidth) * 1.6)
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()

                if hasVisibleImageSlice,
                   !subCropRect.isNull,
                   subCropRect.width >= 2,
                   subCropRect.height >= 2 {
                    let patchKey = RedactionPatchKey(
                        baseCropX: Int(geom.cropRect.origin.x.rounded()),
                        baseCropY: Int(geom.cropRect.origin.y.rounded()),
                        baseCropW: Int(geom.cropRect.width.rounded()),
                        baseCropH: Int(geom.cropRect.height.rounded()),
                        cropX: Int(subCropRect.origin.x),
                        cropY: Int(subCropRect.origin.y),
                        cropW: Int(subCropRect.width),
                        cropH: Int(subCropRect.height),
                        style: .blur,
                        strokeTenths: Int((item.strokeWidth * 10.0).rounded()),
                        cols: 0,
                        rows: 0
                    )
                    let blurredPatch: CGImage?
                    if let hit = RedactionPatchCache.shared.lookup(sourceImage: sourceImage, key: patchKey) {
                        blurredPatch = hit
                    } else if let patchCG = croppedCG.cropping(to: subCropRect),
                              let built = makePureCGBlurredImage(patchCG, downsampleFactor: max(4.0, strength * 2.4), passes: 3) {
                        RedactionPatchCache.shared.store(sourceImage: sourceImage, key: patchKey, image: built)
                        blurredPatch = built
                    } else {
                        blurredPatch = nil
                    }
                    if let blurredPatch {
                        ctx.interpolationQuality = .high
                        ctx.draw(blurredPatch, in: visibleRect.insetBy(dx: -4.0 * renderScale, dy: -4.0 * renderScale))
                        ctx.setFillColor(NSColor(calibratedWhite: 0.5, alpha: 0.14).cgColor)
                        ctx.fill(visibleRect)
                    }
                }
                ctx.restoreGState()

                if hasVisibleImageSlice {
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.setLineWidth(max(1.0, 1.0 * renderScale))
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.55, alpha: 0.30).cgColor)
                    ctx.strokePath()
                    ctx.restoreGState()
                }

            case .solid:
                ctx.saveGState()
                ctx.addPath(path)
                ctx.setFillColor(item.nsColor.cgColor)
                ctx.fillPath()
                ctx.restoreGState()

                let lum = 0.2126 * item.colorR + 0.7152 * item.colorG + 0.0722 * item.colorB
                let rimWhite: CGFloat = (lum < 0.35) ? 1.0 : 0.0
                ctx.saveGState()
                ctx.addPath(path)
                ctx.setLineWidth(max(1.0, 1.2 * renderScale))
                ctx.setStrokeColor(NSColor(calibratedWhite: rimWhite, alpha: 0.24).cgColor)
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    private static func makeScrambledMosaicCGImage(_ patchCG: CGImage, cols: Int, rows: Int) -> CGImage? {
        let cs = ImageAnalyzer.sharedSRGBColorSpace
        // Downsample directly to the tiny (cols x rows) mosaic grid in C++/CoreGraphics (~100x less memory & CPU than full-res loop).
        var gridPixels = [UInt8](repeating: 0, count: rows * cols * 4)
        guard let gridCtx = CGContext(
            data: &gridPixels,
            width: cols,
            height: rows,
            bitsPerComponent: 8,
            bytesPerRow: cols * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        gridCtx.interpolationQuality = .medium
        gridCtx.draw(patchCG, in: CGRect(x: 0, y: 0, width: cols, height: rows))

        var outPixels = [UInt8](repeating: 0, count: rows * cols * 4)
        for r in 0..<rows {
            for c in 0..<cols {
                let h = UInt32(truncatingIfNeeded: (c &* 73856093) ^ (r &* 19349663) ^ 0x9E3779B9)
                let jitterCol = min(cols - 1, max(0, c + Int(h % 3) - 1))
                let jitterRow = min(rows - 1, max(0, r + Int((h >> 4) % 3) - 1))

                let srcIdx = (jitterRow * cols + jitterCol) * 4
                let outIdx = (r * cols + c) * 4
                let avgA = Int(gridPixels[srcIdx + 3])
                if avgA <= 4 {
                    outPixels[outIdx] = 0
                    outPixels[outIdx + 1] = 0
                    outPixels[outIdx + 2] = 0
                    outPixels[outIdx + 3] = 0
                } else {
                    let rawDelta = Int((h >> 8) % 33) - 16
                    let scaledDelta = (rawDelta * avgA) / 255
                    outPixels[outIdx]     = UInt8(min(avgA, max(0, Int(gridPixels[srcIdx]) + scaledDelta)))
                    outPixels[outIdx + 1] = UInt8(min(avgA, max(0, Int(gridPixels[srcIdx + 1]) + scaledDelta)))
                    outPixels[outIdx + 2] = UInt8(min(avgA, max(0, Int(gridPixels[srcIdx + 2]) + scaledDelta)))
                    outPixels[outIdx + 3] = UInt8(avgA)
                }
            }
        }

        guard let outCtx = CGContext(
            data: &outPixels,
            width: cols,
            height: rows,
            bitsPerComponent: 8,
            bytesPerRow: cols * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        return outCtx.makeImage()
    }

    private static func makePureCGBlurredImage(_ cgImage: CGImage, downsampleFactor: CGFloat, passes: Int) -> CGImage? {
        let cs = ImageAnalyzer.sharedSRGBColorSpace
        let origW = max(4, cgImage.width)
        let origH = max(4, cgImage.height)
        let smallW = max(3, Int(CGFloat(origW) / max(2.0, downsampleFactor)))
        let smallH = max(3, Int(CGFloat(origH) / max(2.0, downsampleFactor)))

        var current: CGImage = cgImage
        for _ in 0..<max(1, passes) {
            guard let downCtx = CGContext(
                data: nil, width: smallW, height: smallH,
                bitsPerComponent: 8, bytesPerRow: smallW * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { break }
            downCtx.interpolationQuality = .high
            downCtx.draw(current, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
            guard let downImg = downCtx.makeImage() else { break }

            let midW = max(smallW + 2, min(origW, smallW * 2))
            let midH = max(smallH + 2, min(origH, smallH * 2))
            guard let upCtx = CGContext(
                data: nil, width: midW, height: midH,
                bitsPerComponent: 8, bytesPerRow: midW * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { break }
            upCtx.interpolationQuality = .high
            upCtx.draw(downImg, in: CGRect(x: 0, y: 0, width: midW, height: midH))
            if let upImg = upCtx.makeImage() {
                current = upImg
            }
        }
        return current
    }

    // MARK: - Vector Annotations Rendering (Arrows, Shapes, Counters, Multi-line Text)

    private static func drawVectorAnnotations(
        _ annotations: [AnnotationItem],
        in ctx: CGContext,
        geom: LayoutGeometry,
        originalPixelSize: CGSize,
        userScale: CGFloat,
        renderScale: CGFloat
    ) {
        let pxFactor = 2.0 * renderScale * userScale

        for item in annotations {
            switch item.kind {
            case .redact, .spotlight:
                continue

            case .arrow:
                let startPt = quartzPoint(from: item.start, geom: geom, originalPixelSize: originalPixelSize)
                let endPt = quartzPoint(from: item.end, geom: geom, originalPixelSize: originalPixelSize)
                let dx = endPt.x - startPt.x
                let dy = endPt.y - startPt.y
                let dist = hypot(dx, dy)
                guard dist >= 4 else { continue }

                let strokeW = max(1.5, CGFloat(item.strokeWidth) * pxFactor)
                let headLen = min(dist * 0.72, max(strokeW * 3.8, 12.0 * pxFactor))
                let headAngle: CGFloat = .pi / 6.2
                let angle = atan2(dy, dx)

                let shaftLen = max(0.0, dist - headLen * 0.62)
                let shaftEnd = CGPoint(
                    x: startPt.x + cos(angle) * shaftLen,
                    y: startPt.y + sin(angle) * shaftLen
                )

                let wing1 = CGPoint(
                    x: endPt.x - headLen * cos(angle - headAngle),
                    y: endPt.y - headLen * sin(angle - headAngle)
                )
                let wing2 = CGPoint(
                    x: endPt.x - headLen * cos(angle + headAngle),
                    y: endPt.y - headLen * sin(angle + headAngle)
                )

                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -2.0 * renderScale),
                    blur: 5.0 * renderScale,
                    color: NSColor(calibratedWhite: 0.0, alpha: 0.32).cgColor
                )
                if shaftLen > 1.0 {
                    ctx.setStrokeColor(item.nsColor.cgColor)
                    ctx.setLineWidth(strokeW)
                    ctx.setLineCap(.round)
                    ctx.move(to: startPt)
                    ctx.addLine(to: shaftEnd)
                    ctx.strokePath()
                }

                ctx.setFillColor(item.nsColor.cgColor)
                ctx.move(to: endPt)
                ctx.addLine(to: wing1)
                ctx.addLine(to: wing2)
                ctx.closePath()
                ctx.fillPath()
                ctx.restoreGState()

            case .shape(let shapeKind, let fillStyle):
                let strokeW = max(1.5, CGFloat(item.strokeWidth) * pxFactor)

                if shapeKind == .line {
                    let startPt = quartzPoint(from: item.start, geom: geom, originalPixelSize: originalPixelSize)
                    let endPt = quartzPoint(from: item.end, geom: geom, originalPixelSize: originalPixelSize)
                    guard hypot(endPt.x - startPt.x, endPt.y - startPt.y) >= 3 else { continue }
                    ctx.saveGState()
                    ctx.setShadow(
                        offset: CGSize(width: 0, height: -2.0 * renderScale),
                        blur: 4.0 * renderScale,
                        color: NSColor(calibratedWhite: 0.0, alpha: 0.25).cgColor
                    )
                    ctx.setStrokeColor(item.nsColor.cgColor)
                    ctx.setLineWidth(strokeW)
                    ctx.setLineCap(.round)
                    ctx.move(to: startPt)
                    ctx.addLine(to: endPt)
                    ctx.strokePath()
                    ctx.restoreGState()
                    continue
                }

                let box = quartzRect(from: item.start, item.end, geom: geom, originalPixelSize: originalPixelSize)
                guard box.width >= 3, box.height >= 3 else { continue }

                let path: CGPath
                switch shapeKind {
                case .rectangle:
                    let corner = min(min(box.width, box.height) * 0.2, 10.0 * pxFactor)
                    path = CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)
                case .circle:
                    path = CGPath(ellipseIn: box, transform: nil)
                case .triangle:
                    let tri = CGMutablePath()
                    tri.move(to: CGPoint(x: box.midX, y: box.maxY))
                    tri.addLine(to: CGPoint(x: box.maxX, y: box.minY))
                    tri.addLine(to: CGPoint(x: box.minX, y: box.minY))
                    tri.closeSubpath()
                    path = tri
                case .diamond:
                    let dia = CGMutablePath()
                    dia.move(to: CGPoint(x: box.midX, y: box.maxY))
                    dia.addLine(to: CGPoint(x: box.maxX, y: box.midY))
                    dia.addLine(to: CGPoint(x: box.midX, y: box.minY))
                    dia.addLine(to: CGPoint(x: box.minX, y: box.midY))
                    dia.closeSubpath()
                    path = dia
                case .line:
                    continue
                }

                ctx.saveGState()
                ctx.setLineJoin(.round)
                ctx.setLineCap(.round)

                switch fillStyle {
                case .solid:
                    ctx.setShadow(
                        offset: CGSize(width: 0, height: -2.0 * renderScale),
                        blur: 5.0 * renderScale,
                        color: NSColor(calibratedWhite: 0.0, alpha: 0.28).cgColor
                    )
                    ctx.addPath(path)
                    ctx.setFillColor(item.nsColor.cgColor)
                    ctx.fillPath()

                case .tint:
                    ctx.addPath(path)
                    ctx.setFillColor(item.nsColor.withAlphaComponent(0.20).cgColor)
                    ctx.fillPath()
                    ctx.setShadow(
                        offset: CGSize(width: 0, height: -2.0 * renderScale),
                        blur: 4.0 * renderScale,
                        color: NSColor(calibratedWhite: 0.0, alpha: 0.25).cgColor
                    )
                    ctx.addPath(path)
                    ctx.setStrokeColor(item.nsColor.cgColor)
                    ctx.setLineWidth(strokeW)
                    ctx.strokePath()

                case .outline:
                    ctx.setShadow(
                        offset: CGSize(width: 0, height: -2.0 * renderScale),
                        blur: 4.0 * renderScale,
                        color: NSColor(calibratedWhite: 0.0, alpha: 0.25).cgColor
                    )
                    ctx.addPath(path)
                    ctx.setStrokeColor(item.nsColor.cgColor)
                    ctx.setLineWidth(strokeW)
                    ctx.strokePath()
                }
                ctx.restoreGState()

            case .freehand(let points, let brushStyle):
                guard points.count >= 2 else { continue }
                let qPoints = points.map { quartzPoint(from: $0, geom: geom, originalPixelSize: originalPixelSize) }
                let path = CGMutablePath()
                path.move(to: qPoints[0])
                if qPoints.count == 2 {
                    path.addLine(to: qPoints[1])
                } else {
                    for i in 1..<(qPoints.count - 1) {
                        let mid = CGPoint(
                            x: (qPoints[i].x + qPoints[i + 1].x) * 0.5,
                            y: (qPoints[i].y + qPoints[i + 1].y) * 0.5
                        )
                        path.addQuadCurve(to: mid, control: qPoints[i])
                    }
                    path.addLine(to: qPoints[qPoints.count - 1])
                }

                let baseStroke = max(1.5, CGFloat(item.strokeWidth) * pxFactor)
                ctx.saveGState()
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.addPath(path)

                switch brushStyle {
                case .pen:
                    ctx.setShadow(
                        offset: CGSize(width: 0, height: -1.5 * renderScale),
                        blur: 3.5 * renderScale,
                        color: NSColor(calibratedWhite: 0.0, alpha: 0.24).cgColor
                    )
                    ctx.setStrokeColor(item.nsColor.cgColor)
                    ctx.setLineWidth(baseStroke)
                    ctx.strokePath()
                case .highlighter:
                    ctx.setStrokeColor(item.nsColor.withAlphaComponent(0.36).cgColor)
                    ctx.setLineWidth(max(10.0 * pxFactor, baseStroke * 3.4))
                    ctx.strokePath()
                }
                ctx.restoreGState()

            case .counter(let number):
                let center = quartzPoint(from: item.start, geom: geom, originalPixelSize: originalPixelSize)
                let radius = counterRadiusPoints(for: item.strokeWidth) * pxFactor
                let circleRect = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2.0,
                    height: radius * 2.0
                )

                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -2.0 * renderScale),
                    blur: max(3.0, radius * 0.22),
                    color: NSColor(calibratedWhite: 0.0, alpha: 0.34).cgColor
                )
                ctx.setFillColor(item.nsColor.cgColor)
                ctx.fillEllipse(in: circleRect)
                ctx.restoreGState()

                ctx.saveGState()
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(max(1.2, min(2.4 * pxFactor, radius * 0.13)))
                ctx.strokeEllipse(in: circleRect)
                ctx.restoreGState()

                let digitScale: CGFloat
                if number >= 100 {
                    digitScale = 0.70
                } else if number >= 10 {
                    digitScale = 0.88
                } else {
                    digitScale = 1.08
                }

                drawCenteredString(
                    "\(number)",
                    in: ctx,
                    center: center,
                    fontSize: radius * digitScale,
                    weight: .heavy,
                    color: .white
                )

            case .text(let content, let bgStyle):
                let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let centerPt = quartzPoint(from: item.start, geom: geom, originalPixelSize: originalPixelSize)
                let fontPx = max(12.0, CGFloat(item.fontSize) * pxFactor)
                drawCenteredTextAnnotation(
                    trimmed,
                    bgStyle: bgStyle,
                    in: ctx,
                    center: centerPt,
                    fontPx: fontPx,
                    color: item.nsColor,
                    colorRGB: (item.colorR, item.colorG, item.colorB),
                    renderScale: renderScale
                )
            }
        }
    }

    private static func drawCenteredString(
        _ text: String,
        in ctx: CGContext,
        center: CGPoint,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) {
        let gCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gCtx
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let nsStr = text as NSString
        let sz = nsStr.size(withAttributes: attrs)
        // Optically center digits/capitals vertically using capHeight instead of full line-box descender height
        let drawOriginY = center.y - (abs(font.descender) + font.capHeight * 0.5)
        nsStr.draw(
            at: NSPoint(x: center.x - sz.width / 2.0, y: drawOriginY),
            withAttributes: attrs
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawCenteredTextAnnotation(
        _ text: String,
        bgStyle: TextBackgroundStyle,
        in ctx: CGContext,
        center: CGPoint,
        fontPx: CGFloat,
        color: NSColor,
        colorRGB: (Double, Double, Double),
        renderScale: CGFloat
    ) {
        let lum = 0.2126 * colorRGB.0 + 0.7152 * colorRGB.1 + 0.0722 * colorRGB.2
        let textColor: NSColor
        switch bgStyle {
        case .transparent:
            textColor = color
        case .glass, .pill:
            textColor = (lum > 0.68) ? NSColor(calibratedWhite: 0.08, alpha: 1.0) : .white
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = fontPx * 0.10

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontPx, weight: .bold),
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]
        let nsStr = text as NSString
        let sz = measureTextBlock(text, fontPx: fontPx)
        let textDrawRect = NSRect(
            x: center.x - sz.width / 2.0,
            y: center.y - sz.height / 2.0,
            width: sz.width,
            height: sz.height
        )

        switch bgStyle {
        case .pill, .glass:
            let padX = fontPx * 0.54
            let padY = fontPx * 0.28
            let pillW = sz.width + padX * 2.0
            let pillH = sz.height + padY * 2.0
            let pillRect = CGRect(
                x: center.x - pillW / 2.0,
                y: center.y - pillH / 2.0,
                width: pillW,
                height: pillH
            )
            let radius = min(pillH * 0.36, fontPx * 0.75)
            let pillPath = CGPath(
                roundedRect: pillRect,
                cornerWidth: radius,
                cornerHeight: radius,
                transform: nil
            )

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -2.5 * renderScale),
                blur: 6.0 * renderScale,
                color: NSColor(calibratedWhite: 0.0, alpha: bgStyle == .pill ? 0.34 : 0.22).cgColor
            )
            ctx.addPath(pillPath)
            let fillAlpha: CGFloat = (bgStyle == .pill) ? 1.0 : 0.62
            ctx.setFillColor(color.withAlphaComponent(fillAlpha).cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            if bgStyle == .glass {
                ctx.saveGState()
                ctx.addPath(pillPath)
                ctx.setLineWidth(max(1.0, 1.4 * renderScale))
                ctx.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.35).cgColor)
                ctx.strokePath()
                ctx.restoreGState()
            }

            let gCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gCtx
            nsStr.draw(in: textDrawRect, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .transparent:
            ctx.saveGState()
            let shadowCol = (lum > 0.5)
                ? NSColor(calibratedWhite: 0.0, alpha: 0.58).cgColor
                : NSColor(calibratedWhite: 1.0, alpha: 0.68).cgColor
            ctx.setShadow(
                offset: CGSize(width: 0, height: -1.5 * renderScale),
                blur: 3.5 * renderScale,
                color: shadowCol
            )
            let gCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gCtx
            nsStr.draw(in: textDrawRect, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            ctx.restoreGState()
        }
    }

    // MARK: - Background & Window Header Helpers

    private static func drawBackground(
        in ctx: CGContext,
        rect: CGRect,
        settings: StyleSettings,
        colorSpace: CGColorSpace,
        renderScale: CGFloat,
        forceOpaqueForJPEG: Bool
    ) {
        switch settings.backgroundMode {
        case .transparent:
            if forceOpaqueForJPEG {
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fill(rect)
            }
            // Otherwise leave ctx cleared to RGBA (0, 0, 0, 0) for true alpha-transparent PNG!

        case .preset:
            let cgColors = settings.selectedPreset.stops.map { $0.nsColor.cgColor } as CFArray
            let count = settings.selectedPreset.stops.count
            var locations = (0..<count).map { CGFloat($0) / CGFloat(max(1, count - 1)) }
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: &locations) {
                let (start, end) = gradientPoints(for: rect, angleDegrees: settings.selectedPreset.angleDegrees)
                ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }

        case .customGradient:
            let startNS = NSColor(settings.customStartColor).usingColorSpace(.sRGB) ?? .systemBlue
            let endNS = NSColor(settings.customEndColor).usingColorSpace(.sRGB) ?? .systemPurple
            let cgColors = [startNS.cgColor, endNS.cgColor] as CFArray
            var locations: [CGFloat] = [0.0, 1.0]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: &locations) {
                let (start, end) = gradientPoints(for: rect, angleDegrees: settings.customAngle)
                ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }

        case .solid:
            let solidNS = NSColor(settings.solidColor).usingColorSpace(.sRGB) ?? .darkGray
            ctx.setFillColor(solidNS.cgColor)
            ctx.fill(rect)

        case .image:
            if let bgImage = settings.wallpaperImage,
               let bgCG = ImageAnalyzer.cgImage(from: bgImage) {
                let finalCG: CGImage
                if settings.wallpaperBlur > 0.5 {
                    let blurKey = Int((settings.wallpaperBlur * 4.0).rounded())
                    finalCG = WallpaperBlurCache.shared.blurredImage(
                        for: bgImage,
                        sourceCG: bgCG,
                        blurKey: blurKey
                    ) {
                        makePureCGBlurredImage(
                            bgCG,
                            downsampleFactor: 1.5 + CGFloat(settings.wallpaperBlur) * 0.65,
                            passes: 3
                        )
                    }
                } else {
                    finalCG = bgCG
                }
                let imgW = CGFloat(finalCG.width)
                let imgH = CGFloat(finalCG.height)
                let scale = max(rect.width / imgW, rect.height / imgH)
                let drawW = imgW * scale
                let drawH = imgH * scale
                let drawRect = CGRect(
                    x: (rect.width - drawW) / 2.0,
                    y: (rect.height - drawH) / 2.0,
                    width: drawW,
                    height: drawH
                )
                ctx.draw(finalCG, in: drawRect)
                if settings.wallpaperDim > 0.001 {
                    ctx.setFillColor(NSColor(calibratedWhite: 0.0, alpha: settings.wallpaperDim).cgColor)
                    ctx.fill(rect)
                }
            } else {
                let cgColors = settings.selectedPreset.stops.map { $0.nsColor.cgColor } as CFArray
                var locations: [CGFloat] = [0.0, 0.5, 1.0]
                if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: &locations) {
                    let (start, end) = gradientPoints(for: rect, angleDegrees: 135)
                    ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }
        }
    }

    private static func drawWindowChrome(
        in ctx: CGContext,
        cardRect: CGRect,
        headerHeight: CGFloat,
        style: WindowChromeStyle
    ) {
        let headerRect = CGRect(
            x: cardRect.minX,
            y: cardRect.maxY - headerHeight,
            width: cardRect.width,
            height: headerHeight
        )

        let bgColor: NSColor = (style == .dark)
            ? NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 0.96)
            : NSColor(srgbRed: 0.95, green: 0.96, blue: 0.98, alpha: 0.96)
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(headerRect)

        let sepColor: NSColor = (style == .dark)
            ? NSColor(calibratedWhite: 1.0, alpha: 0.08)
            : NSColor(calibratedWhite: 0.0, alpha: 0.08)
        ctx.setFillColor(sepColor.cgColor)
        ctx.fill(CGRect(x: headerRect.minX, y: headerRect.minY, width: headerRect.width, height: max(1.0, headerHeight * 0.03)))

        let dotDiameter = headerHeight * 0.34
        let spacing = dotDiameter * 1.65
        let startX = headerRect.minX + headerHeight * 0.48
        let centerY = headerRect.midY - dotDiameter * 0.5

        let colors: [NSColor] = [
            NSColor(srgbRed: 1.00, green: 0.37, blue: 0.34, alpha: 1.0),
            NSColor(srgbRed: 1.00, green: 0.74, blue: 0.18, alpha: 1.0),
            NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1.0)
        ]

        for (index, dotColor) in colors.enumerated() {
            let dotRect = CGRect(
                x: startX + CGFloat(index) * spacing,
                y: centerY,
                width: dotDiameter,
                height: dotDiameter
            )
            ctx.setFillColor(dotColor.cgColor)
            ctx.fillEllipse(in: dotRect)
        }
    }

    private static func gradientPoints(for rect: CGRect, angleDegrees: Double) -> (CGPoint, CGPoint) {
        let radians = (angleDegrees - 90.0) * .pi / 180.0
        let dx = CGFloat(cos(radians))
        let dy = CGFloat(-sin(radians))
        let cx = rect.midX
        let cy = rect.midY
        let halfSpan = (abs(dx) * rect.width + abs(dy) * rect.height) / 2.0
        return (
            CGPoint(x: cx - dx * halfSpan, y: cy - dy * halfSpan),
            CGPoint(x: cx + dx * halfSpan, y: cy + dy * halfSpan)
        )
    }
}

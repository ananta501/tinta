import AppKit
import CoreGraphics

enum PaintCompositor {
    /// Renders all `PaintScreenshotItem` layers onto a workspace board of `boardPixelSize` (top-left origin `(0, 0)`).
    static func renderBoardImage(
        boardPixelSize: CGSize,
        items: [PaintScreenshotItem],
        fill: PaintBoardFill,
        itemStyle: PaintItemCardStyle = .none,
        maxDimension: CGFloat? = nil
    ) -> NSImage {
        let fullWidth = max(64, Int(boardPixelSize.width.rounded()))
        let fullHeight = max(64, Int(boardPixelSize.height.rounded()))
        let scale: CGFloat
        if let cap = maxDimension {
            let longest = CGFloat(max(fullWidth, fullHeight))
            scale = (longest > cap && longest > 1) ? (cap / longest) : 1.0
        } else {
            scale = 1.0
        }
        let ctxWidth = max(32, Int((CGFloat(fullWidth) * scale).rounded()))
        let ctxHeight = max(32, Int((CGFloat(fullHeight) * scale).rounded()))
        let cs = ImageAnalyzer.sharedSRGBColorSpace

        guard let ctx = CGContext(
            data: nil,
            width: ctxWidth,
            height: ctxHeight,
            bitsPerComponent: 8,
            bytesPerRow: ctxWidth * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: NSSize(width: fullWidth / 2, height: fullHeight / 2))
        }

        ctx.interpolationQuality = (scale < 0.99) ? .medium : .high
        ctx.setShouldAntialias(true)
        if scale < 0.999 {
            ctx.scaleBy(x: scale, y: scale)
        }

        let width = fullWidth
        let height = fullHeight
        let fullRect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        ctx.clear(fullRect)

        // 1. Paint Board Fill (Plain White `#FFFFFF` by default, custom Solid color, or Clear RGBA `alpha = 0`)
        switch fill {
        case .solid(let r, let g, let b):
            ctx.setFillColor(NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor)
            ctx.fill(fullRect)
        case .clear:
            break
        }

        // 2. Draw each screenshot layer in bottom-to-top Z order (supporting per-item crop + optional Border / Shadow)
        for item in items {
            let drawRect = CGRect(
                x: item.framePx.minX,
                y: CGFloat(height) - item.framePx.maxY,
                width: max(2.0, item.framePx.width),
                height: max(2.0, item.framePx.height)
            )

            let imageToDraw: CGImage
            if item.isCropped {
                let fullImgBounds = CGRect(origin: .zero, size: item.naturalPixelSize)
                let cropPx = CGRect(
                    x: floor(item.cropNormalized.minX * item.naturalPixelSize.width),
                    y: floor(item.cropNormalized.minY * item.naturalPixelSize.height),
                    width: max(4.0, ceil(item.cropNormalized.width * item.naturalPixelSize.width)),
                    height: max(4.0, ceil(item.cropNormalized.height * item.naturalPixelSize.height))
                ).intersection(fullImgBounds)
                imageToDraw = item.cgImage.cropping(to: cropPx) ?? item.cgImage
            } else {
                imageToDraw = item.cgImage
            }

            switch itemStyle {
            case .none:
                ctx.draw(imageToDraw, in: drawRect)

            case .border:
                ctx.draw(imageToDraw, in: drawRect)
                ctx.saveGState()
                let borderCol = fill.isLight
                    ? NSColor(calibratedWhite: 0.08, alpha: 0.16).cgColor
                    : NSColor(calibratedWhite: 1.0, alpha: 0.24).cgColor
                ctx.setStrokeColor(borderCol)
                ctx.setLineWidth(2.0)
                ctx.stroke(drawRect.insetBy(dx: 0.5, dy: 0.5))
                ctx.restoreGState()

            case .shadow:
                let radius = min(14.0, min(drawRect.width, drawRect.height) * 0.06)
                let roundedPath = CGPath(roundedRect: drawRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -8.0),
                    blur: 22.0,
                    color: NSColor(calibratedWhite: 0.0, alpha: 0.24).cgColor
                )
                ctx.addPath(roundedPath)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillPath()
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(roundedPath)
                ctx.clip()
                ctx.draw(imageToDraw, in: drawRect)
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(roundedPath)
                ctx.setStrokeColor(NSColor(calibratedWhite: fill.isLight ? 0.0 : 1.0, alpha: 0.12).cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()
                ctx.restoreGState()
            }
        }

        guard let cg = ctx.makeImage() else {
            return NSImage(size: NSSize(width: width / 2, height: height / 2))
        }
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(width) / 2.0, height: CGFloat(height) / 2.0))
    }

    /// Instant `O(1)` `ImageAnalysisResult` for the Paint Board (avoids per-frame pixel scanning during 120Hz drags).
    static func fastBoardAnalysis(boardPixelSize: CGSize, fill: PaintBoardFill) -> ImageAnalysisResult {
        let w = max(64.0, boardPixelSize.width.rounded())
        let h = max(64.0, boardPixelSize.height.rounded())
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        let edgeColor: NSColor
        let hasAlpha: Bool
        switch fill {
        case .solid(let r, let g, let b):
            edgeColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
            hasAlpha = false
        case .clear:
            edgeColor = .clear
            hasAlpha = true
        }
        return ImageAnalysisResult(
            dominantEdgeColor: edgeColor,
            isUniformEdgeBackground: false,
            contentCropRect: full,
            originalPixelSize: CGSize(width: w, height: h),
            hasAlphaTransparency: hasAlpha
        )
    }

    /// Computes MS-Paint + smart snap placement for a newly snapped/pasted screenshot:
    /// 1. Snaps cleanly to the RIGHT of the rightmost/selected item if there is enough room on the current board.
    /// 2. Otherwise stacks cleanly (below if vertical room exists, or slightly cascaded on top inside the board)
    ///    so the user can resize the Paint workspace and move it freely afterward (or keep it stacked).
    static func computePlacementForNewItem(
        naturalSize: CGSize,
        existingItems: [PaintScreenshotItem],
        selectedItemID: UUID?,
        currentBoardSize: CGSize
    ) -> (framePx: CGRect, updatedBoardSize: CGSize, placedRight: Bool) {
        let itemW = naturalSize.width
        let itemH = naturalSize.height
        let gap: CGFloat = 20.0
        let margin: CGFloat = 24.0

        var boardW = max(currentBoardSize.width, itemW + margin * 2.0)
        var boardH = max(currentBoardSize.height, itemH + margin * 2.0)

        guard !existingItems.isEmpty else {
            let startFrame = CGRect(x: margin, y: margin, width: itemW, height: itemH)
            return (startFrame, CGSize(width: boardW, height: boardH), true)
        }

        let anchorItem: PaintScreenshotItem = {
            if let selID = selectedItemID, let found = existingItems.first(where: { $0.id == selID }) {
                return found
            }
            return existingItems.max(by: { $0.framePx.maxX < $1.framePx.maxX }) ?? existingItems.last!
        }()

        // 1. Try snapping to the RIGHT of `anchorItem` (or rightmost item) within current `boardW`
        let rightCandidateX = anchorItem.framePx.maxX + gap
        let rightCandidateY = max(0.0, min(boardH - itemH, anchorItem.framePx.minY))
        if rightCandidateX + itemW <= boardW {
            let frame = CGRect(x: rightCandidateX, y: rightCandidateY, width: itemW, height: itemH)
            return (frame, CGSize(width: boardW, height: boardH), true)
        }

        let globalMaxX = existingItems.map(\.framePx.maxX).max() ?? 0
        if globalMaxX + gap + itemW <= boardW {
            let frame = CGRect(x: globalMaxX + gap, y: margin, width: itemW, height: itemH)
            return (frame, CGSize(width: boardW, height: boardH), true)
        }

        // 2. If it cannot fit on the right, try stacking cleanly BELOW within current `boardH`
        let bottomCandidateY = anchorItem.framePx.maxY + gap
        let bottomCandidateX = max(0.0, min(boardW - itemW, anchorItem.framePx.minX))
        if bottomCandidateY + itemH <= boardH {
            let frame = CGRect(x: bottomCandidateX, y: bottomCandidateY, width: itemW, height: itemH)
            return (frame, CGSize(width: boardW, height: boardH), false)
        }

        // 3. Otherwise stack/cascade cleanly on top inside the board so both items remain visible & movable!
        let cascadeStep: CGFloat = 36.0
        let rawX = anchorItem.framePx.minX + cascadeStep
        let rawY = anchorItem.framePx.minY + cascadeStep
        let clampedX = max(0.0, min(boardW - itemW, rawX))
        let clampedY = max(0.0, min(boardH - itemH, rawY))
        boardW = max(boardW, clampedX + itemW)
        boardH = max(boardH, clampedY + itemH)
        let stackedFrame = CGRect(x: clampedX, y: clampedY, width: itemW, height: itemH)
        return (stackedFrame, CGSize(width: boardW, height: boardH), false)
    }
}

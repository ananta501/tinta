import AppKit
import CoreGraphics
import SwiftUI

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case studio = "Studio"
    case paint = "Paint"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .studio: return "sparkles.rectangle.stack"
        case .paint: return "paintbrush.pointed.fill"
        }
    }
}

enum PaintBoardFill: Equatable {
    case solid(r: Double, g: Double, b: Double)
    case clear

    static let white = PaintBoardFill.solid(r: 1.0, g: 1.0, b: 1.0)
    static let dark  = PaintBoardFill.solid(r: 0.08, g: 0.09, b: 0.12)

    static func from(swiftUIColor: Color) -> PaintBoardFill {
        let ns = NSColor(swiftUIColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        return .solid(
            r: Double(ns.redComponent),
            g: Double(ns.greenComponent),
            b: Double(ns.blueComponent)
        )
    }

    var nsColor: NSColor {
        switch self {
        case .solid(let r, let g, let b):
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .clear:
            return .clear
        }
    }

    var isLight: Bool {
        switch self {
        case .solid(let r, let g, let b):
            return (0.2126 * r + 0.7152 * g + 0.0722 * b) > 0.55
        case .clear:
            return false
        }
    }
}

/// Optional visual framing around each screenshot placed on a Paint Board (solves white-on-white blending).
enum PaintItemCardStyle: String, CaseIterable, Identifiable, Equatable {
    case none = "Flat"
    case border = "Border"
    case shadow = "Shadow"

    var id: String { rawValue }
}

enum PaintBoardResizeEdge: Equatable {
    case left
    case top
    case right
    case bottom
    case bottomRight
}

struct PaintAlignmentGuide: Equatable {
    var verticalXNormalized: CGFloat? = nil
    var horizontalYNormalized: CGFloat? = nil
}

/// Represents a movable, proportionally resizable, non-destructively croppable screenshot on the Paint Board.
/// Coordinates (`framePx`) are stored in pixel coordinates of the Paint Board with `(0, 0)` at TOP-LEFT.
struct PaintScreenshotItem: Identifiable, Equatable {
    let id: UUID
    var image: NSImage
    var cgImage: CGImage
    var naturalPixelSize: CGSize
    var framePx: CGRect
    /// Non-destructive normalized [0...1] crop within `cgImage` (top-left origin).
    var cropNormalized: CGRect
    var label: String

    init(
        id: UUID = UUID(),
        image: NSImage,
        framePx: CGRect? = nil,
        cropNormalized: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        label: String = "Screenshot"
    ) {
        self.id = id
        self.image = image
        let resolvedCG = ImageAnalyzer.cgImage(from: image) ?? PaintScreenshotItem.makeFallbackCGImage()
        self.cgImage = resolvedCG
        let pxSize = CGSize(width: max(1, resolvedCG.width), height: max(1, resolvedCG.height))
        self.naturalPixelSize = pxSize
        self.framePx = framePx ?? CGRect(origin: .zero, size: pxSize)
        self.cropNormalized = cropNormalized
        self.label = label
    }

    var isCropped: Bool {
        cropNormalized.minX > 0.004
            || cropNormalized.minY > 0.004
            || cropNormalized.width < 0.992
            || cropNormalized.height < 0.992
    }

    static func == (lhs: PaintScreenshotItem, rhs: PaintScreenshotItem) -> Bool {
        lhs.id == rhs.id
            && lhs.framePx == rhs.framePx
            && lhs.cropNormalized == rhs.cropNormalized
            && lhs.label == rhs.label
    }

    func normalizedRect(in boardSize: CGSize) -> CGRect {
        let bw = max(1.0, boardSize.width)
        let bh = max(1.0, boardSize.height)
        return CGRect(
            x: framePx.minX / bw,
            y: framePx.minY / bh,
            width: framePx.width / bw,
            height: framePx.height / bh
        )
    }

    private static func makeFallbackCGImage() -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: 2, height: 2,
            bitsPerComponent: 8, bytesPerRow: 8,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }
}

/// Full undo/redo state snapshot covering both annotations and Paint Mode board state.
struct CanvasUndoState {
    var annotations: [AnnotationItem]
    var paintBoardSize: CGSize
    var paintItems: [PaintScreenshotItem]
    var paintBoardFill: PaintBoardFill
    var paintItemStyle: PaintItemCardStyle
    var selectedPaintItemID: UUID?
}

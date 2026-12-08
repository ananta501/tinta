import AppKit
import SwiftUI

enum CanvasCursorKind: Equatable {
    case arrow
    case pointingHand
    case crosshair
    case iBeam
    case openHand
    case closedHand
    case resizeNWSE // ↖↘ Diagonal (Top-Left / Bottom-Right)
    case resizeNESW // ↗↙ Diagonal (Top-Right / Bottom-Left)
    case resizeEW   // ↔ Horizontal (MS Paint Right Board Edge)
    case resizeNS   // ↕ Vertical (MS Paint Bottom Board Edge)
}

@MainActor
enum CursorManager {
    private static var currentKind: CanvasCursorKind = .arrow

    private static let nwseCursor: NSCursor = makeDoubleArrowCursor(angleRadians: -.pi / 4.0)
    private static let neswCursor: NSCursor = makeDoubleArrowCursor(angleRadians: .pi / 4.0)
    private static let ewCursor: NSCursor = makeDoubleArrowCursor(angleRadians: 0.0)
    private static let nsCursorVal: NSCursor = makeDoubleArrowCursor(angleRadians: .pi / 2.0)

    static func apply(_ kind: CanvasCursorKind) {
        let target = nsCursor(for: kind)
        guard kind != currentKind || NSCursor.current !== target else { return }
        currentKind = kind
        target.set()
    }

    static func reset() {
        currentKind = .arrow
        NSCursor.arrow.set()
    }

    static func nsCursor(for kind: CanvasCursorKind) -> NSCursor {
        switch kind {
        case .arrow: return .arrow
        case .pointingHand: return .pointingHand
        case .crosshair: return .crosshair
        case .iBeam: return .iBeam
        case .openHand: return .openHand
        case .closedHand: return .closedHand
        case .resizeNWSE: return nwseCursor
        case .resizeNESW: return neswCursor
        case .resizeEW: return ewCursor
        case .resizeNS: return nsCursorVal
        }
    }

    /// Renders a crisp 2x Retina macOS-style double-headed resize cursor at any angle (black fill with white halo border).
    private static func makeDoubleArrowCursor(angleRadians: CGFloat) -> NSCursor {
        let ptSize: CGFloat = 22
        let px = Int(ptSize * 2)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: px * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .crosshair
        }

        ctx.setShouldAntialias(true)
        let center = CGFloat(px) / 2.0
        ctx.translateBy(x: center, y: center)
        ctx.rotate(by: angleRadians)

        // Build horizontal double-headed arrow centered at (0, 0)
        let halfSpan: CGFloat = 15.0
        let headLen: CGFloat = 6.8
        let headHalfW: CGFloat = 5.4
        let shaftHalfW: CGFloat = 1.9

        let p = CGMutablePath()
        p.move(to: CGPoint(x: -halfSpan, y: 0))
        p.addLine(to: CGPoint(x: -halfSpan + headLen, y: headHalfW))
        p.addLine(to: CGPoint(x: -halfSpan + headLen, y: shaftHalfW))
        p.addLine(to: CGPoint(x: halfSpan - headLen, y: shaftHalfW))
        p.addLine(to: CGPoint(x: halfSpan - headLen, y: headHalfW))
        p.addLine(to: CGPoint(x: halfSpan, y: 0))
        p.addLine(to: CGPoint(x: halfSpan - headLen, y: -headHalfW))
        p.addLine(to: CGPoint(x: halfSpan - headLen, y: -shaftHalfW))
        p.addLine(to: CGPoint(x: -halfSpan + headLen, y: -shaftHalfW))
        p.addLine(to: CGPoint(x: -halfSpan + headLen, y: -headHalfW))
        p.closeSubpath()

        // White outer stroke for contrast on dark screenshots + black inner fill
        ctx.addPath(p)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(3.2)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        ctx.addPath(p)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()

        guard let cg = ctx.makeImage() else { return .crosshair }
        let img = NSImage(cgImage: cg, size: NSSize(width: ptSize, height: ptSize))
        return NSCursor(image: img, hotSpot: NSPoint(x: ptSize / 2.0, y: ptSize / 2.0))
    }
}

extension View {
    /// Changes the cursor to a pointing hand when hovering over interactive pill/swatch controls.
    func pointingHandCursor() -> some View {
        self.onContinuousHover { phase in
            switch phase {
            case .active:
                CursorManager.apply(.pointingHand)
            case .ended:
                CursorManager.reset()
            }
        }
    }
}

import AppKit
import SwiftUI

/// Manages borderless Always-on-Top pinned screenshot windows (Snipaste / Shottr style).
/// Drag anywhere on the pinned image to move it, scroll to adjust opacity, or click `✕` / double-click to close.
@MainActor
final class PinnedOverlayManager {
    static let shared = PinnedOverlayManager()

    private var panels: [NSPanel] = []

    var activePinCount: Int { panels.count }

    func pinImage(_ image: NSImage) {
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let imgSize = image.size
        let maxW = screenFrame.width * 0.55
        let maxH = screenFrame.height * 0.55
        let scale = min(1.0, min(maxW / max(1, imgSize.width), maxH / max(1, imgSize.height)))
        let panelW = max(180, (imgSize.width * scale).rounded())
        let panelH = max(120, (imgSize.height * scale).rounded())

        let cascade = CGFloat(panels.count % 6) * 26.0
        let origin = NSPoint(
            x: screenFrame.midX - panelW * 0.5 + cascade,
            y: screenFrame.midY - panelH * 0.5 - cascade
        )
        let rect = NSRect(origin: origin, size: NSSize(width: panelW, height: panelH))

        let panel = PinnedScreenshotPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.aspectRatio = NSSize(width: panelW, height: panelH)
        panel.minSize = NSSize(width: 140, height: 90)
        panel.isReleasedWhenClosed = false

        let contentView = PinnedImageContentView(
            image: image,
            onClose: { [weak self, weak panel] in
                guard let panel else { return }
                self?.closePanel(panel)
            },
            onAdjustOpacity: { [weak panel] delta in
                guard let panel else { return }
                panel.alphaValue = min(1.0, max(0.25, panel.alphaValue + delta))
            }
        )
        panel.contentView = NSHostingView(rootView: contentView)
        panel.onEscapePressed = { [weak self, weak panel] in
            guard let panel else { return }
            self?.closePanel(panel)
        }

        panels.append(panel)
        panel.orderFrontRegardless()
    }

    func closeAllPins() {
        let all = panels
        panels.removeAll()
        for p in all {
            p.orderOut(nil)
            p.close()
        }
    }

    private func closePanel(_ panel: NSPanel) {
        panels.removeAll { $0 === panel }
        panel.orderOut(nil)
        panel.close()
    }
}

private final class PinnedScreenshotPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

private final class PinHoverState: ObservableObject {
    @Published var isHovered: Bool = false
}

private struct PinnedImageContentView: View {
    let image: NSImage
    let onClose: () -> Void
    let onAdjustOpacity: (CGFloat) -> Void

    @StateObject private var hoverState = PinHoverState()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            hoverState.isHovered
                                ? Color(red: 0.169, green: 0.231, blue: 1.00).opacity(0.85)
                                : Color.white.opacity(0.28),
                            lineWidth: hoverState.isHovered ? 2.0 : 1.0
                        )
                )
                .onTapGesture(count: 2) {
                    onClose()
                }

            if hoverState.isHovered {
                HStack(spacing: 4) {
                    Button {
                        onAdjustOpacity(-0.15)
                    } label: {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.black.opacity(0.68)))
                    }
                    .buttonStyle(.plain)
                    .help("Dim pinned window")

                    Button {
                        onAdjustOpacity(0.15)
                    } label: {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.black.opacity(0.68)))
                    }
                    .buttonStyle(.plain)
                    .help("Brighten pinned window")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color(red: 0.169, green: 0.231, blue: 1.00)))
                    }
                    .buttonStyle(.plain)
                    .help("Unpin (or double-click)")
                }
                .padding(8)
                .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                hoverState.isHovered = hovering
            }
        }
    }
}

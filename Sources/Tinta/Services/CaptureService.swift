import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum CaptureMode: Sendable {
    case regionOrSpaceWindow
    case windowOnly
    case fullScreen
}

private final class ContinuationOnceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: Bool) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}

func runExternalProcessAsync(executablePath: String, arguments: [String]) async -> Bool {
    await withCheckedContinuation { continuation in
        let box = ContinuationOnceBox(continuation)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executablePath)
        proc.arguments = arguments

        proc.terminationHandler = { @Sendable finishedProcess in
            box.resume(finishedProcess.terminationStatus == 0)
        }

        do {
            try proc.run()
        } catch {
            proc.terminationHandler = nil
            box.resume(false)
        }
    }
}

private final class LazyTIFFPasteboardProvider: NSObject, NSPasteboardItemDataProvider {
    private let pngData: Data
    private let image: NSImage

    init(pngData: Data, image: NSImage) {
        self.pngData = pngData
        self.image = image
        super.init()
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if type == .png {
            item.setData(pngData, forType: .png)
        } else if type == .tiff, let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
    }
}

@MainActor
enum CaptureService {
    private(set) static var isCapturing: Bool = false
    private static var activeClipboardProvider: LazyTIFFPasteboardProvider?

    private static let exportDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }()

    private static func activeVisibleStudioWindow() -> NSWindow? {
        NSApp.windows.first { win in
            win.styleMask.contains(.titled)
                && !(win is NSPanel)
                && !NSStringFromClass(type(of: win)).contains("StatusBar")
                && win.isVisible
                && !win.isMiniaturized
        }
    }

    static func captureScreen(mode: CaptureMode, delaySeconds: Int = 0) async -> NSImage? {
        guard !isCapturing else { return nil }
        isCapturing = true
        defer { isCapturing = false }

        // Only hide tinta if its Studio window is actually visible on screen;
        // if minimized or closed in the Menu Bar, launch `screencapture` immediately without stealing focus from menus/popovers.
        let visibleStudio = activeVisibleStudioWindow()
        let didHideForCapture: Bool
        if visibleStudio != nil {
            NSApp.hide(nil)
            didHideForCapture = true
        } else {
            didHideForCapture = false
        }

        if delaySeconds > 0 {
            // Wait `delaySeconds` while tinta is hidden so user can open dropdowns, menus, or tooltips
            try? await Task.sleep(nanoseconds: UInt64(delaySeconds) * 1_000_000_000)
        } else if didHideForCapture {
            try? await Task.sleep(nanoseconds: 240_000_000)
        }

        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tinta-capture-\(UUID().uuidString).png")

        let args: [String]
        switch mode {
        case .regionOrSpaceWindow:
            args = ["-i", "-x", tempURL.path]
        case .windowOnly:
            args = ["-i", "-w", "-x", tempURL.path]
        case .fullScreen:
            args = ["-x", tempURL.path]
        }

        let succeeded = await runExternalProcessAsync(
            executablePath: "/usr/sbin/screencapture",
            arguments: args
        )

        var capturedImage: NSImage? = nil
        if succeeded, FileManager.default.fileExists(atPath: tempURL.path) {
            if let data = try? Data(contentsOf: tempURL), let img = NSImage(data: data) {
                capturedImage = img
            }
        }
        try? FileManager.default.removeItem(at: tempURL)

        // If user cancelled (`Esc`) while tinta was already minimized/hidden in the background,
        // keep tinta quietly in the background instead of popping up over their current app.
        if capturedImage == nil && didHideForCapture {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            if let win = visibleStudio {
                if win.isMiniaturized {
                    win.deminiaturize(nil)
                }
                win.makeKeyAndOrderFront(nil)
            }
        }

        return capturedImage
    }

    /// Lightweight pasteboard check with zero image payload IPC reads (used on app activation).
    static func hasClipboardImage(in pb: NSPasteboard = .general) -> Bool {
        let candidateURLs = extractCandidateFileURLs(from: pb)
        if !candidateURLs.isEmpty {
            for url in candidateURLs {
                let resolvedURL = (url as NSURL).filePathURL ?? url.standardizedFileURL
                if isImageFileURL(resolvedURL) { return true }
            }
            return pb.types?.contains(.png) ?? false
        }
        guard let types = pb.types else { return false }
        return types.contains(.png)
            || types.contains(.tiff)
            || types.contains(NSPasteboard.PasteboardType(UTType.jpeg.identifier))
            || types.contains(NSPasteboard.PasteboardType(UTType.heic.identifier))
    }

    private static func extractCandidateFileURLs(from pb: NSPasteboard) -> [URL] {
        var candidateURLs: [URL] = []
        let urlOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: urlOptions) as? [URL] {
            candidateURLs.append(contentsOf: urls)
        }
        if let urlStr = pb.string(forType: .fileURL), let u = URL(string: urlStr) {
            candidateURLs.append(u)
        }
        if let filenames = pb.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            candidateURLs.append(contentsOf: filenames.map { URL(fileURLWithPath: $0) })
        }
        return candidateURLs
    }

    static func readClipboardImage(from pb: NSPasteboard = .general) -> NSImage? {
        let candidateURLs = extractCandidateFileURLs(from: pb)

        // Lazy resolution: check Finder image file URLs first, then `.png`, and only fetch `.tiff` if both are absent.
        for url in candidateURLs {
            let resolvedURL = (url as NSURL).filePathURL ?? url.standardizedFileURL
            guard isImageFileURL(resolvedURL) else { continue }
            if let data = try? Data(contentsOf: resolvedURL), let img = NSImage(data: data) {
                return img
            }
        }
        if let pngData = pb.data(forType: .png), let img = NSImage(data: pngData) {
            return img
        }
        // If Finder placed non-image file URLs (e.g. .txt, .pdf, folder) on the pasteboard,
        // do not fall back to `.tiff` / `NSImage` which would read Finder's generic file-icon preview.
        guard candidateURLs.isEmpty else { return nil }

        if let tiffData = pb.data(forType: .tiff), let img = NSImage(data: tiffData) {
            return img
        }
        if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let first = images.first {
            return first
        }
        return nil
    }

    /// Resolves clipboard contents giving Finder image file URLs strict priority over Finder's low-res `.tiff` file-icon preview.
    static func resolveImageFromPasteboardContents(
        fileURLs: [URL],
        pngData: Data?,
        tiffData: Data?
    ) -> NSImage? {
        for url in fileURLs {
            let resolvedURL = (url as NSURL).filePathURL ?? url.standardizedFileURL
            guard isImageFileURL(resolvedURL) else { continue }
            if let data = try? Data(contentsOf: resolvedURL), let img = NSImage(data: data) {
                return img
            }
        }
        if !fileURLs.isEmpty {
            if let data = pngData, let img = NSImage(data: data) {
                return img
            }
            return nil
        }
        if let data = pngData ?? tiffData, let img = NSImage(data: data) {
            return img
        }
        return nil
    }

    nonisolated private static let knownImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "gif", "bmp", "icns", "avif", "jp2"
    ]

    nonisolated static func isImageFileURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return false }
        if knownImageExtensions.contains(ext) {
            return true
        }
        return UTType(filenameExtension: ext)?.conforms(to: .image) ?? false
    }

    static func copyToClipboard(pngData: Data, image: NSImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        // Provide `.png` eagerly and `.tiff` lazily so 30-60 MB uncompressed TIFF is never allocated unless a legacy app requests it.
        item.setData(pngData, forType: .png)
        let provider = LazyTIFFPasteboardProvider(pngData: pngData, image: image)
        activeClipboardProvider = provider
        item.setDataProvider(provider, forTypes: [.tiff])
        pb.writeObjects([item])
    }

    static func openImagePanel() -> NSImage? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Open Screenshot or Image"
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .tiff, .webP]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK,
              let url = panel.url,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return NSImage(data: data)
    }

    static func saveExportPanel(data: Data, format: ExportFormat) -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.title = "Export Styled Screenshot"
        switch format {
        case .png:
            panel.allowedContentTypes = [.png]
        case .jpeg:
            panel.allowedContentTypes = [.jpeg]
        }
        panel.canCreateDirectories = true

        panel.nameFieldStringValue = "tinta-\(exportDateFormatter.string(from: Date())).\(format.fileExtension)"

        guard panel.runModal() == .OK, let url = panel.url else {
            return nil
        }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func chooseFolderPanel(title: String = "Choose Quick Save Folder") -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func quickSaveToDirectory(data: Data, format: ExportFormat, directoryURL: URL) -> URL? {
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let baseName = "tinta-\(exportDateFormatter.string(from: Date()))"
        let ext = format.fileExtension
        var targetURL = directoryURL.appendingPathComponent("\(baseName).\(ext)")
        var suffix = 2
        while FileManager.default.fileExists(atPath: targetURL.path) {
            targetURL = directoryURL.appendingPathComponent("\(baseName)-\(suffix).\(ext)")
            suffix += 1
        }
        do {
            try data.write(to: targetURL, options: .atomic)
            return targetURL
        } catch {
            return nil
        }
    }

    static func currentDesktopWallpaper() -> NSImage? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            return nil
        }
        // Decode desktop wallpaper at a bounded 2560px max edge instead of loading full 6K/80MB uncompressed bitmaps.
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2560
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
    }
}

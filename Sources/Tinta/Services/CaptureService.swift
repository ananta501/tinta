import AppKit
import Foundation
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

@MainActor
enum CaptureService {
    private(set) static var isCapturing: Bool = false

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

    static func readClipboardImage(from pb: NSPasteboard = .general) -> NSImage? {
        // Gather any Finder copied file URLs (covers modern `.fileURL` file-reference URLs and legacy `NSFilenamesPboardType`).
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

        if let resolved = resolveImageFromPasteboardContents(
            fileURLs: candidateURLs,
            pngData: pb.data(forType: .png),
            tiffData: pb.data(forType: .tiff)
        ) {
            return resolved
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
        if let data = pngData ?? tiffData, let img = NSImage(data: data) {
            return img
        }
        return nil
    }

    private static let knownImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "gif", "bmp", "icns", "avif", "jp2"
    ]

    static func isImageFileURL(_ url: URL) -> Bool {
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
        item.setData(pngData, forType: .png)
        if let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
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

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        panel.nameFieldStringValue = "tinta-\(formatter.string(from: Date())).\(format.fileExtension)"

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
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let baseName = "tinta-\(formatter.string(from: Date()))"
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
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return NSImage(data: data)
    }
}

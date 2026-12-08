import AppKit
import SwiftUI

/// Captures the hosting `NSWindow` of the main SwiftUI `EditorView` so closing the window with `⌘W`
/// hides it cleanly (`orderOut`) while keeping tinta alive in the macOS Menu Bar, and syncs
/// window appearance (`Auto System` / `Light` / `Dark`).
struct StudioWindowObserver: NSViewRepresentable {
    let onWindowAttached: (NSWindow) -> Void

    final class WindowObserverView: NSView {
        var onWindowAttached: ((NSWindow) -> Void)?
        private weak var attachedWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let win = window, win !== attachedWindow else { return }
            attachedWindow = win
            onWindowAttached?(win)
        }
    }

    func makeNSView(context: Context) -> WindowObserverView {
        let view = WindowObserverView()
        view.onWindowAttached = onWindowAttached
        return view
    }

    func updateNSView(_ nsView: WindowObserverView, context: Context) {
        nsView.onWindowAttached = onWindowAttached
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var viewModel: EditorViewModel? {
        didSet {
            viewModel?.onPresentStudioWindowRequested = { [weak self] in
                _ = self?.showStudioWindow()
            }
            viewModel?.onHideStudioWindowRequested = {
                NSApp.hide(nil)
            }
            viewModel?.onAppearanceChanged = { [weak self] in
                self?.syncWindowAndMenuAppearance()
            }
            syncWindowAndMenuAppearance()
            consumePendingOpenURLsIfReady()
        }
    }

    private weak var studioWindow: NSWindow?
    private var pendingOpenURLs: [URL] = []
    private var keyDownMonitor: Any?
    private var keyUpMonitor: Any?
    private var gestureMonitor: Any?
    private var statusItem: NSStatusItem?
    private var snapAreaMenuItem: NSMenuItem?
    private var snapWindowMenuItem: NSMenuItem?
    private var snapScreenMenuItem: NSMenuItem?
    private var globalHotKeyMenuItem: NSMenuItem?
    private var themeMenuItems: [AppThemeMode: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        setupMenuBarStatusItem()
        setupGlobalHotKeys()
        setupCanvasEventMonitors()
        UpdateCheckerService.shared.checkOnLaunchIfOptedIn()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let m = keyDownMonitor { NSEvent.removeMonitor(m); keyDownMonitor = nil }
        if let m = keyUpMonitor { NSEvent.removeMonitor(m); keyUpMonitor = nil }
        if let m = gestureMonitor { NSEvent.removeMonitor(m); gestureMonitor = nil }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        viewModel?.refreshSystemAppearance()
        viewModel?.checkClipboardOnAppActivation()
    }

    /// Prevent Spacebar Peek Original or custom resize cursors from getting stuck when `⌘Tab`-ing away.
    func applicationDidResignActive(_ notification: Notification) {
        viewModel?.isPeekingOriginal = false
        CursorManager.reset()
    }

    /// Clicking the Dock icon or launching tinta again restores the single existing Studio window
    /// (whether minimized in the Dock, hidden with `⌘W`, or hidden with `⌘H`) without spawning a 2nd window!
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if showStudioWindow() {
            return false
        }
        return !flag
    }

    /// Support Finder "Open With -> tinta" and dragging 1 or more images onto tinta's Dock icon.
    func application(_ sender: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let vm = viewModel {
            vm.openImageURLs(urls)
            _ = showStudioWindow()
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    private func consumePendingOpenURLsIfReady() {
        guard let vm = viewModel, !pendingOpenURLs.isEmpty else { return }
        let urls = pendingOpenURLs
        pendingOpenURLs.removeAll()
        vm.openImageURLs(urls)
        _ = showStudioWindow()
    }

    /// Keep tinta alive in the Menu Bar when the Studio window is closed (`⌘W`); `⌘Q` terminates cleanly.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func primaryStudioWindow() -> NSWindow? {
        if let win = studioWindow {
            return win
        }
        return NSApp.windows.first { win in
            win.styleMask.contains(.titled)
                && !(win is NSPanel)
                && !NSStringFromClass(type(of: win)).contains("StatusBar")
        }
    }

    func attachStudioWindow(_ window: NSWindow) {
        if let existing = studioWindow, existing !== window {
            // Defensive guard: if legacy saved window state ever opens a duplicate window, close it and focus the primary one.
            window.delegate = nil
            window.orderOut(nil)
            window.close()
            _ = showStudioWindow()
            return
        }
        guard studioWindow !== window else { return }
        studioWindow = window
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 1280, height: 680)
        window.setFrameAutosaveName("TintaStudioMainWindow")
        ensureWindowFrameVisibleOnScreens(window)
        syncWindowAndMenuAppearance()
    }

    /// Recovers the window onto the active display if an external monitor was unplugged,
    /// and ensures saved frames never open narrower than `minSize` (which would clip toolbar controls).
    private func ensureWindowFrameVisibleOnScreens(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let hasComfortableOverlap = screens.contains { screen in
            let overlap = window.frame.intersection(screen.visibleFrame)
            return !overlap.isNull && overlap.width >= 160 && overlap.height >= 120
        }

        let targetScreenFrame = (window.screen ?? NSScreen.main ?? screens[0]).visibleFrame
        let maxW = max(940, targetScreenFrame.width - 16)
        let maxH = max(620, targetScreenFrame.height - 16)
        let effectiveMinW = min(window.minSize.width, maxW)
        let effectiveMinH = min(window.minSize.height, maxH)

        var frame = window.frame
        var needsUpdate = false

        if frame.width < effectiveMinW {
            frame.size.width = effectiveMinW
            needsUpdate = true
        } else if frame.width > targetScreenFrame.width {
            frame.size.width = maxW
            needsUpdate = true
        }

        if frame.height < effectiveMinH {
            frame.size.height = effectiveMinH
            needsUpdate = true
        } else if frame.height > targetScreenFrame.height {
            frame.size.height = maxH
            needsUpdate = true
        }

        if !hasComfortableOverlap || frame.maxX > targetScreenFrame.maxX + 4 || frame.minX < targetScreenFrame.minX - 4 {
            frame.origin.x = targetScreenFrame.midX - frame.width * 0.5
            frame.origin.y = targetScreenFrame.midY - frame.height * 0.5
            needsUpdate = true
        }
        if needsUpdate {
            window.setFrame(frame, display: true)
        }
    }

    /// Applies `.aqua`, `.darkAqua`, or `nil` (live macOS system appearance) to the Studio window & AppKit panels.
    func syncWindowAndMenuAppearance() {
        guard let vm = viewModel else { return }
        let targetAppearance: NSAppearance?
        switch vm.settings.themeMode {
        case .system:
            targetAppearance = nil
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        }
        studioWindow?.appearance = targetAppearance
        NSApp.appearance = targetAppearance

        for (mode, item) in themeMenuItems {
            item.state = (vm.settings.themeMode == mode) ? .on : .off
        }
    }

    /// Intercept `⌘W` / red traffic-light Close button to hide the Studio window instead of destroying its SwiftUI host.
    /// If currently in macOS Full Screen, exit Full Screen cleanly instead of calling `orderOut` on a Full Screen Space.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender.styleMask.contains(.fullScreen) {
            sender.toggleFullScreen(nil)
            return false
        }
        sender.orderOut(nil)
        return false
    }

    func windowDidMiniaturize(_ notification: Notification) {
        viewModel?.isPeekingOriginal = false
        CursorManager.reset()
    }

    func windowDidResignKey(_ notification: Notification) {
        viewModel?.isPeekingOriginal = false
        CursorManager.reset()
    }

    @discardableResult
    func showStudioWindow() -> Bool {
        NSApp.unhide(nil)
        guard let win = primaryStudioWindow() else {
            NSApp.activate(ignoringOtherApps: true)
            return false
        }
        if win.isMiniaturized {
            win.deminiaturize(nil)
        }
        ensureWindowFrameVisibleOnScreens(win)
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        return true
    }

    @objc func openSettings() {
        _ = showStudioWindow()
        viewModel?.isShowingSettingsSheet = true
    }

    // MARK: - Global System-Wide Hotkeys (`⌥⇧4` & `⌥⇧5`)

    private func setupGlobalHotKeys() {
        let mgr = GlobalHotKeyManager.shared
        mgr.onSnapAreaTriggered = { [weak self] in
            self?.viewModel?.snapRegion()
        }
        mgr.onSnapWindowTriggered = { [weak self] in
            self?.viewModel?.snapWindow()
        }
        mgr.onSnapFullScreenTriggered = { [weak self] in
            self?.viewModel?.snapFullScreen()
        }
        mgr.onConfigurationChanged = { [weak self] in
            self?.updateGlobalHotKeyMenuState()
        }
        mgr.installIfNeeded()
        updateGlobalHotKeyMenuState()
    }

    @objc private func toggleGlobalHotKeys() {
        let mgr = GlobalHotKeyManager.shared
        mgr.setEnabled(!mgr.isEnabled)
        updateGlobalHotKeyMenuState()
    }

    private func updateGlobalHotKeyMenuState() {
        let mgr = GlobalHotKeyManager.shared
        snapAreaMenuItem?.title = "Snap Area or Window (\(mgr.snapAreaSpec.displayLabel))"
        snapWindowMenuItem?.title = "Snap Window Directly (\(mgr.snapWindowSpec.displayLabel))"
        snapScreenMenuItem?.title = "Snap Full Screen (\(mgr.snapFullScreenSpec.displayLabel))"
        globalHotKeyMenuItem?.title = "Enable Global Shortcuts (\(mgr.snapAreaSpec.displayLabel) / \(mgr.snapWindowSpec.displayLabel) / \(mgr.snapFullScreenSpec.displayLabel))"
        globalHotKeyMenuItem?.state = mgr.isEnabled ? .on : .off
    }

    // MARK: - macOS Menu Bar Status Item

    private func makeMenuBarDropIcon() -> NSImage {
        let size = NSSize(width: 15, height: 15)
        let img = NSImage(size: size, flipped: false) { rect in
            let s = min(rect.width, rect.height)
            let p = NSBezierPath()
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: x * s, y: (1.0 - y) * s)
            }
            p.move(to: pt(0.24, 0.12))
            p.line(to: pt(0.74, 0.46))
            p.curve(to: pt(0.74, 0.80), controlPoint1: pt(0.88, 0.57), controlPoint2: pt(0.87, 0.73))
            p.curve(to: pt(0.38, 0.84), controlPoint1: pt(0.62, 0.90), controlPoint2: pt(0.46, 0.90))
            p.curve(to: pt(0.24, 0.58), controlPoint1: pt(0.28, 0.76), controlPoint2: pt(0.25, 0.67))
            p.close()
            NSColor.labelColor.setFill()
            p.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func setupMenuBarStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = makeMenuBarDropIcon()
            button.imagePosition = .imageLeading
            button.title = " tinta"
            button.font = .systemFont(ofSize: 12, weight: .bold)
        }

        let menu = NSMenu()

        let snapAreaItem = NSMenuItem(title: "Snap Area or Window (\(GlobalHotKeyManager.shared.snapAreaSpec.displayLabel))", action: #selector(menuSnapArea), keyEquivalent: "")
        snapAreaItem.target = self
        menu.addItem(snapAreaItem)
        self.snapAreaMenuItem = snapAreaItem

        let snapWinItem = NSMenuItem(title: "Snap Window Directly (\(GlobalHotKeyManager.shared.snapWindowSpec.displayLabel))", action: #selector(menuSnapWindow), keyEquivalent: "")
        snapWinItem.target = self
        menu.addItem(snapWinItem)
        self.snapWindowMenuItem = snapWinItem

        let snapScrItem = NSMenuItem(title: "Snap Full Screen (\(GlobalHotKeyManager.shared.snapFullScreenSpec.displayLabel))", action: #selector(menuSnapFullScreen), keyEquivalent: "")
        snapScrItem.target = self
        menu.addItem(snapScrItem)
        self.snapScreenMenuItem = snapScrItem

        let timerItem = NSMenuItem(title: "Snap in 3 Seconds (Menus/Tooltips)", action: #selector(menuSnapTimer), keyEquivalent: "")
        timerItem.target = self
        menu.addItem(timerItem)

        menu.addItem(.separator())

        let pasteItem = NSMenuItem(title: "Paste & Style Clipboard", action: #selector(menuPasteClipboard), keyEquivalent: "")
        pasteItem.target = self
        menu.addItem(pasteItem)

        let pinItem = NSMenuItem(title: "Pin Current Image on Top", action: #selector(menuPinCurrentImage), keyEquivalent: "")
        pinItem.target = self
        menu.addItem(pinItem)

        let showItem = NSMenuItem(title: "Show tinta Studio", action: #selector(menuShowMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        menu.addItem(.separator())

        // Appearance Submenu (`Auto (System)` / `Light Frosted` / `Dark Frosted`)
        let appearanceParent = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceSubmenu = NSMenu(title: "Appearance")
        for mode in AppThemeMode.allCases {
            let mItem = NSMenuItem(title: mode.menuTitle, action: #selector(menuSelectAppearance(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = mode.rawValue
            appearanceSubmenu.addItem(mItem)
            themeMenuItems[mode] = mItem
        }
        appearanceParent.submenu = appearanceSubmenu
        menu.addItem(appearanceParent)

        let hkToggle = NSMenuItem(title: "Enable Global Shortcuts (⌥⇧4 / ⌥⇧5)", action: #selector(toggleGlobalHotKeys), keyEquivalent: "")
        hkToggle.target = self
        menu.addItem(hkToggle)
        self.globalHotKeyMenuItem = hkToggle

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let aboutItem = NSMenuItem(title: "About tinta \(TintaVersion.current)", action: #selector(menuShowAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit tinta", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
        syncWindowAndMenuAppearance()
    }

    @objc private func menuSelectAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = AppThemeMode(rawValue: raw) else { return }
        viewModel?.settings.themeMode = mode
    }

    @objc private func menuSnapArea() { viewModel?.snapRegion() }
    @objc private func menuSnapWindow() { viewModel?.snapWindow() }
    @objc private func menuSnapFullScreen() { viewModel?.snapFullScreen() }
    @objc private func menuSnapTimer() { viewModel?.snapWithTimer(seconds: 3) }
    @objc private func menuPinCurrentImage() { viewModel?.pinCurrentImage() }
    @objc private func menuCheckForUpdates() {
        _ = showStudioWindow()
        UpdateCheckerService.shared.checkForUpdates(userInitiated: true) { [weak self] msg in
            if let msg {
                self?.viewModel?.showToast(msg)
            }
        }
    }

    @objc private func menuPasteClipboard() {
        showStudioWindow()
        viewModel?.pasteFromClipboard()
    }

    @objc private func menuShowMainWindow() {
        showStudioWindow()
    }

    @objc func menuShowAbout() {
        showStudioWindow()
        let credits = NSAttributedString(
            string: "An ink drop whose tip is a cursor: point, click, mark it up.\n100% Free · Zero Watermark · Studio & Paint Mode",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "tinta",
            .applicationVersion: TintaVersion.current,
            .version: "Build \(TintaVersion.buildNumber)",
            .credits: credits
        ])
    }

    @objc private func menuQuit() { NSApp.terminate(nil) }

    private func isTextInputActive(vm: EditorViewModel) -> Bool {
        if vm.isInlineTextEditing || vm.isShowingOCRSheet || vm.isShowingSettingsSheet { return true }
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSText { return true }
        return false
    }

    // MARK: - Local Canvas Gestures & Single-Key Monitors

    private func setupCanvasEventMonitors() {
        gestureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel]) { [weak self] event in
            guard let self, let vm = self.viewModel,
                  let win = event.window,
                  win === self.studioWindow,
                  !vm.isShowingOCRSheet,
                  !vm.isShowingSettingsSheet else {
                return event
            }
            // Match 3-Zone Frosted Atelier canvas stage (`Left Rail: 200`, `Right Sheet: 276`, `Top Header: 50`)
            let loc = event.locationInWindow
            let contentSize = win.contentView?.bounds.size ?? win.frame.size
            let canvasMinX: CGFloat = 200
            let canvasMaxX = contentSize.width - 276
            let canvasMaxY = contentSize.height - 50
            guard loc.x >= canvasMinX, loc.x <= canvasMaxX, loc.y >= 0, loc.y <= canvasMaxY else {
                return event
            }

            if event.type == .magnify {
                vm.applyMagnificationDelta(Double(event.magnification))
                return nil
            } else if event.type == .scrollWheel {
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if !flags.intersection([.option, .command]).isEmpty {
                    let zoomDelta = Double(event.scrollingDeltaY) * 0.008
                    vm.applyMagnificationDelta(zoomDelta)
                    return nil
                } else if vm.zoomLevel > 1.01 {
                    vm.applyScrollPan(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
                    return nil
                }
            }
            return event
        }

        keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            guard let self, let vm = self.viewModel else { return event }
            if event.keyCode == 49 && vm.isPeekingOriginal {
                vm.isPeekingOriginal = false
                return nil
            }
            return event
        }

        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let vm = self.viewModel,
                  let win = event.window,
                  win === self.studioWindow,
                  win.attachedSheet == nil else {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if !flags.intersection([.command, .option, .control]).isEmpty {
                return event
            }
            if self.isTextInputActive(vm: vm) {
                return event
            }

            let stepPx: CGFloat = flags.contains(.shift) ? 10.0 : 1.5

            switch event.keyCode {
            case 49:
                if !event.isARepeat {
                    vm.isPeekingOriginal = true
                }
                return nil
            case 51, 117:
                if vm.hasDeletableSelection {
                    vm.deleteSelectedAnnotation()
                    return nil
                }
            case 53:
                if vm.activeTool == .crop {
                    vm.activeTool = .select
                    return nil
                } else if vm.selectedAnnotationID != nil {
                    vm.selectedAnnotationID = nil
                    return nil
                } else if vm.selectedPaintItemID != nil {
                    vm.selectedPaintItemID = nil
                    return nil
                } else if vm.activeTool != .select {
                    vm.activeTool = .select
                    return nil
                }
            case 123:
                if vm.hasDeletableSelection {
                    vm.nudgeSelectedAnnotation(dxPixels: -stepPx, dyPixels: 0)
                    return nil
                }
            case 124:
                if vm.hasDeletableSelection {
                    vm.nudgeSelectedAnnotation(dxPixels: stepPx, dyPixels: 0)
                    return nil
                }
            case 125:
                if vm.hasDeletableSelection {
                    vm.nudgeSelectedAnnotation(dxPixels: 0, dyPixels: stepPx)
                    return nil
                }
            case 126:
                if vm.hasDeletableSelection {
                    vm.nudgeSelectedAnnotation(dxPixels: 0, dyPixels: -stepPx)
                    return nil
                }
            case 36:
                if vm.activeTool == .crop {
                    vm.applyCrop()
                    return nil
                }
            default:
                if let chars = event.charactersIgnoringModifiers {
                    switch chars {
                    case "1": vm.activeTool = .select; return nil
                    case "2": vm.activeTool = .crop; return nil
                    case "3": vm.activeTool = .arrow; return nil
                    case "4": vm.activeTool = .rectangle; return nil
                    case "5": vm.activeTool = .freehand; return nil
                    case "6": vm.activeTool = .spotlight; return nil
                    case "7": vm.activeTool = .counter; return nil
                    case "8": vm.activeTool = .text; return nil
                    case "9": vm.activeTool = .redact; return nil
                    default: break
                    }
                }
            }
            return event
        }
    }
}

@main
struct TintaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = EditorViewModel()

    var body: some Scene {
        Window("tinta", id: "studio") {
            EditorView(viewModel: viewModel)
                .background(
                    StudioWindowObserver { win in
                        appDelegate.attachStudioWindow(win)
                    }
                )
                .onAppear {
                    appDelegate.viewModel = viewModel
                }
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About tinta") {
                    appDelegate.menuShowAbout()
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    appDelegate.openSettings()
                }
                .keyboardShortcut(",", modifiers: [.command])

                Menu("Appearance") {
                    ForEach(AppThemeMode.allCases) { mode in
                        Button {
                            viewModel.settings.themeMode = mode
                        } label: {
                            if viewModel.settings.themeMode == mode {
                                Text("✓ \(mode.menuTitle)")
                            } else {
                                Text(mode.menuTitle)
                            }
                        }
                    }
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("Snap Region or Window") {
                    viewModel.snapRegion()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Snap Window") {
                    viewModel.snapWindow()
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])

                Button("Snap Full Screen") {
                    viewModel.snapFullScreen()
                }
                .keyboardShortcut("n", modifiers: [.command, .option])

                Button("Snap in 3 Seconds") {
                    viewModel.snapWithTimer(seconds: 3)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Show tinta Studio") {
                    appDelegate.showStudioWindow()
                }
                .keyboardShortcut("1", modifiers: [.command, .option])

                Button("Open Image…") {
                    viewModel.openImageFile()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText,
                       let undoMgr = textResp.undoManager, undoMgr.canUndo {
                        undoMgr.undo()
                    } else {
                        viewModel.undoAnnotation()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command])

                Button("Redo") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText,
                       let undoMgr = textResp.undoManager, undoMgr.canRedo {
                        undoMgr.redo()
                    } else {
                        viewModel.redoAnnotation()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])

                Divider()

                Button("Duplicate Selected") {
                    viewModel.duplicateSelectedAnnotation()
                }
                .keyboardShortcut("d", modifiers: [.command])
                .disabled(!viewModel.hasDeletableSelection)

                Button("Delete Selected") {
                    viewModel.deleteSelectedAnnotation()
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(!viewModel.hasDeletableSelection)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Cut") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText {
                        textResp.cut(nil)
                    }
                }
                .keyboardShortcut("x", modifiers: [.command])

                Button("Copy") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText {
                        textResp.copy(nil)
                    } else {
                        viewModel.copyOutputToClipboard()
                    }
                }
                .keyboardShortcut("c", modifiers: [.command])

                Button("Paste") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText {
                        textResp.paste(nil)
                    } else {
                        viewModel.pasteFromClipboard()
                    }
                }
                .keyboardShortcut("v", modifiers: [.command])

                Button("Select All") {
                    if let textResp = NSApp.keyWindow?.firstResponder as? NSText {
                        textResp.selectAll(nil)
                    }
                }
                .keyboardShortcut("a", modifiers: [.command])

                Divider()

                Button("Copy All Text (OCR)") {
                    viewModel.copyAllOCRText()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Button("Auto-Redact Sensitive Info") {
                    viewModel.autoRedactSensitiveData()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }

            CommandGroup(after: .saveItem) {
                Button("Export Image…") {
                    viewModel.saveOutputToDisk()
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Save As…") {
                    viewModel.saveOutputToDisk(forceSavePanel: true)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Zoom In") {
                    viewModel.zoomIn()
                }
                .keyboardShortcut("=", modifiers: [.command])

                Button("Zoom Out") {
                    viewModel.zoomOut()
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button("Zoom to Fit") {
                    viewModel.resetZoom()
                }
                .keyboardShortcut("0", modifiers: [.command])

                Button("Reset Layout Controls") {
                    viewModel.resetStyleControls()
                }
                .keyboardShortcut("0", modifiers: [.command, .shift])
            }

            CommandMenu("Tools") {
                Button(viewModel.isPaintMode ? "Switch to Studio Mode" : "Switch to Paint Mode (Multi-Screenshot)") {
                    viewModel.toggleWorkspaceMode()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                ForEach(EditorTool.allCases) { tool in
                    Button(tool.rawValue) {
                        viewModel.activeTool = tool
                    }
                    .keyboardShortcut(KeyEquivalent(Character(tool.shortcutLabel)), modifiers: [.command])
                }

                Divider()

                Button("Pin Current Image on Top") {
                    viewModel.pinCurrentImage()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Button("Inspect OCR Text…") {
                    viewModel.openOCRInspector()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

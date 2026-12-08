import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum SelectionDragAction: Equatable {
    case none
    case moveWhole
    case moveStart
    case moveEnd
    case resizeCorner(moveMinX: Bool, moveMinY: Bool)
    case scaleTextFont(centerUV: CGPoint, initialDist: CGFloat, initialFontSize: Double, isNWSE: Bool)
    case scaleCounterSize(centerUV: CGPoint, initialDist: CGFloat, initialStrokeWidth: Double, isNWSE: Bool)
    case resizePaintBoard(edge: PaintBoardResizeEdge)
    case movePaintItem(id: UUID)
    case resizePaintItemCorner(id: UUID, moveMinX: Bool, moveMinY: Bool)
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published private(set) var sourceImage: NSImage
    @Published private(set) var analysis: ImageAnalysisResult
    @Published var settings: StyleSettings = StyleSettings() {
        didSet {
            if oldValue.themeMode != settings.themeMode {
                onAppearanceChanged?()
            }
            if workspaceMode == .paint && !isRestoringPreferences {
                let desiredFill: PaintBoardFill = (settings.backgroundMode == .solid)
                    ? PaintBoardFill.from(swiftUIColor: settings.solidColor)
                    : .clear
                if paintBoardFill != desiredFill {
                    paintBoardFill = desiredFill
                    return
                }
            }
            if shouldPersistWorkflowPrefs(from: oldValue, to: settings) {
                persistWorkflowPreferences()
            }
            if shouldRefreshCanvas(from: oldValue, to: settings) {
                refreshPreview()
            } else if oldValue.exportScale != settings.exportScale {
                let dims = CanvasRenderer.outputPixelDimensions(analysis: analysis, settings: settings)
                self.outputDimensionsText = "\(dims.width) × \(dims.height) px"
            }
        }
    }

    // UI Appearance & Settings Sheet State
    @Published private(set) var systemIsDark: Bool = EditorViewModel.detectSystemDarkMode() {
        didSet {
            if oldValue != systemIsDark {
                onAppearanceChanged?()
            }
        }
    }
    @Published var isShowingSettingsSheet: Bool = false
    var onAppearanceChanged: (() -> Void)?
    private var systemThemeObserver: NSObjectProtocol?

    // Active Tool & Zoom / Pan / Peek Original
    @Published var activeTool: EditorTool = .select {
        didSet {
            if activeTool != oldValue && isInlineTextEditing {
                commitInlineTextEdit()
            }
            if activeTool != oldValue {
                draftAnnotation = nil
                if activeTool != .select {
                    selectedAnnotationID = nil
                }
            }
            if activeTool == .crop {
                enterCropMode()
            } else if oldValue == .crop {
                croppingPaintItemID = nil
                refreshPreview()
            }
        }
    }

    @Published var zoomLevel: Double = 1.0
    @Published var panOffset: CGSize = .zero
    @Published var isPeekingOriginal: Bool = false {
        didSet { refreshPreview() }
    }

    // Clipboard Change Detection Banner
    @Published var hasPendingClipboardImage: Bool = false
    private var lastObservedPasteboardChangeCount: Int = NSPasteboard.general.changeCount

    // Interactive Crop State (normalized [0...1] on `sourceImage`, centered by default)
    static let defaultCenteredCropRect = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
    @Published var cropDraftNormalized: CGRect = EditorViewModel.defaultCenteredCropRect
    private var cropDragAction: SelectionDragAction = .none
    private var cropOriginalBox: CGRect? = nil

    // Annotations & Drawing State
    @Published var annotations: [AnnotationItem] = [] {
        didSet { refreshPreview() }
    }
    @Published var draftAnnotation: AnnotationItem? {
        didSet { refreshPreview() }
    }
    @Published var selectedAnnotationID: UUID?

    private var isSyncingInspector = false
    private var isRestoringPreferences = false
    private var isBatchingUpdates = false
    private var isPaintSourcePreviewOnly = false

    @Published var annotationColor: Color = Color(red: 0.169, green: 0.231, blue: 1.00) {
        didSet {
            guard !isSyncingInspector else { return }
            applyColorToSelectionIfNeeded()
            if isInlineTextEditing { refreshPreview() }
        }
    }
    @Published var strokeWidth: Double = 4.5 {
        didSet {
            let clamped = min(12.0, max(1.0, strokeWidth))
            if clamped != strokeWidth {
                strokeWidth = clamped
                return
            }
            guard !isSyncingInspector else { return }
            applyStrokeToSelectionIfNeeded()
        }
    }
    @Published var textFontSize: Double = 26.0 {
        didSet {
            let clamped = min(96.0, max(10.0, textFontSize))
            if clamped != textFontSize {
                textFontSize = clamped
                return
            }
            guard !isSyncingInspector else { return }
            persistWorkflowPreferences()
            applyFontSizeToSelectionIfNeeded()
            if isInlineTextEditing { refreshPreview() }
        }
    }
    @Published var textBgStyle: TextBackgroundStyle = .transparent {
        didSet {
            persistWorkflowPreferences()
            guard !isSyncingInspector else { return }
            applyTextBgStyleToSelectionIfNeeded()
            if isInlineTextEditing { refreshPreview() }
        }
    }
    @Published var redactStyle: RedactStyle = .pixelate {
        didSet {
            persistWorkflowPreferences()
            guard !isSyncingInspector else { return }
            applyRedactStyleToSelectionIfNeeded()
        }
    }
    @Published var shapeKind: ShapeKind = .rectangle {
        didSet {
            guard !isSyncingInspector else { return }
            applyShapeToSelectionIfNeeded()
        }
    }
    @Published var shapeFillStyle: ShapeFillStyle = .outline {
        didSet {
            guard !isSyncingInspector else { return }
            applyShapeToSelectionIfNeeded()
        }
    }

    @Published var drawBrushStyle: DrawBrushStyle = .pen {
        didSet {
            guard !isSyncingInspector else { return }
            applyFreehandStyleToSelectionIfNeeded()
        }
    }

    // Inline Canvas Text Editor State
    @Published var isInlineTextEditing: Bool = false
    @Published var inlineTextValue: String = "" {
        didSet {
            if isInlineTextEditing { refreshPreview() }
        }
    }
    @Published var inlineTextAnchorUV: CGPoint = CGPoint(x: 0.5, y: 0.5)
    private var editingExistingTextID: UUID? = nil

    // Paint Mode (Multi-Screenshot Resizable Workspace) State
    @Published private(set) var workspaceMode: WorkspaceMode = .studio
    @Published var paintBoardSize: CGSize = CGSize(width: 1600, height: 1000)
    @Published var paintItems: [PaintScreenshotItem] = []
    @Published var selectedPaintItemID: UUID? = nil
    @Published var paintBoardFill: PaintBoardFill = .white {
        didSet {
            guard workspaceMode == .paint else { return }
            rebuildPaintBoardComposite()
        }
    }
    @Published var paintItemStyle: PaintItemCardStyle = .none {
        didSet {
            guard workspaceMode == .paint else { return }
            rebuildPaintBoardComposite()
        }
    }
    @Published var activeAlignmentGuide: PaintAlignmentGuide = PaintAlignmentGuide()
    @Published private(set) var croppingPaintItemID: UUID? = nil

    private var savedStudioSettingsBeforePaint: StyleSettings? = nil
    private var savedStudioSingleImage: NSImage? = nil
    private var paintDragOriginalItemFrame: CGRect? = nil
    private var boardResizeStartSize: CGSize? = nil
    private var boardResizePxPerLocalPt: CGFloat = 1.0
    private var boardResizeBaseItems: [PaintScreenshotItem] = []
    private var boardResizeBaseAnnotations: [AnnotationItem] = []

    private var undoStack: [CanvasUndoState] = []
    private var redoStack: [CanvasUndoState] = []
    private var dragStartSourcePoint: CGPoint?
    private var movingOriginalStart: CGPoint?
    private var movingOriginalEnd: CGPoint?
    private var movingOriginalBox: CGRect?
    private var movingOriginalFreehandPoints: [CGPoint]?
    private var activeFreehandPoints: [CGPoint] = []
    private var didPushUndoForCurrentDrag: Bool = false
    private(set) var currentDragAction: SelectionDragAction = .none
    var onPresentStudioWindowRequested: (() -> Void)?
    var onHideStudioWindowRequested: (() -> Void)?
    private var lastClickTime: Date = .distantPast
    private var lastClickID: UUID? = nil

    // OCR State
    @Published var isShowingOCRSheet: Bool = false
    @Published var isScanningOCR: Bool = false
    @Published private(set) var latestOCR: OCRScanOutput?

    // Saved Presets & Recent History
    @Published var savedPresets: [SavedStylePreset] = []
    @Published var newPresetName: String = ""
    @Published private(set) var history: [HistoryEntry] = []

    // Preview & Feedback
    @Published private(set) var previewImage: NSImage?
    @Published private(set) var outputDimensionsText: String = ""
    @Published var toastMessage: String?
    @Published var isDropTargeted: Bool = false

    private var toastTask: Task<Void, Never>?
    private let presetsStorageKey = "tinta.savedStylePresets.v2"
    private let prefsStorageKey = "tinta.workflowPrefs.v1"

    init() {
        let initial = ImageAnalyzer.makeWelcomeSampleImage()
        let initialAnalysis = ImageAnalyzer.analyze(initial)
        self.sourceImage = initial
        self.analysis = initialAnalysis
        self.history = [HistoryEntry(image: initial, analysis: initialAnalysis, label: "Sample Card", timestamp: Date())]
        loadPresetsFromStorage()
        loadWorkflowPreferences()
        startObservingSystemAppearance()
        refreshPreview()
    }

    deinit {
        if let obs = systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
    }

    // MARK: - Appearance & Auto System Design Detection

    nonisolated static func detectSystemDarkMode() -> Bool {
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            return style.caseInsensitiveCompare("Dark") == .orderedSame
        }
        return false
    }

    var effectiveIsDark: Bool {
        switch settings.themeMode {
        case .system: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }

    var effectiveColorScheme: ColorScheme {
        effectiveIsDark ? .dark : .light
    }

    func refreshSystemAppearance() {
        systemIsDark = Self.detectSystemDarkMode()
    }

    private func startObservingSystemAppearance() {
        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSystemAppearance()
            }
        }
    }

    private func shouldPersistWorkflowPrefs(from old: StyleSettings, to new: StyleSettings) -> Bool {
        old.autoCopyAfterSnap != new.autoCopyAfterSnap
            || old.hideWindowAfterCopy != new.hideWindowAfterCopy
            || old.exportFormat != new.exportFormat
            || old.exportScale != new.exportScale
            || old.themeMode != new.themeMode
            || old.quickSaveFolderPath != new.quickSaveFolderPath
    }

    private func shouldRefreshCanvas(from old: StyleSettings, to new: StyleSettings) -> Bool {
        // Only re-render the CoreGraphics canvas when an actual visual/layout property changed.
        old.backgroundMode != new.backgroundMode
            || old.selectedPreset != new.selectedPreset
            || old.padding != new.padding
            || old.inset != new.inset
            || old.cornerRadius != new.cornerRadius
            || old.shadowIntensity != new.shadowIntensity
            || old.imageScale != new.imageScale
            || old.autoBalance != new.autoBalance
            || old.useAutoInsetColor != new.useAutoInsetColor
            || old.manualInsetColor != new.manualInsetColor
            || old.manualCropRectNormalized != new.manualCropRectNormalized
            || old.aspectRatio != new.aspectRatio
            || old.windowChrome != new.windowChrome
            || old.customStartColor != new.customStartColor
            || old.customEndColor != new.customEndColor
            || old.customAngle != new.customAngle
            || old.solidColor != new.solidColor
            || old.wallpaperImage !== new.wallpaperImage
            || old.wallpaperBlur != new.wallpaperBlur
            || old.wallpaperDim != new.wallpaperDim
    }

    var isCropModeActive: Bool {
        activeTool == .crop
    }

    var hasActiveManualCrop: Bool {
        settings.manualCropRectNormalized != nil
    }

    var allActiveAnnotations: [AnnotationItem] {
        var result: [AnnotationItem] = []
        for item in annotations {
            if isInlineTextEditing && editingExistingTextID == item.id {
                let liveStr = inlineTextValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !liveStr.isEmpty {
                    var liveCopy = item
                    liveCopy.kind = .text(content: liveStr, bgStyle: textBgStyle)
                    liveCopy.setColor(annotationColor)
                    liveCopy.fontSize = textFontSize
                    result.append(liveCopy)
                }
            } else {
                result.append(item)
            }
        }
        if isInlineTextEditing && editingExistingTextID == nil {
            let liveStr = inlineTextValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !liveStr.isEmpty {
                result.append(
                    AnnotationItem(
                        kind: .text(content: liveStr, bgStyle: textBgStyle),
                        start: inlineTextAnchorUV,
                        end: inlineTextAnchorUV,
                        color: NSColor(annotationColor),
                        strokeWidth: strokeWidth,
                        fontSize: textFontSize
                    )
                )
            }
        }
        if let draft = draftAnnotation {
            result.append(draft)
        }
        return result
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var isSelectedAnnotationText: Bool {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return false }
        if case .text = item.kind { return true }
        return false
    }

    var isSelectedAnnotationRedact: Bool {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return false }
        if case .redact = item.kind { return true }
        return false
    }

    var isSelectedAnnotationShape: Bool {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return false }
        if case .shape = item.kind { return true }
        return false
    }

    var isSelectedAnnotationFreehand: Bool {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return false }
        if case .freehand = item.kind { return true }
        return false
    }

    var isSelectedAnnotationCounter: Bool {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return false }
        if case .counter = item.kind { return true }
        return false
    }

    var isPaintMode: Bool {
        workspaceMode == .paint
    }

    var hasDeletableSelection: Bool {
        selectedAnnotationID != nil || (workspaceMode == .paint && selectedPaintItemID != nil)
    }

    var selectedPaintItemIsCropped: Bool {
        guard workspaceMode == .paint,
              let pID = selectedPaintItemID,
              let item = paintItems.first(where: { $0.id == pID }) else { return false }
        return item.isCropped
    }

    // MARK: - Paint Mode (MS-Paint Multi-Screenshot Workspace) Lifecycle

    func setWorkspaceMode(_ mode: WorkspaceMode) {
        guard mode != workspaceMode else { return }
        cancelInlineTextEdit()

        switch mode {
        case .paint:
            let incomingStudioCrop = settings.manualCropRectNormalized
            savedStudioSettingsBeforePaint = settings
            savedStudioSingleImage = sourceImage

            // Switch to plain white blank MS-Paint workspace (`Flush` 0px frame) in one batched mutation
            isBatchingUpdates = true
            isRestoringPreferences = true
            var paintSettings = settings
            paintSettings.padding = 0
            paintSettings.inset = 0
            paintSettings.cornerRadius = 0
            paintSettings.shadowIntensity = 0
            paintSettings.imageScale = 100
            paintSettings.autoBalance = false
            paintSettings.manualCropRectNormalized = nil
            paintSettings.aspectRatio = .auto
            paintSettings.windowChrome = .none
            paintSettings.backgroundMode = .solid
            paintSettings.solidColor = .white
            settings = paintSettings
            isRestoringPreferences = false

            paintBoardFill = .white

            if paintItems.isEmpty {
                var firstItem = PaintScreenshotItem(image: sourceImage, label: "Screenshot 1")
                if let crop = incomingStudioCrop {
                    firstItem.cropNormalized = crop
                }
                let crop = firstItem.cropNormalized
                let imgW = max(20.0, (firstItem.naturalPixelSize.width * crop.width).rounded())
                let imgH = max(20.0, (firstItem.naturalPixelSize.height * crop.height).rounded())
                let margin: CGFloat = 24.0
                // Provide immediate plain white workspace room on right & bottom so user can paste/snap next SS or resize freely
                let initBoardW = max(1400.0, imgW + 440.0)
                let initBoardH = max(860.0, imgH + 140.0)
                var placedFirst = firstItem
                placedFirst.framePx = CGRect(x: margin, y: margin, width: imgW, height: imgH)

                // Remap any existing annotations onto Screenshot 1's position on the Paint board
                if !annotations.isEmpty {
                    let cw = max(0.001, crop.width)
                    let ch = max(0.001, crop.height)
                    annotations = annotations.map { ann in
                        var copy = ann
                        let sx = (ann.start.x - crop.minX) / cw
                        let sy = (ann.start.y - crop.minY) / ch
                        let ex = (ann.end.x - crop.minX) / cw
                        let ey = (ann.end.y - crop.minY) / ch
                        copy.start = CGPoint(
                            x: min(1.0, max(0.0, (margin + sx * imgW) / initBoardW)),
                            y: min(1.0, max(0.0, (margin + sy * imgH) / initBoardH))
                        )
                        copy.end = CGPoint(
                            x: min(1.0, max(0.0, (margin + ex * imgW) / initBoardW)),
                            y: min(1.0, max(0.0, (margin + ey * imgH) / initBoardH))
                        )
                        if case .freehand(let pts, let style) = ann.kind {
                            copy.kind = .freehand(
                                points: pts.map { p in
                                    let px = (p.x - crop.minX) / cw
                                    let py = (p.y - crop.minY) / ch
                                    return CGPoint(
                                        x: min(1.0, max(0.0, (margin + px * imgW) / initBoardW)),
                                        y: min(1.0, max(0.0, (margin + py * imgH) / initBoardH))
                                    )
                                },
                                style: style
                            )
                        }
                        return copy
                    }
                }

                paintBoardSize = CGSize(width: initBoardW, height: initBoardH)
                paintItems = [placedFirst]
                selectedPaintItemID = placedFirst.id
            }

            workspaceMode = .paint
            activeTool = .select
            selectedAnnotationID = nil
            undoStack.removeAll()
            redoStack.removeAll()
            zoomLevel = 1.0
            panOffset = .zero
            latestOCR = nil
            isBatchingUpdates = false
            rebuildPaintBoardComposite()
            showToast("Paint Mode · Drag edges to resize white space or Snap/Paste more screenshots")

        case .studio:
            ensureFullResPaintCompositeIfNeeded()
            let currentTheme = settings.themeMode
            let currentFmt = settings.exportFormat
            let currentScl = settings.exportScale
            let currentAutoCopy = settings.autoCopyAfterSnap

            isBatchingUpdates = true
            workspaceMode = .studio
            activeTool = .select
            croppingPaintItemID = nil
            selectedPaintItemID = nil
            activeAlignmentGuide = PaintAlignmentGuide()

            if var restored = savedStudioSettingsBeforePaint {
                restored.themeMode = currentTheme
                restored.exportFormat = currentFmt
                restored.exportScale = currentScl
                restored.autoCopyAfterSnap = currentAutoCopy
                restored.manualCropRectNormalized = nil
                isRestoringPreferences = true
                settings = restored
                isRestoringPreferences = false
            } else {
                settings.resetLayout()
                settings.manualCropRectNormalized = nil
            }

            // If user combined multiple screenshots in Paint Mode, keep their composite + annotations ready to frame in Studio Mode;
            // if only 1 screenshot was present, remap annotations back onto that single screenshot so zero work is lost!
            if paintItems.count == 1 {
                let singleItem = paintItems[0]
                let f = singleItem.framePx
                let bw = max(1.0, paintBoardSize.width)
                let bh = max(1.0, paintBoardSize.height)

                if !annotations.isEmpty, f.width > 1, f.height > 1 {
                    let subCrop = singleItem.cropNormalized
                    annotations = annotations.map { ann in
                        var copy = ann
                        let relStartX = min(1.0, max(0.0, (ann.start.x * bw - f.minX) / f.width))
                        let relStartY = min(1.0, max(0.0, (ann.start.y * bh - f.minY) / f.height))
                        let relEndX   = min(1.0, max(0.0, (ann.end.x * bw - f.minX) / f.width))
                        let relEndY   = min(1.0, max(0.0, (ann.end.y * bh - f.minY) / f.height))
                        copy.start = CGPoint(
                            x: subCrop.minX + relStartX * subCrop.width,
                            y: subCrop.minY + relStartY * subCrop.height
                        )
                        copy.end = CGPoint(
                            x: subCrop.minX + relEndX * subCrop.width,
                            y: subCrop.minY + relEndY * subCrop.height
                        )
                        if case .freehand(let pts, let style) = ann.kind {
                            copy.kind = .freehand(
                                points: pts.map { p in
                                    let rx = min(1.0, max(0.0, (p.x * bw - f.minX) / f.width))
                                    let ry = min(1.0, max(0.0, (p.y * bh - f.minY) / f.height))
                                    return CGPoint(x: subCrop.minX + rx * subCrop.width, y: subCrop.minY + ry * subCrop.height)
                                },
                                style: style
                            )
                        }
                        return copy
                    }
                }
                if singleItem.isCropped {
                    settings.manualCropRectNormalized = singleItem.cropNormalized
                }
                sourceImage = singleItem.image
                analysis = ImageAnalyzer.analyze(singleItem.image)
            } else if paintItems.isEmpty, let single = savedStudioSingleImage {
                sourceImage = single
                analysis = ImageAnalyzer.analyze(single)
                annotations = []
            } else {
                analysis = ImageAnalyzer.analyze(sourceImage)
            }

            // Clear paintItems & saved Studio single-image reference on exit to release RAM and ensure clean future round-trips.
            paintItems.removeAll()
            savedStudioSingleImage = nil
            savedStudioSettingsBeforePaint = nil

            undoStack.removeAll()
            redoStack.removeAll()
            zoomLevel = 1.0
            panOffset = .zero
            latestOCR = nil
            isBatchingUpdates = false
            refreshPreview()
            showToast("Studio Mode")
        }
    }

    func toggleWorkspaceMode() {
        setWorkspaceMode(workspaceMode == .paint ? .studio : .paint)
    }

    func rebuildPaintBoardComposite(previewOnly: Bool = false) {
        guard workspaceMode == .paint else { return }
        let boardImg = PaintCompositor.renderBoardImage(
            boardPixelSize: paintBoardSize,
            items: paintItems,
            fill: paintBoardFill,
            itemStyle: paintItemStyle,
            maxDimension: previewOnly ? 1800 : nil
        )
        self.isPaintSourcePreviewOnly = previewOnly
        self.sourceImage = boardImg
        self.analysis = PaintCompositor.fastBoardAnalysis(
            boardPixelSize: paintBoardSize,
            fill: paintBoardFill
        )
        self.latestOCR = nil
        refreshPreview()
    }

    private func ensureFullResPaintCompositeIfNeeded() {
        guard workspaceMode == .paint, isPaintSourcePreviewOnly else { return }
        rebuildPaintBoardComposite(previewOnly: false)
    }

    func appendScreenshotToPaintBoard(_ image: NSImage, label: String = "Screenshot", fromSnap: Bool = false) {
        pushUndoSnapshot()
        var newItem = PaintScreenshotItem(
            image: image,
            label: "\(label) \(paintItems.count + 1)"
        )
        let oldBoardSize = paintBoardSize
        let placement = PaintCompositor.computePlacementForNewItem(
            naturalSize: newItem.naturalPixelSize,
            existingItems: paintItems,
            selectedItemID: selectedPaintItemID,
            currentBoardSize: paintBoardSize
        )
        newItem.framePx = placement.framePx

        if placement.updatedBoardSize != oldBoardSize {
            remapAnnotationsForBoardResize(from: oldBoardSize, to: placement.updatedBoardSize)
            paintBoardSize = placement.updatedBoardSize
        }

        paintItems.append(newItem)
        activeTool = .select
        selectedAnnotationID = nil
        selectedPaintItemID = newItem.id
        rebuildPaintBoardComposite()

        if fromSnap && settings.autoCopyAfterSnap {
            if let pngData = CanvasRenderer.renderPNGData(
                sourceImage: sourceImage,
                analysis: analysis,
                settings: settings,
                annotations: annotations
            ), let outImg = NSImage(data: pngData) {
                CaptureService.copyToClipboard(pngData: pngData, image: outImg)
                lastObservedPasteboardChangeCount = NSPasteboard.general.changeCount
                showToast("✓ Added to Paint Board & Auto-Copied")
                return
            }
        }

        if paintItems.count == 1 {
            showToast("Placed on Paint Board")
        } else if placement.placedRight {
            showToast("✓ Added & Snapped to Right")
        } else {
            showToast("✓ Added Stacked — resize board edge or drag to arrange")
        }
    }

    func startNewBlankPaintBoard(width: CGFloat = 1600, height: CGFloat = 1000) {
        if workspaceMode != .paint {
            setWorkspaceMode(.paint)
        }
        pushUndoSnapshot()
        paintItems.removeAll()
        annotations.removeAll()
        selectedPaintItemID = nil
        selectedAnnotationID = nil
        paintBoardFill = .white
        syncSettingsFromPaintBoardFill(.white)
        paintBoardSize = CGSize(width: max(320, width), height: max(240, height))
        zoomLevel = 1.0
        panOffset = .zero
        rebuildPaintBoardComposite()
        showToast("New Blank White Paint Board")
    }

    func fitPaintBoardToItems(marginPx: CGFloat = 24.0) {
        guard workspaceMode == .paint, !paintItems.isEmpty else { return }
        pushUndoSnapshot()
        let minX = paintItems.map(\.framePx.minX).min() ?? 0
        let minY = paintItems.map(\.framePx.minY).min() ?? 0
        let shiftX = marginPx - minX
        let shiftY = marginPx - minY

        for idx in paintItems.indices {
            paintItems[idx].framePx.origin.x += shiftX
            paintItems[idx].framePx.origin.y += shiftY
        }

        let maxX = paintItems.map(\.framePx.maxX).max() ?? 400
        let maxY = paintItems.map(\.framePx.maxY).max() ?? 300
        let newSize = CGSize(
            width: max(240, (maxX + marginPx).rounded()),
            height: max(180, (maxY + marginPx).rounded())
        )
        remapAnnotationsForBoardResize(from: paintBoardSize, to: newSize, pixelShiftX: shiftX, pixelShiftY: shiftY)
        paintBoardSize = newSize
        rebuildPaintBoardComposite()
        showToast("Fitted Paint Board (\(Int(newSize.width)) × \(Int(newSize.height)) px)")
    }

    func expandPaintBoard(addWidthPx: CGFloat, addHeightPx: CGFloat) {
        guard workspaceMode == .paint else { return }
        pushUndoSnapshot()
        let oldSize = paintBoardSize
        let newSize = CGSize(
            width: max(240, (oldSize.width + addWidthPx).rounded()),
            height: max(180, (oldSize.height + addHeightPx).rounded())
        )
        remapAnnotationsForBoardResize(from: oldSize, to: newSize)
        paintBoardSize = newSize
        rebuildPaintBoardComposite()
    }

    func bringSelectedPaintItemToFront() {
        guard workspaceMode == .paint,
              let id = selectedPaintItemID,
              let idx = paintItems.firstIndex(where: { $0.id == id }),
              idx < paintItems.count - 1 else { return }
        pushUndoSnapshot()
        let item = paintItems.remove(at: idx)
        paintItems.append(item)
        rebuildPaintBoardComposite()
    }

    func sendSelectedPaintItemToBack() {
        guard workspaceMode == .paint,
              let id = selectedPaintItemID,
              let idx = paintItems.firstIndex(where: { $0.id == id }),
              idx > 0 else { return }
        pushUndoSnapshot()
        let item = paintItems.remove(at: idx)
        paintItems.insert(item, at: 0)
        rebuildPaintBoardComposite()
    }

    func resetSelectedPaintItemOriginalSize() {
        guard workspaceMode == .paint,
              let id = selectedPaintItemID,
              let idx = paintItems.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshot()
        let nat = paintItems[idx].naturalPixelSize
        let crop = paintItems[idx].cropNormalized
        paintItems[idx].framePx.size = CGSize(
            width: max(20, (nat.width * crop.width).rounded()),
            height: max(20, (nat.height * crop.height).rounded())
        )
        if paintItems[idx].framePx.maxX > paintBoardSize.width || paintItems[idx].framePx.maxY > paintBoardSize.height {
            let oldSize = paintBoardSize
            let newSize = CGSize(
                width: max(oldSize.width, paintItems[idx].framePx.maxX + 24),
                height: max(oldSize.height, paintItems[idx].framePx.maxY + 24)
            )
            remapAnnotationsForBoardResize(from: oldSize, to: newSize)
            paintBoardSize = newSize
        }
        rebuildPaintBoardComposite()
        showToast("100% Original Screenshot Scale")
    }

    private func remapAnnotationsForBoardResize(
        from oldSize: CGSize,
        to newSize: CGSize,
        pixelShiftX: CGFloat = 0,
        pixelShiftY: CGFloat = 0
    ) {
        guard !annotations.isEmpty,
              oldSize.width > 1, oldSize.height > 1,
              newSize.width > 1, newSize.height > 1 else { return }
        annotations = annotations.map { item in
            var copy = item
            let sx = (item.start.x * oldSize.width + pixelShiftX) / newSize.width
            let sy = (item.start.y * oldSize.height + pixelShiftY) / newSize.height
            let ex = (item.end.x * oldSize.width + pixelShiftX) / newSize.width
            let ey = (item.end.y * oldSize.height + pixelShiftY) / newSize.height
            copy.start = CGPoint(x: min(1.0, max(0.0, sx)), y: min(1.0, max(0.0, sy)))
            copy.end = CGPoint(x: min(1.0, max(0.0, ex)), y: min(1.0, max(0.0, ey)))
            if case .freehand(let pts, let style) = item.kind {
                copy.kind = .freehand(
                    points: pts.map { p in
                        let px = (p.x * oldSize.width + pixelShiftX) / newSize.width
                        let py = (p.y * oldSize.height + pixelShiftY) / newSize.height
                        return CGPoint(x: min(1.0, max(0.0, px)), y: min(1.0, max(0.0, py)))
                    },
                    style: style
                )
            }
            return copy
        }
    }

    // MARK: - Clipboard Change Detection

    func checkClipboardOnAppActivation() {
        let currentCount = NSPasteboard.general.changeCount
        guard currentCount != lastObservedPasteboardChangeCount else { return }
        lastObservedPasteboardChangeCount = currentCount
        if CaptureService.hasClipboardImage() {
            withAnimation(.easeOut(duration: 0.2)) {
                hasPendingClipboardImage = true
            }
        }
    }

    func acceptPendingClipboardImage() {
        hasPendingClipboardImage = false
        pasteFromClipboard()
    }

    func dismissPendingClipboardBanner() {
        withAnimation(.easeOut(duration: 0.18)) {
            hasPendingClipboardImage = false
        }
    }

    func setNewImage(_ image: NSImage, sourceLabel: String? = nil, recordHistory: Bool = true, fromSnap: Bool = false, cachedAnalysis: ImageAnalysisResult? = nil) {
        cancelInlineTextEdit()
        hasPendingClipboardImage = false
        lastObservedPasteboardChangeCount = NSPasteboard.general.changeCount

        let computedAnalysis: ImageAnalysisResult?
        if workspaceMode == .paint {
            computedAnalysis = cachedAnalysis
        } else {
            computedAnalysis = cachedAnalysis ?? ImageAnalyzer.analyze(image)
        }

        if recordHistory {
            let entry = HistoryEntry(
                image: image,
                analysis: computedAnalysis,
                label: sourceLabel ?? "Capture",
                timestamp: Date()
            )
            history.insert(entry, at: 0)
            if history.count > 6 {
                history.removeLast(history.count - 6)
            }
        }

        // In Paint Mode, Snap / Paste / Open / Drop / History Restore appends onto the active Paint Board!
        if workspaceMode == .paint {
            appendScreenshotToPaintBoard(image, label: sourceLabel ?? "Capture", fromSnap: fromSnap)
            return
        }

        isBatchingUpdates = true
        self.paintItems.removeAll()
        self.selectedPaintItemID = nil
        self.sourceImage = image
        self.analysis = computedAnalysis ?? ImageAnalyzer.analyze(image)
        self.settings.manualCropRectNormalized = nil
        if activeTool == .crop {
            activeTool = .select
        }
        self.annotations = []
        self.draftAnnotation = nil
        self.selectedAnnotationID = nil
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.latestOCR = nil
        self.zoomLevel = 1.0
        self.panOffset = .zero
        self.isPeekingOriginal = false
        isBatchingUpdates = false

        refreshPreview()

        if fromSnap && settings.autoCopyAfterSnap {
            if let pngData = CanvasRenderer.renderPNGData(
                sourceImage: sourceImage,
                analysis: analysis,
                settings: settings,
                annotations: annotations
            ), let outImg = NSImage(data: pngData) {
                CaptureService.copyToClipboard(pngData: pngData, image: outImg)
                lastObservedPasteboardChangeCount = NSPasteboard.general.changeCount
                showToast("✓ Captured & Auto-Copied to Clipboard")
                return
            }
        }

        if let label = sourceLabel {
            showToast(label)
        }
    }

    func restoreHistoryEntry(_ entry: HistoryEntry) {
        let cleanLabel = entry.label.hasPrefix("Loaded ")
            ? String(entry.label.dropFirst("Loaded ".count))
            : entry.label
        setNewImage(entry.image, sourceLabel: "Restored \(cleanLabel)", recordHistory: false, cachedAnalysis: entry.analysis)
    }

    func refreshPreview() {
        guard !isBatchingUpdates else { return }
        if isPeekingOriginal {
            self.previewImage = sourceImage
            let origW = Int(analysis.originalPixelSize.width.rounded())
            let origH = Int(analysis.originalPixelSize.height.rounded())
            self.outputDimensionsText = "Original · \(origW) × \(origH) px"
            return
        }

        let rendered = CanvasRenderer.render(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: allActiveAnnotations,
            ignoreCropForEditing: isCropModeActive,
            maxDimension: 1800
        )
        self.previewImage = rendered
        let dims = CanvasRenderer.outputPixelDimensions(analysis: analysis, settings: settings)
        self.outputDimensionsText = "\(dims.width) × \(dims.height) px"
    }

    // MARK: - Dynamic Hover & Drag Cursor Resolution

    func resolveHoverCursor(at localPt: CGPoint, mapper: PreviewCoordinateMapper) -> CanvasCursorKind {
        if isPeekingOriginal || isInlineTextEditing {
            return .arrow
        }

        let uv = mapper.sourceNormalized(fromLocalCanvasPoint: localPt)

        switch activeTool {
        case .crop:
            let box = cropDraftNormalized
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
            let tr = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.minY))
            let bl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.maxY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
            let grab: CGFloat = 13.0
            if hypot(localPt.x - tl.x, localPt.y - tl.y) <= grab || hypot(localPt.x - br.x, localPt.y - br.y) <= grab {
                return .resizeNWSE
            }
            if hypot(localPt.x - tr.x, localPt.y - tr.y) <= grab || hypot(localPt.x - bl.x, localPt.y - bl.y) <= grab {
                return .resizeNESW
            }
            if box.contains(uv) {
                return .openHand
            }
            return .crosshair

        case .text:
            if let hitID = hitTestAnnotation(at: uv),
               let item = annotations.first(where: { $0.id == hitID }),
               case .text = item.kind {
                return .iBeam
            }
            return .iBeam

        case .arrow, .rectangle, .freehand, .spotlight, .counter, .redact:
            return .crosshair

        case .select:
            if workspaceMode == .paint, let edge = hitTestPaintBoardResizeHandle(localPt: localPt, mapper: mapper) {
                return cursorForDragAction(.resizePaintBoard(edge: edge))
            }
            if let selID = selectedAnnotationID,
               let selItem = annotations.first(where: { $0.id == selID }),
               let handle = hitTestResizeHandle(item: selItem, localPt: localPt, mapper: mapper) {
                return cursorForDragAction(handle)
            }
            if hitTestAnnotation(at: uv) != nil {
                return .openHand
            }
            if workspaceMode == .paint {
                if let pID = selectedPaintItemID,
                   let pItem = paintItems.first(where: { $0.id == pID }),
                   let pHandle = hitTestPaintItemCornerHandle(item: pItem, localPt: localPt, mapper: mapper) {
                    return cursorForDragAction(pHandle)
                }
                if hitTestPaintItem(at: uv) != nil {
                    return .openHand
                }
            }
            return .arrow
        }
    }

    private func cursorForDragAction(_ action: SelectionDragAction) -> CanvasCursorKind {
        switch action {
        case .none: return .arrow
        case .moveWhole, .movePaintItem: return .closedHand
        case .moveStart, .moveEnd: return .crosshair
        case .resizeCorner(let moveMinX, let moveMinY):
            return (moveMinX == moveMinY) ? .resizeNWSE : .resizeNESW
        case .resizePaintItemCorner(_, let moveMinX, let moveMinY):
            return (moveMinX == moveMinY) ? .resizeNWSE : .resizeNESW
        case .scaleTextFont(_, _, _, let isNWSE):
            return isNWSE ? .resizeNWSE : .resizeNESW
        case .scaleCounterSize(_, _, _, let isNWSE):
            return isNWSE ? .resizeNWSE : .resizeNESW
        case .resizePaintBoard(let edge):
            switch edge {
            case .left, .right: return .resizeEW
            case .top, .bottom: return .resizeNS
            case .bottomRight: return .resizeNWSE
            }
        }
    }

    // MARK: - Zoom & Trackpad Pan Controls

    func zoomIn() {
        zoomLevel = min(3.0, (zoomLevel * 1.25 * 100).rounded() / 100)
    }

    func zoomOut() {
        let next = max(0.5, (zoomLevel / 1.25 * 100).rounded() / 100)
        zoomLevel = next
        if next <= 1.0 { panOffset = .zero }
    }

    func applyMagnificationDelta(_ delta: Double) {
        let next = min(3.0, max(0.5, zoomLevel * (1.0 + delta)))
        zoomLevel = (next * 100).rounded() / 100
        if zoomLevel <= 1.0 { panOffset = .zero }
    }

    func applyScrollPan(dx: CGFloat, dy: CGFloat) {
        guard zoomLevel > 1.01 else { return }
        let maxPan: CGFloat = 520 * CGFloat(zoomLevel - 1.0)
        panOffset = CGSize(
            width: min(maxPan, max(-maxPan, panOffset.width + dx)),
            height: min(maxPan, max(-maxPan, panOffset.height + dy))
        )
    }

    func resetZoom() {
        zoomLevel = 1.0
        panOffset = .zero
    }

    // MARK: - Quick Framing Presets

    func applyQuickFraming(padding: Double, inset: Double, radius: Double, shadow: Double) {
        var next = settings
        next.padding = padding
        next.inset = inset
        next.cornerRadius = radius
        next.shadowIntensity = shadow
        settings = next
    }

    // MARK: - Interactive Crop Tool (Supports Both Full Canvas & Per-Screenshot Crop in Paint Mode)

    private func enterCropMode() {
        selectedAnnotationID = nil
        if workspaceMode == .paint,
           let pID = selectedPaintItemID,
           let pItem = paintItems.first(where: { $0.id == pID }) {
            croppingPaintItemID = pID
            cropDraftNormalized = pItem.normalizedRect(in: paintBoardSize)
            refreshPreview()
            return
        }
        croppingPaintItemID = nil
        if let existing = settings.manualCropRectNormalized {
            cropDraftNormalized = existing
        } else {
            cropDraftNormalized = Self.defaultCenteredCropRect
        }
        refreshPreview()
    }

    func applyCrop() {
        // Per-Screenshot Non-Destructive Crop in Paint Mode
        if workspaceMode == .paint,
           let pID = croppingPaintItemID ?? selectedPaintItemID,
           let pIdx = paintItems.firstIndex(where: { $0.id == pID }) {
            let itemBoxUV = paintItems[pIdx].normalizedRect(in: paintBoardSize)
            let trimmedUV = cropDraftNormalized.intersection(itemBoxUV)
            guard !trimmedUV.isNull,
                  trimmedUV.width > 0.015,
                  trimmedUV.height > 0.015,
                  itemBoxUV.width > 0.001,
                  itemBoxUV.height > 0.001 else {
                showToast("Crop region is too small")
                return
            }
            pushUndoSnapshot()
            let relX = (trimmedUV.minX - itemBoxUV.minX) / itemBoxUV.width
            let relY = (trimmedUV.minY - itemBoxUV.minY) / itemBoxUV.height
            let relW = trimmedUV.width / itemBoxUV.width
            let relH = trimmedUV.height / itemBoxUV.height
            let oldSub = paintItems[pIdx].cropNormalized
            paintItems[pIdx].cropNormalized = CGRect(
                x: min(0.98, max(0.0, oldSub.minX + relX * oldSub.width)),
                y: min(0.98, max(0.0, oldSub.minY + relY * oldSub.height)),
                width: min(1.0, max(0.02, relW * oldSub.width)),
                height: min(1.0, max(0.02, relH * oldSub.height))
            )
            paintItems[pIdx].framePx = CGRect(
                x: (trimmedUV.minX * paintBoardSize.width).rounded(),
                y: (trimmedUV.minY * paintBoardSize.height).rounded(),
                width: max(24.0, (trimmedUV.width * paintBoardSize.width).rounded()),
                height: max(24.0, (trimmedUV.height * paintBoardSize.height).rounded())
            )
            croppingPaintItemID = nil
            activeTool = .select
            rebuildPaintBoardComposite()
            showToast("✓ Cropped Selected Screenshot")
            return
        }

        guard cropDraftNormalized.width > 0.03, cropDraftNormalized.height > 0.03 else {
            showToast("Crop region is too small")
            return
        }
        // If crop covers essentially the entire image, clear manual crop so full centered bounds are used
        if cropDraftNormalized.minX <= 0.005,
           cropDraftNormalized.minY <= 0.005,
           cropDraftNormalized.width >= 0.99,
           cropDraftNormalized.height >= 0.99 {
            settings.manualCropRectNormalized = nil
        } else {
            settings.manualCropRectNormalized = cropDraftNormalized
        }
        activeTool = .select
        showToast("✓ Applied Crop")
    }

    func resetCrop() {
        if workspaceMode == .paint,
           let pID = croppingPaintItemID ?? selectedPaintItemID,
           let pIdx = paintItems.firstIndex(where: { $0.id == pID }),
           (paintItems[pIdx].isCropped || activeTool == .crop) {
            pushUndoSnapshot()
            let curCrop = paintItems[pIdx].cropNormalized
            let scaleX = paintItems[pIdx].framePx.width / max(1.0, paintItems[pIdx].naturalPixelSize.width * curCrop.width)
            paintItems[pIdx].cropNormalized = CGRect(x: 0, y: 0, width: 1, height: 1)
            paintItems[pIdx].framePx.size = CGSize(
                width: max(40.0, (paintItems[pIdx].naturalPixelSize.width * scaleX).rounded()),
                height: max(40.0, (paintItems[pIdx].naturalPixelSize.height * scaleX).rounded())
            )
            if paintItems[pIdx].framePx.maxX > paintBoardSize.width || paintItems[pIdx].framePx.maxY > paintBoardSize.height {
                let oldSize = paintBoardSize
                let newSize = CGSize(
                    width: max(oldSize.width, paintItems[pIdx].framePx.maxX + 24),
                    height: max(oldSize.height, paintItems[pIdx].framePx.maxY + 24)
                )
                remapAnnotationsForBoardResize(from: oldSize, to: newSize)
                paintBoardSize = newSize
            }
            rebuildPaintBoardComposite()
            if activeTool == .crop {
                cropDraftNormalized = paintItems[pIdx].normalizedRect(in: paintBoardSize)
            }
            showToast("Restored Uncropped Screenshot")
            return
        }

        croppingPaintItemID = nil
        settings.manualCropRectNormalized = nil
        cropDraftNormalized = Self.defaultCenteredCropRect
        zoomLevel = 1.0
        panOffset = .zero
        refreshPreview()
        showToast("Centered & Reset Crop")
    }

    // MARK: - Font Size Steppers & Inline Canvas Text Editor

    func stepFontSize(by delta: Double) {
        textFontSize = min(96.0, max(10.0, (textFontSize + delta).rounded()))
    }

    func beginNewInlineText(at uv: CGPoint) {
        if isInlineTextEditing {
            commitInlineTextEdit()
        }
        editingExistingTextID = nil
        inlineTextAnchorUV = uv
        inlineTextValue = ""
        isInlineTextEditing = true
        refreshPreview()
    }

    func beginEditingSelectedTextAnnotation() {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }),
              case .text(let existingStr, let bgStyle) = item.kind else { return }
        isSyncingInspector = true
        textBgStyle = bgStyle
        annotationColor = item.swiftUIColor
        textFontSize = item.fontSize
        isSyncingInspector = false

        editingExistingTextID = id
        inlineTextAnchorUV = item.start
        inlineTextValue = existingStr
        isInlineTextEditing = true
        refreshPreview()
    }

    func commitInlineTextEdit() {
        guard isInlineTextEditing else { return }
        let trimmed = inlineTextValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetID = editingExistingTextID
        let anchor = inlineTextAnchorUV

        isInlineTextEditing = false
        editingExistingTextID = nil
        inlineTextValue = ""

        if let existingID = targetID,
           let idx = annotations.firstIndex(where: { $0.id == existingID }) {
            pushUndoSnapshot()
            if trimmed.isEmpty {
                annotations.remove(at: idx)
                selectedAnnotationID = nil
            } else {
                annotations[idx].kind = .text(content: trimmed, bgStyle: textBgStyle)
                annotations[idx].setColor(annotationColor)
                annotations[idx].fontSize = textFontSize
                selectedAnnotationID = existingID
            }
        } else if !trimmed.isEmpty {
            pushUndoSnapshot()
            let newItem = AnnotationItem(
                kind: .text(content: trimmed, bgStyle: textBgStyle),
                start: anchor,
                end: anchor,
                color: NSColor(annotationColor),
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )
            annotations.append(newItem)
            selectedAnnotationID = newItem.id
            activeTool = .select
        } else {
            refreshPreview()
        }
    }

    func cancelInlineTextEdit() {
        guard isInlineTextEditing else { return }
        isInlineTextEditing = false
        editingExistingTextID = nil
        inlineTextValue = ""
        refreshPreview()
    }

    // MARK: - Precision Keyboard Nudging, Duplicate & Shift-Angle Snapping

    /// Snaps `currentLocal` to 45° increments relative to `startLocal` when Shift is held.
    static func snapPointTo45Degrees(start: CGPoint, current: CGPoint) -> CGPoint {
        let dx = current.x - start.x
        let dy = current.y - start.y
        let dist = hypot(dx, dy)
        guard dist > 2 else { return current }
        let angle = atan2(dy, dx)
        let step = CGFloat.pi / 4.0
        let snappedAngle = (angle / step).rounded() * step
        return CGPoint(
            x: start.x + cos(snappedAngle) * dist,
            y: start.y + sin(snappedAngle) * dist
        )
    }

    func nudgeSelectedAnnotation(dxPixels: CGFloat, dyPixels: CGFloat) {
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }),
           analysis.originalPixelSize.width > 1,
           analysis.originalPixelSize.height > 1 {
            pushUndoSnapshot()
            let rawDu = dxPixels / analysis.originalPixelSize.width
            let rawDv = dyPixels / analysis.originalPixelSize.height
            var item = annotations[idx]
            let bbox = item.normalizedBoundingBox
            let du = min(1.0 - bbox.maxX, max(-bbox.minX, rawDu))
            let dv = min(1.0 - bbox.maxY, max(-bbox.minY, rawDv))
            item.start = CGPoint(x: item.start.x + du, y: item.start.y + dv)
            item.end = CGPoint(x: item.end.x + du, y: item.end.y + dv)
            if case .freehand(let pts, let style) = item.kind {
                item.kind = .freehand(
                    points: pts.map { CGPoint(x: $0.x + du, y: $0.y + dv) },
                    style: style
                )
            }
            annotations[idx] = item
            return
        }

        if workspaceMode == .paint,
           let pID = selectedPaintItemID,
           let pIdx = paintItems.firstIndex(where: { $0.id == pID }) {
            pushUndoSnapshot()
            paintItems[pIdx].framePx.origin.x += dxPixels * 2.0
            paintItems[pIdx].framePx.origin.y += dyPixels * 2.0
            rebuildPaintBoardComposite()
        }
    }

    func duplicateSelectedAnnotation() {
        if let id = selectedAnnotationID,
           let item = annotations.first(where: { $0.id == id }) {
            pushUndoSnapshot()
            let rawOffsetU = 24.0 / max(200.0, analysis.originalPixelSize.width)
            let rawOffsetV = 24.0 / max(200.0, analysis.originalPixelSize.height)
            let bbox = item.normalizedBoundingBox
            let offsetU = (bbox.maxX + rawOffsetU <= 1.0) ? rawOffsetU : max(-bbox.minX, -rawOffsetU)
            let offsetV = (bbox.maxY + rawOffsetV <= 1.0) ? rawOffsetV : max(-bbox.minY, -rawOffsetV)
            var newKind = item.kind
            if case .counter = item.kind {
                let nextNum = annotations.reduce(0) { acc, existing in
                    if case .counter(let n) = existing.kind { return max(acc, n) }
                    return acc
                } + 1
                newKind = .counter(number: nextNum)
            }
            if case .freehand(let pts, let style) = item.kind {
                newKind = .freehand(
                    points: pts.map { CGPoint(x: $0.x + offsetU, y: $0.y + offsetV) },
                    style: style
                )
            }
            let clone = AnnotationItem(
                kind: newKind,
                start: CGPoint(x: item.start.x + offsetU, y: item.start.y + offsetV),
                end: CGPoint(x: item.end.x + offsetU, y: item.end.y + offsetV),
                color: item.nsColor,
                strokeWidth: item.strokeWidth,
                fontSize: item.fontSize
            )
            annotations.append(clone)
            selectedAnnotationID = clone.id
            showToast("Duplicated Annotation")
            return
        }

        if workspaceMode == .paint,
           let pID = selectedPaintItemID,
           let pItem = paintItems.first(where: { $0.id == pID }) {
            pushUndoSnapshot()
            var copy = PaintScreenshotItem(
                image: pItem.image,
                framePx: pItem.framePx.offsetBy(dx: 36, dy: 36),
                cropNormalized: pItem.cropNormalized,
                label: pItem.label + " Copy"
            )
            if copy.framePx.maxX > paintBoardSize.width || copy.framePx.maxY > paintBoardSize.height {
                let oldSize = paintBoardSize
                let newSize = CGSize(
                    width: max(oldSize.width, copy.framePx.maxX + 24),
                    height: max(oldSize.height, copy.framePx.maxY + 24)
                )
                remapAnnotationsForBoardResize(from: oldSize, to: newSize)
                paintBoardSize = newSize
            }
            copy.framePx.origin.x = max(0, copy.framePx.origin.x)
            copy.framePx.origin.y = max(0, copy.framePx.origin.y)
            paintItems.append(copy)
            selectedPaintItemID = copy.id
            rebuildPaintBoardComposite()
            showToast("Duplicated Screenshot on Board")
        }
    }

    // MARK: - Interactive Canvas Dragging, Selection & Corner Scaling

    func handleCanvasDragChanged(startLocal: CGPoint, currentLocal: CGPoint, mapper: PreviewCoordinateMapper) {
        if isInlineTextEditing || isPeekingOriginal {
            return
        }

        let shiftHeld = NSEvent.modifierFlags.contains(.shift)
        let isLineDrag = (activeTool == .arrow) || (activeTool == .rectangle && shapeKind == .line)
        let effectiveLocal: CGPoint
        if shiftHeld && isLineDrag {
            effectiveLocal = Self.snapPointTo45Degrees(start: startLocal, current: currentLocal)
        } else if shiftHeld && activeTool == .rectangle && shapeKind != .line {
            let dx = currentLocal.x - startLocal.x
            let dy = currentLocal.y - startLocal.y
            let side = max(abs(dx), abs(dy))
            effectiveLocal = CGPoint(
                x: startLocal.x + (dx >= 0 ? side : -side),
                y: startLocal.y + (dy >= 0 ? side : -side)
            )
        } else {
            effectiveLocal = currentLocal
        }

        let startUV = mapper.sourceNormalized(fromLocalCanvasPoint: startLocal)
        let currentUV = mapper.sourceNormalized(fromLocalCanvasPoint: effectiveLocal)

        if activeTool == .crop {
            handleCropDragChanged(startLocal: startLocal, startUV: startUV, currentUV: currentUV, mapper: mapper)
            CursorManager.apply(cursorForDragAction(cropDragAction == .none ? .moveEnd : cropDragAction))
            return
        }

        if dragStartSourcePoint == nil {
            dragStartSourcePoint = startUV
            didPushUndoForCurrentDrag = false

            if activeTool == .select {
                // 1. MS-Paint Board Edge & Corner Resize Handles
                if workspaceMode == .paint, let edge = hitTestPaintBoardResizeHandle(localPt: startLocal, mapper: mapper) {
                    currentDragAction = .resizePaintBoard(edge: edge)
                    boardResizeStartSize = paintBoardSize
                    let boardTL = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: 0))
                    let boardBR = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 1, y: 1))
                    let screenBoardW = max(12.0, abs(boardBR.x - boardTL.x))
                    boardResizePxPerLocalPt = paintBoardSize.width / screenBoardW
                    boardResizeBaseItems = paintItems
                    boardResizeBaseAnnotations = annotations
                } else if let selID = selectedAnnotationID,
                          let selIdx = annotations.firstIndex(where: { $0.id == selID }),
                          let handleAction = hitTestResizeHandle(item: annotations[selIdx], localPt: startLocal, mapper: mapper) {
                    currentDragAction = handleAction
                    movingOriginalStart = annotations[selIdx].start
                    movingOriginalEnd = annotations[selIdx].end
                    movingOriginalBox = annotations[selIdx].normalizedBoundingBox
                } else if let hitID = hitTestAnnotation(at: startUV),
                          let idx = annotations.firstIndex(where: { $0.id == hitID }) {
                    selectedAnnotationID = hitID
                    selectedPaintItemID = nil
                    currentDragAction = .moveWhole
                    movingOriginalStart = annotations[idx].start
                    movingOriginalEnd = annotations[idx].end
                    movingOriginalBox = annotations[idx].normalizedBoundingBox
                    if case .freehand(let pts, _) = annotations[idx].kind {
                        movingOriginalFreehandPoints = pts
                    } else {
                        movingOriginalFreehandPoints = nil
                    }
                    syncInspectorFromSelected()
                } else if workspaceMode == .paint,
                          let pSelID = selectedPaintItemID,
                          let pItem = paintItems.first(where: { $0.id == pSelID }),
                          let pCornerAction = hitTestPaintItemCornerHandle(item: pItem, localPt: startLocal, mapper: mapper) {
                    selectedAnnotationID = nil
                    currentDragAction = pCornerAction
                    paintDragOriginalItemFrame = pItem.framePx
                } else if workspaceMode == .paint,
                          let pHitID = hitTestPaintItem(at: startUV),
                          let pItem = paintItems.first(where: { $0.id == pHitID }) {
                    selectedAnnotationID = nil
                    selectedPaintItemID = pHitID
                    currentDragAction = .movePaintItem(id: pHitID)
                    paintDragOriginalItemFrame = pItem.framePx
                } else {
                    selectedAnnotationID = nil
                    selectedPaintItemID = nil
                    currentDragAction = .none
                    movingOriginalStart = nil
                    movingOriginalEnd = nil
                    movingOriginalBox = nil
                }
            }
        }

        switch activeTool {
        case .select:
            CursorManager.apply(cursorForDragAction(currentDragAction))
            guard currentDragAction != .none else { return }

            // Defer undo snapshot until real drag movement (>= 2pt) so plain selection clicks never wipe out Redo!
            if hypot(currentLocal.x - startLocal.x, currentLocal.y - startLocal.y) < 2.0 && !didPushUndoForCurrentDrag {
                return
            }
            if !didPushUndoForCurrentDrag {
                pushUndoSnapshot()
                didPushUndoForCurrentDrag = true
            }

            // Handle Paint Mode Board Resize & Screenshot Move/Resize
            switch currentDragAction {
            case .resizePaintBoard(let edge):
                guard let initBoard = boardResizeStartSize else { return }
                let dxPx = (currentLocal.x - startLocal.x) * boardResizePxPerLocalPt
                let dyPx = (currentLocal.y - startLocal.y) * boardResizePxPerLocalPt

                let newW: CGFloat
                let shiftX: CGFloat
                switch edge {
                case .right, .bottomRight:
                    newW = max(240.0, (initBoard.width + dxPx).rounded())
                    shiftX = 0
                case .left:
                    newW = max(240.0, (initBoard.width - dxPx).rounded())
                    shiftX = newW - initBoard.width
                case .top, .bottom:
                    newW = initBoard.width
                    shiftX = 0
                }

                let newH: CGFloat
                let shiftY: CGFloat
                switch edge {
                case .bottom, .bottomRight:
                    newH = max(180.0, (initBoard.height + dyPx).rounded())
                    shiftY = 0
                case .top:
                    newH = max(180.0, (initBoard.height - dyPx).rounded())
                    shiftY = newH - initBoard.height
                case .left, .right:
                    newH = initBoard.height
                    shiftY = 0
                }

                let nextSize = CGSize(width: newW, height: newH)
                if nextSize != paintBoardSize {
                    if edge == .left || edge == .top || shiftX != 0 || shiftY != 0 {
                        paintItems = boardResizeBaseItems.map { item in
                            var copy = item
                            copy.framePx.origin.x += shiftX
                            copy.framePx.origin.y += shiftY
                            return copy
                        }
                    }
                    isBatchingUpdates = true
                    annotations = boardResizeBaseAnnotations.map { ann in
                        var copy = ann
                        copy.start = CGPoint(
                            x: min(1.0, max(0.0, (ann.start.x * initBoard.width + shiftX) / nextSize.width)),
                            y: min(1.0, max(0.0, (ann.start.y * initBoard.height + shiftY) / nextSize.height))
                        )
                        copy.end = CGPoint(
                            x: min(1.0, max(0.0, (ann.end.x * initBoard.width + shiftX) / nextSize.width)),
                            y: min(1.0, max(0.0, (ann.end.y * initBoard.height + shiftY) / nextSize.height))
                        )
                        if case .freehand(let pts, let style) = ann.kind {
                            copy.kind = .freehand(
                                points: pts.map { p in
                                    CGPoint(
                                        x: min(1.0, max(0.0, (p.x * initBoard.width + shiftX) / nextSize.width)),
                                        y: min(1.0, max(0.0, (p.y * initBoard.height + shiftY) / nextSize.height))
                                    )
                                },
                                style: style
                            )
                        }
                        return copy
                    }
                    paintBoardSize = nextSize
                    isBatchingUpdates = false
                    rebuildPaintBoardComposite(previewOnly: true)
                }
                return

            case .movePaintItem(let pID):
                guard let anchor = dragStartSourcePoint,
                      let origFrame = paintDragOriginalItemFrame,
                      let pIdx = paintItems.firstIndex(where: { $0.id == pID }) else { return }
                let dxPx = (currentUV.x - anchor.x) * paintBoardSize.width
                let dyPx = (currentUV.y - anchor.y) * paintBoardSize.height
                let proposed = CGRect(
                    x: origFrame.minX + dxPx,
                    y: origFrame.minY + dyPx,
                    width: origFrame.width,
                    height: origFrame.height
                )
                let (snappedOrigin, guide) = snapPaintItemOrigin(proposedFrame: proposed, movingID: pID)
                activeAlignmentGuide = guide
                paintItems[pIdx].framePx.origin = snappedOrigin
                rebuildPaintBoardComposite(previewOnly: true)
                return

            case .resizePaintItemCorner(let pID, let moveMinX, let moveMinY):
                guard let anchor = dragStartSourcePoint,
                      let origFrame = paintDragOriginalItemFrame,
                      let pIdx = paintItems.firstIndex(where: { $0.id == pID }) else { return }
                let dxPx = (currentUV.x - anchor.x) * paintBoardSize.width
                let dyPx = (currentUV.y - anchor.y) * paintBoardSize.height
                let optionFreeAspect = NSEvent.modifierFlags.contains(.option)

                var newMinX = moveMinX ? min(origFrame.maxX - 40, origFrame.minX + dxPx) : origFrame.minX
                var newMaxX = moveMinX ? origFrame.maxX : max(origFrame.minX + 40, origFrame.maxX + dxPx)
                var newMinY = moveMinY ? min(origFrame.maxY - 40, origFrame.minY + dyPx) : origFrame.minY
                var newMaxY = moveMinY ? origFrame.maxY : max(origFrame.minY + 40, origFrame.maxY + dyPx)

                if !optionFreeAspect && origFrame.height > 1 {
                    let aspect = origFrame.width / origFrame.height
                    let rawW = max(40, newMaxX - newMinX)
                    let targetH = max(40, rawW / max(0.05, aspect))
                    if moveMinY {
                        newMinY = origFrame.maxY - targetH
                    } else {
                        newMaxY = origFrame.minY + targetH
                    }
                    newMinX = moveMinX ? (origFrame.maxX - rawW) : origFrame.minX
                    newMaxX = moveMinX ? origFrame.maxX : (origFrame.minX + rawW)
                }

                paintItems[pIdx].framePx = CGRect(
                    x: newMinX.rounded(),
                    y: newMinY.rounded(),
                    width: max(40, (newMaxX - newMinX).rounded()),
                    height: max(40, (newMaxY - newMinY).rounded())
                )
                rebuildPaintBoardComposite(previewOnly: true)
                return

            default:
                break
            }

            guard let id = selectedAnnotationID,
                  let anchor = dragStartSourcePoint,
                  let idx = annotations.firstIndex(where: { $0.id == id }) else {
                return
            }

            let dx = currentUV.x - anchor.x
            let dy = currentUV.y - anchor.y
            var updated = annotations[idx]

            switch currentDragAction {
            case .none, .resizePaintBoard, .movePaintItem, .resizePaintItemCorner:
                return
            case .moveWhole:
                guard let origStart = movingOriginalStart, let origEnd = movingOriginalEnd else { return }
                let origBox: CGRect
                if case .freehand = updated.kind, let origPts = movingOriginalFreehandPoints, !origPts.isEmpty {
                    var minX = origPts[0].x, maxX = origPts[0].x
                    var minY = origPts[0].y, maxY = origPts[0].y
                    for p in origPts {
                        if p.x < minX { minX = p.x }
                        if p.x > maxX { maxX = p.x }
                        if p.y < minY { minY = p.y }
                        if p.y > maxY { maxY = p.y }
                    }
                    origBox = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                } else {
                    origBox = CGRect(
                        x: min(origStart.x, origEnd.x),
                        y: min(origStart.y, origEnd.y),
                        width: abs(origEnd.x - origStart.x),
                        height: abs(origEnd.y - origStart.y)
                    )
                }
                let clampedDX = min(1.0 - origBox.maxX, max(-origBox.minX, dx))
                let clampedDY = min(1.0 - origBox.maxY, max(-origBox.minY, dy))
                updated.start = CGPoint(x: origStart.x + clampedDX, y: origStart.y + clampedDY)
                updated.end = CGPoint(x: origEnd.x + clampedDX, y: origEnd.y + clampedDY)
                if case .freehand(_, let style) = updated.kind, let origPts = movingOriginalFreehandPoints {
                    updated.kind = .freehand(
                        points: origPts.map { CGPoint(x: $0.x + clampedDX, y: $0.y + clampedDY) },
                        style: style
                    )
                }
            case .moveStart:
                if shiftHeld {
                    let endLocal = mapper.localCanvasPoint(fromSourceNormalized: updated.end)
                    let snapped = Self.snapPointTo45Degrees(start: endLocal, current: currentLocal)
                    updated.start = mapper.sourceNormalized(fromLocalCanvasPoint: snapped)
                } else {
                    updated.start = currentUV
                }
            case .moveEnd:
                if shiftHeld {
                    let startPtLocal = mapper.localCanvasPoint(fromSourceNormalized: updated.start)
                    let snapped = Self.snapPointTo45Degrees(start: startPtLocal, current: currentLocal)
                    updated.end = mapper.sourceNormalized(fromLocalCanvasPoint: snapped)
                } else {
                    updated.end = currentUV
                }
            case .resizeCorner(let moveMinX, let moveMinY):
                guard let box = movingOriginalBox else { return }
                let newMinX = moveMinX ? min(box.maxX - 0.01, max(0.0, box.minX + dx)) : box.minX
                let newMaxX = moveMinX ? box.maxX : max(box.minX + 0.01, min(1.0, box.maxX + dx))
                let newMinY = moveMinY ? min(box.maxY - 0.01, max(0.0, box.minY + dy)) : box.minY
                let newMaxY = moveMinY ? origMaxYFallback(box.maxY) : max(box.minY + 0.01, min(1.0, box.maxY + dy))
                updated.start = CGPoint(x: newMinX, y: newMinY)
                updated.end = CGPoint(x: newMaxX, y: newMaxY)
            case .scaleTextFont(let centerUV, let initialDist, let initialFontSize, _):
                let centerLocal = mapper.localCanvasPoint(fromSourceNormalized: centerUV)
                let curDist = max(8.0, hypot(currentLocal.x - centerLocal.x, currentLocal.y - centerLocal.y))
                let ratio = Double(curDist / max(8.0, initialDist))
                let scaledFont = min(96.0, max(10.0, (initialFontSize * ratio).rounded()))
                updated.fontSize = scaledFont
                isSyncingInspector = true
                textFontSize = scaledFont
                isSyncingInspector = false
            case .scaleCounterSize(let centerUV, let initialDist, let initialStrokeWidth, _):
                let centerLocal = mapper.localCanvasPoint(fromSourceNormalized: centerUV)
                let curDist = max(6.0, hypot(currentLocal.x - centerLocal.x, currentLocal.y - centerLocal.y))
                let ratio = CGFloat(curDist / max(6.0, initialDist))
                let initRadiusPt = CanvasRenderer.counterRadiusPoints(for: initialStrokeWidth)
                let targetRadiusPt = initRadiusPt * ratio
                let newStroke = min(12.0, max(1.0, Double((targetRadiusPt - 6.5) / 2.0)))
                updated.strokeWidth = newStroke
                isSyncingInspector = true
                strokeWidth = newStroke
                isSyncingInspector = false
            }
            annotations[idx] = updated

        case .arrow:
            CursorManager.apply(.crosshair)
            draftAnnotation = AnnotationItem(
                kind: .arrow,
                start: startUV,
                end: currentUV,
                color: NSColor(annotationColor),
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )

        case .rectangle:
            CursorManager.apply(.crosshair)
            draftAnnotation = AnnotationItem(
                kind: .shape(kind: shapeKind, fillStyle: shapeFillStyle),
                start: startUV,
                end: currentUV,
                color: NSColor(annotationColor),
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )

        case .freehand:
            CursorManager.apply(.crosshair)
            if activeFreehandPoints.isEmpty {
                activeFreehandPoints = [startUV]
            }
            if let last = activeFreehandPoints.last, hypot(currentUV.x - last.x, currentUV.y - last.y) >= 0.0025 {
                activeFreehandPoints.append(currentUV)
            }
            draftAnnotation = AnnotationItem(
                kind: .freehand(points: activeFreehandPoints, style: drawBrushStyle),
                start: activeFreehandPoints.first ?? startUV,
                end: activeFreehandPoints.last ?? currentUV,
                color: NSColor(annotationColor),
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )

        case .spotlight:
            CursorManager.apply(.crosshair)
            draftAnnotation = AnnotationItem(
                kind: .spotlight,
                start: startUV,
                end: currentUV,
                color: .white,
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )

        case .redact:
            CursorManager.apply(.crosshair)
            draftAnnotation = AnnotationItem(
                kind: .redact(style: redactStyle),
                start: startUV,
                end: currentUV,
                color: NSColor(annotationColor).usingColorSpace(.sRGB) ?? .black,
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )

        case .counter, .text, .crop:
            break
        }
    }

    private func handleCropDragChanged(
        startLocal: CGPoint,
        startUV: CGPoint,
        currentUV: CGPoint,
        mapper: PreviewCoordinateMapper
    ) {
        if dragStartSourcePoint == nil {
            dragStartSourcePoint = startUV
            cropOriginalBox = cropDraftNormalized
            let box = cropDraftNormalized
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
            let tr = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.minY))
            let bl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.maxY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
            let grab: CGFloat = 13.0
            if hypot(startLocal.x - tl.x, startLocal.y - tl.y) <= grab {
                cropDragAction = .resizeCorner(moveMinX: true, moveMinY: true)
            } else if hypot(startLocal.x - tr.x, startLocal.y - tr.y) <= grab {
                cropDragAction = .resizeCorner(moveMinX: false, moveMinY: true)
            } else if hypot(startLocal.x - bl.x, startLocal.y - bl.y) <= grab {
                cropDragAction = .resizeCorner(moveMinX: true, moveMinY: false)
            } else if hypot(startLocal.x - br.x, startLocal.y - br.y) <= grab {
                cropDragAction = .resizeCorner(moveMinX: false, moveMinY: false)
            } else if box.contains(startUV) {
                cropDragAction = .moveWhole
            } else {
                cropDragAction = .none
            }
        }

        guard let anchor = dragStartSourcePoint, let orig = cropOriginalBox else { return }
        let dx = currentUV.x - anchor.x
        let dy = currentUV.y - anchor.y

        switch cropDragAction {
        case .resizeCorner(let moveMinX, let moveMinY):
            let newMinX = moveMinX ? min(orig.maxX - 0.04, max(0.0, orig.minX + dx)) : orig.minX
            let newMaxX = moveMinX ? orig.maxX : max(orig.minX + 0.04, min(1.0, orig.maxX + dx))
            let newMinY = moveMinY ? min(orig.maxY - 0.04, max(0.0, orig.minY + dy)) : orig.minY
            let newMaxY = moveMinY ? orig.maxY : max(orig.minY + 0.04, min(1.0, orig.maxY + dy))
            cropDraftNormalized = CGRect(x: newMinX, y: newMinY, width: newMaxX - newMinX, height: newMaxY - newMinY)

        case .moveWhole:
            let clampedX = min(1.0 - orig.width, max(0.0, orig.minX + dx))
            let clampedY = min(1.0 - orig.height, max(0.0, orig.minY + dy))
            cropDraftNormalized = CGRect(x: clampedX, y: clampedY, width: orig.width, height: orig.height)

        default:
            let minX = min(startUV.x, currentUV.x)
            let minY = min(startUV.y, currentUV.y)
            let w = max(0.04, abs(currentUV.x - startUV.x))
            let h = max(0.04, abs(currentUV.y - startUV.y))
            cropDraftNormalized = CGRect(
                x: minX,
                y: minY,
                width: min(1.0 - minX, w),
                height: min(1.0 - minY, h)
            )
        }
    }

    func handleCanvasDragEnded(startLocal: CGPoint, endLocal: CGPoint, mapper: PreviewCoordinateMapper) {
        if isInlineTextEditing {
            commitInlineTextEdit()
            return
        }
        if isPeekingOriginal {
            return
        }

        let shiftHeld = NSEvent.modifierFlags.contains(.shift)
        let isLineDrag = (activeTool == .arrow) || (activeTool == .rectangle && shapeKind == .line)
        let effectiveEndLocal: CGPoint
        if shiftHeld && isLineDrag {
            effectiveEndLocal = Self.snapPointTo45Degrees(start: startLocal, current: endLocal)
        } else if shiftHeld && activeTool == .rectangle && shapeKind != .line {
            let dx = endLocal.x - startLocal.x
            let dy = endLocal.y - startLocal.y
            let side = max(abs(dx), abs(dy))
            effectiveEndLocal = CGPoint(
                x: startLocal.x + (dx >= 0 ? side : -side),
                y: startLocal.y + (dy >= 0 ? side : -side)
            )
        } else {
            effectiveEndLocal = endLocal
        }
        let endUV = mapper.sourceNormalized(fromLocalCanvasPoint: effectiveEndLocal)

        let endedPaintBoardDrag: Bool
        switch currentDragAction {
        case .resizePaintBoard, .movePaintItem, .resizePaintItemCorner:
            endedPaintBoardDrag = didPushUndoForCurrentDrag
        default:
            endedPaintBoardDrag = false
        }

        defer {
            dragStartSourcePoint = nil
            movingOriginalStart = nil
            movingOriginalEnd = nil
            movingOriginalBox = nil
            movingOriginalFreehandPoints = nil
            activeFreehandPoints = []
            paintDragOriginalItemFrame = nil
            boardResizeStartSize = nil
            boardResizeBaseItems = []
            boardResizeBaseAnnotations = []
            activeAlignmentGuide = PaintAlignmentGuide()
            didPushUndoForCurrentDrag = false
            currentDragAction = .none
            cropOriginalBox = nil
            cropDragAction = .none
            draftAnnotation = nil
            if endedPaintBoardDrag {
                rebuildPaintBoardComposite(previewOnly: false)
            }
            CursorManager.apply(resolveHoverCursor(at: endLocal, mapper: mapper))
        }

        if activeTool == .crop {
            return
        }

        let dragDist = hypot(endLocal.x - startLocal.x, endLocal.y - startLocal.y)

        switch activeTool {
        case .select:
            if dragDist < 3 {
                if let hitID = hitTestAnnotation(at: endUV) {
                    let now = Date()
                    if hitID == lastClickID, now.timeIntervalSince(lastClickTime) < 0.38 {
                        selectedAnnotationID = hitID
                        selectedPaintItemID = nil
                        syncInspectorFromSelected()
                        if isSelectedAnnotationText {
                            beginEditingSelectedTextAnnotation()
                        }
                        lastClickID = nil
                        return
                    }
                    lastClickID = hitID
                    lastClickTime = now
                    selectedAnnotationID = hitID
                    selectedPaintItemID = nil
                    syncInspectorFromSelected()
                } else if workspaceMode == .paint, let pHitID = hitTestPaintItem(at: endUV) {
                    lastClickID = nil
                    selectedAnnotationID = nil
                    selectedPaintItemID = pHitID
                } else {
                    lastClickID = nil
                    selectedAnnotationID = nil
                    selectedPaintItemID = nil
                }
            }

        case .freehand:
            if let draft = draftAnnotation, case .freehand(let pts, _) = draft.kind, pts.count >= 2 {
                draftAnnotation = nil
                pushUndoSnapshot()
                annotations.append(draft)
                selectedAnnotationID = draft.id
            } else {
                draftAnnotation = nil
            }

        case .arrow, .rectangle, .spotlight, .redact:
            if let draft = draftAnnotation {
                draftAnnotation = nil
                if dragDist >= 5 {
                    pushUndoSnapshot()
                    annotations.append(draft)
                    selectedAnnotationID = draft.id
                }
            }

        case .counter:
            pushUndoSnapshot()
            let nextNum = annotations.reduce(0) { acc, item in
                if case .counter(let n) = item.kind { return max(acc, n) }
                return acc
            } + 1
            let badge = AnnotationItem(
                kind: .counter(number: nextNum),
                start: endUV,
                end: endUV,
                color: NSColor(annotationColor),
                strokeWidth: strokeWidth,
                fontSize: textFontSize
            )
            annotations.append(badge)
            selectedAnnotationID = badge.id

        case .text:
            if let hitID = hitTestAnnotation(at: endUV),
               let item = annotations.first(where: { $0.id == hitID }),
               case .text = item.kind {
                selectedAnnotationID = hitID
                beginEditingSelectedTextAnnotation()
            } else {
                beginNewInlineText(at: endUV)
            }

        case .crop:
            break
        }
    }

    private func hitTestResizeHandle(
        item: AnnotationItem,
        localPt: CGPoint,
        mapper: PreviewCoordinateMapper
    ) -> SelectionDragAction? {
        let grabRadius: CGFloat = 11.5
        switch item.kind {
        case .arrow:
            let p1 = mapper.localCanvasPoint(fromSourceNormalized: item.start)
            let p2 = mapper.localCanvasPoint(fromSourceNormalized: item.end)
            if hypot(localPt.x - p1.x, localPt.y - p1.y) <= grabRadius { return .moveStart }
            if hypot(localPt.x - p2.x, localPt.y - p2.y) <= grabRadius { return .moveEnd }
            return nil

        case .shape(let sKind, _) where sKind == .line:
            let p1 = mapper.localCanvasPoint(fromSourceNormalized: item.start)
            let p2 = mapper.localCanvasPoint(fromSourceNormalized: item.end)
            if hypot(localPt.x - p1.x, localPt.y - p1.y) <= grabRadius { return .moveStart }
            if hypot(localPt.x - p2.x, localPt.y - p2.y) <= grabRadius { return .moveEnd }
            return nil

        case .shape, .redact, .spotlight:
            let box = item.normalizedBoundingBox
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
            let tr = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.minY))
            let bl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.maxY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
            if hypot(localPt.x - tl.x, localPt.y - tl.y) <= grabRadius {
                return .resizeCorner(moveMinX: true, moveMinY: true)
            }
            if hypot(localPt.x - tr.x, localPt.y - tr.y) <= grabRadius {
                return .resizeCorner(moveMinX: false, moveMinY: true)
            }
            if hypot(localPt.x - bl.x, localPt.y - bl.y) <= grabRadius {
                return .resizeCorner(moveMinX: true, moveMinY: false)
            }
            if hypot(localPt.x - br.x, localPt.y - br.y) <= grabRadius {
                return .resizeCorner(moveMinX: false, moveMinY: false)
            }
            return nil

        case .text:
            let normBox = CanvasRenderer.textNormalizedBoundingBox(
                for: item,
                analysis: analysis,
                settings: settings
            )
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.minY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.maxY))
            let rect = CGRect(
                x: min(tl.x, br.x) - 4,
                y: min(tl.y, br.y) - 4,
                width: max(18, abs(br.x - tl.x) + 8),
                height: max(16, abs(br.y - tl.y) + 8)
            )
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY), // 0: Top-Left (NWSE)
                CGPoint(x: rect.maxX, y: rect.minY), // 1: Top-Right (NESW)
                CGPoint(x: rect.minX, y: rect.maxY), // 2: Bottom-Left (NESW)
                CGPoint(x: rect.maxX, y: rect.maxY)  // 3: Bottom-Right (NWSE)
            ]
            for (idx, c) in corners.enumerated() {
                if hypot(localPt.x - c.x, localPt.y - c.y) <= grabRadius {
                    let centerLocal = mapper.localCanvasPoint(fromSourceNormalized: item.start)
                    let initDist = max(12.0, hypot(localPt.x - centerLocal.x, localPt.y - centerLocal.y))
                    let isNWSE = (idx == 0 || idx == 3)
                    return .scaleTextFont(
                        centerUV: item.start,
                        initialDist: initDist,
                        initialFontSize: item.fontSize,
                        isNWSE: isNWSE
                    )
                }
            }
            return nil

        case .freehand:
            return nil

        case .counter:
            let normBox = CanvasRenderer.counterNormalizedBoundingBox(
                for: item,
                analysis: analysis,
                settings: settings
            )
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.minY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.maxY))
            let rect = CGRect(
                x: min(tl.x, br.x) - 4,
                y: min(tl.y, br.y) - 4,
                width: max(14, abs(br.x - tl.x) + 8),
                height: max(14, abs(br.y - tl.y) + 8)
            )
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.minX, y: rect.maxY),
                CGPoint(x: rect.maxX, y: rect.maxY)
            ]
            for (idx, c) in corners.enumerated() {
                if hypot(localPt.x - c.x, localPt.y - c.y) <= grabRadius {
                    let centerLocal = mapper.localCanvasPoint(fromSourceNormalized: item.start)
                    let initDist = max(8.0, hypot(localPt.x - centerLocal.x, localPt.y - centerLocal.y))
                    let isNWSE = (idx == 0 || idx == 3)
                    return .scaleCounterSize(
                        centerUV: item.start,
                        initialDist: initDist,
                        initialStrokeWidth: item.strokeWidth,
                        isNWSE: isNWSE
                    )
                }
            }
            return nil
        }
    }

    private func hitTestAnnotation(at uv: CGPoint) -> UUID? {
        // Pass 1: Direct hit on counters, text, arrows, filled shapes, redactions, spotlights, and hollow-shape borders
        for item in annotations.reversed() {
            switch item.kind {
            case .counter:
                let box = CanvasRenderer.counterNormalizedBoundingBox(
                    for: item,
                    analysis: analysis,
                    settings: settings
                ).insetBy(dx: -0.008, dy: -0.008)
                let rx = max(0.012, box.width / 2.0)
                let ry = max(0.012, box.height / 2.0)
                let normDx = (uv.x - box.midX) / rx
                let normDy = (uv.y - box.midY) / ry
                if (normDx * normDx + normDy * normDy) <= 1.0 {
                    return item.id
                }
            case .text:
                let box = CanvasRenderer.textNormalizedBoundingBox(
                    for: item,
                    analysis: analysis,
                    settings: settings
                ).insetBy(dx: -0.010, dy: -0.010)
                if box.contains(uv) {
                    return item.id
                }
            case .redact, .spotlight:
                let box = item.normalizedBoundingBox.insetBy(dx: -0.010, dy: -0.010)
                if box.contains(uv) {
                    return item.id
                }
            case .shape(let sKind, let fillStyle):
                if sKind == .line {
                    if distanceToSegment(p: uv, a: item.start, b: item.end) < 0.024 {
                        return item.id
                    }
                    continue
                }
                let outer = item.normalizedBoundingBox.insetBy(dx: -0.012, dy: -0.012)
                guard outer.contains(uv) else { continue }
                if fillStyle != .outline {
                    return item.id
                }
                // For hollow frames, prefer border ring in Pass 1 so items inside remain clickable!
                let borderPadX = max(0.018, (CGFloat(item.strokeWidth) * 2.0) / max(200.0, analysis.originalPixelSize.width) + 0.012)
                let borderPadY = max(0.018, (CGFloat(item.strokeWidth) * 2.0) / max(200.0, analysis.originalPixelSize.height) + 0.012)
                if item.normalizedBoundingBox.width > borderPadX * 2.5,
                   item.normalizedBoundingBox.height > borderPadY * 2.5 {
                    let innerHollow = item.normalizedBoundingBox.insetBy(dx: borderPadX, dy: borderPadY)
                    if !innerHollow.contains(uv) {
                        return item.id
                    }
                } else {
                    return item.id
                }
            case .freehand(let pts, _):
                guard pts.count >= 2 else { continue }
                guard item.normalizedBoundingBox.insetBy(dx: -0.025, dy: -0.025).contains(uv) else { continue }
                for i in 0..<(pts.count - 1) {
                    if distanceToSegment(p: uv, a: pts[i], b: pts[i + 1]) < 0.022 {
                        return item.id
                    }
                }
            case .arrow:
                if distanceToSegment(p: uv, a: item.start, b: item.end) < 0.024 {
                    return item.id
                }
            }
        }

        // Pass 2: Fallback to interior of hollow shapes when nothing inside was hit
        for item in annotations.reversed() {
            if case .shape(let sKind, let fillStyle) = item.kind, sKind != .line, fillStyle == .outline {
                if item.normalizedBoundingBox.contains(uv) {
                    return item.id
                }
            }
        }
        return nil
    }

    // MARK: - Paint Mode Hit-Testing & Magnetic Alignment Snapping

    private func hitTestPaintBoardResizeHandle(localPt: CGPoint, mapper: PreviewCoordinateMapper) -> PaintBoardResizeEdge? {
        guard workspaceMode == .paint else { return nil }
        let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: 0))
        let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 1, y: 1))
        let midX = (tl.x + br.x) * 0.5
        let midY = (tl.y + br.y) * 0.5
        let grab: CGFloat = 14.0

        // Bottom-Right Corner grip (`↖↘`)
        if hypot(localPt.x - br.x, localPt.y - br.y) <= grab {
            return .bottomRight
        }
        // Right Edge MS-Paint grip (`↔`)
        if hypot(localPt.x - br.x, localPt.y - midY) <= grab
            || (abs(localPt.x - br.x) <= 7.0 && localPt.y >= tl.y + 18 && localPt.y <= br.y - 18) {
            return .right
        }
        // Bottom Edge MS-Paint grip (`↕`)
        if hypot(localPt.x - midX, localPt.y - br.y) <= grab
            || (abs(localPt.y - br.y) <= 7.0 && localPt.x >= tl.x + 18 && localPt.x <= br.x - 18) {
            return .bottom
        }
        // Left Edge MS-Paint grip (`↔`) — expands left & shifts placed screenshots right
        if hypot(localPt.x - tl.x, localPt.y - midY) <= grab {
            return .left
        }
        // Top Edge MS-Paint grip (`↕`) — expands top & shifts placed screenshots down
        if hypot(localPt.x - midX, localPt.y - tl.y) <= grab {
            return .top
        }
        return nil
    }

    private func hitTestPaintItemCornerHandle(
        item: PaintScreenshotItem,
        localPt: CGPoint,
        mapper: PreviewCoordinateMapper
    ) -> SelectionDragAction? {
        let normBox = item.normalizedRect(in: paintBoardSize)
        let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.minY))
        let tr = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.minY))
        let bl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.maxY))
        let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.maxY))
        let grab: CGFloat = 12.0
        if hypot(localPt.x - tl.x, localPt.y - tl.y) <= grab {
            return .resizePaintItemCorner(id: item.id, moveMinX: true, moveMinY: true)
        }
        if hypot(localPt.x - tr.x, localPt.y - tr.y) <= grab {
            return .resizePaintItemCorner(id: item.id, moveMinX: false, moveMinY: true)
        }
        if hypot(localPt.x - bl.x, localPt.y - bl.y) <= grab {
            return .resizePaintItemCorner(id: item.id, moveMinX: true, moveMinY: false)
        }
        if hypot(localPt.x - br.x, localPt.y - br.y) <= grab {
            return .resizePaintItemCorner(id: item.id, moveMinX: false, moveMinY: false)
        }
        return nil
    }

    private func hitTestPaintItem(at uv: CGPoint) -> UUID? {
        for item in paintItems.reversed() {
            if item.normalizedRect(in: paintBoardSize).contains(uv) {
                return item.id
            }
        }
        return nil
    }

    private func snapPaintItemOrigin(
        proposedFrame: CGRect,
        movingID: UUID
    ) -> (CGPoint, PaintAlignmentGuide) {
        var x = proposedFrame.minX
        var y = proposedFrame.minY
        let w = proposedFrame.width
        let h = proposedFrame.height
        let bw = paintBoardSize.width
        let bh = paintBoardSize.height
        let snapTol: CGFloat = 14.0
        let gap: CGFloat = 20.0
        var guide = PaintAlignmentGuide()

        var xTargets: [(targetOriginX: CGFloat, guideX: CGFloat)] = [
            (0, 0),
            (24, 24),
            (bw - w, bw),
            (bw - 24 - w, bw - 24),
            ((bw - w) * 0.5, bw * 0.5)
        ]
        var yTargets: [(targetOriginY: CGFloat, guideY: CGFloat)] = [
            (0, 0),
            (24, 24),
            (bh - h, bh),
            (bh - 24 - h, bh - 24),
            ((bh - h) * 0.5, bh * 0.5)
        ]

        for other in paintItems where other.id != movingID {
            let f = other.framePx
            // Flush & clean-gap horizontal snaps (Desktop + Mobile side-by-side)
            xTargets.append((f.maxX, f.maxX))
            xTargets.append((f.maxX + gap, f.maxX + gap * 0.5))
            xTargets.append((f.minX - w, f.minX))
            xTargets.append((f.minX - gap - w, f.minX - gap * 0.5))
            xTargets.append((f.minX, f.minX))
            xTargets.append((f.midX - w * 0.5, f.midX))
            xTargets.append((f.maxX - w, f.maxX))

            // Vertical top / center / bottom / stack snaps
            yTargets.append((f.minY, f.minY))
            yTargets.append((f.midY - h * 0.5, f.midY))
            yTargets.append((f.maxY - h, f.maxY))
            yTargets.append((f.maxY, f.maxY))
            yTargets.append((f.maxY + gap, f.maxY + gap * 0.5))
            yTargets.append((f.minY - h, f.minY))
            yTargets.append((f.minY - gap - h, f.minY - gap * 0.5))
        }

        if let bestX = xTargets.min(by: { abs($0.targetOriginX - x) < abs($1.targetOriginX - x) }),
           abs(bestX.targetOriginX - x) <= snapTol {
            x = bestX.targetOriginX
            guide.verticalXNormalized = bestX.guideX / max(1.0, bw)
        }
        if let bestY = yTargets.min(by: { abs($0.targetOriginY - y) < abs($1.targetOriginY - y) }),
           abs(bestY.targetOriginY - y) <= snapTol {
            y = bestY.targetOriginY
            guide.horizontalYNormalized = bestY.guideY / max(1.0, bh)
        }

        return (CGPoint(x: x.rounded(), y: y.rounded()), guide)
    }

    private func distanceToSegment(p: CGPoint, a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.000001 { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(1.0, max(0.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }

    private func syncInspectorFromSelected() {
        guard let id = selectedAnnotationID,
              let item = annotations.first(where: { $0.id == id }) else { return }
        isSyncingInspector = true
        defer { isSyncingInspector = false }

        annotationColor = item.swiftUIColor
        strokeWidth = item.strokeWidth
        textFontSize = item.fontSize

        switch item.kind {
        case .redact(let style):
            redactStyle = style
        case .shape(let sKind, let fillStyle):
            shapeKind = sKind
            shapeFillStyle = fillStyle
        case .freehand(_, let brushStyle):
            drawBrushStyle = brushStyle
        case .text(_, let bgStyle):
            textBgStyle = bgStyle
        case .arrow, .counter, .spotlight:
            break
        }
    }

    private var lastStyleUndoTimestamp: Date = .distantPast

    private func pushUndoSnapshotForStyleEdit(coalesce: Bool = false) {
        let now = Date()
        if coalesce && now.timeIntervalSince(lastStyleUndoTimestamp) < 0.45 {
            lastStyleUndoTimestamp = now
            return
        }
        lastStyleUndoTimestamp = now
        pushUndoSnapshot()
    }

    private func applyColorToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndoSnapshotForStyleEdit(coalesce: true)
        annotations[idx].setColor(annotationColor)
    }

    private func applyStrokeToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        guard annotations[idx].strokeWidth != strokeWidth else { return }
        pushUndoSnapshotForStyleEdit(coalesce: true)
        annotations[idx].strokeWidth = strokeWidth
    }

    private func applyFontSizeToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }),
              case .text = annotations[idx].kind else { return }
        guard annotations[idx].fontSize != textFontSize else { return }
        pushUndoSnapshotForStyleEdit(coalesce: true)
        annotations[idx].fontSize = textFontSize
    }

    private func applyRedactStyleToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }),
              case .redact(let existingStyle) = annotations[idx].kind,
              existingStyle != redactStyle else { return }
        pushUndoSnapshotForStyleEdit()
        annotations[idx].kind = .redact(style: redactStyle)
    }

    private func applyShapeToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }),
              case .shape(let existingKind, let existingFill) = annotations[idx].kind,
              existingKind != shapeKind || existingFill != shapeFillStyle else { return }
        pushUndoSnapshotForStyleEdit()
        annotations[idx].kind = .shape(kind: shapeKind, fillStyle: shapeFillStyle)
    }

    private func applyFreehandStyleToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }),
              case .freehand(let pts, let existingStyle) = annotations[idx].kind,
              existingStyle != drawBrushStyle else { return }
        pushUndoSnapshotForStyleEdit()
        annotations[idx].kind = .freehand(points: pts, style: drawBrushStyle)
    }

    private func applyTextBgStyleToSelectionIfNeeded() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }),
              case .text(let str, let existingStyle) = annotations[idx].kind,
              existingStyle != textBgStyle else { return }
        pushUndoSnapshotForStyleEdit()
        annotations[idx].kind = .text(content: str, bgStyle: textBgStyle)
    }

    private func syncSettingsFromPaintBoardFill(_ fill: PaintBoardFill) {
        isRestoringPreferences = true
        defer { isRestoringPreferences = false }
        switch fill {
        case .solid(let r, let g, let b):
            settings.backgroundMode = .solid
            settings.solidColor = Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
        case .clear:
            settings.backgroundMode = .transparent
        }
    }

    private func captureCurrentUndoState() -> CanvasUndoState {
        CanvasUndoState(
            annotations: annotations,
            paintBoardSize: paintBoardSize,
            paintItems: paintItems,
            paintBoardFill: paintBoardFill,
            paintItemStyle: paintItemStyle,
            selectedPaintItemID: selectedPaintItemID
        )
    }

    private func restoreUndoState(_ state: CanvasUndoState) {
        if workspaceMode == .paint {
            isBatchingUpdates = true
            paintBoardSize = state.paintBoardSize
            paintItems = state.paintItems
            paintBoardFill = state.paintBoardFill
            syncSettingsFromPaintBoardFill(state.paintBoardFill)
            paintItemStyle = state.paintItemStyle
            annotations = state.annotations
            if let restoredSel = state.selectedPaintItemID, paintItems.contains(where: { $0.id == restoredSel }) {
                selectedPaintItemID = restoredSel
            } else {
                selectedPaintItemID = paintItems.last?.id
            }
            isBatchingUpdates = false
            rebuildPaintBoardComposite()
        } else {
            annotations = state.annotations
        }
        selectedAnnotationID = nil
    }

    func pushUndoSnapshot() {
        let cap = (workspaceMode == .paint) ? 20 : 40
        undoStack.append(captureCurrentUndoState())
        if undoStack.count > cap { undoStack.removeFirst(undoStack.count - cap) }
        redoStack.removeAll()
    }

    func undoAnnotation() {
        if isInlineTextEditing { cancelInlineTextEdit(); return }
        guard let prev = undoStack.popLast() else { return }
        let cap = (workspaceMode == .paint) ? 20 : 40
        redoStack.append(captureCurrentUndoState())
        if redoStack.count > cap { redoStack.removeFirst(redoStack.count - cap) }
        restoreUndoState(prev)
    }

    func redoAnnotation() {
        guard let next = redoStack.popLast() else { return }
        let cap = (workspaceMode == .paint) ? 20 : 40
        undoStack.append(captureCurrentUndoState())
        if undoStack.count > cap { undoStack.removeFirst(undoStack.count - cap) }
        restoreUndoState(next)
    }

    func deleteSelectedAnnotation() {
        if let id = selectedAnnotationID {
            pushUndoSnapshot()
            annotations.removeAll { $0.id == id }
            selectedAnnotationID = nil
            return
        }
        if workspaceMode == .paint, let pID = selectedPaintItemID {
            pushUndoSnapshot()
            paintItems.removeAll { $0.id == pID }
            selectedPaintItemID = paintItems.last?.id
            rebuildPaintBoardComposite()
            showToast("Removed Screenshot from Board")
        }
    }

    func clearAllAnnotations() {
        cancelInlineTextEdit()
        guard !annotations.isEmpty else { return }
        pushUndoSnapshot()
        annotations.removeAll()
        selectedAnnotationID = nil
        showToast("Cleared Annotations")
    }

    // MARK: - Async VisionKit OCR & 1-Click Auto-Redaction

    private func ensureOCRScannedAsync() async -> OCRScanOutput? {
        ensureFullResPaintCompositeIfNeeded()
        if let cached = latestOCR { return cached }
        let capturedSource = sourceImage
        guard let cg = ImageAnalyzer.cgImage(from: capturedSource) else {
            return OCRScanOutput(fullText: "", lines: [], sensitiveMatches: [])
        }
        isScanningOCR = true
        let scanned = await VisionService.scanCGImageAsync(cg)
        isScanningOCR = false
        // Discard stale OCR results if the user switched/pasted a different image while Vision was scanning.
        guard self.sourceImage === capturedSource else { return nil }
        latestOCR = scanned
        return scanned
    }

    func autoRedactSensitiveData() {
        Task {
            guard let scan = await ensureOCRScannedAsync() else { return }
            guard !scan.sensitiveMatches.isEmpty else {
                if scan.lines.isEmpty {
                    showToast("VisionKit found no text in this image")
                } else {
                    showToast("Scanned \(scan.lines.count) lines · No sensitive items found")
                }
                return
            }

            var newItems: [AnnotationItem] = []
            var categories = Set<String>()

            let solidBarColor = (redactStyle == .solid)
                ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.13, alpha: 1.0)
                : (NSColor(annotationColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.13, alpha: 1.0))

            for match in scan.sensitiveMatches {
                let rect = match.topLeftNormalizedRect
                let start = CGPoint(x: rect.minX, y: rect.minY)
                let end = CGPoint(x: rect.maxX, y: rect.maxY)
                let center = CGPoint(x: rect.midX, y: rect.midY)

                let alreadyCovered = annotations.contains { existing in
                    if case .redact = existing.kind {
                        return existing.normalizedBoundingBox.contains(center)
                    }
                    return false
                }
                if alreadyCovered { continue }

                let item = AnnotationItem(
                    kind: .redact(style: redactStyle),
                    start: start,
                    end: end,
                    color: solidBarColor,
                    strokeWidth: strokeWidth,
                    fontSize: textFontSize
                )
                newItems.append(item)
                categories.insert(match.category)
            }

            if !newItems.isEmpty {
                pushUndoSnapshot()
                annotations.append(contentsOf: newItems)
                let summary = categories.sorted().joined(separator: ", ")
                showToast("✓ Auto-Redacted \(newItems.count) item\(newItems.count == 1 ? "" : "s") (\(summary))")
            } else {
                showToast("Sensitive items are already redacted")
            }
        }
    }

    func copyAllOCRText() {
        Task {
            guard let scan = await ensureOCRScannedAsync() else { return }
            let text = scan.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                showToast("No recognizable text found in image")
                return
            }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            lastObservedPasteboardChangeCount = pb.changeCount
            showToast("✓ Copied \(scan.lines.count) OCR line\(scan.lines.count == 1 ? "" : "s") to Clipboard")
        }
    }

    func openOCRInspector() {
        Task {
            guard await ensureOCRScannedAsync() != nil else { return }
            isShowingOCRSheet = true
        }
    }

    // MARK: - Presets & Workflow Persistence

    private struct WorkflowPrefs: Codable {
        var autoCopyAfterSnap: Bool
        var exportFormatRaw: String
        var exportScaleRaw: String
        var textFontSize: Double
        var textBgStyleRaw: String
        var redactStyleRaw: String
        var themeModeRaw: String?
        var quickSaveFolderPath: String?
        var hideWindowAfterCopy: Bool?
    }

    private func loadWorkflowPreferences() {
        guard let data = UserDefaults.standard.data(forKey: prefsStorageKey),
              let decoded = try? JSONDecoder().decode(WorkflowPrefs.self, from: data) else { return }
        isRestoringPreferences = true
        defer { isRestoringPreferences = false }
        settings.autoCopyAfterSnap = decoded.autoCopyAfterSnap
        if let fmt = ExportFormat(rawValue: decoded.exportFormatRaw) { settings.exportFormat = fmt }
        if let scl = ExportScale(rawValue: decoded.exportScaleRaw) { settings.exportScale = scl }
        textFontSize = min(96.0, max(10.0, decoded.textFontSize))
        if let bg = TextBackgroundStyle(rawValue: decoded.textBgStyleRaw) { textBgStyle = bg }
        if let rd = RedactStyle(rawValue: decoded.redactStyleRaw) { redactStyle = rd }
        if let tmRaw = decoded.themeModeRaw, let tm = AppThemeMode(rawValue: tmRaw) {
            settings.themeMode = tm
        }
        settings.quickSaveFolderPath = decoded.quickSaveFolderPath
        settings.hideWindowAfterCopy = decoded.hideWindowAfterCopy ?? false
    }

    private func persistWorkflowPreferences() {
        guard !isRestoringPreferences else { return }
        let prefs = WorkflowPrefs(
            autoCopyAfterSnap: settings.autoCopyAfterSnap,
            exportFormatRaw: settings.exportFormat.rawValue,
            exportScaleRaw: settings.exportScale.rawValue,
            textFontSize: textFontSize,
            textBgStyleRaw: textBgStyle.rawValue,
            redactStyleRaw: redactStyle.rawValue,
            themeModeRaw: settings.themeMode.rawValue,
            quickSaveFolderPath: settings.quickSaveFolderPath,
            hideWindowAfterCopy: settings.hideWindowAfterCopy
        )
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: prefsStorageKey)
        }
    }

    func saveCurrentStyleAsPreset() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Preset \(savedPresets.count + 1)" : trimmed
        let preset = SavedStylePreset.from(name: finalName, settings: settings)
        savedPresets.append(preset)
        newPresetName = ""
        persistPresetsToStorage()
        showToast("Saved Preset '\(finalName)'")
    }

    func applySavedPreset(_ preset: SavedStylePreset) {
        preset.apply(to: &settings)
        showToast("Applied '\(preset.name)'")
    }

    func deleteSavedPreset(_ preset: SavedStylePreset) {
        savedPresets.removeAll { $0.id == preset.id }
        persistPresetsToStorage()
    }

    private func loadPresetsFromStorage() {
        guard let data = UserDefaults.standard.data(forKey: presetsStorageKey),
              let decoded = try? JSONDecoder().decode([SavedStylePreset].self, from: data) else {
            return
        }
        self.savedPresets = decoded
    }

    private func persistPresetsToStorage() {
        if let data = try? JSONEncoder().encode(savedPresets) {
            UserDefaults.standard.set(data, forKey: presetsStorageKey)
        }
    }

    // MARK: - Capture & Input Actions

    private func origMaxYFallback(_ v: CGFloat) -> CGFloat { v }

    func snapRegion() {
        Task {
            if let img = await CaptureService.captureScreen(mode: .regionOrSpaceWindow, delaySeconds: 0) {
                setNewImage(img, sourceLabel: "Captured Screenshot", fromSnap: true)
                onPresentStudioWindowRequested?()
            }
        }
    }

    func snapWindow() {
        Task {
            if let img = await CaptureService.captureScreen(mode: .windowOnly, delaySeconds: 0) {
                setNewImage(img, sourceLabel: "Captured Window", fromSnap: true)
                onPresentStudioWindowRequested?()
            }
        }
    }

    func snapFullScreen() {
        Task {
            if let img = await CaptureService.captureScreen(mode: .fullScreen, delaySeconds: 0) {
                setNewImage(img, sourceLabel: "Captured Full Screen", fromSnap: true)
                onPresentStudioWindowRequested?()
            }
        }
    }

    func pinCurrentImage() {
        if isInlineTextEditing { commitInlineTextEdit() }
        ensureFullResPaintCompositeIfNeeded()
        guard let fullImage = CanvasRenderer.render(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations
        ) else {
            showToast("Pin render failed")
            return
        }
        PinnedOverlayManager.shared.pinImage(fullImage)
        showToast("Pinned Floating Window (Double-click to close)")
    }

    func snapWithTimer(seconds: Int = 3) {
        showToast("Hiding for \(seconds)s — open any menu/tooltip now…")
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if let img = await CaptureService.captureScreen(mode: .regionOrSpaceWindow, delaySeconds: seconds) {
                setNewImage(img, sourceLabel: "Captured \(seconds)s Timed Snap", fromSnap: true)
                onPresentStudioWindowRequested?()
            }
        }
    }

    func pasteFromClipboard() {
        if let img = CaptureService.readClipboardImage() {
            setNewImage(img, sourceLabel: "Pasted from Clipboard")
            onPresentStudioWindowRequested?()
        } else {
            showToast("No image found on clipboard")
        }
    }

    func openImageFile() {
        onPresentStudioWindowRequested?()
        if let img = CaptureService.openImagePanel() {
            setNewImage(img, sourceLabel: "Opened Image")
            onPresentStudioWindowRequested?()
        }
    }

    /// Handles Finder "Open With -> tinta" and dropping 1 or more image files onto tinta's Dock icon.
    func openImageURLs(_ urls: [URL]) {
        let loaded: [(NSImage, String)] = urls.compactMap { url in
            guard CaptureService.isImageFileURL(url),
                  let data = try? Data(contentsOf: url),
                  let img = NSImage(data: data) else {
                return nil
            }
            return (img, url.lastPathComponent)
        }
        guard !loaded.isEmpty else { return }

        if loaded.count > 1 && workspaceMode != .paint {
            // Multiple images opened together: place the first, switch to Paint Mode, and append the rest!
            setNewImage(loaded[0].0, sourceLabel: "Opened \(loaded[0].1)")
            setWorkspaceMode(.paint)
            for (img, name) in loaded.dropFirst() {
                setNewImage(img, sourceLabel: "Opened \(name)")
            }
            showToast("✓ Combined \(loaded.count) Images in Paint Mode")
            return
        }

        for (img, name) in loaded {
            setNewImage(img, sourceLabel: "Opened \(name)")
        }
    }

    func loadDemoSample() {
        let sample = ImageAnalyzer.makeWelcomeSampleImage()
        setNewImage(sample, sourceLabel: "Sample Card")
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let supportedImageTypes: [UTType] = [.png, .jpeg, .tiff, .webP, .heic, .gif, .image]
        var acceptedAny = false

        // Decode all dropped providers first before mutating Studio/Paint state so dropping non-image files never wipes the canvas.
        var matchingProviders: [(provider: NSItemProvider, isFileURL: Bool, imageUT: UTType?)] = []
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self),
               provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matchingProviders.append((provider, true, nil))
                acceptedAny = true
            } else if let ut = supportedImageTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                matchingProviders.append((provider, false, ut))
                acceptedAny = true
            }
        }
        guard acceptedAny else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var decoded: [(index: Int, image: NSImage, label: String)] = []

        for (idx, entry) in matchingProviders.enumerated() {
            if entry.isFileURL {
                group.enter()
                _ = entry.provider.loadObject(ofClass: URL.self) { url, _ in
                    defer { group.leave() }
                    guard let url, url.isFileURL else { return }
                    let resolvedURL = (url as NSURL).filePathURL ?? url.standardizedFileURL
                    guard CaptureService.isImageFileURL(resolvedURL),
                          let data = try? Data(contentsOf: resolvedURL),
                          let img = NSImage(data: data) else { return }
                    lock.lock()
                    decoded.append((idx, img, "Dropped \(resolvedURL.lastPathComponent)"))
                    lock.unlock()
                }
            } else if let ut = entry.imageUT {
                group.enter()
                entry.provider.loadDataRepresentation(forTypeIdentifier: ut.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let img = NSImage(data: data) else { return }
                    lock.lock()
                    decoded.append((idx, img, "Dropped Image"))
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let ordered = decoded.sorted { $0.index < $1.index }
            guard !ordered.isEmpty else { return }
            if ordered.count > 1 && self.workspaceMode != .paint {
                self.startNewBlankPaintBoard()
            }
            for item in ordered {
                self.setNewImage(item.image, sourceLabel: item.label)
            }
        }

        return acceptedAny
    }

    // MARK: - Wallpaper & Export Actions

    func applyDesktopWallpaper() {
        if let desktop = CaptureService.currentDesktopWallpaper() {
            settings.wallpaperImage = desktop
            settings.backgroundMode = .image
            showToast("Applied Mac Desktop Wallpaper")
        } else {
            showToast("Could not read desktop wallpaper")
        }
    }

    func chooseCustomWallpaper() {
        if let img = CaptureService.openImagePanel() {
            settings.wallpaperImage = img
            settings.backgroundMode = .image
            showToast("Applied Custom Background")
        }
    }

    func copyOutputToClipboard() {
        if isInlineTextEditing { commitInlineTextEdit() }
        ensureFullResPaintCompositeIfNeeded()
        guard let pngData = CanvasRenderer.renderPNGData(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations
        ),
        let fullImage = NSImage(data: pngData) else {
            showToast("Render failed")
            return
        }
        CaptureService.copyToClipboard(pngData: pngData, image: fullImage)
        lastObservedPasteboardChangeCount = NSPasteboard.general.changeCount
        showToast("✓ Copied Crisp PNG to Clipboard")
        if settings.hideWindowAfterCopy {
            onHideStudioWindowRequested?()
        }
    }

    func chooseQuickSaveFolder() {
        if let folderURL = CaptureService.chooseFolderPanel() {
            settings.quickSaveFolderPath = folderURL.path
            showToast("Quick Save: \(folderURL.lastPathComponent)")
        }
    }

    func clearQuickSaveFolder() {
        settings.quickSaveFolderPath = nil
        showToast("Save dialog restored (Ask Every Time)")
    }

    func saveOutputToDisk(forceSavePanel: Bool = false) {
        if isInlineTextEditing { commitInlineTextEdit() }
        ensureFullResPaintCompositeIfNeeded()
        guard let exportData = CanvasRenderer.renderExportData(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations
        ) else {
            showToast("Render failed")
            return
        }
        if !forceSavePanel,
           let folderPath = settings.quickSaveFolderPath,
           !folderPath.isEmpty {
            let folderURL = URL(fileURLWithPath: folderPath, isDirectory: true)
            if let savedURL = CaptureService.quickSaveToDirectory(
                data: exportData,
                format: settings.exportFormat,
                directoryURL: folderURL
            ) {
                showToast("✓ Quick-Saved \(savedURL.lastPathComponent)")
                return
            }
        }
        if let savedURL = CaptureService.saveExportPanel(data: exportData, format: settings.exportFormat) {
            showToast("✓ Saved \(savedURL.lastPathComponent)")
        }
    }

    func makeDragItemProvider() -> NSItemProvider {
        if isInlineTextEditing { commitInlineTextEdit() }
        ensureFullResPaintCompositeIfNeeded()
        guard let exportData = CanvasRenderer.renderExportData(
            sourceImage: sourceImage,
            analysis: analysis,
            settings: settings,
            annotations: annotations
        ) else {
            return NSItemProvider()
        }

        let ext = settings.exportFormat.fileExtension
        let utType: UTType = (settings.exportFormat == .jpeg) ? .jpeg : .png

        let dragDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("tinta-drag", isDirectory: true)
        try? FileManager.default.createDirectory(at: dragDir, withIntermediateDirectories: true)

        // Prune stale drag temp files (> 10 minutes old) so long-running menu-bar sessions stay tidy
        if let existing = try? FileManager.default.contentsOfDirectory(at: dragDir, includingPropertiesForKeys: [.creationDateKey]) {
            let cutoff = Date().addingTimeInterval(-600)
            for fileURL in existing {
                if let created = (try? fileURL.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
                   created < cutoff {
                    try? FileManager.default.removeItem(at: fileURL)
                }
            }
        }

        let tempURL = dragDir
            .appendingPathComponent("tinta-\(Self.dragTimeFormatter.string(from: Date())).\(ext)")
        try? exportData.write(to: tempURL, options: .atomic)

        if let provider = NSItemProvider(contentsOf: tempURL) {
            provider.suggestedName = tempURL.deletingPathExtension().lastPathComponent
            return provider
        }

        let fallback = NSItemProvider()
        fallback.registerDataRepresentation(forTypeIdentifier: utType.identifier, visibility: .all) { @Sendable completion in
            completion(exportData, nil)
            return nil
        }
        return fallback
    }

    private static let dragTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HHmmss"
        return f
    }()

    func resetStyleControls() {
        if workspaceMode == .paint {
            isBatchingUpdates = true
            isRestoringPreferences = true
            var paintSettings = settings
            paintSettings.padding = 0
            paintSettings.inset = 0
            paintSettings.cornerRadius = 0
            paintSettings.shadowIntensity = 0
            paintSettings.imageScale = 100
            paintSettings.autoBalance = false
            paintSettings.manualCropRectNormalized = nil
            paintSettings.aspectRatio = .auto
            paintSettings.windowChrome = .none
            paintSettings.backgroundMode = .solid
            paintSettings.solidColor = .white
            settings = paintSettings
            isRestoringPreferences = false
            paintBoardFill = .white
            cropDraftNormalized = Self.defaultCenteredCropRect
            zoomLevel = 1.0
            panOffset = .zero
            if activeTool == .crop { activeTool = .select }
            isBatchingUpdates = false
            rebuildPaintBoardComposite()
            showToast("Reset Plain White Paint Board")
            return
        }
        settings.resetLayout()
        cropDraftNormalized = Self.defaultCenteredCropRect
        zoomLevel = 1.0
        panOffset = .zero
        if activeTool == .crop {
            activeTool = .select
        }
        showToast("Reset & Centered Canvas")
    }

    func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            toastMessage = text
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }
}

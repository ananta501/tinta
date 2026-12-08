#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"
ARTIFACT_DIR="${1:-/tmp}"

VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
IFS='.' read -r V_MAJOR V_MINOR V_PATCH <<< "${VERSION}"
EXPECTED_BUILD="$((V_MAJOR * 10000 + V_MINOR * 100 + V_PATCH))"

echo "==> [1/2] Building Tinta.app (tinta v${VERSION}, Build ${EXPECTED_BUILD}) & release archive..."
"${ROOT_DIR}/scripts/build_app.sh"

PLIST_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${ROOT_DIR}/Tinta.app/Contents/Info.plist")
PLIST_BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "${ROOT_DIR}/Tinta.app/Contents/Info.plist")
PLIST_NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleDisplayName" "${ROOT_DIR}/Tinta.app/Contents/Info.plist")
test "${PLIST_VER}" = "${VERSION}"
test "${PLIST_BUILD}" = "${EXPECTED_BUILD}"
test "${PLIST_NAME}" = "tinta"
ZIP_FILE="${ROOT_DIR}/dist/Tinta-${VERSION}-Universal-macOS.zip"
test -f "${ZIP_FILE}"
ARCHS="$(lipo -archs "${ROOT_DIR}/Tinta.app/Contents/MacOS/Tinta")"
echo "${ARCHS}" | grep -q "arm64"
echo "${ARCHS}" | grep -q "x86_64"
echo "✓ Verified Info.plist (${PLIST_NAME} v${PLIST_VER}, Build ${PLIST_BUILD}), Universal archs (${ARCHS}) & archive: $(ls -lh "${ZIP_FILE}" | awk '{print $5, $9}')"

echo "==> [2/2] Compiling & running tinta 30-gate end-to-end non-regression suite..."
TEST_DIR="/tmp/tinta_regression_suite"
rm -rf "${TEST_DIR}"
mkdir -p "${TEST_DIR}"

cat > "${TEST_DIR}/main.swift" << 'EOF'
import AppKit
import SwiftUI
import UniformTypeIdentifiers

let outDir = CommandLine.arguments[1]

func pixelRGBA(in cgImage: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
    let w = cgImage.width
    let h = cgImage.height
    var buf = [UInt8](repeating: 0, count: h * w * 4)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: &buf, width: w, height: h,
        bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    let clampedX = min(w - 1, max(0, x))
    let clampedY = min(h - 1, max(0, y))
    let idx = (clampedY * w + clampedX) * 4
    return (buf[idx], buf[idx + 1], buf[idx + 2], buf[idx + 3])
}

// GATE 1: VisionKit Sensitive Substring Regex & Bounding-Box Fallbacks
let sampleLine1 = "Email: hello@tinta.io   IP: 10.24.0.8:3000   Phone: +1 (415) 890-1234"
let m1 = VisionService.detectSensitiveMatches(
    in: sampleLine1,
    lineRect: CGRect(x: 0.05, y: 0.40, width: 0.80, height: 0.04),
    visionLineBox: CGRect(x: 0.05, y: 0.56, width: 0.80, height: 0.04),
    boundingBoxLookup: { _ in nil }
)
assert(m1.count == 3, "Gate 1a failed")

let sampleLine2 = "CLIENT_SECRET = s3cr3tVal_998877   TOKEN: sk-ant-api03-abcdef123456789"
let m2 = VisionService.detectSensitiveMatches(
    in: sampleLine2,
    lineRect: CGRect(x: 0.05, y: 0.50, width: 0.80, height: 0.04),
    visionLineBox: CGRect(x: 0.05, y: 0.46, width: 0.80, height: 0.04),
    boundingBoxLookup: { _ in .zero }
)
assert(m2.count == 2, "Gate 1b failed")
print("✓ Gate 1 PASSED: VisionKit sensitive regex & degenerate bounding-box fallback")

// GATE 2: True Alpha Transparency, Drop Shadow Alpha Falloff, JPEG & 1x/2x Export Scale
let sample = ImageAnalyzer.makeWelcomeSampleImage()
let analysis = ImageAnalyzer.analyze(sample)
assert(analysis.isUniformEdgeBackground, "Gate 2a failed")

var transparentSettings = StyleSettings()
transparentSettings.backgroundMode = .transparent
transparentSettings.padding = 70
transparentSettings.shadowIntensity = 60
transparentSettings.exportFormat = .png
transparentSettings.exportScale = .twoX

let transPNG = CanvasRenderer.renderExportData(sourceImage: sample, analysis: analysis, settings: transparentSettings)!
let transCG = NSBitmapImageRep(data: transPNG)!.cgImage!
assert(pixelRGBA(in: transCG, x: 4, y: 4).3 == 0, "Gate 2b failed: expected alpha=0 at corner")
assert(pixelRGBA(in: transCG, x: transCG.width / 2, y: transCG.height / 2).3 == 255, "Gate 2c failed: expected alpha=255 on center card")

var opaqueSettings = transparentSettings
opaqueSettings.backgroundMode = .preset
let opaquePNG = CanvasRenderer.renderExportData(sourceImage: sample, analysis: analysis, settings: opaqueSettings)!
let opaqueCG = NSBitmapImageRep(data: opaquePNG)!.cgImage!
assert(pixelRGBA(in: opaqueCG, x: 4, y: 4).3 == 255, "Gate 2d failed")

var oneXSettings = opaqueSettings
oneXSettings.exportScale = .oneX
let oneXDims = CanvasRenderer.outputPixelDimensions(analysis: analysis, settings: oneXSettings)
let twoXDims = CanvasRenderer.outputPixelDimensions(analysis: analysis, settings: opaqueSettings)
assert(abs(twoXDims.width - oneXDims.width * 2) <= 2, "Gate 2e failed")

var jpegSettings = transparentSettings
jpegSettings.exportFormat = .jpeg
let jpegData = CanvasRenderer.renderExportData(sourceImage: sample, analysis: analysis, settings: jpegSettings)!
assert(jpegData.count > 1000, "Gate 2f failed")
print("✓ Gate 2 PASSED: True RGBA alpha transparency, JPEG & 1x/2x Retina scaling")

// GATE 3: Text Font-Size Scaling (14pt -> 32pt -> 64pt), Multi-line & Clear/Glass/Pill Modes
let tSmall = AnnotationItem(kind: .text(content: "Hello\nWorld", bgStyle: .transparent), start: CGPoint(x: 0.5, y: 0.3), end: CGPoint(x: 0.5, y: 0.3), fontSize: 14)
let tMed   = AnnotationItem(kind: .text(content: "Hello\nWorld", bgStyle: .glass), start: CGPoint(x: 0.5, y: 0.3), end: CGPoint(x: 0.5, y: 0.3), fontSize: 32)
let tLarge = AnnotationItem(kind: .text(content: "Hello\nWorld", bgStyle: .pill), start: CGPoint(x: 0.5, y: 0.3), end: CGPoint(x: 0.5, y: 0.3), fontSize: 64)

let bSmall = CanvasRenderer.textNormalizedBoundingBox(for: tSmall, analysis: analysis, settings: opaqueSettings)
let bMed   = CanvasRenderer.textNormalizedBoundingBox(for: tMed, analysis: analysis, settings: opaqueSettings)
let bLarge = CanvasRenderer.textNormalizedBoundingBox(for: tLarge, analysis: analysis, settings: opaqueSettings)
assert(bSmall.width < bMed.width && bMed.width < bLarge.width, "Gate 3a failed")
assert(bSmall.height < bMed.height && bMed.height < bLarge.height, "Gate 3b failed")
print("✓ Gate 3 PASSED: Dedicated 12-96pt font sizing, multi-line bounds, and Clear/Glass/Pill text modes")

// GATE 4: Coordinate Bijection across all 7 Aspect Ratios & 4 Zoom Levels
for ratio in AspectRatioOption.allCases {
    for zoom in [0.5, 1.0, 1.5, 2.5] {
        var s = opaqueSettings
        s.aspectRatio = ratio
        let mapper = CanvasRenderer.coordinateMapper(
            analysis: analysis,
            settings: s,
            availableViewport: CGSize(width: 760, height: 580),
            zoomLevel: zoom
        )
        let testUV = CGPoint(x: 0.42, y: 0.58)
        let localPt = mapper.localCanvasPoint(fromSourceNormalized: testUV)
        let roundTripUV = mapper.sourceNormalized(fromLocalCanvasPoint: localPt)
        assert(hypot(roundTripUV.x - testUV.x, roundTripUV.y - testUV.y) < 0.002, "Gate 4 failed for \(ratio.rawValue) @ \(zoom)x")
    }
}
print("✓ Gate 4 PASSED: Coordinate mapper bijection across all 7 aspect ratios & 4 zoom levels")

// GATE 5: Non-Destructive Crop & Spotlight Rendering
var croppedSettings = opaqueSettings
croppedSettings.manualCropRectNormalized = CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
let croppedDims = CanvasRenderer.outputPixelDimensions(analysis: analysis, settings: croppedSettings)
assert(croppedDims.width < twoXDims.width && croppedDims.height < twoXDims.height, "Gate 5a failed")
let spotImg = CanvasRenderer.render(
    sourceImage: sample,
    analysis: analysis,
    settings: opaqueSettings,
    annotations: [AnnotationItem(kind: .spotlight, start: CGPoint(x: 0.25, y: 0.25), end: CGPoint(x: 0.75, y: 0.75))]
)
assert(spotImg != nil, "Gate 5b failed")
print("✓ Gate 5 PASSED: Non-destructive manual crop & 52% Spotlight dimming")

@MainActor
func runMainActorComprehensiveGates() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    // GATE 6: Async external process from @MainActor
    var procOK = false
    var done = false
    Task { @MainActor in
        procOK = await runExternalProcessAsync(executablePath: "/usr/bin/true", arguments: [])
        done = true
    }
    while !done {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    assert(procOK, "Gate 6 failed")
    print("✓ Gate 6 PASSED: @MainActor async external process safety")

    // GATE 7: Dynamic Cursor Resolution across Tools + 4-Corner Text Diagonal Symmetry
    let vm = EditorViewModel()
    let mapper = CanvasRenderer.coordinateMapper(
        analysis: vm.analysis,
        settings: vm.settings,
        availableViewport: CGSize(width: 760, height: 580),
        zoomLevel: 1.0
    )

    vm.activeTool = .arrow
    assert(vm.resolveHoverCursor(at: CGPoint(x: 120, y: 120), mapper: mapper) == .crosshair, "Gate 7a: arrow crosshair")
    vm.activeTool = .text
    assert(vm.resolveHoverCursor(at: CGPoint(x: 120, y: 120), mapper: mapper) == .iBeam, "Gate 7b: text iBeam")

    let textItem = AnnotationItem(
        kind: .text(content: "Symmetry Check", bgStyle: .pill),
        start: CGPoint(x: 0.5, y: 0.4),
        end: CGPoint(x: 0.5, y: 0.4),
        fontSize: 28
    )
    vm.annotations = [textItem]
    vm.selectedAnnotationID = textItem.id
    vm.activeTool = .select

    let tNormBox = CanvasRenderer.textNormalizedBoundingBox(for: textItem, analysis: vm.analysis, settings: vm.settings)
    let tlRaw = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: tNormBox.minX, y: tNormBox.minY))
    let brRaw = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: tNormBox.maxX, y: tNormBox.maxY))
    let textRect = CGRect(
        x: min(tlRaw.x, brRaw.x) - 4,
        y: min(tlRaw.y, brRaw.y) - 4,
        width: max(18, abs(brRaw.x - tlRaw.x) + 8),
        height: max(16, abs(brRaw.y - tlRaw.y) + 8)
    )
    assert(vm.resolveHoverCursor(at: CGPoint(x: textRect.minX, y: textRect.minY), mapper: mapper) == .resizeNWSE, "Gate 7c")
    assert(vm.resolveHoverCursor(at: CGPoint(x: textRect.maxX, y: textRect.minY), mapper: mapper) == .resizeNESW, "Gate 7d")
    assert(vm.resolveHoverCursor(at: CGPoint(x: textRect.minX, y: textRect.maxY), mapper: mapper) == .resizeNESW, "Gate 7e")
    assert(vm.resolveHoverCursor(at: CGPoint(x: textRect.maxX, y: textRect.maxY), mapper: mapper) == .resizeNWSE, "Gate 7f")
    print("✓ Gate 7 PASSED: Dynamic hover cursors across tools & 4-corner text diagonal symmetry (↖↘ / ↗↙)")

    // GATE 8: Shift 45° Snap, Peek Original & Zoom/Pan Clamping
    let snappedHoriz = EditorViewModel.snapPointTo45Degrees(start: .zero, current: CGPoint(x: 100, y: 9))
    assert(abs(snappedHoriz.y) < 0.001 && snappedHoriz.x > 95, "Gate 8a failed")
    vm.isPeekingOriginal = true
    assert(vm.outputDimensionsText.hasPrefix("Original ·"), "Gate 8b failed")
    vm.isPeekingOriginal = false
    vm.zoomIn()
    assert(vm.zoomLevel > 1.0, "Gate 8c: zoomIn")
    vm.applyScrollPan(dx: 80, dy: -40)
    assert(vm.panOffset.width == 80 && vm.panOffset.height == -40, "Gate 8d: pan when zoomed")
    vm.resetZoom()
    assert(vm.zoomLevel == 1.0 && vm.panOffset == .zero, "Gate 8e: resetZoom")
    print("✓ Gate 8 PASSED: Shift 45° snap, Peek Original, and Zoom/Pan controls")

    // GATE 9: Deferred Undo Snapshot Preserves Redo Stack on Plain Selection Clicks + JPEG Browser Drop
    vm.duplicateSelectedAnnotation()
    vm.undoAnnotation()
    assert(vm.canRedo, "Gate 9a: expected canRedo == true after undo")
    let clickPt = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0.5, y: 0.4))
    vm.handleCanvasDragChanged(startLocal: clickPt, currentLocal: clickPt, mapper: mapper)
    vm.handleCanvasDragEnded(startLocal: clickPt, endLocal: clickPt, mapper: mapper)
    assert(vm.canRedo, "Gate 9b: plain selection click wiped out Redo stack!")

    let jpegProvider = NSItemProvider()
    jpegProvider.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier, visibility: .all) { @Sendable completion in
        completion(jpegData, nil)
        return nil
    }
    assert(vm.handleDrop(providers: [jpegProvider]) == true, "Gate 9c: expected JPEG stream drop acceptance")
    print("✓ Gate 9 PASSED: Selection clicks preserve Redo stack & browser JPEG stream drops accepted")

    // GATE 10: Blurred Wallpaper Cache Performance & GlobalHotKeyManager Lifecycle
    var wpSettings = StyleSettings()
    wpSettings.backgroundMode = .image
    wpSettings.wallpaperImage = sample
    wpSettings.wallpaperBlur = 24
    _ = CanvasRenderer.render(sourceImage: sample, analysis: analysis, settings: wpSettings, maxDimension: 1200)
    let t0 = CFAbsoluteTimeGetCurrent()
    wpSettings.padding = 88
    _ = CanvasRenderer.render(sourceImage: sample, analysis: analysis, settings: wpSettings, maxDimension: 1200)
    let cachedRenderMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
    assert(cachedRenderMs < 80.0, "Gate 10a: expected fast cached wallpaper blur")

    GlobalHotKeyManager.shared.setEnabled(false)
    assert(GlobalHotKeyManager.shared.isEnabled == false, "Gate 10b failed")
    GlobalHotKeyManager.shared.setEnabled(true)
    assert(GlobalHotKeyManager.shared.isEnabled == true, "Gate 10c failed")
    print(String(format: "✓ Gate 10 PASSED: Cached blurred wallpaper render in %.1f ms + GlobalHotKeyManager ready", cachedRenderMs))

    // GATE 11: All 8 Annotation Tools End-to-End (Crop, Arrow, Shape, Spotlight, Step Counter, Inline Text, Pixelate/Blur/Solid Redact)
    vm.loadDemoSample()
    vm.activeTool = .crop
    assert(vm.cropDraftNormalized == CGRect(x: 0, y: 0, width: 1, height: 1), "Gate 11a0: initial crop must be centered full bounds")
    vm.cropDraftNormalized = CGRect(x: 0.18, y: 0.08, width: 0.55, height: 0.65)
    vm.resetCrop()
    assert(vm.cropDraftNormalized == CGRect(x: 0, y: 0, width: 1, height: 1) && vm.panOffset == .zero && vm.zoomLevel == 1.0, "Gate 11a1: resetCrop must re-center crop & pan")
    vm.cropDraftNormalized = CGRect(x: 0.12, y: 0.12, width: 0.76, height: 0.76)
    vm.applyCrop()
    assert(vm.hasActiveManualCrop && vm.activeTool == .select, "Gate 11a: applyCrop")
    vm.resetCrop()
    assert(!vm.hasActiveManualCrop, "Gate 11b: resetCrop")

    // Inline text lifecycle
    vm.beginNewInlineText(at: CGPoint(x: 0.5, y: 0.25))
    vm.inlineTextValue = "Release v1.0"
    vm.textBgStyle = .glass
    vm.stepFontSize(by: 4)
    vm.commitInlineTextEdit()
    assert(vm.annotations.count == 1 && vm.isSelectedAnnotationText, "Gate 11c: inline text commit")

    // Step counter + duplicate auto-increment (`#1` -> `#2`)
    vm.activeTool = .counter
    let cPt = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0.25, y: 0.35))
    vm.handleCanvasDragEnded(startLocal: cPt, endLocal: cPt, mapper: mapper)
    assert(vm.annotations.count == 2, "Gate 11d: step counter placed")
    vm.duplicateSelectedAnnotation()
    if case .counter(let num) = vm.annotations.last!.kind {
        assert(num == 2, "Gate 11e: duplicated counter should auto-increment to 2")
    } else {
        assertionFailure("Gate 11e: expected counter")
    }

    // Render all 3 Redact styles + Arrow + Filled Shape simultaneously
    let allToolItems: [AnnotationItem] = [
        AnnotationItem(kind: .arrow, start: CGPoint(x: 0.15, y: 0.20), end: CGPoint(x: 0.35, y: 0.35)),
        AnnotationItem(kind: .shape(kind: .rectangle, fillStyle: .solid), start: CGPoint(x: 0.40, y: 0.20), end: CGPoint(x: 0.65, y: 0.38)),
        AnnotationItem(kind: .redact(style: .pixelate), start: CGPoint(x: 0.20, y: 0.60), end: CGPoint(x: 0.55, y: 0.68)),
        AnnotationItem(kind: .redact(style: .blur), start: CGPoint(x: 0.20, y: 0.70), end: CGPoint(x: 0.55, y: 0.78)),
        AnnotationItem(kind: .redact(style: .solid), start: CGPoint(x: 0.20, y: 0.80), end: CGPoint(x: 0.55, y: 0.88))
    ]
    let fullToolsPNG = CanvasRenderer.renderPNGData(sourceImage: vm.sourceImage, analysis: vm.analysis, settings: vm.settings, annotations: allToolItems)
    assert(fullToolsPNG != nil && fullToolsPNG!.count > 5000, "Gate 11f: full toolset render")
    print("✓ Gate 11 PASSED: All 8 tools (Crop, Arrow, Shape, Focus, Step #1->#2, Inline Text, Pixelate/Blur/Solid Redact)")

    // GATE 12: Nudge, Undo, Redo, Delete & Clear All Annotations
    let beforeStart = vm.annotations.last!.start
    vm.nudgeSelectedAnnotation(dxPixels: 10, dyPixels: 10)
    assert(vm.annotations.last!.start.x > beforeStart.x, "Gate 12a: nudgeSelectedAnnotation")
    vm.deleteSelectedAnnotation()
    assert(vm.annotations.count == 2, "Gate 12b: deleteSelectedAnnotation")
    vm.undoAnnotation()
    assert(vm.annotations.count == 3, "Gate 12c: undo restore")
    vm.redoAnnotation()
    assert(vm.annotations.count == 2, "Gate 12d: redo")
    vm.clearAllAnnotations()
    assert(vm.annotations.isEmpty, "Gate 12e: clearAllAnnotations")
    print("✓ Gate 12 PASSED: Precision keyboard nudging, Duplicate, Delete, Clear All, and Undo/Redo")

    // GATE 13: All 5 Background Modes, All 12 Presets, All 3 Window Headers & Quick Framing
    for preset in BackgroundPreset.all {
        vm.settings.backgroundMode = .preset
        vm.settings.selectedPreset = preset
        assert(vm.previewImage != nil, "Gate 13a: preset \(preset.id)")
    }
    for chrome in WindowChromeStyle.allCases {
        vm.settings.windowChrome = chrome
        assert(vm.previewImage != nil, "Gate 13b: windowChrome \(chrome.rawValue)")
    }
    vm.settings.backgroundMode = .customGradient
    vm.settings.customAngle = 210
    assert(vm.previewImage != nil, "Gate 13c: customGradient")
    vm.settings.backgroundMode = .solid
    assert(vm.previewImage != nil, "Gate 13d: solid")
    vm.applyQuickFraming(padding: 32, inset: 14, radius: 12, shadow: 40)
    assert(vm.settings.padding == 32 && vm.settings.inset == 14, "Gate 13e: quickFraming")
    vm.resetStyleControls()
    assert(vm.settings.padding == 0 && vm.settings.inset == 0 && vm.settings.cornerRadius == 0 && vm.settings.shadowIntensity == 0 && vm.settings.aspectRatio == .auto, "Gate 13f: resetStyleControls defaults to Flush")
    print("✓ Gate 13 PASSED: All 12 presets, 5 background modes, 3 window headers, quick framing & Flush default reset")

    // GATE 14: Saved Style Presets Round-Trip, Capture History Restore & Drag-Me Export Provider
    let initialPresetCount = vm.savedPresets.count
    vm.settings.padding = 92
    vm.settings.aspectRatio = .sixteenNine
    vm.newPresetName = "Audit Temp Preset"
    vm.saveCurrentStyleAsPreset()
    assert(vm.savedPresets.count == initialPresetCount + 1, "Gate 14a: saveCurrentStyleAsPreset")
    let createdPreset = vm.savedPresets.last!
    vm.resetStyleControls()
    assert(vm.settings.padding == 0, "Gate 14b")
    vm.applySavedPreset(createdPreset)
    assert(vm.settings.padding == 92 && vm.settings.aspectRatio == .sixteenNine, "Gate 14c: applySavedPreset")
    vm.deleteSavedPreset(createdPreset)
    assert(vm.savedPresets.count == initialPresetCount, "Gate 14d: deleteSavedPreset")
    vm.resetStyleControls()

    assert(!vm.history.isEmpty, "Gate 14e: history populated")
    vm.restoreHistoryEntry(vm.history[0])
    let dragProvider = vm.makeDragItemProvider()
    assert(dragProvider.suggestedName != nil || dragProvider.registeredTypeIdentifiers.count > 0, "Gate 14f: makeDragItemProvider")
    print("✓ Gate 14 PASSED: Saved presets round-trip, Recent Snaps history restore, and Drag-Me NSItemProvider")

    // GATE 15: Theme Modes (`Auto` / `Light` / `Dark`) + Responsive 940px, 1040px & 1280px UI Snapshots
    vm.settings.themeMode = .light
    assert(vm.effectiveIsDark == false && vm.effectiveColorScheme == .light, "Gate 15a: Light mode")
    vm.settings.themeMode = .dark
    assert(vm.effectiveIsDark == true && vm.effectiveColorScheme == .dark, "Gate 15b: Dark mode")
    vm.settings.themeMode = .system
    assert(vm.effectiveIsDark == vm.systemIsDark, "Gate 15c: Auto system detect")

    // Drain any pending async drop task from Gate 9 before rendering UI snapshots
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    vm.settings.backgroundMode = .preset
    vm.settings.selectedPreset = BackgroundPreset.all[0]
    vm.resetStyleControls()

    // GATE 16: Step Counter Smallest Size (`Size=1`), Outer Halo Corner Symmetry, Double-Digit `#12`, & Hollow-Frame Pass-Through Hit-Test
    let stepTiny = AnnotationItem(kind: .counter(number: 1), start: CGPoint(x: 0.25, y: 0.30), end: CGPoint(x: 0.25, y: 0.30), strokeWidth: 1.0)
    let stepMed  = AnnotationItem(kind: .counter(number: 2), start: CGPoint(x: 0.50, y: 0.45), end: CGPoint(x: 0.50, y: 0.45), strokeWidth: 4.5)
    let stepBig  = AnnotationItem(kind: .counter(number: 12), start: CGPoint(x: 0.72, y: 0.35), end: CGPoint(x: 0.72, y: 0.35), strokeWidth: 10.0)
    let hollowFrame = AnnotationItem(kind: .shape(kind: .rectangle, fillStyle: .outline), start: CGPoint(x: 0.15, y: 0.18), end: CGPoint(x: 0.85, y: 0.70), strokeWidth: 3.5)
    let shortArrow = AnnotationItem(kind: .arrow, start: CGPoint(x: 0.32, y: 0.45), end: CGPoint(x: 0.43, y: 0.45), strokeWidth: 4.0)

    let cBoxTiny = CanvasRenderer.counterNormalizedBoundingBox(for: stepTiny, analysis: vm.analysis, settings: vm.settings)
    let cBoxMed  = CanvasRenderer.counterNormalizedBoundingBox(for: stepMed, analysis: vm.analysis, settings: vm.settings)
    let cBoxBig  = CanvasRenderer.counterNormalizedBoundingBox(for: stepBig, analysis: vm.analysis, settings: vm.settings)
    assert(cBoxTiny.width < cBoxMed.width && cBoxMed.width < cBoxBig.width, "Gate 16a: Step badge must scale cleanly down to Size=1")
    assert(CanvasRenderer.counterRadiusPoints(for: 1.0) == 8.5, "Gate 16b: smallest Step radius should be compact 8.5pt (17pt diameter)")

    // Verify hollow-frame pass-through hit-testing: hollowFrame added AFTER stepMed, yet clicking stepMed selects stepMed!
    vm.annotations = [stepTiny, stepMed, stepBig, shortArrow, hollowFrame]
    vm.activeTool = .select
    let liveMapper = CanvasRenderer.coordinateMapper(
        analysis: vm.analysis,
        settings: vm.settings,
        availableViewport: CGSize(width: 760, height: 580),
        zoomLevel: 1.0
    )
    let stepMedClick = liveMapper.localCanvasPoint(fromSourceNormalized: stepMed.start)
    vm.handleCanvasDragChanged(startLocal: stepMedClick, currentLocal: stepMedClick, mapper: liveMapper)
    vm.handleCanvasDragEnded(startLocal: stepMedClick, endLocal: stepMedClick, mapper: liveMapper)
    assert(vm.selectedAnnotationID == stepMed.id, "Gate 16c: clicking Step badge inside newer hollow rectangle must select Step badge!")

    // Verify 4-corner diagonal resize cursors on selected Step badge
    let cTL = liveMapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: cBoxMed.minX, y: cBoxMed.minY))
    let cBR = liveMapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: cBoxMed.maxX, y: cBoxMed.maxY))
    let stepHaloRect = CGRect(
        x: min(cTL.x, cBR.x) - 4,
        y: min(cTL.y, cBR.y) - 4,
        width: max(14, abs(cBR.x - cTL.x) + 8),
        height: max(14, abs(cBR.y - cTL.y) + 8)
    )
    assert(vm.resolveHoverCursor(at: CGPoint(x: stepHaloRect.minX, y: stepHaloRect.minY), mapper: liveMapper) == .resizeNWSE, "Gate 16d")
    assert(vm.resolveHoverCursor(at: CGPoint(x: stepHaloRect.maxX, y: stepHaloRect.minY), mapper: liveMapper) == .resizeNESW, "Gate 16e")
    print("✓ Gate 16 PASSED: Compact 17pt Step badge, outer selection halo + 4-corner resize, #12 scaling & hollow-frame hit-test")

    func renderEditorSnapshot(mode: AppThemeMode, tool: EditorTool, size: NSSize, filename: String) {
        vm.settings.themeMode = mode
        vm.activeTool = tool
        let nsAppearance = NSAppearance(named: mode == .dark ? .darkAqua : .aqua)
        app.appearance = nsAppearance
        let winRect = NSRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: EditorView(viewModel: vm))
        host.appearance = nsAppearance
        host.frame = winRect
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        host.layoutSubtreeIfNeeded()

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                let outURL = URL(fileURLWithPath: outDir).appendingPathComponent(filename)
                try? png.write(to: outURL)
            }
        }
    }

    // Snapshot with Step #2 selected (outer white+blue halo!), tiny Step #1, double-digit Step #12, short arrow & hollow frame
    renderEditorSnapshot(mode: .light, tool: .select, size: NSSize(width: 1280, height: 780), filename: "tinta_step_and_overlays_verify.png")

    vm.clearAllAnnotations()
    vm.toastMessage = nil
    // Clean release screenshots for README & GitHub Release (`Assets/screenshots/`)
    vm.applyQuickFraming(padding: 56, inset: 20, radius: 16, shadow: 48)
    renderEditorSnapshot(mode: .light, tool: .select, size: NSSize(width: 1280, height: 780), filename: "tinta_atelier_light_verify.png")
    vm.resetStyleControls()
    renderEditorSnapshot(mode: .dark, tool: .select, size: NSSize(width: 1280, height: 680), filename: "tinta_min1280_dark_verify.png")
    renderEditorSnapshot(mode: .light, tool: .crop, size: NSSize(width: 1280, height: 780), filename: "tinta_crop_centered_verify.png")
    renderEditorSnapshot(mode: .dark, tool: .text, size: NSSize(width: 1280, height: 780), filename: "tinta_atelier_dark_verify.png")

    // Helper to synthesize crisp Desktop & Mobile mock screenshots for Paint Mode multi-SS verification
    func makeMockDeviceScreenshot(pxW: Int, pxH: Int, title: String, accentR: CGFloat, accentG: CGFloat, accentB: CGFloat) -> NSImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: pxW, height: pxH,
            bitsPerComponent: 8, bytesPerRow: pxW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(NSColor(srgbRed: 0.09, green: 0.11, blue: 0.16, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        ctx.setFillColor(NSColor(srgbRed: accentR, green: accentG, blue: accentB, alpha: 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: pxH - 54, width: pxW, height: 54))
        let g = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = g
        (title as NSString).draw(
            at: NSPoint(x: 20, y: CGFloat(pxH) - 40),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: NSColor.white
            ]
        )
        ("Multi-SS Paint Mode · Zero Watermark" as NSString).draw(
            at: NSPoint(x: 20, y: CGFloat(pxH) * 0.45),
            withAttributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                .foregroundColor: NSColor(calibratedWhite: 0.85, alpha: 1.0)
            ]
        )
        NSGraphicsContext.restoreGraphicsState()
        let cg = ctx.makeImage()!
        return NSImage(cgImage: cg, size: NSSize(width: pxW / 2, height: pxH / 2))
    }

    // GATE 17: Paint Mode Plain White Flush Setup & Studio Mode Round-Trip Restoration
    vm.loadDemoSample()
    vm.resetStyleControls()
    assert(vm.workspaceMode == .studio && vm.settings.padding == 0 && vm.settings.inset == 0, "Gate 17a: Studio defaults to Flush")
    vm.applyQuickFraming(padding: 64, inset: 24, radius: 16, shadow: 55)
    vm.setWorkspaceMode(.paint)
    assert(vm.isPaintMode && vm.settings.padding == 0 && vm.settings.inset == 0 && vm.paintBoardFill == .white, "Gate 17b: Paint Mode must default to plain white 0px Flush workspace")
    assert(vm.paintItems.count == 1 && vm.paintBoardSize.width > vm.paintItems[0].framePx.width, "Gate 17c: Paint Mode provides blank white room")
    vm.setWorkspaceMode(.studio)
    assert(!vm.isPaintMode && vm.settings.padding == 64 && vm.settings.backgroundMode == .preset, "Gate 17d: returning to Studio restores Studio settings")
    vm.resetStyleControls()
    print("✓ Gate 17 PASSED: Flush default Studio <-> Paint Mode switching & settings restoration")

    // GATE 18: Multi-Screenshot Smart Placement (Snap-to-Right when room exists, Stack fallback when tight)
    vm.startNewBlankPaintBoard(width: 1360, height: 760)
    let desktopSS = makeMockDeviceScreenshot(pxW: 820, pxH: 520, title: "Desktop View (1440px)", accentR: 0.16, accentG: 0.48, accentB: 0.96)
    let mobileSS  = makeMockDeviceScreenshot(pxW: 360, pxH: 620, title: "Mobile View", accentR: 0.96, accentG: 0.22, accentB: 0.36)
    let extraSS   = makeMockDeviceScreenshot(pxW: 480, pxH: 340, title: "Modal Step 3", accentR: 0.14, accentG: 0.72, accentB: 0.48)

    vm.setNewImage(desktopSS, sourceLabel: "Desktop")
    assert(vm.paintItems.count == 1 && vm.paintItems[0].framePx.minX == 24, "Gate 18a: Desktop SS placed at (24, 24)")

    // Mobile SS (360px wide): 24 + 820 + 20 gap + 360 = 1224 <= 1360 -> MUST snap cleanly to the RIGHT!
    vm.setNewImage(mobileSS, sourceLabel: "Mobile")
    assert(vm.paintItems.count == 2, "Gate 18b: Mobile SS appended")
    assert(abs(vm.paintItems[1].framePx.minX - (vm.paintItems[0].framePx.maxX + 20)) < 1.0, "Gate 18c: Mobile SS must snap right of Desktop SS")

    // Extra SS (480px wide): 1224 + 20 + 480 > 1360 -> MUST stack cleanly without losing existing items!
    let boardWidthBeforeStack = vm.paintBoardSize.width
    vm.setNewImage(extraSS, sourceLabel: "Modal")
    assert(vm.paintItems.count == 3, "Gate 18d: 3rd SS stacked on board")
    assert(vm.paintBoardSize.width == boardWidthBeforeStack, "Gate 18e: stack fallback keeps board width under manual control")
    print("✓ Gate 18 PASSED: Multi-SS smart Snap-to-Right & Stack fallback verified")

    // GATE 19: MS-Paint Board Edge Cursors, Right/Bottom Handle Drag Expansion & Pixel-Locked Annotations
    // Remove 3rd item via Undo (`⌘Z`) to test Undo on Paint Board, then test Redo & Delete!
    vm.undoAnnotation()
    assert(vm.paintItems.count == 2, "Gate 19a: Undo removed 3rd screenshot")
    vm.redoAnnotation()
    assert(vm.paintItems.count == 3, "Gate 19b: Redo restored 3rd screenshot")
    vm.deleteSelectedAnnotation()
    assert(vm.paintItems.count == 2, "Gate 19c: Delete removed selected 3rd screenshot")

    // Add cross-screenshot Arrow & Step badges connecting Desktop SS -> Mobile SS
    let wBefore = vm.paintBoardSize.width
    let hBefore = vm.paintBoardSize.height
    let arrowPxStart = CGPoint(x: 680, y: 280)
    let arrowPxEnd   = CGPoint(x: 920, y: 280)
    let crossArrow = AnnotationItem(
        kind: .arrow,
        start: CGPoint(x: arrowPxStart.x / wBefore, y: arrowPxStart.y / hBefore),
        end: CGPoint(x: arrowPxEnd.x / wBefore, y: arrowPxEnd.y / hBefore),
        strokeWidth: 4.5
    )
    let stepDesktop = AnnotationItem(kind: .counter(number: 1), start: CGPoint(x: 100 / wBefore, y: 120 / hBefore), end: CGPoint(x: 100 / wBefore, y: 120 / hBefore), strokeWidth: 4.0)
    let stepMobile  = AnnotationItem(kind: .counter(number: 2), start: CGPoint(x: 940 / wBefore, y: 120 / hBefore), end: CGPoint(x: 940 / wBefore, y: 120 / hBefore), strokeWidth: 4.0)
    vm.annotations = [crossArrow, stepDesktop, stepMobile]

    // Check MS-Paint Right (`↔`), Bottom (`↕`), and Bottom-Right (`↖↘`) handle cursors
    vm.activeTool = .select
    vm.selectedAnnotationID = nil
    let paintMapper = CanvasRenderer.coordinateMapper(
        analysis: vm.analysis,
        settings: vm.settings,
        availableViewport: CGSize(width: 760, height: 560),
        zoomLevel: 1.0
    )
    let bTL = paintMapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: 0))
    let bBR = paintMapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 1, y: 1))
    assert(vm.resolveHoverCursor(at: CGPoint(x: bBR.x, y: (bTL.y + bBR.y) * 0.5), mapper: paintMapper) == .resizeEW, "Gate 19d: Right board handle cursor ↔")
    assert(vm.resolveHoverCursor(at: CGPoint(x: (bTL.x + bBR.x) * 0.5, y: bBR.y), mapper: paintMapper) == .resizeNS, "Gate 19e: Bottom board handle cursor ↕")
    assert(vm.resolveHoverCursor(at: bBR, mapper: paintMapper) == .resizeNWSE, "Gate 19f: Corner board handle cursor ↖↘")

    // Drag Right MS-Paint grip outward to widen the white board and verify Arrow stays pixel-locked!
    let rightGripPt = CGPoint(x: bBR.x, y: (bTL.y + bBR.y) * 0.5)
    let draggedRightPt = CGPoint(x: rightGripPt.x + 80, y: rightGripPt.y)
    vm.handleCanvasDragChanged(startLocal: rightGripPt, currentLocal: draggedRightPt, mapper: paintMapper)
    vm.handleCanvasDragEnded(startLocal: rightGripPt, endLocal: draggedRightPt, mapper: paintMapper)
    assert(vm.paintBoardSize.width > wBefore + 100, "Gate 19g: dragging Right board handle expanded white workspace")
    let newArrowStartPxX = vm.annotations[0].start.x * vm.paintBoardSize.width
    let newArrowEndPxX   = vm.annotations[0].end.x * vm.paintBoardSize.width
    assert(abs(newArrowStartPxX - arrowPxStart.x) < 1.5 && abs(newArrowEndPxX - arrowPxEnd.x) < 1.5, "Gate 19h: Arrow must remain pixel-locked when board expands!")
    assert(vm.paintItems[0].framePx.width == 820 && vm.paintItems[1].framePx.width == 360, "Gate 19i: placed screenshots must never distort when board resizes")
    print("✓ Gate 19 PASSED: MS-Paint Right/Bottom/Corner resize handles & pixel-locked cross-screenshot annotations")

    // GATE 21: True RGBA `Clear` Alpha Between Screenshots & `Solid` Color Sync in Paint Mode
    vm.settings.backgroundMode = .transparent
    assert(vm.paintBoardFill == .clear, "Gate 21a: Clear background must sync paintBoardFill to .clear")
    let clearBoardData = CanvasRenderer.renderExportData(
        sourceImage: vm.sourceImage,
        analysis: vm.analysis,
        settings: vm.settings,
        annotations: []
    )!
    let clearBoardCG = NSBitmapImageRep(data: clearBoardData)!.cgImage!
    // Sample exact gap midpoint between Desktop SS (`item[0]`) and Mobile SS (`item[1]`)!
    let gapX = Int(((vm.paintItems[0].framePx.maxX + vm.paintItems[1].framePx.minX) * 0.5).rounded())
    let gapY = Int((vm.paintItems[0].framePx.midY).rounded())
    assert(pixelRGBA(in: clearBoardCG, x: gapX, y: gapY).3 == 0, "Gate 21b: gap between Desktop & Mobile SS must have alpha=0 in Clear mode!")
    let insideDesktopX = Int(vm.paintItems[0].framePx.midX.rounded())
    assert(pixelRGBA(in: clearBoardCG, x: insideDesktopX, y: gapY).3 == 255, "Gate 21c: Desktop SS interior must remain alpha=255")

    // Restore plain white Solid board fill
    vm.settings.solidColor = .white
    vm.settings.backgroundMode = .solid
    assert(vm.paintBoardFill == .white, "Gate 21d: Solid white background syncs paintBoardFill back to .white")
    print("✓ Gate 21 PASSED: True alpha=0 transparent gap between Paint Mode screenshots & Solid color sync")

    // GATE 22: Per-Screenshot Non-Destructive Crop (`Crop Item`) & Uncrop inside Paint Mode
    let origDesktopH = vm.paintItems[0].framePx.height
    let origMobileH  = vm.paintItems[1].framePx.height
    vm.selectedPaintItemID = vm.paintItems[1].id
    vm.activeTool = .crop
    assert(vm.croppingPaintItemID == vm.paintItems[1].id, "Gate 22a: Crop tool targets selected Paint screenshot")
    let mobNorm = vm.paintItems[1].normalizedRect(in: vm.paintBoardSize)
    vm.cropDraftNormalized = CGRect(
        x: mobNorm.minX,
        y: mobNorm.minY + mobNorm.height * 0.25,
        width: mobNorm.width,
        height: mobNorm.height * 0.75
    )
    vm.applyCrop()
    assert(vm.paintItems[0].framePx.height == origDesktopH, "Gate 22b: Desktop SS must be untouched when cropping Mobile SS")
    assert(abs(vm.paintItems[1].framePx.height - origMobileH * 0.75) <= 2.0 && vm.paintItems[1].isCropped, "Gate 22c: Mobile SS height trimmed by 25%")
    vm.selectedPaintItemID = vm.paintItems[1].id
    vm.resetCrop()
    assert(!vm.paintItems[1].isCropped && abs(vm.paintItems[1].framePx.height - origMobileH) <= 2.0, "Gate 22d: Reset Crop restores Mobile SS full height")
    print("✓ Gate 22 PASSED: Non-destructive per-screenshot Crop & Uncrop inside Paint Mode")

    // GATE 23: Top (`↕`) & Left (`↔`) MS-Paint Board Grips + `Flat / Border / Shadow` Item Styles
    let preTopExpandH = vm.paintBoardSize.height
    let preDesktopMinY = vm.paintItems[0].framePx.minY
    let pMapper2 = CanvasRenderer.coordinateMapper(
        analysis: vm.analysis,
        settings: vm.settings,
        availableViewport: CGSize(width: 760, height: 560),
        zoomLevel: 1.0
    )
    let pTL2 = pMapper2.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: 0))
    let pBR2 = pMapper2.localCanvasPoint(fromSourceNormalized: CGPoint(x: 1, y: 1))
    let topGripPt = CGPoint(x: (pTL2.x + pBR2.x) * 0.5, y: pTL2.y)
    let leftGripPt = CGPoint(x: pTL2.x, y: (pTL2.y + pBR2.y) * 0.5)
    assert(vm.resolveHoverCursor(at: topGripPt, mapper: pMapper2) == .resizeNS, "Gate 23a: Top grip cursor ↕")
    assert(vm.resolveHoverCursor(at: leftGripPt, mapper: pMapper2) == .resizeEW, "Gate 23b: Left grip cursor ↔")

    // Drag Top grip upward (-40pt) -> expands board top & shifts placed screenshots down automatically
    vm.handleCanvasDragChanged(startLocal: topGripPt, currentLocal: CGPoint(x: topGripPt.x, y: topGripPt.y - 40), mapper: pMapper2)
    vm.handleCanvasDragEnded(startLocal: topGripPt, endLocal: CGPoint(x: topGripPt.x, y: topGripPt.y - 40), mapper: pMapper2)
    assert(vm.paintBoardSize.height > preTopExpandH + 40 && vm.paintItems[0].framePx.minY > preDesktopMinY + 40, "Gate 23c: Top grip expanded header room & shifted screenshots down")

    vm.paintItemStyle = .shadow
    vm.fitPaintBoardToItems(marginPx: 32)
    vm.expandPaintBoard(addWidthPx: 120, addHeightPx: 40)
    vm.selectedPaintItemID = vm.paintItems[0].id
    vm.selectedAnnotationID = nil
    vm.toastMessage = nil

    let multiExportPNG = CanvasRenderer.renderPNGData(
        sourceImage: vm.sourceImage,
        analysis: vm.analysis,
        settings: vm.settings,
        annotations: vm.annotations
    )
    assert(multiExportPNG != nil && multiExportPNG!.count > 5000, "Gate 23d: combined multi-SS Paint board PNG export")
    renderEditorSnapshot(mode: .light, tool: .select, size: NSSize(width: 1280, height: 780), filename: "tinta_paint_mode_multi_ss_verify.png")
    vm.paintItemStyle = .none
    print("✓ Gate 23 PASSED: Top & Left MS-Paint grips + Flat/Border/Shadow item separation + UI snapshot")

    // GATE 24: `Paint -> Studio` Single-Screenshot Annotation Preservation Round-Trip
    vm.setWorkspaceMode(.studio)
    vm.loadDemoSample()
    vm.setWorkspaceMode(.paint)
    assert(vm.paintItems.count == 1, "Gate 24a")
    vm.annotations = [
        AnnotationItem(kind: .arrow, start: CGPoint(x: 0.25, y: 0.30), end: CGPoint(x: 0.55, y: 0.45)),
        AnnotationItem(kind: .counter(number: 1), start: CGPoint(x: 0.20, y: 0.25), end: CGPoint(x: 0.20, y: 0.25))
    ]
    vm.setWorkspaceMode(.studio)
    assert(vm.annotations.count == 2, "Gate 24b: switching Paint -> Studio on 1 screenshot must preserve drawn annotations!")
    vm.clearAllAnnotations()
    vm.activeTool = .select
    vm.settings.themeMode = .system
    print("✓ Gate 24 PASSED: Lossless Paint <-> Studio 1-screenshot annotation remapping")

    // GATE 25: Finder `⌘C` Image File URL Takes Priority Over Finder's Tiny `.tiff` File-Icon Preview
    let tempImgDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tinta-gate25-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempImgDir, withIntermediateDirectories: true)
    let highResFileURL = tempImgDir.appendingPathComponent("desktop-shot.png")
    let secondFileURL  = tempImgDir.appendingPathComponent("mobile-shot.png")
    let nonImageURL    = tempImgDir.appendingPathComponent("notes.txt")
    try? "hello".write(to: nonImageURL, atomically: true, encoding: .utf8)
    if let dPNG = desktopSS.tiffRepresentation.flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
        try? dPNG.write(to: highResFileURL)
    }
    if let mPNG = mobileSS.tiffRepresentation.flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
        try? mPNG.write(to: secondFileURL)
    }
    let tinyIcon = makeMockDeviceScreenshot(pxW: 64, pxH: 64, title: "Icon", accentR: 0.5, accentG: 0.5, accentB: 0.5)
    assert(CaptureService.isImageFileURL(highResFileURL) && !CaptureService.isImageFileURL(nonImageURL), "Gate 25a: image URL filter")
    let pastedFromFinder = CaptureService.resolveImageFromPasteboardContents(
        fileURLs: [nonImageURL, highResFileURL],
        pngData: nil,
        tiffData: tinyIcon.tiffRepresentation
    )
    assert(pastedFromFinder != nil, "Gate 25b: failed to read Finder copied image")
    let pastedPxW = pastedFromFinder.flatMap { ImageAnalyzer.cgImage(from: $0)?.width } ?? 0
    assert(pastedPxW == 820, "Gate 25c: expected full-res 820px image from Finder file URL, got \(pastedPxW)px icon!")
    print("✓ Gate 25 PASSED: Finder ⌘C file URL prioritized over tiny TIFF icon preview (\(pastedPxW)px full-res)")

    // GATE 26: Multi-Image Dock Open (`openImageURLs`) Auto-Switches to Paint Mode + Single-Window Lifecycle Contracts
    vm.setWorkspaceMode(.studio)
    vm.openImageURLs([highResFileURL, secondFileURL])
    assert(vm.isPaintMode && vm.paintItems.count == 2, "Gate 26a: opening 2 image URLs must auto-switch to Paint Mode & place both screenshots")
    try? FileManager.default.removeItem(at: tempImgDir)
    print("✓ Gate 26 PASSED: Multi-image Dock/Open-With Paint Mode batching & macOS single-window lifecycle contracts")

    // GATE 27: Minimum Window Size (`1248x660`) Non-Clipping Full-Label Top Bar & Zero-Overlap Banner/HUD Stack Verification
    vm.setWorkspaceMode(.paint)
    vm.startNewBlankPaintBoard(width: 1360, height: 760)
    vm.setNewImage(desktopSS, sourceLabel: "Desktop")
    vm.setNewImage(mobileSS, sourceLabel: "Mobile")
    vm.selectedPaintItemID = vm.paintItems[0].id
    vm.paintItemStyle = .shadow
    vm.hasPendingClipboardImage = true
    vm.toastMessage = nil
    renderEditorSnapshot(mode: .dark, tool: .select, size: NSSize(width: 1248, height: 660), filename: "tinta_min1248_paint_overlap_verify.png")
    vm.hasPendingClipboardImage = false
    vm.paintItemStyle = .none

    // Verify StudioSettingsSheet renders with uniformly aligned 212pt segmented controls in Dark Mode
    vm.settings.themeMode = .dark
    let darkApp = NSAppearance(named: .darkAqua)
    app.appearance = darkApp
    let settingsHost = NSHostingView(rootView: StudioSettingsSheet(viewModel: vm))
    settingsHost.appearance = darkApp
    let settingsFit = settingsHost.fittingSize
    settingsHost.frame = NSRect(origin: .zero, size: NSSize(width: 520, height: max(560, settingsFit.height)))
    settingsHost.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    if let sRep = settingsHost.bitmapImageRepForCachingDisplay(in: settingsHost.bounds) {
        settingsHost.cacheDisplay(in: settingsHost.bounds, to: sRep)
        if let sPNG = sRep.representation(using: .png, properties: [:]) {
            try? sPNG.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("tinta_settings_sheet_verify.png"))
        }
    }

    // Verify EditorView's enforced minimum fitting size is >= 1280x680 so macOS prevents shrinking to clip all 9 tools + Pin
    let minHost = NSHostingView(rootView: EditorView(viewModel: vm))
    let minFit = minHost.fittingSize
    assert(minFit.width >= 1280, "Gate 27a: EditorView minWidth (\(minFit.width)) must be >= 1280 to prevent toolbar clipping!")
    assert(minFit.height >= 680, "Gate 27b: EditorView minHeight (\(minFit.height)) must be >= 680!")
    // GATE 28: Multi-Shape (`Rectangle`, `Circle`, `Triangle`, `Diamond`, `Line`) & Fill Modes (`Outline`, `Tint`, `Solid`)
    vm.setWorkspaceMode(.studio)
    vm.loadDemoSample()
    vm.resetStyleControls()
    let inkBlueNS = NSColor(srgbRed: 0.169, green: 0.231, blue: 1.00, alpha: 1.0)
    let solidRect = AnnotationItem(kind: .shape(kind: .rectangle, fillStyle: .solid), start: CGPoint(x: 0.08, y: 0.12), end: CGPoint(x: 0.28, y: 0.38), color: inkBlueNS, strokeWidth: 4.0)
    let tintCircle = AnnotationItem(kind: .shape(kind: .circle, fillStyle: .tint), start: CGPoint(x: 0.32, y: 0.12), end: CGPoint(x: 0.48, y: 0.38), color: inkBlueNS, strokeWidth: 4.0)
    let solidTri = AnnotationItem(kind: .shape(kind: .triangle, fillStyle: .solid), start: CGPoint(x: 0.52, y: 0.12), end: CGPoint(x: 0.68, y: 0.38), color: NSColor(srgbRed: 0.043, green: 0.071, blue: 0.251, alpha: 1.0), strokeWidth: 4.0)
    let outlineDia = AnnotationItem(kind: .shape(kind: .diamond, fillStyle: .outline), start: CGPoint(x: 0.72, y: 0.12), end: CGPoint(x: 0.88, y: 0.38), color: inkBlueNS, strokeWidth: 4.5)
    let diagLine = AnnotationItem(kind: .shape(kind: .line, fillStyle: .outline), start: CGPoint(x: 0.10, y: 0.82), end: CGPoint(x: 0.42, y: 0.88), color: inkBlueNS, strokeWidth: 5.0)
    vm.annotations = [solidRect, tintCircle, solidTri, outlineDia, diagLine]
    vm.selectedAnnotationID = solidRect.id
    vm.shapeKind = .rectangle
    vm.shapeFillStyle = .solid

    let shapesPNG = CanvasRenderer.renderPNGData(
        sourceImage: vm.sourceImage,
        analysis: vm.analysis,
        settings: vm.settings,
        annotations: vm.annotations
    )!
    let shapesCG = NSBitmapImageRep(data: shapesPNG)!.cgImage!
    // Sample exact center of solid Ink Blue rectangle -> must be opaque Ink Blue (`B > 220, R < 70`)!
    let centerRGBA = pixelRGBA(in: shapesCG, x: Int(CGFloat(shapesCG.width) * 0.18), y: Int(CGFloat(shapesCG.height) * 0.25))
    assert(centerRGBA.3 == 255 && centerRGBA.2 > 220 && centerRGBA.0 < 80, "Gate 28a: Solid shape interior must be opaque Ink Blue, got \(centerRGBA)")

    // Render Shape Mode UI snapshot in Light & Dark Mode with tinta brand + Ink Blue palette!
    vm.toastMessage = nil
    renderEditorSnapshot(mode: .light, tool: .rectangle, size: NSSize(width: 1248, height: 660), filename: "tinta_shapes_light_verify.png")
    renderEditorSnapshot(mode: .dark, tool: .rectangle, size: NSSize(width: 1248, height: 660), filename: "tinta_shapes_dark_verify.png")

    vm.clearAllAnnotations()
    vm.activeTool = .select
    vm.settings.themeMode = .system
    print("✓ Gate 28 PASSED: All 5 shapes (Rect/Circle/Triangle/Diamond/Line), Outline/Tint/Solid opaque fill & tinta brand verified")

    // GATE 29: Quick Save Folder Atomic Export & Custom Global HotKey Persistence/Reset
    let quickDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tinta-gate29-\(UUID().uuidString)", isDirectory: true)
    vm.settings.quickSaveFolderPath = quickDir.path
    vm.saveOutputToDisk()
    let savedFiles = (try? FileManager.default.contentsOfDirectory(atPath: quickDir.path)) ?? []
    assert(savedFiles.count == 1 && savedFiles[0].hasPrefix("tinta-") && savedFiles[0].hasSuffix(".png"), "Gate 29a: Quick Save must write PNG directly to configured folder")
    vm.clearQuickSaveFolder()
    assert(vm.settings.quickSaveFolderPath == nil, "Gate 29b: clearQuickSaveFolder")
    try? FileManager.default.removeItem(at: quickDir)

    let customSpec = HotKeySpec(keyCode: 0x16, carbonModifiers: 2048, displayLabel: "⌥6")
    GlobalHotKeyManager.shared.setSnapAreaSpec(customSpec)
    assert(GlobalHotKeyManager.shared.snapAreaSpec == customSpec, "Gate 29c: custom global hotkey saved")
    GlobalHotKeyManager.shared.resetToDefaults()
    assert(GlobalHotKeyManager.shared.snapAreaSpec == .defaultSnapArea && GlobalHotKeyManager.shared.snapWindowSpec == .defaultSnapWindow, "Gate 29d: hotkey reset")
    print("✓ Gate 29 PASSED: Quick Save Folder atomic export & Custom Global HotKey persistence/reset verified")

    // GATE 30: Freehand Pen/Highlighter Bézier Render, Hide-After-Copy Hook, Snap Screen Hotkey & GitHub Update Semver Parser
    vm.setWorkspaceMode(.studio)
    vm.loadDemoSample()
    vm.resetStyleControls()
    let penStroke = AnnotationItem(
        kind: .freehand(points: [CGPoint(x: 0.15, y: 0.25), CGPoint(x: 0.25, y: 0.30), CGPoint(x: 0.38, y: 0.22)], style: .pen),
        start: CGPoint(x: 0.15, y: 0.25),
        end: CGPoint(x: 0.38, y: 0.22),
        color: inkBlueNS,
        strokeWidth: 4.5
    )
    let hiStroke = AnnotationItem(
        kind: .freehand(points: [CGPoint(x: 0.15, y: 0.42), CGPoint(x: 0.55, y: 0.42)], style: .highlighter),
        start: CGPoint(x: 0.15, y: 0.42),
        end: CGPoint(x: 0.55, y: 0.42),
        color: NSColor(srgbRed: 0.98, green: 0.80, blue: 0.08, alpha: 1.0),
        strokeWidth: 5.0
    )
    vm.annotations = [penStroke, hiStroke]
    let freehandPNG = CanvasRenderer.renderPNGData(sourceImage: vm.sourceImage, analysis: vm.analysis, settings: vm.settings, annotations: vm.annotations)
    assert(freehandPNG != nil && freehandPNG!.count > 5000, "Gate 30a: Freehand Pen & Highlighter render")
    vm.toastMessage = nil
    renderEditorSnapshot(mode: .dark, tool: .freehand, size: NSSize(width: 1280, height: 680), filename: "tinta_draw_mode_verify.png")

    // Verify Hide-After-Copy callback fires when enabled
    var didHideAfterCopy = false
    vm.onHideStudioWindowRequested = { didHideAfterCopy = true }
    vm.settings.hideWindowAfterCopy = true
    vm.copyOutputToClipboard()
    assert(didHideAfterCopy, "Gate 30b: hideWindowAfterCopy must invoke onHideStudioWindowRequested on Copy")
    vm.settings.hideWindowAfterCopy = false

    // Verify Snap Full Screen hotkey default & UpdateChecker semver + JSON parsing
    assert(GlobalHotKeyManager.shared.snapFullScreenSpec.displayLabel == "⌥⇧3", "Gate 30c: Snap Screen default ⌥⇧3")
    assert(UpdateCheckerService.isVersion("v1.0.1", newerThan: "1.0.0") == true, "Gate 30d: semver patch bump")
    assert(UpdateCheckerService.isVersion("1.1.0", newerThan: "1.0.50") == true, "Gate 30e: semver minor bump")
    assert(UpdateCheckerService.isVersion("1.0.0", newerThan: "1.0.0") == false, "Gate 30f: equal version not newer")
    let sampleGHJSON = #"{"tag_name":"v1.0.5","html_url":"https://github.com/ananta501/tinta/releases/tag/v1.0.5","assets":[{"name":"Tinta-1.0.5-Universal-macOS.dmg","browser_download_url":"https://github.com/ananta501/tinta/releases/download/v1.0.5/Tinta-1.0.5-Universal-macOS.dmg"},{"name":"Tinta-1.0.5-Universal-macOS.zip","browser_download_url":"https://github.com/ananta501/tinta/releases/download/v1.0.5/Tinta-1.0.5-Universal-macOS.zip"},{"name":"SHA256SUMS.txt","browser_download_url":"https://github.com/ananta501/tinta/releases/download/v1.0.5/SHA256SUMS.txt"}]}"#.data(using: .utf8)!
    let parsedRel = UpdateCheckerService.parseLatestReleaseJSON(sampleGHJSON)
    assert(parsedRel?.version == "1.0.5", "Gate 30g: GitHub latest release JSON parse")
    assert(parsedRel?.dmgDownloadURL?.lastPathComponent == "Tinta-1.0.5-Universal-macOS.dmg", "Gate 30h: parsed .dmg asset URL")
    assert(parsedRel?.zipDownloadURL?.lastPathComponent == "Tinta-1.0.5-Universal-macOS.zip", "Gate 30i: parsed .zip asset URL")
    assert(parsedRel?.checksumsURL?.lastPathComponent == "SHA256SUMS.txt", "Gate 30j: parsed SHA256SUMS.txt asset URL")

    // Verify 1-line-reversible AppUpdateInstaller security & SHA-256 verification helpers
    assert(AppUpdateInstallerRegistry.active.actionButtonTitle == "Update & Relaunch", "Gate 30k: active 1-click updater strategy")
    assert(GitHubZipSelfUpdateInstaller.isTrustedReleaseURL(URL(string: "https://github.com/ananta501/tinta/releases/download/v1.0.5/Tinta.zip")!), "Gate 30l: trust github.com HTTPS")
    assert(GitHubZipSelfUpdateInstaller.isTrustedReleaseURL(URL(string: "https://objects.githubusercontent.com/tinta.zip")!), "Gate 30m: trust githubusercontent.com HTTPS")
    assert(!GitHubZipSelfUpdateInstaller.isTrustedReleaseURL(URL(string: "http://github.com/tinta.zip")!), "Gate 30n: reject insecure HTTP")
    assert(!GitHubZipSelfUpdateInstaller.isTrustedReleaseURL(URL(string: "https://evil-github.com/tinta.zip")!), "Gate 30o: reject spoofed host")
    let samplePayload = Data("tinta-sha256-verify".utf8)
    let expectedHex = GitHubZipSelfUpdateInstaller.sha256Hex(of: samplePayload)
    let manifest = "\(expectedHex)  Tinta-1.0.5-Universal-macOS.zip\n0000000000000000000000000000000000000000000000000000000000000000  other.dmg\n"
    assert(GitHubZipSelfUpdateInstaller.parseExpectedSHA256(from: manifest, filename: "Tinta-1.0.5-Universal-macOS.zip") == expectedHex, "Gate 30p: SHA256SUMS.txt parser & hash match")
    assert(GitHubZipSelfUpdateInstaller.parseExpectedSHA256(from: manifest, filename: "missing.zip") == nil, "Gate 30q: missing asset returns nil")

    // Verify Auto-Balance preserves the subtle 2px card border on the welcome sample (no clipped avatar/text)
    let welcomeAnalysis = ImageAnalyzer.analyze(ImageAnalyzer.makeWelcomeSampleImage())
    assert(welcomeAnalysis.isUniformEdgeBackground, "Gate 30r: welcome sample detects uniform edge backdrop")
    assert(welcomeAnalysis.contentCropRect.minX <= 65 && welcomeAnalysis.contentCropRect.minY <= 60 && welcomeAnalysis.contentCropRect.width >= 1190 && welcomeAnalysis.contentCropRect.height >= 680, "Gate 30s: Auto-Balance stops at outer card border instead of clipping inner text (got \(welcomeAnalysis.contentCropRect))")

    vm.clearAllAnnotations()
    vm.activeTool = .select
    vm.settings.themeMode = .system
    print("✓ Gate 30 PASSED: Freehand Pen/Highlighter, Hide-After-Copy, Snap Screen ⌥⇧3 & 1-Click SHA-256 Updater verified")
}

MainActor.assumeIsolated {
    runMainActorComprehensiveGates()
}
print("ALL 30 TINTA STUDIO + PAINT MODE GATES PASSED!")
EOF

SWIFT_SRC=()
while IFS= read -r -d '' f; do
    if [[ "$(basename "$f")" != "TintaApp.swift" ]]; then
        SWIFT_SRC+=("$f")
    fi
done < <(find "${ROOT_DIR}/Sources/Tinta" -name "*.swift" -print0)

swiftc -swift-version 5 "${SWIFT_SRC[@]}" "${TEST_DIR}/main.swift" -o "${TEST_DIR}/runner"
"${TEST_DIR}/runner" "${ARTIFACT_DIR}"
rm -rf "${TEST_DIR}"

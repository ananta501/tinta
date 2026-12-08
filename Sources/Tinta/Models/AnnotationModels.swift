import AppKit
import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case select = "Select"
    case crop = "Crop"
    case arrow = "Arrow"
    case rectangle = "Shape"
    case freehand = "Draw"
    case spotlight = "Focus"
    case counter = "Step"
    case text = "Text"
    case redact = "Redact"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .crop: return "crop"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .freehand: return "pencil.tip"
        case .spotlight: return "light.max"
        case .counter: return "1.circle.fill"
        case .text: return "textformat"
        case .redact: return "eye.slash.fill"
        }
    }

    var shortcutLabel: String {
        switch self {
        case .select: return "1"
        case .crop: return "2"
        case .arrow: return "3"
        case .rectangle: return "4"
        case .freehand: return "5"
        case .spotlight: return "6"
        case .counter: return "7"
        case .text: return "8"
        case .redact: return "9"
        }
    }
}

enum RedactStyle: String, CaseIterable, Identifiable {
    case pixelate = "Pixelate"
    case blur = "Blur"
    case solid = "Solid"

    var id: String { rawValue }
}

enum TextBackgroundStyle: String, CaseIterable, Identifiable {
    case transparent = "Clear"
    case glass = "Glass"
    case pill = "Pill"

    var id: String { rawValue }
}

enum ShapeKind: String, CaseIterable, Identifiable, Equatable, Sendable {
    case rectangle = "Rectangle"
    case circle = "Circle"
    case triangle = "Triangle"
    case diamond = "Diamond"
    case line = "Line"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .rectangle: return "rectangle"
        case .circle: return "circle"
        case .triangle: return "triangle"
        case .diamond: return "diamond"
        case .line: return "line.diagonal"
        }
    }

    var supportsFill: Bool {
        self != .line
    }
}

enum ShapeFillStyle: String, CaseIterable, Identifiable, Equatable, Sendable {
    case outline = "Outline"
    case tint = "Tint"
    case solid = "Solid"

    var id: String { rawValue }
}

enum DrawBrushStyle: String, CaseIterable, Identifiable, Equatable, Sendable {
    case pen = "Pen"
    case highlighter = "Highlighter"

    var id: String { rawValue }
}

enum AnnotationKind: Equatable {
    case arrow
    case shape(kind: ShapeKind, fillStyle: ShapeFillStyle)
    case freehand(points: [CGPoint], style: DrawBrushStyle)
    case spotlight
    case counter(number: Int)
    case text(content: String, bgStyle: TextBackgroundStyle)
    case redact(style: RedactStyle)
}

/// Annotation coordinates (`start`, `end`) are stored in normalized [0...1] coordinates
/// of `sourceImage` with (0, 0) at TOP-LEFT so they stay locked to screenshot content
/// regardless of Padding, Inset, Auto-Balance, Crop, Scale, Window Header, or Aspect Ratio.
struct AnnotationItem: Identifiable, Equatable {
    let id: UUID
    var kind: AnnotationKind
    var start: CGPoint
    var end: CGPoint
    var colorR: Double
    var colorG: Double
    var colorB: Double
    var strokeWidth: Double
    /// Dedicated font size in logical points (`12...96`) for `.text` annotations so arrow/shape stroke width stays independent.
    var fontSize: Double

    init(
        id: UUID = UUID(),
        kind: AnnotationKind,
        start: CGPoint,
        end: CGPoint,
        color: NSColor = NSColor(srgbRed: 0.169, green: 0.231, blue: 1.00, alpha: 1.0),
        strokeWidth: Double = 4.5,
        fontSize: Double = 26.0
    ) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        let rgb = color.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
        self.colorR = Double(rgb.redComponent)
        self.colorG = Double(rgb.greenComponent)
        self.colorB = Double(rgb.blueComponent)
        self.strokeWidth = strokeWidth
        self.fontSize = fontSize
    }

    var nsColor: NSColor {
        NSColor(srgbRed: colorR, green: colorG, blue: colorB, alpha: 1.0)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: colorR, green: colorG, blue: colorB, opacity: 1.0)
    }

    mutating func setColor(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
        colorR = Double(ns.redComponent)
        colorG = Double(ns.greenComponent)
        colorB = Double(ns.blueComponent)
    }

    var normalizedBoundingBox: CGRect {
        if case .freehand(let pts, _) = kind, !pts.isEmpty {
            var minX = pts[0].x, maxX = pts[0].x
            var minY = pts[0].y, maxY = pts[0].y
            for p in pts {
                if p.x < minX { minX = p.x }
                if p.x > maxX { maxX = p.x }
                if p.y < minY { minY = p.y }
                if p.y > maxY { maxY = p.y }
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
        let minX = min(start.x, end.x)
        let minY = min(start.y, end.y)
        let w = abs(end.x - start.x)
        let h = abs(end.y - start.y)
        return CGRect(x: minX, y: minY, width: w, height: h)
    }
}

struct SavedStylePreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var backgroundModeRaw: String
    var presetId: String
    var customStartRGB: [Double]
    var customEndRGB: [Double]
    var customAngle: Double
    var solidRGB: [Double]
    var manualInsetRGB: [Double]?
    var padding: Double
    var inset: Double
    var cornerRadius: Double
    var shadowIntensity: Double
    var imageScale: Double
    var autoBalance: Bool
    var useAutoInsetColor: Bool
    var aspectRatioRaw: String
    var windowChromeRaw: String
    var exportFormatRaw: String?
    var exportScaleRaw: String?

    static func from(name: String, settings: StyleSettings) -> SavedStylePreset {
        func rgb(_ c: Color) -> [Double] {
            let ns = NSColor(c).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            return [Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent)]
        }
        return SavedStylePreset(
            id: UUID(),
            name: name,
            backgroundModeRaw: settings.backgroundMode.rawValue,
            presetId: settings.selectedPreset.id,
            customStartRGB: rgb(settings.customStartColor),
            customEndRGB: rgb(settings.customEndColor),
            customAngle: settings.customAngle,
            solidRGB: rgb(settings.solidColor),
            manualInsetRGB: rgb(settings.manualInsetColor),
            padding: settings.padding,
            inset: settings.inset,
            cornerRadius: settings.cornerRadius,
            shadowIntensity: settings.shadowIntensity,
            imageScale: settings.imageScale,
            autoBalance: settings.autoBalance,
            useAutoInsetColor: settings.useAutoInsetColor,
            aspectRatioRaw: settings.aspectRatio.rawValue,
            windowChromeRaw: settings.windowChrome.rawValue,
            exportFormatRaw: settings.exportFormat.rawValue,
            exportScaleRaw: settings.exportScale.rawValue
        )
    }

    func apply(to settings: inout StyleSettings) {
        if let mode = BackgroundMode(rawValue: backgroundModeRaw) {
            settings.backgroundMode = mode
        }
        if let found = BackgroundPreset.all.first(where: { $0.id == presetId }) {
            settings.selectedPreset = found
        }
        if customStartRGB.count == 3 {
            settings.customStartColor = Color(.sRGB, red: customStartRGB[0], green: customStartRGB[1], blue: customStartRGB[2])
        }
        if customEndRGB.count == 3 {
            settings.customEndColor = Color(.sRGB, red: customEndRGB[0], green: customEndRGB[1], blue: customEndRGB[2])
        }
        settings.customAngle = customAngle
        if solidRGB.count == 3 {
            settings.solidColor = Color(.sRGB, red: solidRGB[0], green: solidRGB[1], blue: solidRGB[2])
        }
        if let insetRGB = manualInsetRGB, insetRGB.count == 3 {
            settings.manualInsetColor = Color(.sRGB, red: insetRGB[0], green: insetRGB[1], blue: insetRGB[2])
        }
        settings.padding = padding
        settings.inset = inset
        settings.cornerRadius = cornerRadius
        settings.shadowIntensity = shadowIntensity
        settings.imageScale = imageScale
        settings.autoBalance = autoBalance
        settings.useAutoInsetColor = useAutoInsetColor
        if let ratio = AspectRatioOption(rawValue: aspectRatioRaw) {
            settings.aspectRatio = ratio
        }
        if let chrome = WindowChromeStyle(rawValue: windowChromeRaw) {
            settings.windowChrome = chrome
        }
        if let fmtRaw = exportFormatRaw, let fmt = ExportFormat(rawValue: fmtRaw) {
            settings.exportFormat = fmt
        }
        if let sclRaw = exportScaleRaw, let scl = ExportScale(rawValue: sclRaw) {
            settings.exportScale = scl
        }
    }
}

struct HistoryEntry: Identifiable {
    let id: UUID = UUID()
    let image: NSImage
    let thumbnail: NSImage
    let analysis: ImageAnalysisResult?
    let label: String
    let timestamp: Date

    init(
        image: NSImage,
        thumbnail: NSImage? = nil,
        analysis: ImageAnalysisResult? = nil,
        label: String,
        timestamp: Date
    ) {
        self.image = image
        self.thumbnail = thumbnail ?? ImageAnalyzer.makeThumbnail(from: image)
        self.analysis = analysis
        self.label = label
        self.timestamp = timestamp
    }
}

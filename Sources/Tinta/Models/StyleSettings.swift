import AppKit
import SwiftUI

enum BackgroundMode: String, CaseIterable, Identifiable {
    case preset = "Presets"
    case customGradient = "Gradient"
    case solid = "Solid"
    case image = "Wallpaper"
    case transparent = "Clear"

    var id: String { rawValue }

    var tabLabel: String {
        switch self {
        case .preset: return "Presets"
        case .customGradient: return "Grad"
        case .solid: return "Solid"
        case .image: return "Image"
        case .transparent: return "Clear"
        }
    }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case png = "PNG"
    case jpeg = "JPEG"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

enum ExportScale: String, CaseIterable, Identifiable {
    case oneX = "1x"
    case twoX = "2x"

    var id: String { rawValue }

    var factor: CGFloat {
        switch self {
        case .oneX: return 0.5
        case .twoX: return 1.0
        }
    }
}

struct GradientStopSpec: Equatable {
    var r: Double
    var g: Double
    var b: Double

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

struct BackgroundPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let stops: [GradientStopSpec]
    let angleDegrees: Double

    static let all: [BackgroundPreset] = [
        BackgroundPreset(
            id: "cool-breeze",
            name: "Breeze",
            stops: [
                GradientStopSpec(r: 0.22, g: 0.74, b: 0.97),
                GradientStopSpec(r: 0.39, g: 0.40, b: 0.95),
                GradientStopSpec(r: 0.66, g: 0.33, b: 0.97)
            ],
            angleDegrees: 135
        ),
        BackgroundPreset(
            id: "sunset-glow",
            name: "Sunset",
            stops: [
                GradientStopSpec(r: 0.99, g: 0.36, b: 0.49),
                GradientStopSpec(r: 0.98, g: 0.57, b: 0.24),
                GradientStopSpec(r: 0.99, g: 0.80, b: 0.28)
            ],
            angleDegrees: 130
        ),
        BackgroundPreset(
            id: "charm",
            name: "Charm",
            stops: [
                GradientStopSpec(r: 0.96, g: 0.45, b: 0.71),
                GradientStopSpec(r: 0.75, g: 0.35, b: 0.95),
                GradientStopSpec(r: 0.31, g: 0.27, b: 0.90)
            ],
            angleDegrees: 140
        ),
        BackgroundPreset(
            id: "violet",
            name: "Violet",
            stops: [
                GradientStopSpec(r: 0.55, g: 0.47, b: 0.99),
                GradientStopSpec(r: 0.38, g: 0.26, b: 0.88),
                GradientStopSpec(r: 0.19, g: 0.18, b: 0.51)
            ],
            angleDegrees: 145
        ),
        BackgroundPreset(
            id: "rose",
            name: "Rose",
            stops: [
                GradientStopSpec(r: 1.00, g: 0.60, b: 0.68),
                GradientStopSpec(r: 0.96, g: 0.25, b: 0.47),
                GradientStopSpec(r: 0.62, g: 0.09, b: 0.30)
            ],
            angleDegrees: 135
        ),
        BackgroundPreset(
            id: "beach",
            name: "Beach",
            stops: [
                GradientStopSpec(r: 0.08, g: 0.72, b: 0.65),
                GradientStopSpec(r: 0.22, g: 0.82, b: 0.86),
                GradientStopSpec(r: 0.99, g: 0.85, b: 0.62)
            ],
            angleDegrees: 125
        ),
        BackgroundPreset(
            id: "flower",
            name: "Flower",
            stops: [
                GradientStopSpec(r: 0.99, g: 0.71, b: 0.65),
                GradientStopSpec(r: 0.96, g: 0.46, b: 0.72),
                GradientStopSpec(r: 0.69, g: 0.52, b: 0.98)
            ],
            angleDegrees: 135
        ),
        BackgroundPreset(
            id: "emerald",
            name: "Emerald",
            stops: [
                GradientStopSpec(r: 0.20, g: 0.83, b: 0.60),
                GradientStopSpec(r: 0.06, g: 0.58, b: 0.53),
                GradientStopSpec(r: 0.05, g: 0.29, b: 0.38)
            ],
            angleDegrees: 140
        ),
        BackgroundPreset(
            id: "oceanic",
            name: "Ocean",
            stops: [
                GradientStopSpec(r: 0.05, g: 0.65, b: 0.91),
                GradientStopSpec(r: 0.15, g: 0.39, b: 0.92),
                GradientStopSpec(r: 0.12, g: 0.16, b: 0.48)
            ],
            angleDegrees: 135
        ),
        BackgroundPreset(
            id: "solar",
            name: "Solar",
            stops: [
                GradientStopSpec(r: 0.98, g: 0.80, b: 0.08),
                GradientStopSpec(r: 0.98, g: 0.45, b: 0.09),
                GradientStopSpec(r: 0.86, g: 0.15, b: 0.28)
            ],
            angleDegrees: 130
        ),
        BackgroundPreset(
            id: "midnight",
            name: "Midnight",
            stops: [
                GradientStopSpec(r: 0.18, g: 0.21, b: 0.29),
                GradientStopSpec(r: 0.10, g: 0.12, b: 0.18),
                GradientStopSpec(r: 0.05, g: 0.06, b: 0.10)
            ],
            angleDegrees: 145
        ),
        BackgroundPreset(
            id: "clean-silver",
            name: "Silver",
            stops: [
                GradientStopSpec(r: 0.96, g: 0.97, b: 0.99),
                GradientStopSpec(r: 0.88, g: 0.91, b: 0.95),
                GradientStopSpec(r: 0.79, g: 0.84, b: 0.90)
            ],
            angleDegrees: 145
        )
    ]
}

enum AspectRatioOption: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case square = "1:1"
    case fourThree = "4:3"
    case sixteenNine = "16:9"
    case nineSixteen = "9:16"
    case fourFive = "4:5"
    case twoOne = "2:1"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .auto: return "Fit"
        case .square: return "Post"
        case .fourThree: return "Slide"
        case .sixteenNine: return "Wide"
        case .nineSixteen: return "Story"
        case .fourFive: return "Portrait"
        case .twoOne: return "Banner"
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .auto: return nil
        case .square: return 1.0
        case .fourThree: return 4.0 / 3.0
        case .sixteenNine: return 16.0 / 9.0
        case .nineSixteen: return 9.0 / 16.0
        case .fourFive: return 4.0 / 5.0
        case .twoOne: return 2.0
        }
    }
}

enum WindowChromeStyle: String, CaseIterable, Identifiable {
    case none = "None"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }
}

enum AppThemeMode: String, CaseIterable, Identifiable, Codable {
    case system = "Auto"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .system: return "Auto (System)"
        case .light: return "Light Frosted"
        case .dark: return "Dark Frosted"
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }
}

struct StyleSettings {
    var themeMode: AppThemeMode = .system
    var backgroundMode: BackgroundMode = .preset
    var selectedPreset: BackgroundPreset = BackgroundPreset.all[0]

    var customStartColor: Color = Color(red: 0.24, green: 0.55, blue: 0.98)
    var customEndColor: Color = Color(red: 0.62, green: 0.30, blue: 0.96)
    var customAngle: Double = 135

    var solidColor: Color = Color(red: 0.14, green: 0.16, blue: 0.22)

    var wallpaperImage: NSImage? = nil
    var wallpaperBlur: Double = 0
    var wallpaperDim: Double = 0.05

    // Core layout controls — defaults to crisp edge-to-edge Flush (`0px`) framing
    var padding: Double = 0
    var inset: Double = 0
    var cornerRadius: Double = 0
    var shadowIntensity: Double = 0
    var imageScale: Double = 100

    // Auto-styling & non-destructive crop
    var autoBalance: Bool = true
    var useAutoInsetColor: Bool = true
    var manualInsetColor: Color = .white
    /// Optional non-destructive manual crop in normalized [0...1] top-left coordinates of `sourceImage`.
    var manualCropRectNormalized: CGRect? = nil

    var aspectRatio: AspectRatioOption = .auto
    var windowChrome: WindowChromeStyle = .none

    // Export & workflow options
    var exportFormat: ExportFormat = .png
    var exportScale: ExportScale = .twoX
    var autoCopyAfterSnap: Bool = false
    /// When enabled, `⌘C` / Copy hides Tinta immediately so focus returns to your previous app for instant pasting.
    var hideWindowAfterCopy: Bool = false
    /// Optional Quick Save directory path: when set, `⌘S` / `Save PNG` writes immediately without a Save dialog.
    var quickSaveFolderPath: String? = nil

    mutating func resetLayout() {
        padding = 0
        inset = 0
        cornerRadius = 0
        shadowIntensity = 0
        imageScale = 100
        autoBalance = true
        useAutoInsetColor = true
        manualCropRectNormalized = nil
        aspectRatio = .auto
        windowChrome = .none
    }
}

import AppKit
import SwiftUI

// MARK: - Native AppKit NSVisualEffectView Wrapper

struct VisualEffectSurface: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    var isEmphasized: Bool = false

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.isEmphasized = isEmphasized
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.isEmphasized != isEmphasized { nsView.isEmphasized = isEmphasized }
        if nsView.state != .followsWindowActiveState { nsView.state = .followsWindowActiveState }
    }
}

// MARK: - Official tinta Brand Assets Loader (App Bundle Resources + Project Fallback)

enum TintaBrandAssets {
    private static func loadPNG(named name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Assets/\(name).png")
        if let img = NSImage(contentsOf: cwdURL) {
            return img
        }
        return nil
    }

    static let appIcon: NSImage? = loadPNG(named: "tinta-icon")
    static let logoLight: NSImage? = loadPNG(named: "tinta-logo-light")
    static let logoDark: NSImage? = loadPNG(named: "tinta-logo-dark")
}

// MARK: - tinta Brand Logo Mark & Wordmark ("01 · THE DROP")

struct TintaDropShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let ox = rect.midX - s * 0.5
        let oy = rect.midY - s * 0.5
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }
        var p = Path()
        p.move(to: pt(0.28, 0.14))
        p.addQuadCurve(to: pt(0.32, 0.14), control: pt(0.295, 0.12))
        p.addLine(to: pt(0.70, 0.45))
        p.addCurve(to: pt(0.71, 0.78), control1: pt(0.84, 0.56), control2: pt(0.83, 0.71))
        p.addCurve(to: pt(0.38, 0.80), control1: pt(0.60, 0.88), control2: pt(0.45, 0.87))
        p.addCurve(to: pt(0.28, 0.57), control1: pt(0.31, 0.73), control2: pt(0.29, 0.65))
        p.addLine(to: pt(0.27, 0.17))
        p.addQuadCurve(to: pt(0.28, 0.14), control: pt(0.27, 0.15))
        p.closeSubpath()
        return p
    }
}

struct TintaDropLogoMark: View {
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            if let icon = TintaBrandAssets.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .strokeBorder(Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.28), lineWidth: 0.75)
                    )
                    .shadow(color: Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.14), radius: 2, y: 1)
            } else {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(Color.white)
                TintaDropShape()
                    .fill(Color(red: 0.169, green: 0.231, blue: 1.00))
                    .frame(width: size * 0.80, height: size * 0.80)
            }
        }
        .frame(width: size, height: size)
    }
}

struct TintaWordmarkLogo: View {
    let isDark: Bool
    var height: CGFloat = 17

    var body: some View {
        if let logo = isDark ? TintaBrandAssets.logoDark : TintaBrandAssets.logoLight {
            Image(nsImage: logo)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
        } else {
            HStack(spacing: 5) {
                TintaDropLogoMark(size: height)
                Text("tinta")
                    .font(.system(size: height * 0.78, weight: .heavy))
            }
        }
    }
}

// MARK: - Adaptive Frosted & Liquid Glass Palette (tinta — Ink Blue, Navy, Periwinkle, Paper)

struct StudioTheme {
    let isDark: Bool

    /// Signature tinta Ink Blue (`#2B3BFF`) — slightly lifted in Dark Mode for crisp text/icon legibility
    var brandAccent: Color {
        isDark
            ? Color(red: 0.37, green: 0.45, blue: 1.00)
            : Color(red: 0.169, green: 0.231, blue: 1.00)
    }

    /// Exact `#2B3BFF` Ink Blue for solid primary action pills (`Save PNG`, `Paint`, `+ Add SS`, `Done`)
    var brandSolidFill: Color {
        Color(red: 0.169, green: 0.231, blue: 1.00)
    }

    /// Periwinkle (`#8C96FF`) soft accent
    var periwinkleAccent: Color {
        Color(red: 0.549, green: 0.588, blue: 1.00)
    }

    /// Navy (`#0B1240`) deep ink
    var navyInk: Color {
        Color(red: 0.043, green: 0.071, blue: 0.251)
    }

    var systemBlueAccent: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00)
            : Color(red: 0.169, green: 0.231, blue: 1.00)
    }

    /// Lighter frosted left sidebar overlay tinted with Paper (`#F1F2FF`) / deep Navy (`#0B1240`)
    var leftRailTint: Color {
        isDark
            ? Color(red: 0.068, green: 0.082, blue: 0.155).opacity(0.84)
            : Color(red: 0.962, green: 0.966, blue: 1.000).opacity(0.82)
    }

    /// Calm single-row frosted header overlay
    var headerTint: Color {
        isDark
            ? Color(red: 0.075, green: 0.090, blue: 0.168).opacity(0.78)
            : Color(red: 0.968, green: 0.972, blue: 1.000).opacity(0.74)
    }

    /// Settled, flat right styling sheet overlay
    var rightSheetTint: Color {
        isDark
            ? Color(red: 0.068, green: 0.082, blue: 0.155).opacity(0.84)
            : Color(red: 0.958, green: 0.962, blue: 0.998).opacity(0.80)
    }

    /// Serene center canvas stage base color (Paper `#F1F2FF` in Light, deep Navy in Dark)
    var stageBase: Color {
        isDark
            ? Color(red: 0.045, green: 0.058, blue: 0.128)
            : Color(red: 0.945, green: 0.949, blue: 1.000)
    }

    /// Flat settled group card inside sidebars
    var flatCardFill: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.065)
            : Color.white.opacity(0.74)
    }

    var flatCardBorder: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.12)
            : Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.07)
    }

    var subtleTrackFill: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.10)
            : Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.055)
    }

    var activeSegmentFill: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.22)
            : Color.white
    }

    var hairline: Color {
        isDark
            ? Color(red: 0.549, green: 0.588, blue: 1.00).opacity(0.11)
            : Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.08)
    }

    var sectionHeaderText: Color {
        isDark
            ? Color(red: 0.72, green: 0.76, blue: 1.00).opacity(0.55)
            : Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.46)
    }

    var primaryText: Color {
        isDark
            ? Color.white.opacity(0.94)
            : Color(red: 0.043, green: 0.071, blue: 0.251)
    }

    var secondaryText: Color {
        isDark
            ? Color(red: 0.78, green: 0.81, blue: 1.00).opacity(0.64)
            : Color(red: 0.043, green: 0.071, blue: 0.251).opacity(0.56)
    }

    var activeToolPillFill: Color {
        isDark
            ? Color.white.opacity(0.94)
            : Color(red: 0.043, green: 0.071, blue: 0.251)
    }

    var activeToolPillText: Color {
        isDark
            ? Color(red: 0.043, green: 0.071, blue: 0.251)
            : Color.white
    }
}

// MARK: - macOS Tahoe Specular Liquid Glass Modifier

struct LiquidGlassModifier: ViewModifier {
    let isDark: Bool
    var cornerRadius: CGFloat = 999

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                ZStack {
                    VisualEffectSurface(material: .hudWindow, blendingMode: .withinWindow)
                    LinearGradient(
                        colors: isDark
                            ? [
                                Color.white.opacity(0.15),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.11)
                            ]
                            : [
                                Color.white.opacity(0.82),
                                Color.white.opacity(0.52),
                                Color.white.opacity(0.70)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .clipShape(shape)
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: isDark
                            ? [
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.09),
                                Color.white.opacity(0.16)
                            ]
                            : [
                                Color.white.opacity(0.96),
                                Color.white.opacity(0.45),
                                Color.white.opacity(0.75)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.34 : 0.10),
                radius: 14,
                y: 4
            )
    }
}

extension View {
    func liquidGlass(isDark: Bool, cornerRadius: CGFloat = 999) -> some View {
        modifier(LiquidGlassModifier(isDark: isDark, cornerRadius: cornerRadius))
    }
}

// MARK: - Reusable Hover-Aware Apple Music Sidebar Row (Zero @State Macro)

final class HoverFlagBox: ObservableObject {
    @Published var isHovered: Bool = false
}

struct AppleMusicRailRow: View {
    let title: String
    let icon: String
    var iconColor: Color? = nil
    var shortcut: String? = nil
    var isEmphasized: Bool = false
    var isSpinning: Bool = false
    var isDisabled: Bool = false
    let theme: StudioTheme
    let action: () -> Void

    @StateObject private var hoverBox = HoverFlagBox()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isSpinning {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 15, height: 15)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(iconColor ?? theme.primaryText.opacity(0.78))
                        .frame(width: 15)
                }

                Text(title)
                    .font(.system(size: 12, weight: isEmphasized ? .semibold : .medium))
                    .foregroundColor(theme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.secondaryText.opacity(0.78))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isEmphasized
                            ? (theme.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.065))
                            : (hoverBox.isHovered
                                ? (theme.isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.042))
                                : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .pointingHandCursor()
        .onHover { hovering in
            hoverBox.isHovered = hovering
        }
    }
}

// MARK: - tinta Studio Settings Sheet (`⌘,`)

@MainActor
final class HotKeyRecorderState: ObservableObject {
    private static weak var activeRecorder: HotKeyRecorderState?

    @Published var isRecording: Bool = false
    private var monitor: Any?

    func beginRecording(onCapture: @escaping (HotKeySpec) -> Void) {
        if let existing = Self.activeRecorder, existing !== self {
            existing.stopRecording()
        }
        stopRecording()
        Self.activeRecorder = self
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape cancels recording
                self.stopRecording()
                return nil
            }
            if let spec = HotKeySpec.from(event: event) {
                self.stopRecording()
                onCapture(spec)
                return nil
            }
            return nil
        }
    }

    func stopRecording() {
        isRecording = false
        if Self.activeRecorder === self {
            Self.activeRecorder = nil
        }
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    deinit {
        if let m = monitor {
            NSEvent.removeMonitor(m)
        }
    }
}

struct HotKeyRecorderPill: View {
    let label: String
    let theme: StudioTheme
    let onRecorded: (HotKeySpec) -> Void

    @StateObject private var recorder = HotKeyRecorderState()

    var body: some View {
        Button {
            if recorder.isRecording {
                recorder.stopRecording()
            } else {
                recorder.beginRecording(onCapture: onRecorded)
            }
        } label: {
            Text(recorder.isRecording ? "Press keys…" : label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(recorder.isRecording ? .white : theme.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(recorder.isRecording ? theme.brandSolidFill : theme.subtleTrackFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(recorder.isRecording ? theme.periwinkleAccent : theme.flatCardBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help("Click, then press a modifier + key shortcut (Esc to cancel)")
        .onDisappear {
            recorder.stopRecording()
        }
    }
}

struct StudioSettingsSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject private var hotKeyManager = GlobalHotKeyManager.shared
    @ObservedObject private var launchAtLogin = LaunchAtLoginManager.shared
    @ObservedObject private var updateChecker = UpdateCheckerService.shared

    var body: some View {
        let theme = StudioTheme(isDark: viewModel.effectiveIsDark)

        ZStack {
            VisualEffectSurface(material: .sheet, blendingMode: .withinWindow)
            theme.rightSheetTint

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 8) {
                        TintaDropLogoMark(size: 20)
                        Text("tinta Settings")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(theme.primaryText)
                    }
                    Spacer()
                    Button("Done") {
                        viewModel.isShowingSettingsSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brandSolidFill)
                    .controlSize(.small)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 16) {

                // 1. Appearance (Auto System Detect / Light / Dark)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("APPEARANCE")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.sectionHeaderText)
                        Spacer()
                        Text("macOS System: \(viewModel.systemIsDark ? "Dark" : "Light")")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(theme.secondaryText)
                    }

                    HStack(spacing: 8) {
                        ForEach(AppThemeMode.allCases) { mode in
                            let selected = (viewModel.settings.themeMode == mode)
                            Button {
                                viewModel.settings.themeMode = mode
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: mode.icon)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(selected ? theme.brandAccent : theme.secondaryText)
                                    Text(mode.menuTitle)
                                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                        .foregroundColor(theme.primaryText)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? theme.activeSegmentFill : theme.flatCardFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            selected ? theme.brandAccent.opacity(0.75) : theme.flatCardBorder,
                                            lineWidth: selected ? 1.5 : 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .pointingHandCursor()
                        }
                    }
                }

                // 2. Capture, Custom Global Shortcuts & Quick Save Folder
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("CAPTURE, SHORTCUTS & QUICK SAVE")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.sectionHeaderText)
                        Spacer()
                        if hotKeyManager.snapAreaSpec != .defaultSnapArea
                            || hotKeyManager.snapWindowSpec != .defaultSnapWindow
                            || hotKeyManager.snapFullScreenSpec != .defaultSnapFullScreen {
                            Button("Reset Shortcuts") {
                                hotKeyManager.resetToDefaults()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.brandAccent)
                            .pointingHandCursor()
                        }
                    }

                    VStack(spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Global Capture Shortcuts")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text("Capture area or window from any app without Accessibility permissions")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.secondaryText)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { hotKeyManager.isEnabled },
                                set: { hotKeyManager.setEnabled($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }

                        if hotKeyManager.isEnabled {
                            HStack(spacing: 8) {
                                HStack(spacing: 5) {
                                    Text("Area")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(theme.secondaryText)
                                    HotKeyRecorderPill(label: hotKeyManager.snapAreaSpec.displayLabel, theme: theme) { spec in
                                        hotKeyManager.setSnapAreaSpec(spec)
                                    }
                                }
                                Spacer()
                                HStack(spacing: 5) {
                                    Text("Window")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(theme.secondaryText)
                                    HotKeyRecorderPill(label: hotKeyManager.snapWindowSpec.displayLabel, theme: theme) { spec in
                                        hotKeyManager.setSnapWindowSpec(spec)
                                    }
                                }
                                Spacer()
                                HStack(spacing: 5) {
                                    Text("Screen")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(theme.secondaryText)
                                    HotKeyRecorderPill(label: hotKeyManager.snapFullScreenSpec.displayLabel, theme: theme) { spec in
                                        hotKeyManager.setSnapFullScreenSpec(spec)
                                    }
                                }
                            }
                        }

                        Divider().opacity(0.28)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Quick Save Folder (⌘S)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text(abbreviatedFolderPath(viewModel.settings.quickSaveFolderPath))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(theme.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            if viewModel.settings.quickSaveFolderPath != nil {
                                Button("Clear") {
                                    viewModel.clearQuickSaveFolder()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button("Choose…") {
                                viewModel.chooseQuickSaveFolder()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Divider().opacity(0.28)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Hide Window After Copy (⌘C)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text("Returns straight to your previous app after copying so you can paste immediately")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.secondaryText)
                            }
                            Spacer()
                            Toggle("", isOn: $viewModel.settings.hideWindowAfterCopy)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }

                        Divider().opacity(0.28)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Launch Tinta at Login")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text("Keeps global capture shortcuts ready automatically after restarting your Mac")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.secondaryText)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { launchAtLogin.isEnabled },
                                set: { launchAtLogin.setEnabled($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }

                        Divider().opacity(0.28)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-Copy Styled Image After Snap")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text("Places the rendered PNG directly on your clipboard on capture")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.secondaryText)
                            }
                            Spacer()
                            Toggle("", isOn: $viewModel.settings.autoCopyAfterSnap)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
                }

                // 3. Export & Tool Defaults (Uniformly Aligned 212pt Segmented Controls)
                VStack(alignment: .leading, spacing: 8) {
                    Text("EXPORT & ANNOTATION DEFAULTS")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.sectionHeaderText)

                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Text("Default Export Format")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.primaryText)
                            Spacer(minLength: 8)
                            settingsSegmentedRow(
                                items: ExportFormat.allCases.map { ($0, $0.rawValue) },
                                selection: $viewModel.settings.exportFormat,
                                theme: theme
                            )
                            .frame(width: 212)
                        }

                        Divider().opacity(0.25)

                        HStack(spacing: 12) {
                            Text("Default Resolution Scale")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.primaryText)
                            Spacer(minLength: 8)
                            settingsSegmentedRow(
                                items: ExportScale.allCases.map { ($0, $0 == .twoX ? "2x Retina" : "1x") },
                                selection: $viewModel.settings.exportScale,
                                theme: theme
                            )
                            .frame(width: 212)
                        }

                        Divider().opacity(0.25)

                        HStack(spacing: 12) {
                            Text("Default Redact Style")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.primaryText)
                            Spacer(minLength: 8)
                            settingsSegmentedRow(
                                items: RedactStyle.allCases.map { ($0, $0.rawValue) },
                                selection: $viewModel.redactStyle,
                                theme: theme
                            )
                            .frame(width: 212)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
                }

                // 4. Privacy-First Updates (Opt-In GitHub Releases Check)
                VStack(alignment: .leading, spacing: 8) {
                    Text("UPDATES")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.sectionHeaderText)

                    VStack(spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Check GitHub Releases on Launch (Opt-In)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Text(
                                    updateChecker.installStatusMessage
                                        ?? updateChecker.installErrorMessage
                                        ?? updateChecker.lastStatusMessage
                                        ?? "Zero telemetry · off by default unless enabled"
                                )
                                    .font(.system(size: 10.5))
                                    .foregroundColor(updateChecker.installErrorMessage != nil ? Color.orange : theme.secondaryText)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: $updateChecker.autoCheckEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)

                            Button(updateChecker.isChecking ? "Checking…" : "Check Now") {
                                updateChecker.checkForUpdates(userInitiated: true)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(updateChecker.isChecking || updateChecker.isInstalling)
                        }

                        if let update = updateChecker.availableUpdate {
                            Divider()
                            HStack(spacing: 8) {
                                if updateChecker.isInstalling {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(theme.brandAccent)
                                }
                                Text("Tinta v\(update.version) ready · SHA-256 verified")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                Spacer()
                                Button("Release Page") {
                                    updateChecker.openDownloadPage()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(updateChecker.isInstalling)

                                Button(updateChecker.isInstalling ? "Updating…" : updateChecker.installActionTitle) {
                                    updateChecker.installAvailableUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(theme.brandSolidFill)
                                .controlSize(.small)
                                .disabled(updateChecker.isInstalling)
                            }
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
                }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(width: 520)
        .frame(minHeight: 420, idealHeight: 600, maxHeight: 620)
        .preferredColorScheme(viewModel.effectiveColorScheme)
        .onAppear {
            viewModel.refreshSystemAppearance()
            launchAtLogin.refreshStatus()
        }
    }

    private func abbreviatedFolderPath(_ path: String?) -> String {
        guard let path, !path.isEmpty else {
            return "Ask Every Time (Save Dialog · ⇧⌘S always asks)"
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func settingsSegmentedRow<T: Hashable>(
        items: [(T, String)],
        selection: Binding<T>,
        theme: StudioTheme
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { value, label in
                let isSelected = (selection.wrappedValue == value)
                Button {
                    selection.wrappedValue = value
                } label: {
                    Text(label)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? .white : theme.secondaryText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? theme.brandSolidFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.subtleTrackFill)
        )
    }
}

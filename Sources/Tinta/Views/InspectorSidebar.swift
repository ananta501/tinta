import AppKit
import SwiftUI

/// Zone 3 of the 3-Zone Frosted Atelier: Settled, Flat Frosted Styling Sheet
/// dedicated strictly to visual framing, card layout, backgrounds, appearance, and export quality.
struct InspectorSidebar: View {
    @ObservedObject var viewModel: EditorViewModel
    let theme: StudioTheme

    private let presetColumns = [
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7)
    ]

    var body: some View {
        ZStack {
            VisualEffectSurface(material: .sheet, blendingMode: .behindWindow)
            theme.rightSheetTint

            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) {
                        autoStyleSection
                        layoutSlidersSection
                        windowHeaderSection
                        backgroundSection
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)

                appearanceAndExportFooter
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .frame(width: 276)
        }
        .frame(width: 276)
        .layoutPriority(2)
        .clipped()
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1)
        }
    }

    // MARK: - Auto-Styling Flat Card

    private var autoStyleSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("AUTO-STYLING")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.5)
                    .foregroundColor(theme.sectionHeaderText)
                Spacer()
                Button("Reset") {
                    viewModel.resetStyleControls()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.brandAccent)
                .pointingHandCursor()
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Auto-Balance")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(theme.primaryText)
                        Text(balanceSubtitle)
                            .font(.system(size: 10))
                            .foregroundColor(theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Toggle("", isOn: $viewModel.settings.autoBalance)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                Rectangle().fill(theme.hairline).frame(height: 1)

                HStack(spacing: 8) {
                    Text("Auto Edge Fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.primaryText)
                    Spacer(minLength: 4)

                    if viewModel.settings.useAutoInsetColor {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(nsColor: viewModel.analysis.dominantEdgeColor))
                            .frame(width: 17, height: 17)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(theme.flatCardBorder, lineWidth: 1)
                            )
                            .help("Detected dominant edge color")
                    } else {
                        ColorPicker("", selection: $viewModel.settings.manualInsetColor, supportsOpacity: false)
                            .labelsHidden()
                            .fixedSize()
                    }

                    Toggle("", isOn: $viewModel.settings.useAutoInsetColor)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                Rectangle().fill(theme.hairline).frame(height: 1)

                HStack(spacing: 8) {
                    Text("Auto-Copy on Snap")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.primaryText)
                    Spacer(minLength: 4)
                    Toggle("", isOn: $viewModel.settings.autoCopyAfterSnap)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.flatCardFill))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
        }
    }

    private var balanceSubtitle: String {
        if viewModel.hasActiveManualCrop { return "Manual crop active" }
        if !viewModel.analysis.isUniformEdgeBackground { return "Full-bleed image" }
        return viewModel.settings.autoBalance ? "Centers content & margins" : "Raw uncropped margins"
    }

    // MARK: - Canvas & Card Framing + Settled Flat Sliders

    private var layoutSlidersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CANVAS & CARD")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.5)
                .foregroundColor(theme.sectionHeaderText)

            HStack(spacing: 3) {
                quickFramingPill("Flush", pad: 0, inset: 0, rad: 0, shd: 0)
                quickFramingPill("Compact", pad: 32, inset: 14, rad: 12, shd: 40)
                quickFramingPill("Balanced", pad: 64, inset: 24, rad: 16, shd: 55)
                quickFramingPill("Spacious", pad: 110, inset: 34, rad: 20, shd: 68)
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.subtleTrackFill))

            VStack(spacing: 9) {
                NumericSliderRow(title: "Padding", value: $viewModel.settings.padding, defaultValue: 0, range: 0...180, unit: "px", theme: theme)
                NumericSliderRow(title: "Inset", value: $viewModel.settings.inset, defaultValue: 0, range: 0...100, unit: "px", theme: theme)
                NumericSliderRow(title: "Rounded", value: $viewModel.settings.cornerRadius, defaultValue: 0, range: 0...48, unit: "px", theme: theme)
                NumericSliderRow(title: "Shadow", value: $viewModel.settings.shadowIntensity, defaultValue: 0, range: 0...100, unit: "%", theme: theme)
                NumericSliderRow(title: "Scale", value: $viewModel.settings.imageScale, defaultValue: 100, range: 50...140, unit: "%", theme: theme)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.flatCardFill))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
        }
    }

    private func quickFramingPill(_ label: String, pad: Double, inset: Double, rad: Double, shd: Double) -> some View {
        let isCurrent = abs(viewModel.settings.padding - pad) < 1 && abs(viewModel.settings.inset - inset) < 1
        return Button {
            viewModel.applyQuickFraming(padding: pad, inset: inset, radius: rad, shadow: shd)
        } label: {
            Text(label)
                .font(.system(size: 10.5, weight: isCurrent ? .semibold : .medium))
                .foregroundColor(isCurrent ? theme.primaryText : theme.secondaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isCurrent ? theme.activeSegmentFill : Color.clear)
                        .shadow(color: isCurrent ? Color.black.opacity(theme.isDark ? 0.22 : 0.06) : .clear, radius: 2, y: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help("Apply \(label) framing")
    }

    // MARK: - Window Header Inline Card

    private var windowHeaderSection: some View {
        HStack(spacing: 6) {
            Text("Header")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(theme.primaryText)
                .fixedSize()

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                ForEach(WindowChromeStyle.allCases) { mode in
                    let active = (viewModel.settings.windowChrome == mode)
                    Button {
                        viewModel.settings.windowChrome = mode
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(active ? theme.activeSegmentFill : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                }
            }
            .padding(2.5)
            .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(theme.subtleTrackFill))
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.flatCardFill))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
    }

    // MARK: - Backgrounds

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("BACKGROUND")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.5)
                .foregroundColor(theme.sectionHeaderText)

            HStack(spacing: 2) {
                ForEach(BackgroundMode.allCases) { mode in
                    let active = (viewModel.settings.backgroundMode == mode)
                    Button {
                        viewModel.settings.backgroundMode = mode
                    } label: {
                        Text(mode.tabLabel)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(active ? theme.activeSegmentFill : Color.clear)
                                    .shadow(color: active ? Color.black.opacity(theme.isDark ? 0.22 : 0.06) : .clear, radius: 2, y: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.subtleTrackFill))

            switch viewModel.settings.backgroundMode {
            case .preset:
                presetGrid
            case .customGradient:
                customGradientControls
            case .solid:
                solidColorControls
            case .image:
                wallpaperControls
            case .transparent:
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.brandAccent)
                    Text("True RGBA alpha canvas. Exports your rounded card & soft shadow with zero background.")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.secondaryText)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
            }
        }
    }

    private var presetGrid: some View {
        LazyVGrid(columns: presetColumns, spacing: 8) {
            ForEach(BackgroundPreset.all) { preset in
                let isSelected = (viewModel.settings.selectedPreset == preset)
                Button {
                    viewModel.settings.selectedPreset = preset
                } label: {
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: preset.stops.map(\.swiftUIColor),
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(height: 30)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? theme.brandAccent : Color.black.opacity(0.12),
                                        lineWidth: isSelected ? 2 : 0.75
                                    )
                            )

                        Text(preset.name)
                            .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                            .foregroundColor(isSelected ? theme.primaryText : theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
        }
    }

    private var customGradientControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    ColorPicker("", selection: $viewModel.settings.customStartColor, supportsOpacity: false)
                        .labelsHidden()
                        .fixedSize()
                    Text("Start")
                        .font(.system(size: 11))
                        .foregroundColor(theme.secondaryText)
                }

                Spacer()

                Button {
                    let tmp = viewModel.settings.customStartColor
                    viewModel.settings.customStartColor = viewModel.settings.customEndColor
                    viewModel.settings.customEndColor = tmp
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                HStack(spacing: 5) {
                    Text("End")
                        .font(.system(size: 11))
                        .foregroundColor(theme.secondaryText)
                    ColorPicker("", selection: $viewModel.settings.customEndColor, supportsOpacity: false)
                        .labelsHidden()
                        .fixedSize()
                }
            }

            NumericSliderRow(title: "Angle", value: $viewModel.settings.customAngle, defaultValue: 135, range: 0...360, unit: "°", theme: theme)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
    }

    private var solidColorControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Canvas Color")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(theme.primaryText)
                Spacer()
                ColorPicker("", selection: $viewModel.settings.solidColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
            }

            HStack(spacing: 7) {
                let quickColors: [Color] = [
                    Color(red: 0.96, green: 0.97, blue: 0.98),
                    Color(red: 0.89, green: 0.91, blue: 0.95),
                    Color(red: 0.15, green: 0.17, blue: 0.23),
                    Color(red: 0.07, green: 0.08, blue: 0.11),
                    Color(red: 0.22, green: 0.47, blue: 0.96),
                    Color(red: 0.11, green: 0.65, blue: 0.54)
                ]
                ForEach(Array(quickColors.enumerated()), id: \.offset) { _, col in
                    Button {
                        viewModel.settings.solidColor = col
                    } label: {
                        Circle()
                            .fill(col)
                            .frame(width: 21, height: 21)
                            .overlay(Circle().strokeBorder(theme.flatCardBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
    }

    private var wallpaperControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Button {
                    viewModel.applyDesktopWallpaper()
                } label: {
                    Label("Desktop", systemImage: "desktopcomputer")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.chooseCustomWallpaper()
                } label: {
                    Label("Choose…", systemImage: "photo")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            NumericSliderRow(title: "Blur", value: $viewModel.settings.wallpaperBlur, defaultValue: 0, range: 0...40, unit: "px", theme: theme)
            NumericSliderRow(
                title: "Dim",
                value: Binding(
                    get: { viewModel.settings.wallpaperDim * 100.0 },
                    set: { viewModel.settings.wallpaperDim = $0 / 100.0 }
                ),
                defaultValue: 5,
                range: 0...65,
                unit: "%",
                theme: theme
            )
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.flatCardFill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
    }

    // MARK: - Settled Appearance (`Auto / Light / Dark`) & Export Footer

    private var appearanceAndExportFooter: some View {
        VStack(spacing: 8) {
            // Appearance Mode Switcher (`Auto` system detect / `Light` / `Dark`)
            HStack(spacing: 6) {
                Text("Theme")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.secondaryText)

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    ForEach(AppThemeMode.allCases) { mode in
                        let active = (viewModel.settings.themeMode == mode)
                        Button {
                            viewModel.settings.themeMode = mode
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: mode.icon)
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            }
                            .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(active ? theme.activeSegmentFill : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .pointingHandCursor()
                        .help("Appearance: \(mode.menuTitle)")
                    }
                }
                .padding(2.5)
                .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(theme.subtleTrackFill))
                .fixedSize()
            }

            // Export Format & Retina Scale
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(ExportFormat.allCases) { fmt in
                        let active = (viewModel.settings.exportFormat == fmt)
                        Button {
                            viewModel.settings.exportFormat = fmt
                        } label: {
                            Text(fmt.rawValue)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .fill(active ? theme.activeSegmentFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }
                }
                .padding(2.5)
                .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(theme.subtleTrackFill))

                HStack(spacing: 2) {
                    ForEach(ExportScale.allCases) { scl in
                        let active = (viewModel.settings.exportScale == scl)
                        Button {
                            viewModel.settings.exportScale = scl
                        } label: {
                            Text(scl == .twoX ? "2x Retina" : "1x")
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .fill(active ? theme.activeSegmentFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }
                }
                .padding(2.5)
                .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(theme.subtleTrackFill))
            }
        }
    }
}

// MARK: - Click-to-Edit & Double-Click-Label-to-Reset Settled Slider Row

private final class SliderRowEditState: ObservableObject {
    @Published var isEditingNumber: Bool = false
    @Published var draftText: String = ""
}

private struct NumericSliderRow: View {
    let title: String
    @Binding var value: Double
    let defaultValue: Double
    let range: ClosedRange<Double>
    let unit: String
    let theme: StudioTheme

    @StateObject private var editState = SliderRowEditState()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(theme.primaryText.opacity(0.88))
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
                    .help("Double-click to reset \(title) to \(Int(defaultValue.rounded()))\(unit)")

                Spacer()

                if editState.isEditingNumber {
                    TextField("", text: $editState.draftText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 54)
                        .focused($isFieldFocused)
                        .onAppear {
                            DispatchQueue.main.async {
                                isFieldFocused = true
                            }
                        }
                        .onChange(of: isFieldFocused) { focused in
                            if !focused && editState.isEditingNumber {
                                commitEdit()
                            }
                        }
                        .onSubmit {
                            commitEdit()
                        }
                        .onExitCommand {
                            editState.isEditingNumber = false
                        }
                } else {
                    Button {
                        editState.draftText = "\(Int(value.rounded()))"
                        editState.isEditingNumber = true
                    } label: {
                        Text("\(Int(value.rounded()))\(unit)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundColor(theme.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.subtleTrackFill))
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Click to enter an exact value")
                }
            }
            .frame(height: 19)

            Slider(value: $value, in: range)
                .controlSize(.mini)
                .tint(theme.brandAccent)
        }
    }

    private func commitEdit() {
        if let parsed = Double(editState.draftText.trimmingCharacters(in: .whitespaces)) {
            value = min(range.upperBound, max(range.lowerBound, parsed))
        }
        editState.isEditingNumber = false
    }
}

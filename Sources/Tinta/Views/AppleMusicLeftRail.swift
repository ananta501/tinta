import AppKit
import SwiftUI

final class PresetComposerState: ObservableObject {
    @Published var isAddingPreset: Bool = false
}

/// Zone 1 of the 3-Zone Frosted Atelier: Lighter Apple Music-inspired Frosted Left Rail
/// housing Capture, Vision AI, Style Presets, Recent Snaps, and Settings (`⌘,`).
struct AppleMusicLeftRail: View {
    @ObservedObject var viewModel: EditorViewModel
    let theme: StudioTheme

    @ObservedObject private var hotKeyManager = GlobalHotKeyManager.shared
    @StateObject private var composerState = PresetComposerState()
    @FocusState private var isPresetFieldFocused: Bool

    var body: some View {
        ZStack {
            VisualEffectSurface(material: .sidebar, blendingMode: .behindWindow)
            theme.leftRailTint

            VStack(alignment: .leading, spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        brandAndSettingsHeader
                        workspaceModeSwitcher
                        captureSection
                        visionAISection
                        presetsSection
                    }
                    .padding(.horizontal, 11)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)

                recentSnapsFooter
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
            }
            .frame(width: 200)
        }
        .frame(width: 200)
        .layoutPriority(2)
        .clipped()
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1)
        }
    }

    // MARK: - Subtle Brand + Settings Header

    private var brandAndSettingsHeader: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                TintaWordmarkLogo(isDark: theme.isDark, height: 17)
                Text(TintaVersion.current)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.secondaryText)
            }
            .padding(.leading, 3)

            Spacer()

            Button {
                viewModel.isShowingSettingsSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.settings.themeMode.icon)
                        .font(.system(size: 10.5, weight: .semibold))
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(theme.secondaryText)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(theme.subtleTrackFill)
                )
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("Settings & Appearance (\(viewModel.settings.themeMode.menuTitle)) — ⌘,")
        }
    }

    // MARK: - Studio vs. Paint Workspace Mode Switcher

    private var workspaceModeSwitcher: some View {
        HStack(spacing: 3) {
            ForEach(WorkspaceMode.allCases) { mode in
                let active = (viewModel.workspaceMode == mode)
                Button {
                    viewModel.setWorkspaceMode(mode)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 10, weight: .semibold))
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                    }
                    .foregroundColor(active ? (mode == .paint ? .white : theme.primaryText) : theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(
                                active
                                    ? (mode == .paint ? theme.brandSolidFill : theme.activeSegmentFill)
                                    : Color.clear
                            )
                            .shadow(color: active ? Color.black.opacity(theme.isDark ? 0.24 : 0.08) : .clear, radius: 2, y: 1)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help(mode == .paint ? "Paint Mode: Plain white resizable multi-screenshot board (⇧⌘P)" : "Studio Mode: Single screenshot auto-framer (⇧⌘P)")
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(theme.subtleTrackFill))
    }

    // MARK: - Capture Section (Apple Music Flat List)

    private var captureSection: some View {
        let prefix = viewModel.isPaintMode ? "+ " : ""
        return VStack(alignment: .leading, spacing: 2) {
            sectionHeader(viewModel.isPaintMode ? "ADD TO PAINT BOARD" : "CAPTURE")

            AppleMusicRailRow(
                title: "\(prefix)Snap Area",
                icon: viewModel.isPaintMode ? "plus.viewfinder" : "viewfinder",
                iconColor: theme.brandAccent,
                shortcut: hotKeyManager.snapAreaSpec.displayLabel,
                isEmphasized: true,
                theme: theme
            ) {
                viewModel.snapRegion()
            }

            AppleMusicRailRow(
                title: "\(prefix)Snap Window",
                icon: "macwindow.on.rectangle",
                iconColor: theme.brandAccent.opacity(0.85),
                shortcut: hotKeyManager.snapWindowSpec.displayLabel,
                theme: theme
            ) {
                viewModel.snapWindow()
            }

            AppleMusicRailRow(
                title: "\(prefix)Snap Screen",
                icon: "display",
                iconColor: theme.brandAccent.opacity(0.75),
                shortcut: hotKeyManager.snapFullScreenSpec.displayLabel,
                theme: theme
            ) {
                viewModel.snapFullScreen()
            }

            AppleMusicRailRow(
                title: "\(prefix)3s Timer",
                icon: "timer",
                iconColor: theme.systemBlueAccent,
                shortcut: "⇧⌘N",
                theme: theme
            ) {
                viewModel.snapWithTimer(seconds: 3)
            }

            AppleMusicRailRow(
                title: "\(prefix)Paste Clipboard",
                icon: "doc.on.clipboard",
                iconColor: theme.systemBlueAccent,
                shortcut: "⌘V",
                theme: theme
            ) {
                viewModel.pasteFromClipboard()
            }

            AppleMusicRailRow(
                title: "\(prefix)Open Image…",
                icon: "folder",
                iconColor: theme.secondaryText,
                shortcut: "⌘O",
                theme: theme
            ) {
                viewModel.openImageFile()
            }
        }
    }

    // MARK: - Vision AI Section

    private var visionAISection: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionHeader("VISION AI")

            AppleMusicRailRow(
                title: "Auto-Redact",
                icon: "eye.slash.fill",
                iconColor: Color.orange,
                shortcut: "⌘R",
                isSpinning: viewModel.isScanningOCR,
                isDisabled: viewModel.isScanningOCR,
                theme: theme
            ) {
                viewModel.autoRedactSensitiveData()
            }

            AppleMusicRailRow(
                title: "Copy OCR Text",
                icon: "text.viewfinder",
                iconColor: Color.orange.opacity(0.88),
                shortcut: "⇧⌘C",
                isDisabled: viewModel.isScanningOCR,
                theme: theme
            ) {
                viewModel.copyAllOCRText()
            }

            AppleMusicRailRow(
                title: "OCR Inspector",
                icon: "doc.text.magnifyingglass",
                iconColor: theme.secondaryText,
                shortcut: "⇧⌘T",
                isDisabled: viewModel.isScanningOCR,
                theme: theme
            ) {
                viewModel.openOCRInspector()
            }
        }
    }

    // MARK: - Presets Section (Curated Quick Looks + User Saved Presets)

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("PRESETS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.5)
                    .foregroundColor(theme.sectionHeaderText)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        composerState.isAddingPreset.toggle()
                    }
                } label: {
                    Image(systemName: composerState.isAddingPreset ? "minus.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(theme.brandAccent)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Save current canvas & background style as a preset")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 2)

            if composerState.isAddingPreset {
                HStack(spacing: 5) {
                    TextField("Preset name…", text: $viewModel.newPresetName)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(.system(size: 11))
                        .focused($isPresetFieldFocused)
                        .onAppear {
                            DispatchQueue.main.async {
                                isPresetFieldFocused = true
                            }
                        }
                        .onSubmit {
                            viewModel.saveCurrentStyleAsPreset()
                            composerState.isAddingPreset = false
                        }
                        .onExitCommand {
                            composerState.isAddingPreset = false
                        }

                    Button("Save") {
                        viewModel.saveCurrentStyleAsPreset()
                        composerState.isAddingPreset = false
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brandAccent)
                    .controlSize(.small)
                    .fixedSize()
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
            }

            // Built-in Atelier Quick Looks
            quickLookRow(
                title: "Mint Breeze",
                colors: [Color(red: 0.20, green: 0.83, blue: 0.60), Color(red: 0.22, green: 0.74, blue: 0.97)],
                isAlpha: false
            ) {
                viewModel.settings.backgroundMode = .preset
                if let beach = BackgroundPreset.all.first(where: { $0.id == "beach" }) {
                    viewModel.settings.selectedPreset = beach
                }
                viewModel.applyQuickFraming(padding: 56, inset: 20, radius: 16, shadow: 48)
            }

            quickLookRow(
                title: "Lavender Hero",
                colors: [Color(red: 0.66, green: 0.52, blue: 0.96), Color(red: 0.98, green: 0.68, blue: 0.86)],
                isAlpha: false
            ) {
                viewModel.settings.backgroundMode = .preset
                if let flower = BackgroundPreset.all.first(where: { $0.id == "flower" }) {
                    viewModel.settings.selectedPreset = flower
                }
                viewModel.applyQuickFraming(padding: 72, inset: 24, radius: 18, shadow: 58)
            }

            quickLookRow(
                title: "Transparent PNG",
                colors: [],
                isAlpha: true
            ) {
                viewModel.settings.backgroundMode = .transparent
                viewModel.applyQuickFraming(padding: 44, inset: 18, radius: 16, shadow: 45)
            }

            // User Saved Presets
            if !viewModel.savedPresets.isEmpty {
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)

                ForEach(viewModel.savedPresets) { preset in
                    HStack(spacing: 6) {
                        Button {
                            viewModel.applySavedPreset(preset)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(theme.brandAccent)
                                Text(preset.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(theme.primaryText)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(preset.aspectRatioRaw)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(theme.secondaryText)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()

                        Button {
                            viewModel.deleteSavedPreset(preset)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(theme.secondaryText.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Delete preset")
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(theme.flatCardFill)
                    )
                }
            }
        }
    }

    private func quickLookRow(
        title: String,
        colors: [Color],
        isAlpha: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isAlpha {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(theme.subtleTrackFill)
                        .frame(width: 13, height: 13)
                        .overlay(
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(theme.secondaryText)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: colors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 13, height: 13)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
                        )
                }

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.primaryText)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    // MARK: - Recent Snaps Footer Strip

    private var recentSnapsFooter: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("RECENT SNAPS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundColor(theme.sectionHeaderText)
                Spacer()
                Button("Sample") {
                    viewModel.loadDemoSample()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(theme.brandAccent)
                .pointingHandCursor()
                .help("Load built-in Retina sample card")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(viewModel.history.prefix(6)) { item in
                        Button {
                            viewModel.restoreHistoryEntry(item)
                        } label: {
                            Image(nsImage: item.thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 56, height: 38)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(theme.flatCardBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Restore \(item.label)")
                    }
                }
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.5)
            .foregroundColor(theme.sectionHeaderText)
            .padding(.horizontal, 8)
            .padding(.bottom, 2)
    }
}

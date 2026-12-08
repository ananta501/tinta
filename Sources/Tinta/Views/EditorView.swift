import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject private var updateChecker = UpdateCheckerService.shared

    private let quickAnnotationColors: [Color] = [
        Color(red: 0.169, green: 0.231, blue: 1.00), // tinta Ink Blue (#2B3BFF)
        Color(red: 0.98, green: 0.22, blue: 0.32),   // Crimson
        Color(red: 0.98, green: 0.64, blue: 0.11),   // Amber
        Color(red: 0.13, green: 0.79, blue: 0.47),   // Emerald
        Color.white                                  // Crisp White
    ]

    var body: some View {
        let theme = StudioTheme(isDark: viewModel.effectiveIsDark)

        HStack(spacing: 0) {
            // ZONE 1: Lighter Apple Music Frosted Left Rail (Capture, Vision AI, Presets, Snaps)
            AppleMusicLeftRail(viewModel: viewModel, theme: theme)

            // ZONE 2: Single Calm Frosted Header + Serene Canvas with Liquid Glass Capsules
            // Minimum 804pt center guarantees ALL 9 full-label tools, Pin, Paint bar, and bottom HUD render cleanly.
            VStack(spacing: 0) {
                atelierTopHeader(theme: theme)
                canvasViewport(theme: theme)
            }
            .frame(minWidth: 804, maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            // ZONE 3: Settled, Flat Frosted Styling Sheet
            InspectorSidebar(viewModel: viewModel, theme: theme)
        }
        .frame(minWidth: 1280, maxWidth: .infinity, minHeight: 680, maxHeight: .infinity)
        .preferredColorScheme(viewModel.effectiveColorScheme)
        .sheet(isPresented: $viewModel.isShowingOCRSheet) {
            OCRInspectorSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isShowingSettingsSheet) {
            StudioSettingsSheet(viewModel: viewModel)
        }
    }

    // MARK: - Single Unified Frosted Header + Responsive Liquid Glass Islands

    private func atelierTopHeader(theme: StudioTheme) -> some View {
        ZStack {
            VisualEffectSurface(material: .headerView, blendingMode: .behindWindow)
            theme.headerTint

            ViewThatFits(in: .horizontal) {
                // Tier 1 (Default at >= 1220px window): Full icon + label on all 8 tools + Drag Me + Copy + Save PNG
                topHeaderRowContent(theme: theme, compactInactiveTools: false, compactShareLabels: false)

                // Tier 2 (Fallback only on very small displays < 1220px): Active tool label + icons + Copy + Save
                topHeaderRowContent(theme: theme, compactInactiveTools: true, compactShareLabels: true)
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 50)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)
        }
    }

    private func topHeaderRowContent(
        theme: StudioTheme,
        compactInactiveTools: Bool,
        compactShareLabels: Bool
    ) -> some View {
        HStack(spacing: 6) {
            // Liquid Glass 8-Tool & Undo/Redo Island
            HStack(spacing: 1) {
                ForEach(EditorTool.allCases) { tool in
                    let isSelected = (viewModel.activeTool == tool)
                    let showLabel = !compactInactiveTools || isSelected
                    Button {
                        viewModel.activeTool = tool
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: tool.icon)
                                .font(.system(size: 10.5, weight: .semibold))
                            if showLabel {
                                Text(tool.rawValue)
                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            }
                        }
                        .padding(.horizontal, showLabel ? 5.5 : 5)
                        .padding(.vertical, 4)
                        .foregroundColor(isSelected ? theme.activeToolPillText : theme.primaryText.opacity(0.84))
                        .background(
                            Capsule()
                                .fill(isSelected ? theme.activeToolPillFill : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("\(tool.rawValue) Tool (\(tool.shortcutLabel) or ⌘\(tool.shortcutLabel))")
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                Button {
                    viewModel.undoAnnotation()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.primaryText.opacity((viewModel.canUndo || viewModel.isInlineTextEditing) ? 0.85 : 0.30))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canUndo && !viewModel.isInlineTextEditing)
                .pointingHandCursor()
                .help("Undo annotation (⌘Z)")

                Button {
                    viewModel.redoAnnotation()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.primaryText.opacity(viewModel.canRedo ? 0.85 : 0.30))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canRedo)
                .pointingHandCursor()
                .help("Redo annotation (⇧⌘Z)")
            }
            .padding(.horizontal, 4.5)
            .padding(.vertical, 3.5)
            .liquidGlass(isDark: theme.isDark)
            .fixedSize()

            Spacer(minLength: 4)

            // Liquid Glass Pin, Drag, Copy & Save Island
            HStack(spacing: 3) {
                Button {
                    viewModel.pinCurrentImage()
                } label: {
                    Image(systemName: "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.primaryText.opacity(0.84))
                        .frame(width: 24, height: 22)
                        .background(Capsule().fill(theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Pin screenshot as Always-on-Top floating window (⌥⌘P)")

                HStack(spacing: 3.5) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 10, weight: .semibold))
                    if !compactShareLabels {
                        Text("Drag Me")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                }
                .foregroundColor(theme.primaryText.opacity(0.84))
                .padding(.horizontal, compactShareLabels ? 6 : 7.5)
                .padding(.vertical, 4)
                .background(Capsule().fill(theme.subtleTrackFill))
                .fixedSize()
                .pointingHandCursor()
                .onDrag { viewModel.makeDragItemProvider() }
                .help("Drag directly into Slack, Notion, Mail, Finder, or browser")

                Button {
                    viewModel.copyOutputToClipboard()
                } label: {
                    Text("Copy")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.primaryText)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Copy styled PNG to clipboard (⌘C)")

                Button {
                    viewModel.saveOutputToDisk()
                } label: {
                    Text(compactShareLabels ? "Save" : "Save \(viewModel.settings.exportFormat.rawValue)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.22, green: 0.29, blue: 1.00),
                                            Color(red: 0.13, green: 0.19, blue: 0.90)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .shadow(color: theme.brandSolidFill.opacity(0.36), radius: 5, y: 2)
                        )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Save styled \(viewModel.settings.exportFormat.rawValue) to disk (⌘S)")
            }
            .padding(.horizontal, 4.5)
            .padding(.vertical, 3.5)
            .liquidGlass(isDark: theme.isDark)
            .fixedSize()
        }
    }

    // MARK: - Floating Liquid Glass Contextual Tool Sub-Capsule

    private var shouldShowContextualCapsule: Bool {
        if viewModel.isPaintMode { return true }
        if viewModel.activeTool != .select { return true }
        if viewModel.selectedAnnotationID != nil { return true }
        if viewModel.hasActiveManualCrop { return true }
        if !viewModel.annotations.isEmpty { return true }
        return false
    }

    private func quickColorDots(theme: StudioTheme) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(quickAnnotationColors.enumerated()), id: \.offset) { _, swatch in
                Button {
                    viewModel.annotationColor = swatch
                } label: {
                    Circle()
                        .fill(swatch)
                        .frame(width: 12.5, height: 12.5)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.24), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func floatingContextualToolCapsule(theme: StudioTheme) -> some View {
        ViewThatFits(in: .horizontal) {
            contextualCapsuleContent(theme: theme, compact: false)
            contextualCapsuleContent(theme: theme, compact: true)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private func contextualCapsuleContent(theme: StudioTheme, compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 7) {
            if viewModel.activeTool == .crop {
                Button {
                    viewModel.applyCrop()
                } label: {
                    Text(viewModel.croppingPaintItemID != nil ? "Apply Item Crop" : "Apply Crop")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.brandSolidFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()

                Button {
                    viewModel.resetCrop()
                } label: {
                    Text("Reset Crop")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(theme.primaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()

                if !compact {
                    Text(viewModel.croppingPaintItemID != nil
                         ? "Drag corners to trim selected screenshot · Return to apply"
                         : "Drag corners · Return to apply")
                        .font(.system(size: 11))
                        .foregroundColor(theme.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }

            } else if viewModel.activeTool == .text || (viewModel.activeTool == .select && viewModel.isSelectedAnnotationText) {
                ColorPicker("", selection: $viewModel.annotationColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .help("Custom text / pill color")

                if !compact {
                    quickColorDots(theme: theme)
                }

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                HStack(spacing: 3) {
                    Button {
                        viewModel.stepFontSize(by: -2)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Text("\(Int(viewModel.textFontSize.rounded()))pt")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.primaryText)
                        .frame(width: 34)

                    Button {
                        viewModel.stepFontSize(by: 2)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    if !compact {
                        Slider(value: $viewModel.textFontSize, in: 10...96)
                            .controlSize(.mini)
                            .frame(width: 58)
                    }
                }
                .fixedSize()

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                HStack(spacing: 2) {
                    ForEach(TextBackgroundStyle.allCases) { bg in
                        let active = (viewModel.textBgStyle == bg)
                        Button {
                            viewModel.textBgStyle = bg
                        } label: {
                            Text(bg.rawValue)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? theme.activeToolPillText : theme.secondaryText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(active ? theme.activeToolPillFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .pointingHandCursor()
                    }
                }
                .fixedSize()

                if viewModel.isSelectedAnnotationText && !viewModel.isInlineTextEditing {
                    Button {
                        viewModel.beginEditingSelectedTextAnnotation()
                    } label: {
                        Text("Edit")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.primaryText)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(theme.subtleTrackFill))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                }

            } else if viewModel.activeTool == .redact || (viewModel.activeTool == .select && viewModel.isSelectedAnnotationRedact) {
                ColorPicker("", selection: $viewModel.annotationColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .help("Solid Redact bar color")

                if !compact {
                    quickColorDots(theme: theme)
                }

                HStack(spacing: 5) {
                    Text("Block")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.secondaryText)
                        .fixedSize()
                    Slider(value: $viewModel.strokeWidth, in: 1...12)
                        .controlSize(.mini)
                        .frame(width: compact ? 48 : 58)
                }
                .fixedSize()

                HStack(spacing: 2) {
                    ForEach(RedactStyle.allCases) { style in
                        let active = (viewModel.redactStyle == style)
                        Button {
                            viewModel.redactStyle = style
                        } label: {
                            Text(style.rawValue)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? theme.activeToolPillText : theme.secondaryText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(active ? theme.activeToolPillFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .pointingHandCursor()
                    }
                }
                .fixedSize()

            } else if viewModel.activeTool == .rectangle || (viewModel.activeTool == .select && viewModel.isSelectedAnnotationShape) {
                ColorPicker("", selection: $viewModel.annotationColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .help("Shape color")

                if !compact {
                    quickColorDots(theme: theme)
                }

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                // Shape Type Selector (`Rectangle`, `Circle`, `Triangle`, `Diamond`, `Line`)
                HStack(spacing: 2) {
                    ForEach(ShapeKind.allCases) { kind in
                        let active = (viewModel.shapeKind == kind)
                        Button {
                            viewModel.shapeKind = kind
                        } label: {
                            Image(systemName: kind.icon)
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                .foregroundColor(active ? theme.activeToolPillText : theme.secondaryText)
                                .frame(width: 22, height: 20)
                                .background(
                                    Capsule()
                                        .fill(active ? theme.activeToolPillFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help(kind == .line ? "Line (Hold ⇧ for 45° snap)" : "\(kind.rawValue) (Hold ⇧ for 1:1)")
                    }
                }
                .fixedSize()

                if viewModel.shapeKind.supportsFill {
                    Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                    // Fill Style Selector (`Outline`, `Tint`, `Solid`)
                    HStack(spacing: 2) {
                        ForEach(ShapeFillStyle.allCases) { style in
                            let active = (viewModel.shapeFillStyle == style)
                            Button {
                                viewModel.shapeFillStyle = style
                            } label: {
                                Text(style.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                    .foregroundColor(active ? theme.activeToolPillText : theme.secondaryText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule()
                                            .fill(active ? theme.activeToolPillFill : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                            .fixedSize()
                            .pointingHandCursor()
                        }
                    }
                    .fixedSize()
                }

                if !viewModel.shapeKind.supportsFill || viewModel.shapeFillStyle != .solid {
                    Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                    HStack(spacing: 5) {
                        Text("Size")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.secondaryText)
                            .fixedSize()
                        Slider(value: $viewModel.strokeWidth, in: 1...12)
                            .controlSize(.mini)
                            .frame(width: compact ? 44 : 56)
                    }
                    .fixedSize()
                }

            } else if viewModel.activeTool == .freehand || (viewModel.activeTool == .select && viewModel.isSelectedAnnotationFreehand) {
                ColorPicker("", selection: $viewModel.annotationColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .help("Brush color")

                if !compact {
                    quickColorDots(theme: theme)
                }

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                HStack(spacing: 2) {
                    ForEach(DrawBrushStyle.allCases) { style in
                        let active = (viewModel.drawBrushStyle == style)
                        Button {
                            viewModel.drawBrushStyle = style
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: style == .pen ? "pencil.tip" : "highlighter")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(style.rawValue)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            }
                            .foregroundColor(active ? theme.activeToolPillText : theme.secondaryText)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(active ? theme.activeToolPillFill : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .pointingHandCursor()
                    }
                }
                .fixedSize()

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                HStack(spacing: 5) {
                    Text("Size")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.secondaryText)
                        .fixedSize()
                    Slider(value: $viewModel.strokeWidth, in: 1...12)
                        .controlSize(.mini)
                        .frame(width: compact ? 44 : 56)
                }
                .fixedSize()

            } else if viewModel.activeTool == .spotlight {
                Text(compact ? "Drag area to spotlight" : "Drag around any UI area to dim surroundings by 52%")
                    .font(.system(size: 11))
                    .foregroundColor(theme.secondaryText)
                    .lineLimit(1)
                    .fixedSize()

            } else if viewModel.isPaintMode && viewModel.activeTool == .select && viewModel.selectedAnnotationID == nil {
                // Dedicated Paint Mode Workspace Bar (`+ Add SS`, `+ Paste`, `+ Space`, `Fit`, `New`, & Selected Screenshot Layer Controls)
                Button {
                    viewModel.snapRegion()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "plus.viewfinder")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Add SS")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(theme.brandSolidFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Snap a new screenshot & add it onto this Paint board (⌥⇧4)")

                Button {
                    viewModel.pasteFromClipboard()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Paste")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundColor(theme.primaryText)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Paste screenshot from clipboard onto Paint board (⌘V)")

                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                Button {
                    viewModel.expandPaintBoard(addWidthPx: 420, addHeightPx: 0)
                } label: {
                    Text(compact ? "+W" : "+Width")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(theme.primaryText)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Expand white space on right (+420 px) — or drag the right/bottom board handles directly")

                Button {
                    viewModel.expandPaintBoard(addWidthPx: 0, addHeightPx: 320)
                } label: {
                    Text(compact ? "+H" : "+Height")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(theme.primaryText)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Expand white space on bottom (+320 px)")

                if !viewModel.paintItems.isEmpty {
                    Button {
                        viewModel.fitPaintBoardToItems()
                    } label: {
                        Text("Fit")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(theme.primaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(theme.subtleTrackFill))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("Auto-fit white Paint workspace snugly around placed screenshots")
                }

                Button {
                    let styles = PaintItemCardStyle.allCases
                    if let cur = styles.firstIndex(of: viewModel.paintItemStyle) {
                        viewModel.pushUndoSnapshot()
                        viewModel.paintItemStyle = styles[(cur + 1) % styles.count]
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: viewModel.paintItemStyle == .none ? "rectangle" : "rectangle.inset.filled")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(viewModel.paintItemStyle.rawValue)
                            .font(.system(size: 10.5, weight: viewModel.paintItemStyle == .none ? .medium : .semibold))
                    }
                    .foregroundColor(viewModel.paintItemStyle == .none ? theme.secondaryText : theme.primaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(viewModel.paintItemStyle == .none ? Color.clear : theme.subtleTrackFill))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Cycle screenshot card separation on board: Flat · Border · Shadow (great for white-on-white screenshots)")

                Button {
                    viewModel.startNewBlankPaintBoard()
                } label: {
                    Text("Blank")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(theme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .fixedSize()
                .pointingHandCursor()
                .help("Clear & start a fresh plain white Paint board")

                if viewModel.selectedPaintItemID != nil {
                    Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                    Button {
                        viewModel.activeTool = .crop
                    } label: {
                        Image(systemName: "crop")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(theme.primaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Crop only this selected screenshot on the Paint board (2)")

                    if viewModel.selectedPaintItemIsCropped {
                        Button {
                            viewModel.resetCrop()
                        } label: {
                            Image(systemName: "arrow.uturn.left.circle")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.brandAccent)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Restore uncropped bounds on selected screenshot")
                    }

                    if !compact && viewModel.paintItems.count > 1 {
                        Button {
                            viewModel.bringSelectedPaintItemToFront()
                        } label: {
                            Image(systemName: "square.2.layers.3d.top.filled")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.primaryText)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Bring selected screenshot to front")

                        Button {
                            viewModel.sendSelectedPaintItemToBack()
                        } label: {
                            Image(systemName: "square.2.layers.3d.bottom.filled")
                                .font(.system(size: 10.5))
                                .foregroundColor(theme.primaryText)
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Send selected screenshot to back")
                    }

                    Button {
                        viewModel.resetSelectedPaintItemOriginalSize()
                    } label: {
                        Text("1:1")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.primaryText)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("Restore selected screenshot to 100% original resolution")

                    Button {
                        viewModel.duplicateSelectedAnnotation()
                    } label: {
                        Image(systemName: "plus.square.on.square")
                            .font(.system(size: 11))
                            .foregroundColor(theme.primaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Duplicate selected screenshot (⌘D)")

                    Button {
                        viewModel.deleteSelectedAnnotation()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(theme.brandAccent)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Remove selected screenshot from Paint board (⌫)")
                }

            } else if viewModel.activeTool != .select || viewModel.selectedAnnotationID != nil {
                ColorPicker("", selection: $viewModel.annotationColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()

                if !compact {
                    quickColorDots(theme: theme)
                }

                HStack(spacing: 5) {
                    Text((viewModel.activeTool == .counter || viewModel.isSelectedAnnotationCounter) ? "Badge" : "Size")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.secondaryText)
                        .fixedSize()
                    Slider(value: $viewModel.strokeWidth, in: 1...12)
                        .controlSize(.mini)
                        .frame(width: compact ? 48 : 60)
                }
                .fixedSize()

                if viewModel.activeTool == .arrow && !compact {
                    Text("Hold ⇧ for 45° snap")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                } else if viewModel.hasActiveManualCrop {
                    Button {
                        viewModel.resetCrop()
                    } label: {
                        Text("Reset Crop")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(theme.primaryText)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(theme.subtleTrackFill))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                }
            }

            if viewModel.selectedAnnotationID != nil {
                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                Button {
                    viewModel.duplicateSelectedAnnotation()
                } label: {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 11))
                        .foregroundColor(theme.primaryText)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Duplicate selected annotation (⌘D)")

                Button {
                    viewModel.deleteSelectedAnnotation()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(theme.brandAccent)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Delete selected annotation (⌫)")
            } else if viewModel.activeTool == .select && !viewModel.annotations.isEmpty {
                Rectangle().fill(theme.hairline).frame(width: 1, height: 14)

                Button("Clear All") {
                    viewModel.clearAllAnnotations()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(theme.brandAccent)
                .fixedSize()
                .pointingHandCursor()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5.5)
        .liquidGlass(isDark: theme.isDark)
        .fixedSize()
    }

    // MARK: - Serene Frosted Canvas Stage + Floating Liquid Glass HUDs

    private func canvasViewport(theme: StudioTheme) -> some View {
        ZStack {
            // Subtle Ambient tinta Stage (Paper & Periwinkle Glow)
            theme.stageBase
            RadialGradient(
                colors: [
                    Color(red: 0.549, green: 0.588, blue: 1.00).opacity(theme.isDark ? 0.16 : 0.24),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 20,
                endRadius: 480
            )
            RadialGradient(
                colors: [
                    Color(red: 0.169, green: 0.231, blue: 1.00).opacity(theme.isDark ? 0.14 : 0.12),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 480
            )

            GeometryReader { geo in
                // Reserve exact breathing space for top contextual capsule, clipboard banner, bottom HUD & MS-Paint outer grips
                let extraPaintMargin: CGFloat = viewModel.isPaintMode ? 36 : 0
                let topSafeReserve: CGFloat = (shouldShowContextualCapsule ? 56 : 16)
                    + (viewModel.hasPendingClipboardImage ? 38 : 0)
                let bottomSafeReserve: CGFloat = 58
                let safeStageSize = CGSize(
                    width: max(200, geo.size.width - 28 - extraPaintMargin),
                    height: max(200, geo.size.height - topSafeReserve - bottomSafeReserve - extraPaintMargin * 0.6)
                )
                let stageVerticalCenterShift: CGFloat = (topSafeReserve - bottomSafeReserve) * 0.5
                let mapper = CanvasRenderer.coordinateMapper(
                    analysis: viewModel.analysis,
                    settings: viewModel.settings,
                    availableViewport: safeStageSize,
                    zoomLevel: viewModel.zoomLevel,
                    ignoreCropForEditing: viewModel.isCropModeActive
                )
                let hitCollar: CGFloat = 16
                let canvasOriginX = (geo.size.width - mapper.fittedCanvasFrame.width) * 0.5 + viewModel.panOffset.width
                let canvasOriginY = (geo.size.height - mapper.fittedCanvasFrame.height) * 0.5 + viewModel.panOffset.height + stageVerticalCenterShift

                ZStack {
                    if let preview = viewModel.previewImage {
                        ZStack(alignment: .topLeading) {
                            if !viewModel.isPeekingOriginal && viewModel.settings.backgroundMode == .transparent {
                                TransparencyCheckerboardView(isDark: theme.isDark)
                                    .frame(
                                        width: mapper.fittedCanvasFrame.width,
                                        height: mapper.fittedCanvasFrame.height
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(theme.hairline, lineWidth: 1)
                                    )
                                    .allowsHitTesting(false)
                            }

                            Image(nsImage: preview)
                                .resizable()
                                .interpolation(.high)
                                .frame(
                                    width: mapper.fittedCanvasFrame.width,
                                    height: mapper.fittedCanvasFrame.height
                                )
                                .shadow(
                                    color: (!viewModel.isPeekingOriginal && viewModel.settings.backgroundMode == .transparent)
                                        ? .clear
                                        : .black.opacity(theme.isDark ? 0.42 : 0.16),
                                    radius: viewModel.isPaintMode ? 12 : 22,
                                    y: viewModel.isPaintMode ? 4 : 10
                                )
                                .overlay(alignment: .topLeading) {
                                    if !viewModel.isPeekingOriginal {
                                        ZStack(alignment: .topLeading) {
                                            if viewModel.isPaintMode && !viewModel.isCropModeActive {
                                                paintModeCanvasOverlay(mapper: mapper, theme: theme, bleed: 12)
                                                    .frame(
                                                        width: mapper.fittedCanvasFrame.width + 24,
                                                        height: mapper.fittedCanvasFrame.height + 24
                                                    )
                                                    .offset(x: -12, y: -12)
                                            }

                                            if viewModel.isCropModeActive {
                                                cropCanvasOverlay(mapper: mapper, theme: theme, bleed: 12)
                                                    .frame(
                                                        width: mapper.fittedCanvasFrame.width + 24,
                                                        height: mapper.fittedCanvasFrame.height + 24
                                                    )
                                                    .offset(x: -12, y: -12)
                                            } else {
                                                selectionCanvasOverlay(mapper: mapper, theme: theme, bleed: 12)
                                                    .frame(
                                                        width: mapper.fittedCanvasFrame.width + 24,
                                                        height: mapper.fittedCanvasFrame.height + 24
                                                    )
                                                    .offset(x: -12, y: -12)
                                            }
                                        }
                                        .allowsHitTesting(false)
                                    }
                                }
                        }
                        .frame(
                            width: mapper.fittedCanvasFrame.width,
                            height: mapper.fittedCanvasFrame.height,
                            alignment: .topLeading
                        )
                        .padding(hitCollar)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let rawPt):
                                let localPt = CGPoint(x: rawPt.x - hitCollar, y: rawPt.y - hitCollar)
                                let kind = viewModel.resolveHoverCursor(at: localPt, mapper: mapper)
                                CursorManager.apply(kind)
                            case .ended:
                                CursorManager.reset()
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("tintaCanvasStage"))
                                .onChanged { value in
                                    let sPt = CGPoint(x: value.startLocation.x - canvasOriginX, y: value.startLocation.y - canvasOriginY)
                                    let cPt = CGPoint(x: value.location.x - canvasOriginX, y: value.location.y - canvasOriginY)
                                    viewModel.handleCanvasDragChanged(
                                        startLocal: sPt,
                                        currentLocal: cPt,
                                        mapper: mapper
                                    )
                                }
                                .onEnded { value in
                                    let sPt = CGPoint(x: value.startLocation.x - canvasOriginX, y: value.startLocation.y - canvasOriginY)
                                    let ePt = CGPoint(x: value.location.x - canvasOriginX, y: value.location.y - canvasOriginY)
                                    viewModel.handleCanvasDragEnded(
                                        startLocal: sPt,
                                        endLocal: ePt,
                                        mapper: mapper
                                    )
                                }
                        )
                        .offset(
                            x: viewModel.panOffset.width,
                            y: viewModel.panOffset.height + stageVerticalCenterShift
                        )

                        if !viewModel.isPeekingOriginal && viewModel.isInlineTextEditing {
                            inlineTextEditorOverlay(
                                mapper: mapper,
                                theme: theme,
                                stageSize: geo.size,
                                canvasOrigin: CGPoint(x: canvasOriginX, y: canvasOriginY)
                            )
                        }
                    }

                    if viewModel.isDropTargeted {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 2.5, dash: [9, 6]))
                            .foregroundColor(theme.brandAccent)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.brandAccent.opacity(0.10)))
                            .padding(22)
                            .overlay(
                                Label("Drop Screenshot to Style", systemImage: "photo.badge.plus")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(theme.primaryText)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 11)
                                    .liquidGlass(isDark: theme.isDark)
                            )
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .coordinateSpace(name: "tintaCanvasStage")
                .clipped()
            }

            // Unified Non-Overlapping Top Floating Stack (Contextual Capsule -> Clipboard Banner -> Toast)
            VStack(spacing: 8) {
                if shouldShowContextualCapsule {
                    floatingContextualToolCapsule(theme: theme)
                        .transition(.opacity)
                }

                if viewModel.hasPendingClipboardImage {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.on.clipboard.fill")
                            .font(.system(size: 11))
                            .foregroundColor(theme.brandAccent)
                        Text("New image on clipboard")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.primaryText)

                        Button {
                            viewModel.acceptPendingClipboardImage()
                        } label: {
                            Text("Paste")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(Capsule().fill(theme.brandSolidFill))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()

                        Button {
                            viewModel.dismissPendingClipboardBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .liquidGlass(isDark: theme.isDark)
                    .transition(.opacity)
                }

                if let update = updateChecker.availableUpdate {
                    HStack(spacing: 8) {
                        if updateChecker.isInstalling {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundColor(theme.brandAccent)
                        }

                        Text(
                            updateChecker.installStatusMessage
                                ?? updateChecker.installErrorMessage
                                ?? "Tinta v\(update.version) is available"
                        )
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(updateChecker.installErrorMessage != nil ? Color.orange : theme.primaryText)
                            .lineLimit(1)

                        if !updateChecker.isInstalling {
                            Button {
                                updateChecker.installAvailableUpdate()
                            } label: {
                                Text(updateChecker.installActionTitle)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(theme.brandSolidFill))
                            }
                            .buttonStyle(.plain)
                            .pointingHandCursor()

                            if updateChecker.installErrorMessage != nil {
                                Button {
                                    updateChecker.openDownloadPage()
                                } label: {
                                    Text("Manual .dmg")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(theme.primaryText)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(Capsule().fill(theme.subtleTrackFill))
                                }
                                .buttonStyle(.plain)
                                .pointingHandCursor()
                            }

                            Button {
                                updateChecker.dismissBanner()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .liquidGlass(isDark: theme.isDark)
                    .transition(.opacity)
                }

                if let toast = viewModel.toastMessage {
                    Text(toast)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(theme.primaryText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .liquidGlass(isDark: theme.isDark)
                        .allowsHitTesting(false)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()
            }
            .padding(.top, 10)
            .padding(.horizontal, 10)

            // Floating Bottom Liquid Glass Ratio, Dimensions, Peek & Zoom Capsule
            VStack {
                Spacer()
                bottomLiquidGlassHUD(theme: theme)
                    .padding(.bottom, 12)
            }
        }
        .onDrop(of: [.fileURL, .png, .jpeg, .tiff, .webP, .heic, .gif, .image], isTargeted: $viewModel.isDropTargeted) { providers in
            viewModel.handleDrop(providers: providers)
        }
    }

    // MARK: - Bottom Floating Liquid Glass HUD (Adaptive for Narrow & Wide Windows)

    private func bottomLiquidGlassHUD(theme: StudioTheme) -> some View {
        ViewThatFits(in: .horizontal) {
            bottomHUDContent(theme: theme, useCompactRatioMenu: false)
            bottomHUDContent(theme: theme, useCompactRatioMenu: true)
        }
        .padding(.horizontal, 10)
    }

    private func bottomHUDContent(theme: StudioTheme, useCompactRatioMenu: Bool) -> some View {
        HStack(spacing: 3) {
            if useCompactRatioMenu {
                Menu {
                    ForEach(AspectRatioOption.allCases) { option in
                        Button("\(option.rawValue) — \(option.subtitle)") {
                            viewModel.settings.aspectRatio = option
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 10, weight: .semibold))
                        Text(viewModel.settings.aspectRatio.rawValue)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(theme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            } else {
                ForEach(AspectRatioOption.allCases) { option in
                    let active = (viewModel.settings.aspectRatio == option)
                    Button {
                        viewModel.settings.aspectRatio = option
                    } label: {
                        Text(option.rawValue)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? theme.activeToolPillText : theme.primaryText.opacity(0.76))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(active ? theme.activeToolPillFill : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("\(option.rawValue) (\(option.subtitle))")
                }
            }

            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1, height: 14)
                .padding(.horizontal, 4)

            HStack(spacing: 4) {
                Text(viewModel.outputDimensionsText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.secondaryText)
                if !viewModel.isPeekingOriginal && viewModel.settings.backgroundMode == .transparent {
                    Text("· Alpha")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(theme.brandAccent)
                }
            }
            .fixedSize()

            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1, height: 14)
                .padding(.horizontal, 4)

            Button {
                viewModel.isPeekingOriginal.toggle()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: viewModel.isPeekingOriginal ? "eye.fill" : "eye")
                        .font(.system(size: 10.5))
                    Text("Orig")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundColor(viewModel.isPeekingOriginal ? .white : theme.primaryText.opacity(0.8))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(viewModel.isPeekingOriginal ? Color.orange : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .fixedSize()
            .pointingHandCursor()
            .help("Toggle or hold Space to compare raw original vs. styled output")

            HStack(spacing: 2) {
                Button {
                    viewModel.zoomOut()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(theme.primaryText.opacity(0.75))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Zoom Out (⌘- or ⌥+Scroll)")

                Button {
                    viewModel.resetZoom()
                } label: {
                    Text("\(Int((viewModel.zoomLevel * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.primaryText)
                        .frame(width: 40)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Reset Zoom to Fit (⌘0)")

                Button {
                    viewModel.zoomIn()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(theme.primaryText.opacity(0.75))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Zoom In (⌘= or Pinch on Trackpad)")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(Capsule().fill(theme.subtleTrackFill))
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .liquidGlass(isDark: theme.isDark)
        .fixedSize()
    }

    // MARK: - Rich Floating Liquid Glass Inline Canvas Text Bar

    @ViewBuilder
    private func inlineTextEditorOverlay(
        mapper: PreviewCoordinateMapper,
        theme: StudioTheme,
        stageSize: CGSize,
        canvasOrigin: CGPoint
    ) -> some View {
        let localAnchor = mapper.localCanvasPoint(fromSourceNormalized: viewModel.inlineTextAnchorUV)
        let stageAnchorX = canvasOrigin.x + localAnchor.x
        let stageAnchorY = canvasOrigin.y + localAnchor.y
        let barWidth: CGFloat = 382
        let barHeight: CGFloat = 38
        let placeAbove = (stageAnchorY + 58 > stageSize.height - 44)
        let targetY = placeAbove ? (stageAnchorY - barHeight - 28) : (stageAnchorY + 26)

        let clampedX = min(
            max(8, stageAnchorX - barWidth / 2.0),
            max(8, stageSize.width - barWidth - 8)
        )
        let clampedY = min(
            max(56, targetY),
            max(56, stageSize.height - barHeight - 44)
        )

        HStack(spacing: 6) {
            AutoFocusNSTextField(
                text: $viewModel.inlineTextValue,
                placeholder: "Type text (⇧⏎ newline)…",
                onCommit: { viewModel.commitInlineTextEdit() },
                onCancel: { viewModel.cancelInlineTextEdit() }
            )
            .frame(width: 158, height: 22)

            Rectangle().fill(theme.hairline).frame(width: 1, height: 16)

            HStack(spacing: 3) {
                Button {
                    viewModel.stepFontSize(by: -3)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 13))
                        .foregroundColor(theme.primaryText)
                }
                .buttonStyle(.plain)
                .help("Smaller text")

                Text("\(Int(viewModel.textFontSize.rounded()))pt")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.primaryText)
                    .frame(width: 31)

                Button {
                    viewModel.stepFontSize(by: 3)
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 13))
                        .foregroundColor(theme.primaryText)
                }
                .buttonStyle(.plain)
                .help("Larger text")
            }

            Rectangle().fill(theme.hairline).frame(width: 1, height: 16)

            Button {
                let all = TextBackgroundStyle.allCases
                if let idx = all.firstIndex(of: viewModel.textBgStyle) {
                    viewModel.textBgStyle = all[(idx + 1) % all.count]
                }
            } label: {
                Text(viewModel.textBgStyle.rawValue)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(theme.primaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(theme.subtleTrackFill))
            }
            .buttonStyle(.plain)
            .help("Cycle text background: Clear · Glass · Pill")

            Button {
                viewModel.commitInlineTextEdit()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(theme.brandAccent)
            }
            .buttonStyle(.plain)
            .help("Commit text (Return)")

            Button {
                viewModel.cancelInlineTextEdit()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .fixedSize()
        .liquidGlass(isDark: theme.isDark, cornerRadius: 12)
        .position(x: clampedX + barWidth * 0.5, y: clampedY + barHeight * 0.5)
    }

    // MARK: - Paint Mode Overlay: MS-Paint Board Resize Grips, Selected Screenshot Frame & Snap Guides

    private func paintModeCanvasOverlay(mapper: PreviewCoordinateMapper, theme: StudioTheme, bleed: CGFloat = 0) -> some View {
        Canvas { rawContext, _ in
            var context = rawContext
            context.translateBy(x: bleed, y: bleed)
            let selectionBlue = Color(red: 0.04, green: 0.52, blue: 1.00)
            let boardTL = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: 0))
            let boardBR = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 1, y: 1))
            let boardRect = CGRect(
                x: min(boardTL.x, boardBR.x),
                y: min(boardTL.y, boardBR.y),
                width: max(8, abs(boardBR.x - boardTL.x)),
                height: max(8, abs(boardBR.y - boardTL.y))
            )

            // 1. Crisp MS-Paint workspace border
            context.stroke(
                Path(boardRect),
                with: .color(theme.isDark ? .white.opacity(0.28) : .black.opacity(0.16)),
                lineWidth: 1.0
            )

            // 2. Smart Alignment Snap Guides while dragging screenshots
            if let gx = viewModel.activeAlignmentGuide.verticalXNormalized {
                let pt = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: gx, y: 0))
                var vLine = Path()
                vLine.move(to: CGPoint(x: pt.x, y: boardRect.minY))
                vLine.addLine(to: CGPoint(x: pt.x, y: boardRect.maxY))
                context.stroke(vLine, with: .color(selectionBlue.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
            if let gy = viewModel.activeAlignmentGuide.horizontalYNormalized {
                let pt = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: 0, y: gy))
                var hLine = Path()
                hLine.move(to: CGPoint(x: boardRect.minX, y: pt.y))
                hLine.addLine(to: CGPoint(x: boardRect.maxX, y: pt.y))
                context.stroke(hLine, with: .color(selectionBlue.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }

            // 3. Selected Screenshot Outline & 4 Corner Resize Handles (when Select tool is active and no annotation is selected)
            if viewModel.activeTool == .select,
               viewModel.selectedAnnotationID == nil,
               let selPaintID = viewModel.selectedPaintItemID,
               let pItem = viewModel.paintItems.first(where: { $0.id == selPaintID }) {
                let norm = pItem.normalizedRect(in: viewModel.paintBoardSize)
                let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: norm.minX, y: norm.minY))
                let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: norm.maxX, y: norm.maxY))
                let itemRect = CGRect(
                    x: min(tl.x, br.x),
                    y: min(tl.y, br.y),
                    width: max(8, abs(br.x - tl.x)),
                    height: max(8, abs(br.y - tl.y))
                )
                context.stroke(Path(itemRect), with: .color(.white.opacity(0.90)), lineWidth: 2.4)
                context.stroke(Path(itemRect), with: .color(selectionBlue), style: StrokeStyle(lineWidth: 1.4, dash: [5, 3]))

                let itemCorners = [
                    CGPoint(x: itemRect.minX, y: itemRect.minY),
                    CGPoint(x: itemRect.maxX, y: itemRect.minY),
                    CGPoint(x: itemRect.minX, y: itemRect.maxY),
                    CGPoint(x: itemRect.maxX, y: itemRect.maxY)
                ]
                for c in itemCorners {
                    let h = CGRect(x: c.x - 4.2, y: c.y - 4.2, width: 8.4, height: 8.4)
                    context.fill(Path(ellipseIn: h), with: .color(.white))
                    context.stroke(Path(ellipseIn: h), with: .color(selectionBlue), lineWidth: 2.0)
                }
            }

            // 4. MS-Paint Outer Board Resize Grips (Left `↔`, Top `↕`, Right `↔`, Bottom `↕`, Bottom-Right `↖↘`)
            if viewModel.activeTool == .select {
                let leftGrip = CGRect(x: boardRect.minX - 3.5, y: boardRect.midY - 11, width: 7, height: 22)
                let topGrip = CGRect(x: boardRect.midX - 11, y: boardRect.minY - 3.5, width: 22, height: 7)
                let rightGrip = CGRect(x: boardRect.maxX - 3.5, y: boardRect.midY - 12, width: 7, height: 24)
                let bottomGrip = CGRect(x: boardRect.midX - 12, y: boardRect.maxY - 3.5, width: 24, height: 7)
                let cornerGrip = CGRect(x: boardRect.maxX - 5, y: boardRect.maxY - 5, width: 10, height: 10)

                for grip in [leftGrip, topGrip] {
                    let p = Path(roundedRect: grip, cornerRadius: 3.5)
                    context.fill(p, with: .color(.white.opacity(0.94)))
                    context.stroke(p, with: .color(theme.brandAccent.opacity(0.75)), lineWidth: 1.4)
                }
                for grip in [rightGrip, bottomGrip] {
                    let p = Path(roundedRect: grip, cornerRadius: 3.5)
                    context.fill(p, with: .color(.white))
                    context.stroke(p, with: .color(theme.brandAccent), lineWidth: 1.6)
                }
                let cp = Path(roundedRect: cornerGrip, cornerRadius: 2.5)
                context.fill(cp, with: .color(.white))
                context.stroke(cp, with: .color(theme.brandAccent), lineWidth: 1.8)
            }
        }
    }

    // MARK: - Interactive Crop Overlay

    private func cropCanvasOverlay(mapper: PreviewCoordinateMapper, theme: StudioTheme, bleed: CGFloat = 0) -> some View {
        Canvas { rawContext, _ in
            var context = rawContext
            context.translateBy(x: bleed, y: bleed)
            let canvasSize = mapper.fittedCanvasFrame.size
            let box = viewModel.cropDraftNormalized
            let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
            let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
            let cropRect = CGRect(
                x: min(tl.x, br.x),
                y: min(tl.y, br.y),
                width: max(12, abs(br.x - tl.x)),
                height: max(12, abs(br.y - tl.y))
            )

            var dimPath = Path()
            dimPath.addRect(CGRect(origin: .zero, size: canvasSize))
            dimPath.addRect(cropRect)
            context.fill(dimPath, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))

            context.stroke(Path(cropRect), with: .color(.white), lineWidth: 2)

            var thirds = Path()
            for i in 1...2 {
                let x = cropRect.minX + cropRect.width * CGFloat(i) / 3.0
                thirds.move(to: CGPoint(x: x, y: cropRect.minY))
                thirds.addLine(to: CGPoint(x: x, y: cropRect.maxY))
                let y = cropRect.minY + cropRect.height * CGFloat(i) / 3.0
                thirds.move(to: CGPoint(x: cropRect.minX, y: y))
                thirds.addLine(to: CGPoint(x: cropRect.maxX, y: y))
            }
            context.stroke(thirds, with: .color(.white.opacity(0.35)), lineWidth: 1)

            let corners = [
                CGPoint(x: cropRect.minX, y: cropRect.minY),
                CGPoint(x: cropRect.maxX, y: cropRect.minY),
                CGPoint(x: cropRect.minX, y: cropRect.maxY),
                CGPoint(x: cropRect.maxX, y: cropRect.maxY)
            ]
            for pt in corners {
                let h = CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)
                context.fill(Path(ellipseIn: h), with: .color(.white))
                context.stroke(Path(ellipseIn: h), with: .color(theme.brandAccent), lineWidth: 2.2)
            }
        }
    }

    // MARK: - High-Contrast Selection & Corner-Resize Handles Overlay

    private func selectionCanvasOverlay(mapper: PreviewCoordinateMapper, theme: StudioTheme, bleed: CGFloat = 0) -> some View {
        Canvas { rawContext, _ in
            var context = rawContext
            context.translateBy(x: bleed, y: bleed)
            guard let selID = viewModel.selectedAnnotationID,
                  let item = viewModel.annotations.first(where: { $0.id == selID }),
                  !viewModel.isInlineTextEditing else {
                return
            }

            let selectionBlue = Color(red: 0.04, green: 0.52, blue: 1.00)
            let underStyle = StrokeStyle(lineWidth: 2.6)
            let dashStyle = StrokeStyle(lineWidth: 1.5, dash: [5, 3])

            func strokeSelectionPath(_ path: Path) {
                context.stroke(path, with: .color(.white.opacity(0.88)), style: underStyle)
                context.stroke(path, with: .color(selectionBlue), style: dashStyle)
            }

            func drawHandle(at pt: CGPoint) {
                let outer = CGRect(x: pt.x - 5.2, y: pt.y - 5.2, width: 10.4, height: 10.4)
                let handle = CGRect(x: pt.x - 4.3, y: pt.y - 4.3, width: 8.6, height: 8.6)
                context.fill(Path(ellipseIn: outer), with: .color(.black.opacity(0.18)))
                context.fill(Path(ellipseIn: handle), with: .color(.white))
                context.stroke(Path(ellipseIn: handle), with: .color(selectionBlue), lineWidth: 2.0)
            }

            switch item.kind {
            case .shape(let sKind, _) where sKind == .line:
                let p1 = mapper.localCanvasPoint(fromSourceNormalized: item.start)
                let p2 = mapper.localCanvasPoint(fromSourceNormalized: item.end)
                var spine = Path()
                spine.move(to: p1)
                spine.addLine(to: p2)
                context.stroke(spine, with: .color(selectionBlue.opacity(0.65)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                drawHandle(at: p1)
                drawHandle(at: p2)

            case .shape, .redact, .spotlight:
                let box = item.normalizedBoundingBox
                let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
                let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
                let strokePad: CGFloat
                if case .shape(_, let fillStyle) = item.kind, fillStyle != .solid {
                    let screenScale = mapper.fittedCanvasFrame.width / max(1.0, mapper.canvasSize.width)
                    strokePad = max(3.5, CGFloat(item.strokeWidth) * screenScale + 3.0)
                } else {
                    strokePad = 3.0
                }
                let rect = CGRect(
                    x: min(tl.x, br.x) - strokePad,
                    y: min(tl.y, br.y) - strokePad,
                    width: max(10, abs(br.x - tl.x) + strokePad * 2.0),
                    height: max(10, abs(br.y - tl.y) + strokePad * 2.0)
                )
                strokeSelectionPath(Path(roundedRect: rect, cornerRadius: 6))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.maxY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.maxY))

            case .freehand:
                let box = item.normalizedBoundingBox
                let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.minX, y: box.minY))
                let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: box.maxX, y: box.maxY))
                let pad: CGFloat = 6.0
                let rect = CGRect(
                    x: min(tl.x, br.x) - pad,
                    y: min(tl.y, br.y) - pad,
                    width: max(14, abs(br.x - tl.x) + pad * 2.0),
                    height: max(14, abs(br.y - tl.y) + pad * 2.0)
                )
                strokeSelectionPath(Path(roundedRect: rect, cornerRadius: 6))

            case .arrow:
                let p1 = mapper.localCanvasPoint(fromSourceNormalized: item.start)
                let p2 = mapper.localCanvasPoint(fromSourceNormalized: item.end)
                var spine = Path()
                spine.move(to: p1)
                spine.addLine(to: p2)
                context.stroke(spine, with: .color(selectionBlue.opacity(0.65)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                drawHandle(at: p1)
                drawHandle(at: p2)

            case .text:
                let normBox = CanvasRenderer.textNormalizedBoundingBox(
                    for: item,
                    analysis: viewModel.analysis,
                    settings: viewModel.settings
                )
                let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.minY))
                let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.maxY))
                let rect = CGRect(
                    x: min(tl.x, br.x) - 4,
                    y: min(tl.y, br.y) - 4,
                    width: max(18, abs(br.x - tl.x) + 8),
                    height: max(16, abs(br.y - tl.y) + 8)
                )
                strokeSelectionPath(Path(roundedRect: rect, cornerRadius: 7))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.maxY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.maxY))

            case .counter:
                let normBox = CanvasRenderer.counterNormalizedBoundingBox(
                    for: item,
                    analysis: viewModel.analysis,
                    settings: viewModel.settings
                )
                let tl = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.minX, y: normBox.minY))
                let br = mapper.localCanvasPoint(fromSourceNormalized: CGPoint(x: normBox.maxX, y: normBox.maxY))
                let rect = CGRect(
                    x: min(tl.x, br.x) - 4,
                    y: min(tl.y, br.y) - 4,
                    width: max(14, abs(br.x - tl.x) + 8),
                    height: max(14, abs(br.y - tl.y) + 8)
                )
                // Clean outer circular halo OUTSIDE the Step badge — never crosses the inner digit!
                strokeSelectionPath(Path(ellipseIn: rect))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.minY))
                drawHandle(at: CGPoint(x: rect.minX, y: rect.maxY))
                drawHandle(at: CGPoint(x: rect.maxX, y: rect.maxY))
            }
        }
    }
}

// MARK: - Adaptive Light / Dark Studio Alpha Transparency Checkerboard

private struct TransparencyCheckerboardView: View {
    let isDark: Bool

    private static let darkTile: NSImage = makeTile(
        base: NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 1.0),
        alt: NSColor(srgbRed: 0.19, green: 0.21, blue: 0.26, alpha: 1.0)
    )
    private static let lightTile: NSImage = makeTile(
        base: NSColor(srgbRed: 0.955, green: 0.965, blue: 0.982, alpha: 1.0),
        alt: NSColor(srgbRed: 0.875, green: 0.892, blue: 0.922, alpha: 1.0)
    )

    private static func makeTile(base: NSColor, alt: NSColor) -> NSImage {
        let tile: CGFloat = 14
        let size = NSSize(width: tile * 2, height: tile * 2)
        return NSImage(size: size, flipped: false) { rect in
            base.setFill()
            rect.fill()
            alt.setFill()
            NSRect(x: 0, y: 0, width: tile, height: tile).fill()
            NSRect(x: tile, y: tile, width: tile, height: tile).fill()
            return true
        }
    }

    var body: some View {
        Image(nsImage: isDark ? Self.darkTile : Self.lightTile)
            .resizable(resizingMode: .tile)
    }
}

// MARK: - AppKit Auto-Focus Inline TextField

private struct AutoFocusNSTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onCommit: () -> Void
    let onCancel: () -> Void

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AutoFocusNSTextField
        var didRequestInitialFocus = false

        init(_ parent: AutoFocusNSTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            if let tf = obj.object as? NSTextField {
                parent.text = tf.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if let event = NSApp.currentEvent,
                   !event.modifierFlags.intersection([.shift, .option]).isEmpty {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    parent.text = control.stringValue
                    return true
                }
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    private final class AutoFocusingField: NSTextField {
        var onAttachedToWindow: ((NSTextField) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onAttachedToWindow?(self)
            }
        }
    }

    func makeNSView(context: Context) -> NSTextField {
        let tf = AutoFocusingField()
        tf.placeholderString = placeholder
        tf.stringValue = text
        tf.font = .systemFont(ofSize: 12.5, weight: .medium)
        tf.textColor = .labelColor
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.lineBreakMode = .byTruncatingHead
        tf.delegate = context.coordinator
        tf.onAttachedToWindow = { [weak coord = context.coordinator] field in
            guard let coord, !coord.didRequestInitialFocus, let win = field.window else { return }
            coord.didRequestInitialFocus = true
            DispatchQueue.main.async {
                win.makeFirstResponder(field)
                if let editor = field.currentEditor() {
                    editor.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
                }
            }
        }
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if !context.coordinator.didRequestInitialFocus, let win = nsView.window {
            context.coordinator.didRequestInitialFocus = true
            DispatchQueue.main.async {
                win.makeFirstResponder(nsView)
                if let editor = nsView.currentEditor() {
                    editor.selectedRange = NSRange(location: nsView.stringValue.utf16.count, length: 0)
                }
            }
        }
    }
}

// MARK: - On-Device VisionKit OCR Sheet

private struct OCRInspectorSheet: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        let scan = viewModel.latestOCR ?? OCRScanOutput(fullText: "", lines: [], sensitiveMatches: [])
        let theme = StudioTheme(isDark: viewModel.effectiveIsDark)

        ZStack {
            VisualEffectSurface(material: .sheet, blendingMode: .withinWindow)
            theme.rightSheetTint

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Recognized Text (macOS VisionKit)", systemImage: "text.viewfinder")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(theme.primaryText)
                    Spacer()
                    Button("Copy All") {
                        viewModel.copyAllOCRText()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brandAccent)
                    .disabled(scan.lines.isEmpty)

                    Button("Done") {
                        viewModel.isShowingOCRSheet = false
                    }
                    .buttonStyle(.bordered)
                }

                if !scan.sensitiveMatches.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.lefthalf.filled")
                            .foregroundColor(.orange)
                        Text("Detected \(scan.sensitiveMatches.count) sensitive item(s): \(Set(scan.sensitiveMatches.map(\.category)).sorted().joined(separator: ", "))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(theme.primaryText)
                        Spacer()
                        Button("Auto-Redact All") {
                            viewModel.autoRedactSensitiveData()
                            viewModel.isShowingOCRSheet = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.14)))
                }

                if scan.lines.isEmpty {
                    Text("No text was detected in the current image.")
                        .foregroundColor(theme.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(scan.lines) { line in
                                HStack {
                                    Text(line.text)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(theme.primaryText)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(line.text, forType: .string)
                                        viewModel.showToast("Copied line")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Copy this line")
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.flatCardFill))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.flatCardBorder, lineWidth: 1))
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 560, height: 420)
        .preferredColorScheme(viewModel.effectiveColorScheme)
    }
}

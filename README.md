# tinta v1.0.2 for macOS

An ink drop whose tip is a cursor: point, click, mark it up. A 100% free, watermark-free, native macOS screenshot studio, multi-shape annotation tool, and **Paint Mode** compositor built in **Swift + SwiftUI + AppKit + CoreGraphics + Apple VisionKit + Carbon HotKeys**.

## Release Artifacts
- **Native macOS App:** `./Tinta.app`
- **Distributable Release Archive:** `./dist/Tinta-1.0.2-macOS.zip`

## Key Capabilities
- **Zero Watermark & Zero Paywall** — lossless `PNG` (with full RGBA alpha transparency) and `JPEG` export at `1x` or `2x Retina`, 1-click clipboard copy (`⌘C`), and **Drag Me** file drag-out.
- **3-Zone Frosted Atelier & Liquid Glass UI (`Auto` / `Light` / `Dark`)** — lighter Apple Music frosted left rail (`NSVisualEffectView`), settled flat right styling sheet, specular Liquid Glass floating capsules, and live macOS system theme detection (`⌘,` Settings, Right Sheet `Theme` bar, and Menu Bar `Appearance` menu).
- **Paint Mode — Multi-Screenshot Resizable Workspace (`⇧⌘P`)** — switch between single-shot **Studio** framing and **Paint** mode:
  - Plain white workspace (`0px` Flush default) with draggable **Left, Top, Right, Bottom, and Bottom-Right MS-Paint resize grips** (`↔` / `↕` / `↖↘`), `+Width`, `+Height`, `Fit`, and `Blank`.
  - Add multiple screenshots (e.g. Desktop + Mobile side-by-side) via **`+ Add SS`**, **`Paste` (`⌘V`)**, **`⌥⇧4` / `⌥⇧5`**, drag-and-drop, or **`Recent Snaps`** — automatically snapping to the right when space permits or stacking cleanly.
  - Move & proportionally resize individual screenshots with magnetic alignment guides, crop any single screenshot non-destructively (`2 Crop`), cycle **`Flat / Border / Shadow`** separation for white-on-white captures, or sync with **`Clear` / `Gradient` / `Solid`** backgrounds for true transparent space between screenshots.
- **Global System-Wide Shortcuts & Menu Bar Utility** — press **`⌥⇧4`** (Snap Area / `Space` for Window) or **`⌥⇧5`** (Snap Window) from *any* app with zero Accessibility permissions, or click the **`tinta` drop icon** in the macOS menu bar. Closing the window (`⌘W`) keeps tinta ready in the menu bar (`⌘Q` quits).
- **Auto-Balance, Edge Fill & Non-Destructive Crop (`2`)** — trims uneven outer margins, matches your screenshot's card edge color, and lets you crop & reset non-destructively anytime.
- **True Transparent Backgrounds (`Clear`)** — exports 32-bit RGBA transparent PNGs (rounded card + soft alpha drop shadow over `alpha = 0`), plus 12 curated gradients, custom 2-stop directional gradients, solid colors, and cached blurred Mac Desktop Wallpapers.
- **Rich Live Text (`7`, `10pt`–`96pt`) & Compact Step Badges (`6`, `17pt`–`61pt`)** — live on-canvas WYSIWYG typing (`⇧Return` multi-line), `−` / `+` font steppers, **4-corner diagonal drag scaling** on both Text and Step badges, optical `capHeight` digit centering, and **Clear / Glass / Pill** text backgrounds.
- **Spotlight (`5`), Annotations & Secure Redaction (`8`)** — Select/Resize (`1`), Crop (`2`), Straight `⇧`-snapped Arrows (`3`), Shapes (`4`), Focus/Spotlight dimming (`5`), Step Counters (`6`), Text (`7`), and Redact (`8`: `Pixelate` scrambled mosaic, `Blur`, `Solid`), with arrow-key nudging, Duplicate (`⌘D`), and Undo/Redo (`⌘Z` / `⇧⌘Z`).
- **1-Click Smart Auto-Redact (`⌘R`) & VisionKit OCR (`⇧⌘C`)** — extracts text offline via Apple VisionKit across single or combined Paint boards and automatically hides emails, IPs, phones, credit cards, API keys, and `SECRET / PASSWORD / TOKEN` values.

## Build, Verify & Install

```bash
# Run full release build + 28-gate automated end-to-end non-regression suite
./scripts/verify_tinta.sh

# Launch directly or install into /Applications
cp -R ./Tinta.app /Applications/
open /Applications/Tinta.app
```

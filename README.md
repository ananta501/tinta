<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/tinta-logo-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/tinta-logo-light.png" />
    <img src="Assets/tinta-logo-light.png" alt="tinta — Screenshots, inked your way." height="64" />
  </picture>
</p>

<h1 align="center">Tinta 1.0.2</h1>

<p align="center"><strong>Screenshots, inked your way.</strong></p>

<p align="center">
  <a href="#license"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-2ea44f" alt="License: GPL-3.0-or-later" /></a>
  <a href="https://github.com/ananta501/tinta/releases/latest"><img src="https://img.shields.io/badge/Download-v1.0.2%20Universal%20macOS-2B3BFF" alt="Download Tinta v1.0.2" /></a>
  <a href="#what-tinta-can-do"><img src="https://img.shields.io/badge/Price-100%25%20Free%20%C2%B7%20Zero%20Watermark-0B1240" alt="100% Free Forever" /></a>
  <a href="https://tako.id/ananta501"><img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-tako.id%2Fananta501-FF813F?logo=buy-me-a-coffee&logoColor=white" alt="Buy Me a Coffee" /></a>
</p>

Tinta is a 100% free, local-first screenshot app for Mac. Capture an area or a window, make it look good in **Studio**, or combine multiple captures and draw on them in **Paint**. Everything you need to explain something with a screenshot, in one native macOS window — with zero watermarks and zero network calls.

---

## Screenshots

| Studio Mode (Light · Framed) | Studio Mode (Dark · Flush Default) |
| :---: | :---: |
| ![Tinta Studio Light](Assets/screenshots/01-studio-light.png) | ![Tinta Studio Dark](Assets/screenshots/02-studio-dark.png) |

| Paint Mode (Multi-Screenshot Resizable Board) | Multi-Shape & Freehand Draw (`Pen · Highlighter`) |
| :---: | :---: |
| ![Tinta Paint Mode](Assets/screenshots/03-paint-mode.png) | ![Tinta Freehand Draw & Shapes](Assets/screenshots/04-shapes.png) |

<p align="center">
  <strong>Settings (`⌘,`) — Auto System Theme, Global Shortcuts & Export Defaults</strong><br /><br />
  <img src="Assets/screenshots/05-settings.png" alt="Tinta Settings Sheet" width="440" />
</p>

---

## Why I built Tinta

I'm new to Mac. On Windows, my screenshot routine was simple: take the screenshot, open **Paint**, paste it in, arrange it, and draw arrows and boxes on top. It was basic, but it worked, and I used it every day.

When I moved to Mac, that routine was gone. The built-in screenshot tool is great for capturing, but it stops there. Marking up in Preview felt slow, and there was no easy place to put a few screenshots side by side, add arrows, and export one clean image. Most screenshot apps I tried either only did markup, or only made screenshots pretty, never both.

So I built the app I was missing:

- **Studio** for one screenshot: Flush by default, or add backgrounds, padding, rounded corners, and shadow ready to share.
- **Paint** for the work I used to do in MS Paint: resize the blank white canvas by dragging any edge, drop/paste multiple screenshots side by side, and mark them up with shapes, arrows, steps, and text.

Tinta means **"ink"** in Indonesian. It's the ink you put on your screenshots.

---

## What's new in 1.0.2

- **Reliability & Bug Fixes:**
  - **Pin on Top Persistence:** Pinned floating windows now stay visible on top across app switches (`hidesOnDeactivate = false`).
  - **Paint Mode & Studio Accuracy:** Fixed Paint Board edge-resize drift, left/top resize reset, Studio ↔ Paint annotation/crop round-trips, cropped item duplicate/100% scale, and bounding-box edge clamping when moving/nudging/duplicating annotations.
  - **Rendering & OCR Safety:** Fixed overlapping Focus/Spotlight dimming, transparent card drop-shadow corner bleed, cropped redaction alignment, `ImageAnalyzer` alpha detection, Vision OCR strict weak sorting & stale-image async race, and non-RGB color fallback safety.
  - **Input, Clipboard & UI Polish:** Ignored Finder non-image file icons on clipboard activation, added `@FocusState` to inline numeric/preset fields & window-attach auto-focus for inline text (`UTF-16` caret), fixed contextual tool capsule switching, eliminated the `12pt` Peek Original jump, added mutual exclusion for shortcut recorder pills, and made Settings (`⌘,`) scrollable on compact displays.
- **Performance & Memory Optimizations:**
  - **5×–15× Faster Drawing & Paint Drags:** Added base styled card caching, redaction patch caching, 100× lighter mosaic downsampling, preview-scale Paint Mode drag composites, and batched `StyleSettings` updates (eliminating 3×–12× redundant renders and slider `UserDefaults` writes).
  - **Lower RAM & Idle Energy:** Downsampled `ImageAnalyzer` to `≤ 512px` (<1 MB vs ~59 MB on 5K), capped Recent Snaps to 6 with pre-generated thumbnails, added zero-copy clipboard activation checks + lazy `.tiff` pasteboard encoding, bounded desktop wallpaper decoding (`≤ 2560px`), O(1) tiled transparency checkerboard, and `.followsWindowActiveState` vibrancy.

---

## What Tinta can do

### Capture
- **Snap Area (`⌥⇧4` / `⌘N`):** Drag to capture any part of the screen (press `Space` to pick a window).
- **Snap Window (`⌥⇧5` / `⇧⌘W`):** Capture a single window directly.
- **Snap Full Screen (`⌥⇧3` / `⌥⌘N`):** Capture the full display immediately.
- **3s Timer (`⇧⌘N`):** Capture after a 3-second delay for dropdown menus and hover states.
- **Paste Clipboard (`⌘V`):** Bring in any copied image or Finder image file at full resolution. Tinta notices when a new image is on the clipboard and offers to paste it.
- **Open Image (`⌘O`) / Drag & Drop:** Open or drop single images into Studio, or drop **2+ images** at once to arrange them automatically in Paint Mode.
- **Recent Snaps:** Your latest captures, one click away.

### Studio: make one screenshot look good
- **Auto-Balance:** Centers the content and evens out uneven margins.
- **Auto Edge Fill:** Matches inner card inset color to your screenshot's edge color.
- **Auto-Copy on Snap:** Copies the rendered PNG straight to your clipboard right after capture.
- **Canvas & Card spacing:** **Flush** (default), Compact, Balanced, or Spacious, plus fine-tuned **Padding, Inset, Rounded, Shadow**, and **Scale** sliders (click any number to type exact values; double-click any label to reset).
- **Window header:** None, Light, or Dark macOS traffic-light bar.
- **Backgrounds:** 12 curated presets (Breeze, Sunset, Charm, Violet, Rose, Beach, Flower, Emerald, Ocean, Solar, Midnight, Silver), custom 2-stop gradient, solid color, desktop/custom image with blur & dim, or true RGBA **Clear** transparency.
- **Aspect ratios:** Auto, `1:1`, `4:3`, `16:9`, `9:16`, `4:5`, and `2:1` for posts, slides, and docs.
- **Orig (`Space`):** Hold Space or click Orig to compare against the raw original at any time.
- **Style presets:** Built-in quick looks (Mint Breeze, Lavender Hero, Transparent PNG) plus save your own reusable presets (`+`).

### Paint: arrange screenshots and draw on them
- **Multi-Screenshot Board (`⇧⌘P`):** Drag any of the 5 outer MS-Paint grips (Top, Bottom, Left, Right, Bottom-Right) or click `+Width`, `+Height`, `Fit`, or `Blank`.
- **Select (`1`) & Crop (`2`):** Move, proportionally resize (`⌥` free aspect), reorder layers, duplicate (`⌘D`), or non-destructively crop any individual screenshot on the board.
- **Arrow (`3`):** Crisp arrows with `⇧` 45° angle snapping.
- **Shape (`4`):** Rectangle, Circle, Triangle, Diamond, and Line with **Outline**, **Tint**, and **Solid** fill modes.
- **Draw (`5`):** Freehand **Pen** (smooth Bézier strokes) and translucent **Highlighter** marker.
- **Focus (`6`):** Spotlight one area by dimming the surroundings.
- **Step (`7`):** Auto-incrementing numbered badges (`1, 2, 3…`) with 4-corner drag scaling.
- **Text (`8`):** Live on-canvas WYSIWYG text (`10pt–96pt`, `⇧⏎` multi-line) with Clear, Glass, or Pill styles.
- **Redact (`9`):** Pixelate (scrambled mosaic), Blur, or Solid color bars.
- Full **Undo (`⌘Z`) / Redo (`⇧⌘Z`)**, keyboard arrow nudging (`⇧` for 10px steps), and **Clear All**.

### Vision AI (100% On-Device)
- **Auto-Redact (`⌘R`):** Detects emails, IP addresses, phone numbers, credit cards, API keys, and `SECRET/TOKEN/PASSWORD` values offline using Apple VisionKit and redacts them in one click.
- **Copy OCR Text (`⇧⌘C`):** Copies all recognized text from the screenshot directly to your clipboard.
- **OCR Inspector (`⇧⌘T`):** Review detected text lines and sensitive matches before copying or redacting.

### Export & Workflow
- **Copy (`⌘C`)**, **Save PNG/JPEG (`⌘S`)** (instant save when a **Quick Save Folder** is configured in Settings, or `⇧⌘S` for Save As…), or **Drag Me** straight into Slack, Notion, Mail, Finder, or browsers.
- **PNG** (lossless, true RGBA alpha) or **JPEG**, at **1x** or **2x Retina**.
- **Theme:** Auto (System Detect), Light Frosted, or Dark Frosted (`⌘,` Settings, Right Sheet, or Menu Bar).

---

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Snap Area (Global — works from any app) | `⌥⇧4` (or `⌘N` inside Tinta) |
| Snap Window (Global — works from any app) | `⌥⇧5` (or `⇧⌘W` inside Tinta) |
| Snap Full Screen (Global — works from any app) | `⌥⇧3` (or `⌥⌘N` inside Tinta) |
| 3s Timer Snap | `⇧⌘N` |
| Paste Clipboard | `⌘V` |
| Open Image… | `⌘O` |
| Switch Studio / Paint Mode | `⇧⌘P` |
| Pin Current Image on Top | `⌥⌘P` |
| Auto-Redact (Vision AI) | `⌘R` |
| Copy OCR Text | `⇧⌘C` |
| OCR Inspector | `⇧⌘T` |
| Tools (Select, Crop, Arrow, Shape, Draw, Focus, Step, Text, Redact) | `1`–`9` (or `⌘1`–`⌘9`) |
| Hold to Peek Original | `Space` |
| Undo / Redo | `⌘Z` / `⇧⌘Z` |
| Duplicate / Delete Selected | `⌘D` / `⌫` |
| Copy Output / Quick Save / Save As | `⌘C` / `⌘S` / `⇧⌘S` |
| Zoom In / Out / Fit | `⌘=` / `⌘-` / `⌘0` |
| Settings | `⌘,` |

---

## Requirements and install

- **macOS:** macOS 13.0 Ventura or newer (`13 Ventura`, `14 Sonoma`, `15 Sequoia`, `26 Tahoe+`)
- **Architecture:** **Universal Binary** — native **Apple Silicon** (`M1–M5`, `arm64`) **and Intel** (`x86_64`)
- **Download:** [Download Tinta 1.0.2 (Universal `.dmg` & `.zip`)](https://github.com/ananta501/tinta/releases/latest)

### First-Launch Gatekeeper & Safe Installation

Because Tinta is **100% free open-source software** signed ad-hoc (without a paid Apple Developer ID subscription), macOS adds a quarantine flag to downloaded `.dmg` / `.zip` releases on first launch:

- **Option A (Recommended — `.dmg`):** Open `Tinta-1.0.2-Universal-macOS.dmg` and drag **Tinta.app** into **Applications**, then open it once and click **Open Anyway** in **System Settings → Privacy & Security**.
- **Option B (Terminal — instant, zero prompts):**

```bash
# 1. Verify archive integrity
shasum -a 256 -c SHA256SUMS.txt

# 2. Install into /Applications
cp -R ./Tinta.app /Applications/

# 3. Clear download quarantine attribute and launch
xattr -dr com.apple.quarantine /Applications/Tinta.app
open /Applications/Tinta.app
```

- On first capture, allow **Screen Recording** in **System Settings → Privacy & Security → Screen & System Audio Recording** so Tinta can capture your screen.

---

## Known issues

- **Gatekeeper warning on first download:** Ad-hoc signed builds trigger macOS's unverified-developer prompt once until approved via **Open Anyway** or `xattr -dr com.apple.quarantine`.
- **Screen Recording re-toggle after updates:** Because ad-hoc builds change binary hash on updates, macOS may ask you to toggle **tinta** off and back on once in **Screen & System Audio Recording** after installing a new build.

---

## License

All **Tinta** source code is free and open-source software licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)** — see [LICENSE](LICENSE) and [SECURITY.md](SECURITY.md).

- **100% Native Apple Frameworks:** Built solely with Swift, SwiftUI, AppKit, CoreGraphics, Apple VisionKit, and Carbon HotKeys — zero third-party runtime dependencies and zero network/telemetry calls.
- **Versioning:** Custom semantic rollover versioning (`VERSION` + `./scripts/bump_version.sh`).

---

## Disclaimer & Limitation of Liability

- **Provided "AS IS":** In accordance with **GNU GPL-3.0 Sections 15 & 16**, Tinta is distributed in the hope that it will be useful, **WITHOUT ANY WARRANTY** — without even the implied warranty of merchantability or fitness for a particular purpose. In no event shall the author or copyright holder be liable for any claim, damages, data loss, unintended disclosure of sensitive information, or other liability arising from use of this software.
- **Always Verify Redactions:** VisionKit Auto-Redact is a convenience helper; always visually inspect your exported image before sharing sensitive screenshots publicly.
- **No Affiliation:** Tinta is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc. or Microsoft Corporation.

---

## Support Development & Feedback

Tinta is **100% free and open-source forever** under `GPL-3.0-or-later` — no trials, no subscriptions, no watermarks. Found a bug or have an idea? [Open an issue on GitHub](https://github.com/ananta501/tinta/issues). If Tinta saved you time, you can optionally support development:

[![Buy Me a Coffee on Tako](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-tako.id%2Fananta501-FF813F?style=for-the-badge&logo=buy-me-a-coffee&logoColor=white)](https://tako.id/ananta501)

---

## Build & Verify From Source

No Xcode installation is required — macOS Command Line Tools (`xcode-select --install`) are sufficient:

```bash
# Run full Release build + 30-gate end-to-end verification suite
./scripts/verify_tinta.sh

# Package drag-to-Applications .dmg installer + SHA256SUMS.txt
./scripts/build_dmg.sh

# Bump version (only when cutting a new release)
./scripts/bump_version.sh
```

---

## Brand reference

| | |
|---|---|
| **Name** | Tinta ("ink" in Indonesian), always written lowercase in the logo: **tinta** |
| **Logo** | An ink drop whose tip is a cursor: point, click, mark it up |
| **Wordmark font** | Sora Bold |
| **UI font** | Inter (or the macOS system font) |

**Colors**

| Name | Hex | Use |
|---|---|---|
| Ink Blue | `#2B3BFF` | Main accent: primary buttons, selected states, the logo |
| Navy | `#0B1240` | Wordmark and dark text |
| Periwinkle | `#8C96FF` | Highlights, hover states, accent on dark backgrounds |
| Paper | `#F1F2FF` | Light backgrounds and cards |

---

## Short copy you can reuse

**App Store subtitle (30 characters max)**
Capture, style and mark up

**One-liner**
Tinta is the Mac screenshot app for people who miss MS Paint: capture, make it pretty, then draw on it.

**Short description**
Capture an area or a window, style it in Studio with backgrounds, padding and shadows, then arrange and mark it up in Paint with arrows, shapes, steps and text. Tinta can also hide private details and copy text from your screenshots.

**Social post**
I switched to Mac and missed one thing from Windows: pasting screenshots into Paint and drawing arrows on them. So I built my own app. Meet Tinta (Indonesian for "ink"): capture, style and mark up screenshots in one window. Version 1.0.1 is out now.

# Security & Privacy Policy

## Local-First & Privacy-First Architecture
- **Zero Telemetry / Zero Cloud Sync:** `Tinta` never collects analytics, crash telemetry, or user identifiers. Every screenshot, Paint board, OCR scan, and auto-redaction runs 100% locally on your Mac.
- **Zero Background Network Calls by Default:** The only optional network requests `Tinta` can make are a read-only HTTPS `GET` to `https://api.github.com/repos/ananta501/tinta/releases/latest` when you explicitly click **Check for Updates…** / **Check Now** (or opt into launch checks in Settings, disabled by default), and — only when you explicitly click **Update & Relaunch** — downloading the official release `.zip` and `SHA256SUMS.txt` strictly from `github.com` / `githubusercontent.com` over HTTPS with mandatory `SHA-256` verification before replacing the app bundle.
- **On-Device VisionKit OCR:** Text recognition and sensitive-data detection (emails, IP addresses, phone numbers, API keys, and tokens) run strictly on-device via Apple's native `Vision` framework — no image or text ever leaves your machine.
- **Temporary File Hygiene:** Temporary screen-capture files are deleted immediately after loading into memory, and drag-out export files inside `NSTemporaryDirectory()/tinta-drag/` are pruned automatically after 10 minutes.
- **Minimal Permissions:** `Tinta` only requests macOS **Screen Recording** permission when you capture an area, window, or full screen, and requires **zero Accessibility permissions** for its global capture shortcuts.

## Reporting Security Issues
If you discover a security or privacy issue in `Tinta`, please open a private security advisory or issue on this repository rather than posting sensitive screenshots publicly.

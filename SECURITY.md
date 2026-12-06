# Security & Privacy Policy

## Local-First & Zero-Network Architecture
- **Zero Telemetry / Zero Cloud Sync:** `Tinta` makes **zero** network requests. Every screenshot, Paint board, OCR scan, and auto-redaction runs 100% locally on your Mac.
- **On-Device VisionKit OCR:** Text recognition and sensitive-data detection (emails, IP addresses, phone numbers, API keys, and tokens) run strictly on-device via Apple's native `Vision` framework — no image or text ever leaves your machine.
- **Temporary File Hygiene:** Temporary screen-capture files are deleted immediately after loading into memory, and drag-out export files inside `NSTemporaryDirectory()/tinta-drag/` are pruned automatically after 10 minutes.
- **Minimal Permissions:** `Tinta` only requests macOS **Screen Recording** permission when you capture an area or window, and requires **zero Accessibility permissions** for its global `⌥⇧4` / `⌥⇧5` shortcuts.

## Reporting Security Issues
If you discover a security or privacy issue in `Tinta`, please open a private security advisory or issue on this repository rather than posting sensitive screenshots publicly.

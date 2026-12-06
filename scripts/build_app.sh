#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"
APP_NAME="Tinta"
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"
VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
IFS='.' read -r V_MAJOR V_MINOR V_PATCH <<< "${VERSION}"
BUNDLE_BUILD="$((V_MAJOR * 10000 + V_MINOR * 100 + V_PATCH))"

echo "==> Compiling ${APP_NAME} v${VERSION} (Build ${BUNDLE_BUILD}, Universal arm64 + x86_64 Release)..."
mkdir -p "${ROOT_DIR}/.build/release"
BIN_ARM64="${ROOT_DIR}/.build/release/${APP_NAME}-arm64"
BIN_X86="${ROOT_DIR}/.build/release/${APP_NAME}-x86_64"
BIN_PATH="${ROOT_DIR}/.build/release/${APP_NAME}"

SWIFT_FILES=()
while IFS= read -r -d '' file; do
    SWIFT_FILES+=("$file")
done < <(find "${ROOT_DIR}/Sources/Tinta" -name "*.swift" -print0)

swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macosx13.0 \
  "${SWIFT_FILES[@]}" \
  -o "${BIN_ARM64}"

swiftc -O -swift-version 5 -parse-as-library \
  -target x86_64-apple-macosx13.0 \
  "${SWIFT_FILES[@]}" \
  -o "${BIN_X86}"

lipo -create -output "${BIN_PATH}" "${BIN_ARM64}" "${BIN_X86}"
rm -f "${BIN_ARM64}" "${BIN_X86}"

echo "==> Creating ${APP_NAME}.app bundle structure..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Bundle official tinta icon & light/dark horizontal logos into Resources
cp "${ROOT_DIR}/Assets/tinta-icon.png" "${APP_BUNDLE}/Contents/Resources/tinta-icon.png"
cp "${ROOT_DIR}/Assets/tinta-logo-light.png" "${APP_BUNDLE}/Contents/Resources/tinta-logo-light.png"
cp "${ROOT_DIR}/Assets/tinta-logo-dark.png" "${APP_BUNDLE}/Contents/Resources/tinta-logo-dark.png"

echo "==> Generating custom macOS AppIcon.icns from official Assets/tinta-icon.png..."
cat > /tmp/tinta_gen_icon.swift << 'EOF'
import AppKit
import CoreGraphics

let srcIconPath = CommandLine.arguments[1]
let outPath = CommandLine.arguments[2]

guard let srcData = try? Data(contentsOf: URL(fileURLWithPath: srcIconPath)),
      let srcRep = NSBitmapImageRep(data: srcData),
      let srcCG = srcRep.cgImage else {
    fatalError("Could not load official tinta-icon.png at \(srcIconPath)")
}

func renderIconPNG(px: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: px * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    let s = CGFloat(px)
    let pad = s * 0.09
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.225
    let squirclePath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // macOS squircle drop shadow + crisp white fill
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.045,
        color: NSColor(srgbRed: 0.043, green: 0.071, blue: 0.251, alpha: 0.16).cgColor
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Draw official 1024x1024 tinta-icon.png clipped cleanly inside the macOS squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()
    ctx.draw(srcCG, in: rect)
    ctx.restoreGState()

    // Subtle Periwinkle rim for crisp edge separation on light backgrounds
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(NSColor(srgbRed: 0.549, green: 0.588, blue: 1.00, alpha: 0.22).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    let cgImg = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImg)
    return rep.representation(using: .png, properties: [:])!
}

let entries: [(String, Int)] = [
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

var chunks = Data()
for (tag, px) in entries {
    let png = renderIconPNG(px: px)
    chunks.append(tag.data(using: .ascii)!)
    var len = UInt32(8 + png.count).bigEndian
    chunks.append(Data(bytes: &len, count: 4))
    chunks.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
var totalLen = UInt32(8 + chunks.count).bigEndian
icns.append(Data(bytes: &totalLen, count: 4))
icns.append(chunks)
try! icns.write(to: URL(fileURLWithPath: outPath))
EOF

swiftc -swift-version 5 /tmp/tinta_gen_icon.swift -o /tmp/tinta_gen_icon
/tmp/tinta_gen_icon "${ROOT_DIR}/Assets/tinta-icon.png" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
rm -f /tmp/tinta_gen_icon.swift /tmp/tinta_gen_icon

cat > "${APP_BUNDLE}/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>tinta</string>
    <key>CFBundleExecutable</key>
    <string>Tinta</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.tinta</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>tinta</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUNDLE_BUILD}</string>
    <key>NSHumanReadableCopyright</key>
    <string>tinta v${VERSION} — 100% Free, Zero Watermark (GPL-3.0-or-later)</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Image</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.image</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "${APP_BUNDLE}" 2>/dev/null || true

mkdir -p "${ROOT_DIR}/dist"
rm -f "${ROOT_DIR}/dist/${APP_NAME}-"*.zip "${ROOT_DIR}/dist/${APP_NAME}-"*.dmg
RELEASE_ZIP="${ROOT_DIR}/dist/${APP_NAME}-${VERSION}-Universal-macOS.zip"
rm -f "${RELEASE_ZIP}"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${RELEASE_ZIP}"

echo "==> Successfully built ${APP_BUNDLE} (tinta v${VERSION}, Build ${BUNDLE_BUILD}, Universal arm64+x86_64)"
echo "==> Packaged distributable archive: ${RELEASE_ZIP}"

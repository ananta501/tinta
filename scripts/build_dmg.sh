#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_BUNDLE="${ROOT_DIR}/Tinta.app"
DIST_DIR="${ROOT_DIR}/dist"
DMG_NAME="Tinta-${VERSION}-AppleSilicon-macOS.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "==> Tinta.app not found; building v${VERSION} first..."
    "${ROOT_DIR}/scripts/build_app.sh"
fi

mkdir -p "${DIST_DIR}"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tinta-dmg-stage.XXXXXX")"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "==> Staging Tinta v${VERSION} drag-to-Applications DMG..."
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/Tinta.app"
ln -s /Applications "${STAGE_DIR}/Applications"
if [[ -f "${ROOT_DIR}/LICENSE" ]]; then
    cp "${ROOT_DIR}/LICENSE" "${STAGE_DIR}/LICENSE.txt"
fi

rm -f "${DMG_PATH}"
hdiutil create \
    -volname "Tinta ${VERSION}" \
    -srcfolder "${STAGE_DIR}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${DMG_PATH}" >/dev/null

echo "==> Created drag-to-Applications DMG: ${DMG_PATH}"

# Refresh SHA256SUMS.txt covering both ZIP and DMG archives
(
    cd "${DIST_DIR}"
    shasum -a 256 Tinta-"${VERSION}"-AppleSilicon-macOS.* > SHA256SUMS.txt
)
echo "==> Updated checksum manifest: ${DIST_DIR}/SHA256SUMS.txt"
cat "${DIST_DIR}/SHA256SUMS.txt"

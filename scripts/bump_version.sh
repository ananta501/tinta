#!/usr/bin/env bash
set -euo pipefail

# Tinta Custom Semantic Rollover Versioning (`MAJOR.MINOR.PATCH`):
# - PATCH (3rd digit) increments +1 from 0..50 on each release bump.
# - When PATCH exceeds 50, PATCH resets to 0 and MINOR (2nd digit) increments +1 (0..100).
# - When MINOR exceeds 100, MINOR and PATCH reset to 0 and MAJOR (1st digit) increments +1.

cd "$(dirname "$0")/.."
VERSION_FILE="VERSION"

if [[ ! -f "${VERSION_FILE}" ]]; then
    echo "1.0.0" > "${VERSION_FILE}"
fi

CURRENT="$(tr -d '[:space:]' < "${VERSION_FILE}")"
IFS='.' read -r MAJOR MINOR PATCH <<< "${CURRENT}"

if [[ "${1:-}" == "--current" ]]; then
    echo "${CURRENT}"
    exit 0
fi

PATCH=$((PATCH + 1))
if (( PATCH > 50 )); then
    PATCH=0
    MINOR=$((MINOR + 1))
fi
if (( MINOR > 100 )); then
    MINOR=0
    PATCH=0
    MAJOR=$((MAJOR + 1))
fi

NEXT="${MAJOR}.${MINOR}.${PATCH}"
BUNDLE_BUILD=$((MAJOR * 10000 + MINOR * 100 + PATCH))

if [[ "${1:-}" == "--dry-run" ]]; then
    echo "${NEXT}"
    exit 0
fi

echo "${NEXT}" > "${VERSION_FILE}"

cat > "Sources/Tinta/Models/AppVersion.swift" << EOF
import Foundation

enum TintaVersion {
    static let current = "${NEXT}"
    static let buildNumber = "${BUNDLE_BUILD}"
}
EOF

echo "Bumped Tinta version: ${CURRENT} -> ${NEXT} (build ${BUNDLE_BUILD})"

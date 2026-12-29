#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Reicast"
APP_VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}-${APP_VERSION}-macOS.dmg"

if [ ! -d "${APP_BUNDLE}" ]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/reicast-dmg.XXXXXX")"
trap 'rm -rf "${STAGING_DIR}"' EXIT

echo "==> Preparing DMG staging directory..."
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"

rm -f "${DMG_PATH}"

echo "==> Creating ${DMG_PATH}..."
ATTEMPT=1
until hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"; do
    if [ "${ATTEMPT}" -ge 3 ]; then
        echo "ERROR: hdiutil failed after ${ATTEMPT} attempts" >&2
        exit 1
    fi
    echo "hdiutil busy (attempt ${ATTEMPT}), retrying..."
    ATTEMPT=$((ATTEMPT + 1))
    sleep 2
done

echo "==> Built ${DMG_PATH} successfully!"
ls -lh "${DMG_PATH}"

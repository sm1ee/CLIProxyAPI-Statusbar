#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_DIR="$("${ROOT_DIR}/build.sh" --universal)"
DMG_NAME="CLIProxyAPIStatusBar-${APP_VERSION}.dmg"
DIST_DIR="${ROOT_DIR}/dist"
DMG_ROOT="$(mktemp -d "${ROOT_DIR}/build/dmg.XXXXXX")"
trap 'rm -rf "${DMG_ROOT}"' EXIT

mkdir -p "${DIST_DIR}"
ditto "${APP_DIR}" "${DMG_ROOT}/CLIProxyAPIStatusBar.app"
ln -s /Applications "${DMG_ROOT}/Applications"
hdiutil create -ov -format UDZO -volname "CLI Proxy API Status v${APP_VERSION}" \
  -srcfolder "${DMG_ROOT}" "${DIST_DIR}/${DMG_NAME}" >/dev/null

(
  cd "${DIST_DIR}"
  shasum -a 256 "${DMG_NAME}" > SHA256SUMS
)
printf '%s\n' "${DIST_DIR}/${DMG_NAME}"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="CLIProxyAPIStatusBar"
APP_VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_DIR="${ROOT_DIR}/build/${APP_NAME}.app"
MACOS_DIR="${APP_DIR}/Contents/MacOS"
mkdir -p "${MACOS_DIR}"

architectures=("$(uname -m)")
case "${1:-}" in
  "") ;;
  --universal) architectures=(arm64 x86_64) ;;
  *) printf 'Usage: %s [--universal]\n' "$0" >&2; exit 2 ;;
esac

build_binary() {
  xcrun swiftc -O -parse-as-library -target "$1-apple-macos13.0" \
    "${ROOT_DIR}/StatusBarLogic.swift" \
    "${ROOT_DIR}/CLIProxyAPIStatusBar.swift" \
    "${ROOT_DIR}/AppUpdater.swift" \
    "${ROOT_DIR}/GlobalHotKey.swift" \
    "${ROOT_DIR}/CodexLBStyle.swift" \
    -framework SwiftUI -framework AppKit -framework Foundation -framework Security -framework ServiceManagement -framework UserNotifications -framework Carbon \
    -o "$2"
}

if [[ "${#architectures[@]}" -eq 1 ]]; then
  build_binary "${architectures[0]}" "${MACOS_DIR}/${APP_NAME}"
else
  binaries=()
  for arch in "${architectures[@]}"; do
    binary="${ROOT_DIR}/build/${APP_NAME}-${arch}"
    build_binary "${arch}" "${binary}"
    binaries+=("${binary}")
  done
  xcrun lipo -create "${binaries[@]}" -output "${MACOS_DIR}/${APP_NAME}"
fi

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>CLIProxyAPIStatusBar</string>
  <key>CFBundleIdentifier</key><string>io.smlee.cliproxyapi.statusbar</string>
  <key>CFBundleName</key><string>CLI Proxy API Status</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
  <key>CFBundleVersion</key><string>${APP_VERSION}</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Connect to the CLI Proxy API dashboard on your local network.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>
PLIST
codesign --force --deep --sign - "${APP_DIR}" >/dev/null
printf '%s\n' "${APP_DIR}"

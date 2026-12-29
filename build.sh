#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/OMEN Control.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
PLUGINS_DIR="${CONTENTS_DIR}/PlugIns"
WIDGET_APPEX="${PLUGINS_DIR}/OMENWidget.appex"
BINARY_PATH="${MACOS_DIR}/OMENControl"
WIDGET_BIN="${WIDGET_APPEX}/Contents/MacOS/OMENWidget"

SDK_PATH="$(xcrun --show-sdk-path)"
TARGET_TRIPLE="x86_64-apple-macosx26.0"

echo "[build] SDK: ${SDK_PATH}"
echo "[build] Target: ${TARGET_TRIPLE}"

plutil -lint "${SCRIPT_DIR}/Resources/Info.plist" >/dev/null
plutil -lint "${SCRIPT_DIR}/Widget/Info.plist" >/dev/null

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${WIDGET_APPEX}/Contents/MacOS" "${BUILD_DIR}/module-cache"

cp "${SCRIPT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${SCRIPT_DIR}/Widget/Info.plist" "${WIDGET_APPEX}/Contents/Info.plist"

if [[ -d "${SCRIPT_DIR}/Resources/Icons" ]]; then
    echo "[build] Preparing Light/Dark/Clear macOS 26 AppIcon assets..."
    swiftc \
        -O \
        -module-cache-path "${BUILD_DIR}/module-cache" \
        -sdk "${SDK_PATH}" \
        -target "${TARGET_TRIPLE}" \
        -framework AppKit \
        -framework CoreGraphics \
        -o "${BUILD_DIR}/prepare_icons" \
        "${SCRIPT_DIR}/scripts/prepare_icons.swift"
    "${BUILD_DIR}/prepare_icons" "${SCRIPT_DIR}/Resources/Icons" "${BUILD_DIR}"

    echo "[build] Compiling AppIcon.icon -> Resources/Assets.car (Light/Dark/Clear)..."
    xcrun actool "${BUILD_DIR}/AppIcon.icon" \
        --compile "${RESOURCES_DIR}" \
        --platform macosx \
        --minimum-deployment-target 26.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "${BUILD_DIR}/icon-partial.plist" >/dev/null

    echo "[build] Generating CPU-rasterized fallback Resources/AppIcon.icns..."
    /usr/bin/iconutil -c icns -o "${RESOURCES_DIR}/AppIcon.icns" "${BUILD_DIR}/AppIcon.iconset"
fi

SWIFT_FILES=(
    "${SCRIPT_DIR}/Sources/Theme/ThemePalette.swift"
    "${SCRIPT_DIR}/Sources/Models/OMENModels.swift"
    "${SCRIPT_DIR}/Sources/Backend/NVRMTelemetry.swift"
    "${SCRIPT_DIR}/Sources/Backend/FanSafetyScheduler.swift"
    "${SCRIPT_DIR}/Sources/Backend/SharedStateSync.swift"
    "${SCRIPT_DIR}/Sources/Backend/HelperBridge.swift"
    "${SCRIPT_DIR}/Sources/Backend/HardwareTelemetry.swift"
    "${SCRIPT_DIR}/Sources/Components/VectorIcons.swift"
    "${SCRIPT_DIR}/Sources/Components/LiquidGlassControls.swift"
    "${SCRIPT_DIR}/Sources/App/AppStore.swift"
    "${SCRIPT_DIR}/Sources/Views/BentoGridView.swift"
    "${SCRIPT_DIR}/Sources/Views/PerformanceAndFanView.swift"
    "${SCRIPT_DIR}/Sources/Views/FanCurveEditorView.swift"
    "${SCRIPT_DIR}/Sources/Views/PowerSleepView.swift"
    "${SCRIPT_DIR}/Sources/Views/DiagnosticsView.swift"
    "${SCRIPT_DIR}/Sources/Views/SettingsView.swift"
    "${SCRIPT_DIR}/Sources/Views/OverlaysView.swift"
    "${SCRIPT_DIR}/Sources/Views/MainControlView.swift"
    "${SCRIPT_DIR}/Sources/App/OMENControlApp.swift"
)

echo "[build] Compiling ${#SWIFT_FILES[@]} main Swift sources..."
swiftc \
    -O \
    -parse-as-library \
    -module-cache-path "${BUILD_DIR}/module-cache" \
    -sdk "${SDK_PATH}" \
    -target "${TARGET_TRIPLE}" \
    -framework SwiftUI \
    -framework AppKit \
    -framework Combine \
    -framework IOKit \
    -framework WidgetKit \
    -o "${BINARY_PATH}" \
    "${SWIFT_FILES[@]}"

echo "[build] Compiling WidgetKit extension (OMENWidget.appex)..."
if swiftc \
    -O \
    -application-extension \
    -parse-as-library \
    -module-cache-path "${BUILD_DIR}/module-cache" \
    -sdk "${SDK_PATH}" \
    -target "${TARGET_TRIPLE}" \
    -framework WidgetKit \
    -framework SwiftUI \
    -framework AppKit \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -o "${WIDGET_BIN}" \
    "${SCRIPT_DIR}/Widget/OMENWidget.swift"; then
    codesign --force --sign - --entitlements "${SCRIPT_DIR}/Widget/widget.entitlements" "${WIDGET_APPEX}" >/dev/null
    echo "[build] WidgetKit extension signed OK"
else
    echo "[build] WARN: WidgetKit build skipped (main app unaffected)" >&2
    rm -rf "${WIDGET_APPEX}"
fi

echo "[build] Ad-hoc signing main app bundle..."
codesign --force --sign - "${APP_BUNDLE}" >/dev/null
codesign --verify --strict "${APP_BUNDLE}"

echo "[build] OK -> ${APP_BUNDLE}"

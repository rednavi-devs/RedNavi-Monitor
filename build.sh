#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/RedNaviMonitor.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
HELPERS="$CONTENTS/Helpers"
RES="$CONTENTS/Resources"

echo "[1/5] Preparing build directories..."
rm -rf "$APP" "$BUILD/icon.iconset" "$BUILD/rednavi_telemetry.o"
mkdir -p "$MACOS" "$HELPERS" "$RES"

echo "[2/5] Compiling privileged DPM helper (rednavi-dpm-ctl)..."
clang -O2 -Wall -Wextra -mmacosx-version-min=14.0 \
    -framework IOKit -framework CoreFoundation \
    "$ROOT/Helper/rednavi_dpm_ctl.c" \
    -o "$HELPERS/rednavi-dpm-ctl"
cp "$HELPERS/rednavi-dpm-ctl" "$BUILD/rednavi-dpm-ctl"

echo "[3/5] Compiling C telemetry bridge..."
clang -O2 -Wall -Wextra -mmacosx-version-min=14.0 -c \
    -I"$ROOT/Helper" \
    "$ROOT/Helper/rednavi_telemetry.c" \
    -o "$BUILD/rednavi_telemetry.o"

echo "[4/5] Compiling SwiftUI app (RedNaviMonitor)..."
SWIFT_FILES=(
    "$ROOT/Sources/Localization.swift"
    "$ROOT/Sources/Models.swift"
    "$ROOT/Sources/DriversCollector.swift"
    "$ROOT/Sources/SystemMonitor.swift"
    "$ROOT/Sources/VideoMonitor.swift"
    "$ROOT/Sources/MonitorStore.swift"
    "$ROOT/Sources/DesktopWidgetController.swift"
    "$ROOT/Sources/Views/Theme.swift"
    "$ROOT/Sources/Views/DesktopWidgetView.swift"
    "$ROOT/Sources/Views/OverviewView.swift"
    "$ROOT/Sources/Views/SystemView.swift"
    "$ROOT/Sources/Views/DualDriverView.swift"
    "$ROOT/Sources/Views/ThermalsAndClocksView.swift"
    "$ROOT/Sources/Views/StrategyView.swift"
    "$ROOT/Sources/Views/VideoView.swift"
    "$ROOT/Sources/Views/ProcessesView.swift"
    "$ROOT/Sources/Views/MenuBarView.swift"
    "$ROOT/Sources/Views/OnboardingView.swift"
    "$ROOT/Sources/main.swift"
)

swiftc -O -parse-as-library \
    -target x86_64-apple-macosx14.0 \
    -import-objc-header "$ROOT/Helper/rednavi_telemetry.h" \
    -I"$ROOT/Helper" \
    "${SWIFT_FILES[@]}" \
    "$BUILD/rednavi_telemetry.o" \
    -framework SwiftUI \
    -framework AppKit \
    -framework Charts \
    -framework IOKit \
    -framework CoreFoundation \
    -framework VideoToolbox \
    -framework CoreMedia \
    -o "$MACOS/RedNaviMonitor"

echo "[5/5] Generating icon, Info.plist, and signing bundle..."
cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"
swift "$ROOT/Resources/generate_icon.swift" "$BUILD/icon.iconset"
iconutil -c icns "$BUILD/icon.iconset" -o "$RES/AppIcon.icns"
rm -rf "$BUILD/icon.iconset"

codesign --force --sign - "$HELPERS/rednavi-dpm-ctl"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "Built successfully: $APP"

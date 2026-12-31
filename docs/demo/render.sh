#!/bin/bash
# Regenerates the KeyCut demo from scratch: compile the app's real code (KeyCutCore + the KeyCutApp UI sources, as static modules) + kit +
# scene, render frames offscreen (no window is ever shown, nothing is clicked or captured, no key is watched, the installed app is never
# launched), encode. One command: ./render.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
KIT="${KIT:-$HERE}"; [ -f "$KIT/DemoKit.swift" ] || KIT="$HERE/../kit"          # repo: kit is vendored next to this file
APP="${APP_SRC:-$HERE/../..}"                                                   # repo: docs/demo -> repo root
GIF="${GIF:-$HERE/../demo.gif}"                                                 # repo: docs/demo.gif
BUILD="${BUILD:-${TMPDIR:-/tmp}/keycut-demo}"                                   # never inside the repo (hundreds of MB of frames)
DEMO="$BUILD/Demo.app/Contents"
mkdir -p "$DEMO/MacOS" "$DEMO/Resources"
cp "$HERE/../../CHANGELOG.md" "$DEMO/Resources/"
# The look comes from the package SwiftPM fetched (`swift build` once first): built as its own static module.
"$APP/.build/checkouts/PadinaDesignSystem/Scripts/build-module.sh" "$BUILD" "$(uname -m)-apple-macos14"
# The logic lives in KeyCutCore; the UI sources `import KeyCutCore`. Both become static modules (UI with -enable-testing, so the scene can
# `@testable import` its internal views and AppController). main.swift (the app's entry point) is left out. The data is the
# screenshot tests' Fixture (Tests/KeyCutScreenshotTests/Fixtures.swift), compiled next to the scene.
swiftc -swift-version 6 -O -emit-library -static -module-name KeyCutCore -emit-module -emit-module-path "$BUILD/KeyCutCore.swiftmodule" -suppress-warnings \
  -o "$BUILD/libKeyCutCore.a" "$APP"/Sources/KeyCutCore/*.swift
UI=()
for f in "$APP"/Sources/KeyCutApp/*.swift; do [ "$(basename "$f")" = main.swift ] || UI+=("$f"); done
# Sparkle (Updates.swift): the binary framework SwiftPM fetched (`swift build` once first); never started by the demo.
SPARKLE="${SPARKLE:-$APP/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64}"
swiftc -swift-version 6 -O -parse-as-library -enable-testing -emit-library -static -module-name KeyCutApp -emit-module -emit-module-path "$BUILD/KeyCutApp.swiftmodule" \
  -I "$BUILD" -F "$SPARKLE" -suppress-warnings -o "$BUILD/libKeyCutApp.a" "${UI[@]}"
swiftc -swift-version 5 -parse-as-library -O -suppress-warnings -I "$BUILD" -L "$BUILD" -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker "$SPARKLE" \
  -lKeyCutApp -lKeyCutCore -lPadinaDesignSystem -o "$DEMO/MacOS/demo" "$KIT/DemoKit.swift" "$APP/Tests/KeyCutScreenshotTests/Fixtures.swift" "$HERE/scene.swift"
rm -rf "$BUILD/frames"
KEYCUT_ASSETS="$APP/Assets/icons" \
  "$DEMO/MacOS/demo" "$BUILD/frames" 30 -AppleLocale en_US -AppleLanguages "(en)"     # en_US: "1 hour ago", "9:41 AM"-style text
POSTER=${POSTER:-165}  # the Remember form open in the quick list (shows the app, never the empty desktop)
"$KIT/encode.sh" "$BUILD/frames" "$GIF" "${MP4:-}" "${WEBP:-}" "${POSTER:-}"
rm -rf "$BUILD/frames"                                                            # only after a successful encode (set -e)

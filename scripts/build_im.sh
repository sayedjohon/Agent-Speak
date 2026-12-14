#!/usr/bin/env bash
set -euo pipefail

# Builds AgentSpeakIM.app (macOS 14.0+ InputMethodKit bundle) using swiftc only.
# Compatible with Agent Speak's zero-Xcode, zero-Package.swift workflow.
#
# Usage:
#   bash scripts/build_im.sh                     # Native arch, ad-hoc signed
#   UNIVERSAL=1 bash scripts/build_im.sh         # Universal (arm64 + x86_64)
#   CODESIGN_IDENTITY="Developer ID Application: ..." bash scripts/build_im.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
APP_NAME="AgentSpeakIM.app"
APP_BUNDLE="$BUILD_DIR/$APP_NAME"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
LPROJ_DIR="$RESOURCES_DIR/en.lproj"
DICT_SRC_DIR="$ROOT_DIR/InputMethod/Resources/Dictionaries"
MIN_MACOS="14.0"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
UNIVERSAL="${UNIVERSAL:-0}"

SWIFT_SOURCES=(
    "$ROOT_DIR/Shared/InputLanguageProtocol.swift"
    "$ROOT_DIR/Shared/InputMethodConfig.swift"
    "$ROOT_DIR/InputMethod/Sources/AvroPhoneticGrammar.swift"
    "$ROOT_DIR/InputMethod/Sources/AvroDictionary.swift"
    "$ROOT_DIR/InputMethod/Sources/AvroPhoneticEngine.swift"
    "$ROOT_DIR/InputMethod/Sources/InputEngineRegistry.swift"
    "$ROOT_DIR/InputMethod/Sources/CandidatePanelController.swift"
    "$ROOT_DIR/InputMethod/Sources/AgentSpeakInputController.swift"
    "$ROOT_DIR/InputMethod/Sources/main.swift"
)

FRAMEWORKS=(
    -framework Cocoa
    -framework SwiftUI
    -framework InputMethodKit
    -framework Carbon
)

echo "==> Building $APP_NAME (macOS $MIN_MACOS+)"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$LPROJ_DIR"

compile_arch() {
    local arch="$1"
    local out_bin="$2"
    echo "    Compiling for $arch..."
    swiftc \
        -O \
        -whole-module-optimization \
        -target "${arch}-apple-macos${MIN_MACOS}" \
        -sdk "$(xcrun --show-sdk-path --sdk macosx)" \
        "${FRAMEWORKS[@]}" \
        "${SWIFT_SOURCES[@]}" \
        -o "$out_bin"
}

if [[ "$UNIVERSAL" == "1" ]]; then
    compile_arch "arm64" "$BUILD_DIR/AgentSpeakIM-arm64"
    compile_arch "x86_64" "$BUILD_DIR/AgentSpeakIM-x86_64"
    lipo -create \
        "$BUILD_DIR/AgentSpeakIM-arm64" \
        "$BUILD_DIR/AgentSpeakIM-x86_64" \
        -output "$MACOS_DIR/AgentSpeakIM"
    rm -f "$BUILD_DIR/AgentSpeakIM-arm64" "$BUILD_DIR/AgentSpeakIM-x86_64"
else
    HOST_ARCH="$(uname -m)"
    compile_arch "$HOST_ARCH" "$MACOS_DIR/AgentSpeakIM"
fi

# Copy Info.plist and write localized human-readable mode names for macOS System Settings
cp "$ROOT_DIR/InputMethod/Info.plist" "$CONTENTS/Info.plist"

cat > "$LPROJ_DIR/InfoPlist.strings" << 'STRINGS_EOF'
"CFBundleName" = "Agent Speak Keyboard";
"CFBundleDisplayName" = "Agent Speak Keyboard";
"com.agentspeak.inputmethod.AgentSpeakIM.avro" = "Avro Phonetic (Bengali)";
"com.agentspeak.inputmethod.AgentSpeakIM.english" = "English (Agent Speak)";
STRINGS_EOF

# Bundle full 159,500+ word Bengali lexicon, autocorrect table, and suffix table
if [[ -d "$DICT_SRC_DIR" ]]; then
    echo "    Bundling Avro Phonetic Bengali dictionary resources..."
    mkdir -p "$RESOURCES_DIR/Dictionaries"
    cp -R "$DICT_SRC_DIR/." "$RESOURCES_DIR/Dictionaries/"
else
    echo "    Warning: $DICT_SRC_DIR not found; using built-in core dictionary only."
fi

# Generate crisp template PDF menu bar icons for macOS Input Menu (18x18pt)
echo "    Generating Input Menu template icons..."
swift - "$RESOURCES_DIR" << 'SWIFT_ICON_EOF'
import AppKit
import Foundation

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func writeTemplatePDF(symbol: String, filename: String) {
    let size = NSSize(width: 18, height: 18)
    let data = NSMutableData()
    var mediaBox = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
          let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return }

    ctx.beginPDFPage(nil)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let rect = NSRect(x: 1, y: 2, width: 16, height: 14)
    let path = NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5)
    NSColor.black.setStroke()
    path.lineWidth = 1.25
    path.stroke()

    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 9.5, weight: .bold),
        .foregroundColor: NSColor.black
    ]
    let str = NSAttributedString(string: symbol, attributes: attrs)
    let textSize = str.size()
    let origin = NSPoint(
        x: rect.midX - textSize.width / 2,
        y: rect.midY - textSize.height / 2
    )
    str.draw(at: origin)

    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()

    try? data.write(to: outDir.appendingPathComponent(filename), options: .atomic)
}

writeTemplatePDF(symbol: "অ", filename: "menu_icon.pdf")
writeTemplatePDF(symbol: "অ", filename: "menu_icon_bn.pdf")
writeTemplatePDF(symbol: "A", filename: "menu_icon_en.pdf")
SWIFT_ICON_EOF

# Code sign bundle
echo "    Signing $APP_NAME with identity: $CODESIGN_IDENTITY"
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "==> Built successfully: $APP_BUNDLE"

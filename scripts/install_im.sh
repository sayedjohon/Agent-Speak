#!/usr/bin/env bash
set -euo pipefail

# Builds (if needed), installs AgentSpeakIM.app into ~/Library/Input Methods/,
# and registers + enables it with macOS Text Input Sources without requiring a reboot.
#
# Optional: Pass AGENT_SPEAK_APP="/Applications/Agent Speak.app" to also embed
# AgentSpeakIM.app inside Agent Speak.app/Contents/Library/Input Methods/.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
APP_NAME="AgentSpeakIM.app"
BUILT_APP="$BUILD_DIR/$APP_NAME"
USER_IM_DIR="$HOME/Library/Input Methods"
DEST_APP="$USER_IM_DIR/$APP_NAME"

if [[ ! -d "$BUILT_APP" ]]; then
    bash "$ROOT_DIR/scripts/build_im.sh"
fi

echo "==> Installing to $DEST_APP"
mkdir -p "$USER_IM_DIR"
rm -rf "$DEST_APP"
cp -R "$BUILT_APP" "$DEST_APP"

echo "==> Restarting AgentSpeakIM so macOS loads the new binary..."
pkill -9 -x "AgentSpeakIM" 2>/dev/null || true
sleep 0.4

# Optionally embed inside Agent Speak.app bundle for self-contained distribution
if [[ -n "${AGENT_SPEAK_APP:-}" && -d "$AGENT_SPEAK_APP" ]]; then
    EMBED_DIR="$AGENT_SPEAK_APP/Contents/Library/Input Methods"
    echo "==> Embedding into $EMBED_DIR/$APP_NAME"
    mkdir -p "$EMBED_DIR"
    rm -rf "$EMBED_DIR/$APP_NAME"
    cp -R "$BUILT_APP" "$EMBED_DIR/$APP_NAME"
fi

echo "==> Registering and enabling with macOS Text Input Sources (TIS)..."
swift - "$DEST_APP" << 'SWIFT_TIS_EOF'
import Carbon
import Foundation

let bundlePath = CommandLine.arguments[1]
let bundleURL = URL(fileURLWithPath: bundlePath) as CFURL

let regErr = TISRegisterInputSource(bundleURL)
if regErr != noErr {
    fputs("Warning: TISRegisterInputSource returned \(regErr)\n", stderr)
}

let filter: CFDictionary = [
    kTISPropertyBundleID as String: "com.agentspeak.inputmethod.AgentSpeakIM"
] as CFDictionary

if let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] {
    for source in list {
        let status = TISEnableInputSource(source)
        if let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
            let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
            print("    Enabled \(id) (status: \(status))")
        }
    }
} else {
    print("    Registered. Log out and back in if macOS does not list it immediately.")
}
SWIFT_TIS_EOF

echo "==> Done! Switch via Agent Speak's menu bar, Ctrl+Shift+B, or macOS Input Menu."

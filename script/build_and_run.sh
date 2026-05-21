#!/usr/bin/env bash
set -euo pipefail

APP_NAME="LocalTypist"
PRODUCT_NAME="LocalTypist"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUNDLE="$DIST_DIR/$APP_NAME.app"
APPLICATIONS_BUNDLE="/Applications/$APP_NAME.app"
EXECUTABLE="$BUNDLE/Contents/MacOS/$APP_NAME"
FRAMEWORKS_DIR="$BUNDLE/Contents/Frameworks"
VENDORED_LLAMA_DIR="$ROOT_DIR/.vendor/llama.cpp/build/bin"
CODESIGN_IDENTITY="${LOCALTYPIST_CODESIGN_IDENTITY:-}"

if [[ -f "$VENDORED_LLAMA_DIR/libllama.0.dylib" ]]; then
  LLAMA_DYLIB="$VENDORED_LLAMA_DIR/libllama.0.dylib"
elif [[ -f "$VENDORED_LLAMA_DIR/libllama.dylib" ]]; then
  LLAMA_DYLIB="$VENDORED_LLAMA_DIR/libllama.dylib"
else
  LLAMA_DYLIB="/opt/homebrew/opt/llama.cpp/lib/libllama.0.dylib"
fi

cd "$ROOT_DIR"

if [[ -z "$CODESIGN_IDENTITY" ]]; then
  CODESIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Apple Development/ { print $2; exit }')"
fi
if [[ -z "$CODESIGN_IDENTITY" ]]; then
  CODESIGN_IDENTITY="-"
  echo "No code-signing identity found; using ad-hoc signing. macOS may ask for permissions after each rebuild." >&2
else
  echo "Signing with: $CODESIGN_IDENTITY"
fi

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  pkill -x "$APP_NAME" || true
  sleep 0.3
fi

swift build

mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources" "$FRAMEWORKS_DIR"
cp ".build/debug/$PRODUCT_NAME" "$EXECUTABLE"
chmod +x "$EXECUTABLE"

DYLIBS=()

contains_dylib() {
  local candidate="$1"
  local existing
  [[ "${#DYLIBS[@]}" -gt 0 ]] || return 1
  for existing in "${DYLIBS[@]}"; do
    [[ "$existing" == "$candidate" ]] && return 0
  done
  return 1
}

add_dylib() {
  local source="$1"

  [[ "$source" == /opt/homebrew/* || "$source" == "$ROOT_DIR"/.vendor/* ]] || return 0
  if [[ ! -f "$source" ]]; then
    echo "Missing required dylib: $source" >&2
    exit 1
  fi
  contains_dylib "$source" || DYLIBS+=("$source")
}

resolve_rpath_dependency() {
  local dependency="$1"
  local loader="$2"
  local name
  name="$(basename "$dependency")"

  local candidate
  for candidate in \
    "$(dirname "$loader")/$name" \
    "$VENDORED_LLAMA_DIR/$name" \
    "/opt/homebrew/lib/$name" \
    "/opt/homebrew/opt/llama.cpp/lib/$name" \
    "/opt/homebrew/opt/ggml/lib/$name"; do
    if [[ -f "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done

  return 1
}

discover_dylibs() {
  add_dylib "$LLAMA_DYLIB"

  local index=0
  while [[ "$index" -lt "${#DYLIBS[@]}" ]]; do
    local loader="${DYLIBS[$index]}"
    local dependency
    while IFS= read -r dependency; do
      if [[ "$dependency" == /opt/homebrew/* ]]; then
        add_dylib "$dependency"
      elif [[ "$dependency" == @rpath/* ]]; then
        local resolved
        if resolved="$(resolve_rpath_dependency "$dependency" "$loader")"; then
          add_dylib "$resolved"
        fi
      fi
    done < <(otool -L "$loader" | awk 'NR > 1 { print $1 }')
    index=$((index + 1))
  done
}

copy_dylib() {
  local source="$1"
  local name
  name="$(basename "$source")"

  if [[ ! -f "$source" ]]; then
    echo "Missing required dylib: $source" >&2
    exit 1
  fi

  cp "$source" "$FRAMEWORKS_DIR/$name"
  chmod 755 "$FRAMEWORKS_DIR/$name"
}

discover_dylibs

for dylib in "${DYLIBS[@]}"; do
  copy_dylib "$dylib"
done

/usr/bin/codesign --remove-signature "$EXECUTABLE" 2>/dev/null || true

for dylib in "${DYLIBS[@]}"; do
  bundled="$FRAMEWORKS_DIR/$(basename "$dylib")"
  /usr/bin/codesign --remove-signature "$bundled" 2>/dev/null || true
  /usr/bin/install_name_tool -id "@rpath/$(basename "$dylib")" "$bundled"
done

/usr/bin/install_name_tool -add_rpath "@executable_path/../Frameworks" "$EXECUTABLE" 2>/dev/null || true

rewrite_load_paths() {
  local binary="$1"
  local original
  for original in "${DYLIBS[@]}"; do
    /usr/bin/install_name_tool -change "$original" "@rpath/$(basename "$original")" "$binary" 2>/dev/null || true
    /usr/bin/install_name_tool -change "@rpath/$(basename "$original")" "@rpath/$(basename "$original")" "$binary" 2>/dev/null || true
  done
}

rewrite_load_paths "$EXECUTABLE"
for dylib in "${DYLIBS[@]}"; do
  rewrite_load_paths "$FRAMEWORKS_DIR/$(basename "$dylib")"
done

/usr/bin/plutil -create xml1 "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleIdentifier -string "local.typist.app" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleName -string "$APP_NAME" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleDisplayName -string "$APP_NAME" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleExecutable -string "$APP_NAME" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundlePackageType -string "APPL" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleVersion -string "1" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert CFBundleShortVersionString -string "0.1.0" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert LSMinimumSystemVersion -string "14.0" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert LSUIElement -bool YES "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert NSPrincipalClass -string "NSApplication" "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert NSHighResolutionCapable -bool YES "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert NSScreenCaptureUsageDescription -string "LocalTypist can optionally read visible text from the current app window locally to improve autocomplete context." "$BUNDLE/Contents/Info.plist"
/usr/bin/plutil -insert NSInputMonitoringUsageDescription -string "LocalTypist uses keyboard monitoring locally so Tab can accept suggestions while you type in other apps." "$BUNDLE/Contents/Info.plist"

for dylib in "${DYLIBS[@]}"; do
  /usr/bin/codesign --force --timestamp=none --sign "$CODESIGN_IDENTITY" "$FRAMEWORKS_DIR/$(basename "$dylib")" >/dev/null 2>&1
done
/usr/bin/codesign --force --timestamp=none --sign "$CODESIGN_IDENTITY" "$EXECUTABLE" >/dev/null 2>&1
/usr/bin/codesign --force --deep --timestamp=none --sign "$CODESIGN_IDENTITY" "$BUNDLE" >/dev/null 2>&1

if otool -L "$EXECUTABLE" "$FRAMEWORKS_DIR"/*.dylib | grep -q "/opt/homebrew/"; then
  echo "Bundled app still contains Homebrew load paths." >&2
  otool -L "$EXECUTABLE" "$FRAMEWORKS_DIR"/*.dylib | grep "/opt/homebrew/" >&2
  exit 1
fi

rm -rf "$APPLICATIONS_BUNDLE"
/usr/bin/ditto "$BUNDLE" "$APPLICATIONS_BUNDLE"

/usr/bin/open -n "$APPLICATIONS_BUNDLE"

if [[ "${1:-}" == "--verify" ]]; then
  sleep 1
  pgrep -x "$APP_NAME" >/dev/null
  echo "$APP_NAME launched from $APPLICATIONS_BUNDLE"
fi

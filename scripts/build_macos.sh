#!/usr/bin/env bash
set -euo pipefail

# Builds QuickDrop for macOS (Release) and packages both a drag-to-Applications
# DMG and a ZIP archive suitable for sharing across Apple Silicon and Intel Macs.

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: scripts/build_macos.sh must be run on macOS (detected: $(uname -s))." >&2
  echo "Tip: Run the GitHub Actions workflow '.github/workflows/build_macos.yml' to build on macos-latest from Windows." >&2
  exit 1
fi

for cmd in flutter xcodebuild pod hdiutil ditto; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required tool '$cmd' not found in PATH." >&2
    exit 1
  fi
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build/macos"
RELEASE_DIR="$BUILD_DIR/Build/Products/Release"
APP_BUNDLE="$RELEASE_DIR/QuickDrop.app"
DMG_PATH="$BUILD_DIR/QuickDrop-macOS.dmg"
ZIP_PATH="$BUILD_DIR/QuickDrop-macOS.zip"
STAGE_DIR="$BUILD_DIR/dmg_stage"

RUN_TESTS=true
for arg in "$@"; do
  case "$arg" in
    --skip-tests)
      RUN_TESTS=false
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--skip-tests]" >&2
      exit 1
      ;;
  esac
done

cd "$PROJECT_ROOT"

echo "=== Fetching Flutter dependencies ==="
flutter pub get

if [[ "$RUN_TESTS" == "true" ]]; then
  echo "=== Running analyzer and tests ==="
  flutter analyze
  flutter test
fi

echo "=== Building QuickDrop.app (Release) ==="
flutter build macos --release

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: expected app bundle not found at $APP_BUNDLE" >&2
  exit 1
fi

echo "=== Packaging QuickDrop-macOS.dmg ==="
rm -rf "$STAGE_DIR" "$DMG_PATH" "$ZIP_PATH"
mkdir -p "$STAGE_DIR"
ditto "$APP_BUNDLE" "$STAGE_DIR/QuickDrop.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/README-macOS.txt" <<'EOF'
QuickDrop for macOS
===================

1. Drag QuickDrop.app into your Applications folder.
2. First launch (unsigned build): Right-click QuickDrop.app in Applications,
   choose "Open", and click "Open" again in the Gatekeeper dialog.
   (If macOS still blocks it, run in Terminal:
     xattr -cr /Applications/QuickDrop.app )
3. When prompted for Local Network access, click "Allow" so QuickDrop can
   discover nearby Android, Windows, and Mac devices on your Wi-Fi network.
4. Received files are automatically saved to:
     ~/Downloads/QuickDrop
   (You can change your device name and save folder in the Settings tab.)
EOF

hdiutil create \
  -volname "QuickDrop" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "=== Packaging QuickDrop-macOS.zip ==="
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

rm -rf "$STAGE_DIR"

echo ""
echo "Built macOS artifacts:"
echo "  App bundle : $APP_BUNDLE"
echo "  DMG        : $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
echo "  ZIP        : $ZIP_PATH ($(du -h "$ZIP_PATH" | cut -f1))"


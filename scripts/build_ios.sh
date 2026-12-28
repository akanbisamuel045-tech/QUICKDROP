#!/usr/bin/env bash
set -euo pipefail

# Builds QuickDrop for iPhone/iPad (iOS 14.0+, Release unsigned) and packages
# an unsigned IPA archive (build/ios/QuickDrop-iOS-unsigned.ipa) suitable for
# re-signing via Xcode, AltStore, or SideStore. Optionally builds a Simulator app.

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: scripts/build_ios.sh must be run on macOS (detected: $(uname -s))." >&2
  echo "Tip: Run the GitHub Actions workflow '.github/workflows/build_ios.yml' to build on macos-latest from Windows." >&2
  exit 1
fi

for cmd in flutter xcodebuild pod zip; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required tool '$cmd' not found in PATH." >&2
    exit 1
  fi
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build/ios"
DEVICE_APP="$BUILD_DIR/iphoneos/Runner.app"
IPA_PATH="$BUILD_DIR/QuickDrop-iOS-unsigned.ipa"
STAGE_DIR="$BUILD_DIR/ipa_stage"

RUN_TESTS=true
BUILD_SIMULATOR=false
for arg in "$@"; do
  case "$arg" in
    --skip-tests)
      RUN_TESTS=false
      ;;
    --simulator)
      BUILD_SIMULATOR=true
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--skip-tests] [--simulator]" >&2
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

echo "=== Building QuickDrop for iOS (Release, unsigned) ==="
flutter build ios --release --no-codesign

if [[ ! -d "$DEVICE_APP" ]]; then
  echo "Error: expected iOS app bundle not found at $DEVICE_APP" >&2
  exit 1
fi

echo "=== Packaging QuickDrop-iOS-unsigned.ipa ==="
rm -rf "$STAGE_DIR" "$IPA_PATH"
mkdir -p "$STAGE_DIR/Payload"
cp -R "$DEVICE_APP" "$STAGE_DIR/Payload/Runner.app"

(
  cd "$STAGE_DIR"
  zip -qry "$IPA_PATH" Payload
)

rm -rf "$STAGE_DIR"

if [[ "$BUILD_SIMULATOR" == "true" ]]; then
  echo "=== Building QuickDrop for iOS Simulator (Debug) ==="
  flutter build ios --simulator --debug
fi

echo ""
echo "Built iOS artifacts:"
echo "  App bundle : $DEVICE_APP"
echo "  IPA        : $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1))"
if [[ "$BUILD_SIMULATOR" == "true" ]]; then
  echo "  Simulator  : $BUILD_DIR/iphonesimulator/Runner.app"
fi
echo ""
echo "Signing note:"
echo "  This IPA is unsigned (--no-codesign). To install on an iPhone/iPad:"
echo "    - Re-sign and install via AltStore / SideStore / Sideloadly, OR"
echo "    - Open ios/Runner.xcworkspace in Xcode, choose your Team under"
echo "      Signing & Capabilities, select your iPhone, and press Run."


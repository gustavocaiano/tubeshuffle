#!/usr/bin/env bash
# Clean previous local builds, build a fresh Release TubeShuffle.app from the
# current checkout, replace the installed app in /Applications, and launch it.
# Local libraries, preferences, and Keychain credentials are never deleted.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
macos_dir="$(cd "$script_dir/.." && pwd)"
repo_root="$(cd "$macos_dir/.." && pwd)"

install_dir="/Applications"
sign_identity="-"
run_tests=1
open_after=1
clean_derived_data=1

usage() {
  cat <<'EOF'
Usage: ./macos/scripts/dev-install.sh [options]

Builds a fresh Release TubeShuffle.app from this checkout, cleans old local
build artifacts, replaces the installed TubeShuffle.app, and launches it.
Your local library folder, preferences, and Keychain items are preserved.

Options:
  --skip-tests           Skip xcodebuild tests for a faster rebuild
  --no-open              Do not launch TubeShuffle after installing
  --keep-derived-data    Keep Xcode's ~/Library/Developer/Xcode/DerivedData/TubeShuffle-*
  --dest <dir>           Install directory (default: /Applications)
  --sign <identity>      codesign identity (default: "-" for ad-hoc signing)
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-tests)
      run_tests=0
      shift
      ;;
    --no-open)
      open_after=0
      shift
      ;;
    --keep-derived-data)
      clean_derived_data=0
      shift
      ;;
    --dest)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Error: --dest requires a directory path." >&2
        exit 1
      fi
      install_dir="$2"
      shift 2
      ;;
    --sign)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Error: --sign requires a signing identity." >&2
        exit 1
      fi
      sign_identity="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: dev-install.sh must be run on macOS." >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "Error: xcodebuild was not found. Install Xcode command line tools first." >&2
  exit 1
fi

mkdir -p "$install_dir"
if [[ ! -w "$install_dir" ]]; then
  echo "Error: cannot write to '$install_dir'. Try --dest \"\$HOME/Applications\" or check permissions." >&2
  exit 1
fi

target_app="${install_dir%/}/TubeShuffle.app"
build_root="$repo_root/build"
staging_dir=""

cleanup() {
  if [[ -n "$staging_dir" && -d "$staging_dir" ]]; then
    rm -rf "$staging_dir"
  fi
}
trap cleanup EXIT

echo "==> Closing any running TubeShuffle instance..."
osascript -e 'tell application id "com.tubeshuffle.playbacklab" to quit' >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ! pgrep -x "TubeShuffle" >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done
if pgrep -x "TubeShuffle" >/dev/null 2>&1; then
  echo "Error: TubeShuffle is still running. Quit it manually and rerun dev-install.sh." >&2
  exit 1
fi

echo "==> Cleaning previous local build artifacts..."
mkdir -p "$build_root"
rm -rf "$build_root"/tubeshuffle-delivery-* "$build_root"/dev-install-*
if [[ "$clean_derived_data" -eq 1 && -d "$HOME/Library/Developer/Xcode/DerivedData" ]]; then
  rm -rf "$HOME/Library/Developer/Xcode/DerivedData"/TubeShuffle-*
fi

staging_dir="$(mktemp -d "$build_root/dev-install-XXXXXX")"
chmod 700 "$staging_dir"
derived_dir="$staging_dir/derived"
packages_dir="$staging_dir/packages"
staged_app="$staging_dir/TubeShuffle.app"

xcode_common=(
  -project "$macos_dir/TubeShuffle.xcodeproj"
  -scheme TubeShuffle
  -destination "platform=macOS,arch=arm64"
  -derivedDataPath "$derived_dir"
  -clonedSourcePackagesDirPath "$packages_dir"
  -onlyUsePackageVersionsFromResolvedFile
  ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO
)

if [[ "$run_tests" -eq 1 ]]; then
  echo "==> Running native tests (use --skip-tests for a faster rebuild)..."
  xcodebuild "${xcode_common[@]}" -configuration Debug test
fi

echo "==> Building Release TubeShuffle.app..."
xcodebuild "${xcode_common[@]}" -configuration Release build

built_app="$derived_dir/Build/Products/Release/TubeShuffle.app"
if [[ ! -d "$built_app" ]]; then
  echo "Error: expected build output not found at '$built_app'." >&2
  exit 1
fi

echo "==> Signing TubeShuffle.app (identity: $sign_identity)..."
ditto "$built_app" "$staged_app"
codesign_args=(
  --force
  --sign "$sign_identity"
  --options runtime
  --entitlements "$macos_dir/TubeShuffle/Resources/TubeShuffle.entitlements"
)
if [[ "$sign_identity" == "-" ]]; then
  codesign_args+=(--timestamp=none)
fi
codesign "${codesign_args[@]}" "$staged_app"
codesign --verify --deep --strict "$staged_app"

echo "==> Installing to $target_app..."
rm -rf "$target_app"
ditto "$staged_app" "$target_app"

echo "==> Done! Installed fresh TubeShuffle.app at $target_app."
if [[ "$open_after" -eq 1 ]]; then
  open "$target_app"
fi

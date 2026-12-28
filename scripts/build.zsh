#!/bin/zsh
# Build AlbumMint.app from the Swift package, codesign with sandbox
# entitlements, and install to ~/Applications/AlbumMint.app.
#
# Usage: scripts/build.zsh [--debug] [--no-install] [--launch]
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
DIST_DIR="${ROOT_DIR}/dist"
APP_PATH="${DIST_DIR}/AlbumMint.app"
INSTALL_PATH="${HOME}/Applications/AlbumMint.app"
ICON_PATH="${DIST_DIR}/AppIcon.icns"
ENTITLEMENTS_PATH="${SCRIPT_DIR}/AlbumMint.entitlements"

BUILD_CONFIG="release"
LAUNCH_AFTER=0
INSTALL=1

for arg in "$@"; do
    case "$arg" in
        --debug)
            BUILD_CONFIG="debug"
            ;;
        --no-install)
            INSTALL=0
            ;;
        --launch)
            LAUNCH_AFTER=1
            ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--debug] [--no-install] [--launch]" >&2
            exit 2
            ;;
    esac
done

fail() {
    echo "error: $*" >&2
    exit 1
}

[[ -f "${ENTITLEMENTS_PATH}" ]] || fail "Missing entitlements file: ${ENTITLEMENTS_PATH}"

# 1. Generate Concept A app icon reproducibly.
"${SCRIPT_DIR}/make_app_icon.zsh" "${ICON_PATH}"

# 2. Build SwiftPM executable target (arm64).
SWIFT_FLAGS=(-c "${BUILD_CONFIG}" --arch arm64)
BUILD_LOG="$(mktemp "${TMPDIR:-/tmp}/albummint-build.XXXXXX")"
trap 'rm -f "${BUILD_LOG}"' EXIT

build_ok=0
for attempt in 1 2 3; do
    if ( cd "${ROOT_DIR}" && swift build "${SWIFT_FLAGS[@]}" ) >"${BUILD_LOG}" 2>&1; then
        build_ok=1
        break
    fi
    if /usr/bin/grep -q 'TestingMacros.*could not be found' "${BUILD_LOG}" && (( attempt < 3 )); then
        echo "note: macro-plugin flake on attempt ${attempt} — retrying"
        continue
    fi
    cat "${BUILD_LOG}" >&2
    fail "swift build (${BUILD_CONFIG}) failed"
done
(( build_ok == 1 )) || fail "swift build (${BUILD_CONFIG}) failed"
/usr/bin/grep -E 'warning:' "${BUILD_LOG}" | /usr/bin/grep -v 'ld: warning: search path' || true

BIN_DIR="$(cd "${ROOT_DIR}" && swift build "${SWIFT_FLAGS[@]}" --show-bin-path)"
BINARY="${BIN_DIR}/AlbumMint"
[[ -x "${BINARY}" ]] || fail "Built executable missing at ${BINARY}"

# 3. Assemble dist/AlbumMint.app bundle.
rm -rf "${APP_PATH}"
mkdir -p "${APP_PATH}/Contents/MacOS" "${APP_PATH}/Contents/Resources"

cp "${BINARY}" "${APP_PATH}/Contents/MacOS/AlbumMint"
cp "${ICON_PATH}" "${APP_PATH}/Contents/Resources/AppIcon.icns"

cat > "${APP_PATH}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>AlbumMint</string>
    <key>CFBundleDisplayName</key>
    <string>AlbumMint</string>
    <key>CFBundleIdentifier</key>
    <string>com.balzana.AlbumMint</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleExecutable</key>
    <string>AlbumMint</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>AlbumMint reads photo dates, locations, and media metadata to preview filter matches and non-destructively creates or appends to albums you confirm.</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
</dict>
</plist>
PLIST

# Native bundle localization also covers the system Photos access prompt.
RESOURCE_BUNDLE="${BIN_DIR}/AlbumMint_AlbumMintCore.bundle"
for language in en pt-BR fr es; do
    # SwiftPM lowercases localization names on some toolchains.
    source_dir="$(/usr/bin/find "${RESOURCE_BUNDLE}" -type d -iname "${language}.lproj" -print -quit)"
    [[ -n "$source_dir" ]] || fail "Missing $language resources"
    /usr/bin/plutil -lint -s "$source_dir"/{Localizable,InfoPlist}.strings
    /usr/bin/ditto "$source_dir" "${APP_PATH}/Contents/Resources/${language}.lproj"
done

# 4. Ad-hoc codesign with App Sandbox + Photos + Network Client entitlements.
/usr/bin/codesign --force --sign - --entitlements "${ENTITLEMENTS_PATH}" "${APP_PATH}" >/dev/null 2>&1 \
    || fail "codesign failed"
/usr/bin/codesign --verify --deep --strict "${APP_PATH}" >/dev/null 2>&1 \
    || fail "codesign verification failed on ${APP_PATH}"

# 5. Install only after validating the staged bundle.
"${SCRIPT_DIR}/audit.zsh" --audit-app "${APP_PATH}"
if (( INSTALL == 0 )); then
    echo "Built ${APP_PATH} (${BUILD_CONFIG}, sandboxed)."
    if (( LAUNCH_AFTER == 1 )); then
        open -n "${APP_PATH}" --args --demo
    fi
    exit 0
fi
if /usr/bin/pgrep -x AlbumMint >/dev/null; then
    fail "AlbumMint is running. The new build is available at ${APP_PATH}."
fi
mkdir -p "${HOME}/Applications"
rm -rf "${INSTALL_PATH}"
/usr/bin/ditto "${APP_PATH}" "${INSTALL_PATH}"
/usr/bin/codesign --verify --deep --strict "${INSTALL_PATH}" >/dev/null 2>&1 \
    || fail "codesign verification failed on ${INSTALL_PATH}"

BIN_SIZE="$(/usr/bin/du -h "${INSTALL_PATH}/Contents/MacOS/AlbumMint" | /usr/bin/cut -f1)"
ARCHS="$(/usr/bin/lipo -archs "${INSTALL_PATH}/Contents/MacOS/AlbumMint")"
echo "Built and installed ${INSTALL_PATH} (${BUILD_CONFIG}, ${ARCHS}, ${BIN_SIZE}, sandboxed)."

if (( LAUNCH_AFTER == 1 )); then
    open -n "${INSTALL_PATH}" --args --demo
    sleep 2
    /usr/bin/pgrep -x AlbumMint >/dev/null || fail "Launched AlbumMint is not running after 2 s"
    echo "Demo launch smoke check: AlbumMint is running."
fi

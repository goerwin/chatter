#!/bin/bash
set -euo pipefail

FLOATER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLOATER_BUILD_CONFIGURATION="${1:-release}"
FLOATER_APP_BUNDLE="$FLOATER_ROOT_DIR/build/Floater.app"
FLOATER_LOCAL_SIGNING_IDENTITY="${LOCAL_SIGNING_IDENTITY:-Goerwin Local Code Signing}"
FLOATER_LOCAL_SIGNING_KEYCHAIN="${LOCAL_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/goerwin-signing.keychain-db}"
if [[ "$FLOATER_BUILD_CONFIGURATION" == debug ]]; then
    FLOATER_VERSION=0.0.0
else
    FLOATER_VERSION="${FLOATER_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$FLOATER_ROOT_DIR/Resources/Info.plist")}"
fi
FLOATER_MODULE_CACHE="$FLOATER_ROOT_DIR/.build/module-cache"
FLOATER_SPM_CACHE="$FLOATER_ROOT_DIR/.build/spm-cache"
FLOATER_SPM_CONFIG="$FLOATER_ROOT_DIR/.build/spm-config"
FLOATER_SPM_SECURITY="$FLOATER_ROOT_DIR/.build/spm-security"

if [[ ! "$FLOATER_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "FLOATER_VERSION must be a stable MAJOR.MINOR.PATCH version." >&2
    exit 2
fi

mkdir -p "$FLOATER_MODULE_CACHE" "$FLOATER_SPM_CACHE" "$FLOATER_SPM_CONFIG" "$FLOATER_SPM_SECURITY"
FLOATER_BUILD_BIN_DIR="$(env SWIFTPM_MODULECACHE_OVERRIDE="$FLOATER_MODULE_CACHE" swift build \
    --package-path "$FLOATER_ROOT_DIR" \
    --cache-path "$FLOATER_SPM_CACHE" \
    --config-path "$FLOATER_SPM_CONFIG" \
    --security-path "$FLOATER_SPM_SECURITY" \
    --manifest-cache local \
    --disable-sandbox \
    --configuration "$FLOATER_BUILD_CONFIGURATION" \
    --show-bin-path)"

env SWIFTPM_MODULECACHE_OVERRIDE="$FLOATER_MODULE_CACHE" swift build \
    --package-path "$FLOATER_ROOT_DIR" \
    --cache-path "$FLOATER_SPM_CACHE" \
    --config-path "$FLOATER_SPM_CONFIG" \
    --security-path "$FLOATER_SPM_SECURITY" \
    --manifest-cache local \
    --disable-sandbox \
    --configuration "$FLOATER_BUILD_CONFIGURATION"

rm -rf "$FLOATER_APP_BUNDLE"
mkdir -p "$FLOATER_APP_BUNDLE/Contents/MacOS"
mkdir -p "$FLOATER_APP_BUNDLE/Contents/Resources"
mkdir -p "$FLOATER_APP_BUNDLE/Contents/Frameworks"
FLOATER_SPARKLE_FRAMEWORK="$FLOATER_ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$FLOATER_SPARKLE_FRAMEWORK" "$FLOATER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
cp "$FLOATER_BUILD_BIN_DIR/Floater" "$FLOATER_APP_BUNDLE/Contents/MacOS/Floater"
while IFS= read -r rpath; do
    if [[ "$rpath" == /* ]]; then
        /usr/bin/install_name_tool -delete_rpath "$rpath" "$FLOATER_APP_BUNDLE/Contents/MacOS/Floater"
    fi
done < <(/usr/bin/otool -l "$FLOATER_APP_BUNDLE/Contents/MacOS/Floater" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }')
cp "$FLOATER_BUILD_BIN_DIR/FloaterCLI" "$FLOATER_APP_BUNDLE/Contents/MacOS/floater-cli"
cp "$FLOATER_ROOT_DIR/Resources/Info.plist" "$FLOATER_APP_BUNDLE/Contents/Info.plist"
cp "$FLOATER_ROOT_DIR/Resources/Generated/Floater.icns" "$FLOATER_APP_BUNDLE/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $FLOATER_VERSION" "$FLOATER_APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $FLOATER_VERSION" "$FLOATER_APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$FLOATER_APP_BUNDLE/Contents/PkgInfo"

# Prints the SHA-1 of the self-signed local identity (see README), if present.
# It isn't trusted by Apple, so it's missing from `find-identity -v`.
find_local_identity() {
    local identities line hash
    [[ -f "$FLOATER_LOCAL_SIGNING_KEYCHAIN" ]] || return 0
    # Its keychain has an empty password and locks again after a restart.
    /usr/bin/security unlock-keychain -p "" "$FLOATER_LOCAL_SIGNING_KEYCHAIN" || return 0
    identities="$(/usr/bin/security find-identity -p codesigning "$FLOATER_LOCAL_SIGNING_KEYCHAIN" 2>/dev/null)" || true
    while IFS= read -r line; do
        if [[ "$line" == *"\"$FLOATER_LOCAL_SIGNING_IDENTITY\""* ]]; then
            read -r _ hash _ <<<"$line"
            printf '%s\n' "$hash"
            return
        fi
    done <<<"$identities"
}

verify_signing_certificate() {
    local certificate_dir result=0
    certificate_dir="$(mktemp -d "${TMPDIR:-/tmp}/floater-signing.XXXXXX")" || return
    (
        cd "$certificate_dir" || exit
        /usr/bin/codesign --display --extract-certificates "$FLOATER_APP_BUNDLE" >/dev/null 2>&1
    ) && [[ -f "$certificate_dir/codesign0" ]] \
        && /usr/bin/security verify-cert -p codeSign -R ocsp -c "$certificate_dir/codesign0" || result=$?
    rm -rf "$certificate_dir"
    if [[ "$result" -ne 0 ]]; then
        printf 'Signing certificate is unavailable or not trusted.\n' >&2
    fi
    return "$result"
}

if [[ "$FLOATER_BUILD_CONFIGURATION" != debug && -n "${CODE_SIGNING_IDENTITY:-}" ]]; then
    FLOATER_EMBEDDED_SPARKLE="$FLOATER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework/Versions/B"
    for component in XPCServices/Installer.xpc XPCServices/Downloader.xpc Updater.app Autoupdate; do
        /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$FLOATER_EMBEDDED_SPARKLE/$component"
    done
    /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$FLOATER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
    /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$FLOATER_APP_BUNDLE/Contents/MacOS/floater-cli"
    /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$FLOATER_APP_BUNDLE"
    verify_signing_certificate
elif [[ -n "${CODE_SIGNING_IDENTITY:-}" ]]; then
    /usr/bin/codesign --force --sign "$CODE_SIGNING_IDENTITY" "$FLOATER_APP_BUNDLE"
    verify_signing_certificate
    printf 'Signed with %s\n' "$CODE_SIGNING_IDENTITY"
else
    # Ad-hoc signatures change with every build, which drops the app's
    # Accessibility permission. The local identity keeps it.
    FLOATER_LOCAL_IDENTITY_HASH="$(find_local_identity)"
    if [[ -n "$FLOATER_LOCAL_IDENTITY_HASH" ]]; then
        /usr/bin/codesign --force --sign "$FLOATER_LOCAL_IDENTITY_HASH" "$FLOATER_APP_BUNDLE"
        printf 'Signed with local identity %s\n' "$FLOATER_LOCAL_SIGNING_IDENTITY"
    else
        /usr/bin/codesign --force --sign - "$FLOATER_APP_BUNDLE"
        printf 'No "%s" identity found; signed ad-hoc.\n' "$FLOATER_LOCAL_SIGNING_IDENTITY"
    fi
fi

/usr/bin/codesign --verify --deep --strict --verbose=2 "$FLOATER_APP_BUNDLE"
printf 'Built %s\n' "$FLOATER_APP_BUNDLE"

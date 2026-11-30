#!/bin/bash
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CHATTER_BUILD_CONFIGURATION="${1:-release}"
CHATTER_APP_BUNDLE="$CHATTER_ROOT_DIR/.build/app/Chatter.app"
CHATTER_LOCAL_SIGNING_IDENTITY="${LOCAL_SIGNING_IDENTITY:-Goerwin Local Code Signing}"
CHATTER_LOCAL_SIGNING_KEYCHAIN="${LOCAL_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/goerwin-signing.keychain-db}"
if [[ "$CHATTER_BUILD_CONFIGURATION" == debug ]]; then
    CHATTER_VERSION=0.0.0
else
    CHATTER_VERSION="${CHATTER_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$CHATTER_ROOT_DIR/Resources/Info.plist")}"
fi
CHATTER_MODULE_CACHE="$CHATTER_ROOT_DIR/.build/module-cache"
CHATTER_SPM_CACHE="$CHATTER_ROOT_DIR/.build/spm-cache"
CHATTER_SPM_CONFIG="$CHATTER_ROOT_DIR/.build/spm-config"
CHATTER_SPM_SECURITY="$CHATTER_ROOT_DIR/.build/spm-security"

if [[ ! "$CHATTER_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "CHATTER_VERSION must be a stable MAJOR.MINOR.PATCH version." >&2
    exit 2
fi

mkdir -p "$CHATTER_MODULE_CACHE" "$CHATTER_SPM_CACHE" "$CHATTER_SPM_CONFIG" "$CHATTER_SPM_SECURITY"
CHATTER_BUILD_BIN_DIR="$(env SWIFTPM_MODULECACHE_OVERRIDE="$CHATTER_MODULE_CACHE" swift build \
    --package-path "$CHATTER_ROOT_DIR" \
    --cache-path "$CHATTER_SPM_CACHE" \
    --config-path "$CHATTER_SPM_CONFIG" \
    --security-path "$CHATTER_SPM_SECURITY" \
    --manifest-cache local \
    --disable-sandbox \
    --configuration "$CHATTER_BUILD_CONFIGURATION" \
    --show-bin-path)"

env SWIFTPM_MODULECACHE_OVERRIDE="$CHATTER_MODULE_CACHE" swift build \
    --package-path "$CHATTER_ROOT_DIR" \
    --cache-path "$CHATTER_SPM_CACHE" \
    --config-path "$CHATTER_SPM_CONFIG" \
    --security-path "$CHATTER_SPM_SECURITY" \
    --manifest-cache local \
    --disable-sandbox \
    --configuration "$CHATTER_BUILD_CONFIGURATION"

rm -rf "$CHATTER_APP_BUNDLE"
mkdir -p "$CHATTER_APP_BUNDLE/Contents/MacOS"
mkdir -p "$CHATTER_APP_BUNDLE/Contents/Resources"
mkdir -p "$CHATTER_APP_BUNDLE/Contents/Frameworks"
CHATTER_SPARKLE_FRAMEWORK="$CHATTER_ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$CHATTER_SPARKLE_FRAMEWORK" "$CHATTER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
cp "$CHATTER_BUILD_BIN_DIR/Chatter" "$CHATTER_APP_BUNDLE/Contents/MacOS/Chatter"
while IFS= read -r rpath; do
    if [[ "$rpath" == /* ]]; then
        /usr/bin/install_name_tool -delete_rpath "$rpath" "$CHATTER_APP_BUNDLE/Contents/MacOS/Chatter"
    fi
done < <(/usr/bin/otool -l "$CHATTER_APP_BUNDLE/Contents/MacOS/Chatter" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }')
cp "$CHATTER_ROOT_DIR/Resources/Info.plist" "$CHATTER_APP_BUNDLE/Contents/Info.plist"
cp "$CHATTER_ROOT_DIR/Resources/Generated/Chatter.icns" "$CHATTER_APP_BUNDLE/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $CHATTER_VERSION" "$CHATTER_APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $CHATTER_VERSION" "$CHATTER_APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$CHATTER_APP_BUNDLE/Contents/PkgInfo"

# Prints the SHA-1 of the self-signed local identity (see README), if present.
# It isn't trusted by Apple, so it's missing from `find-identity -v`.
find_local_identity() {
    local identities line hash
    [[ -f "$CHATTER_LOCAL_SIGNING_KEYCHAIN" ]] || return 0
    # Its keychain has an empty password and locks again after a restart.
    /usr/bin/security unlock-keychain -p "" "$CHATTER_LOCAL_SIGNING_KEYCHAIN" || return 0
    identities="$(/usr/bin/security find-identity -p codesigning "$CHATTER_LOCAL_SIGNING_KEYCHAIN" 2>/dev/null)" || true
    while IFS= read -r line; do
        if [[ "$line" == *"\"$CHATTER_LOCAL_SIGNING_IDENTITY\""* ]]; then
            read -r _ hash _ <<<"$line"
            printf '%s\n' "$hash"
            return
        fi
    done <<<"$identities"
}

verify_signing_certificate() {
    local certificate_dir result=0
    certificate_dir="$(mktemp -d "${TMPDIR:-/tmp}/chatter-signing.XXXXXX")" || return
    (
        cd "$certificate_dir" || exit
        /usr/bin/codesign --display --extract-certificates "$CHATTER_APP_BUNDLE" >/dev/null 2>&1
    ) && [[ -f "$certificate_dir/codesign0" ]] \
        && /usr/bin/security verify-cert -p codeSign -R ocsp -c "$certificate_dir/codesign0" || result=$?
    rm -rf "$certificate_dir"
    if [[ "$result" -ne 0 ]]; then
        printf 'Signing certificate is unavailable or not trusted.\n' >&2
    fi
    return "$result"
}

if [[ "$CHATTER_BUILD_CONFIGURATION" != debug && -n "${CODE_SIGNING_IDENTITY:-}" ]]; then
    CHATTER_EMBEDDED_SPARKLE="$CHATTER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework/Versions/B"
    for component in XPCServices/Installer.xpc XPCServices/Downloader.xpc Updater.app Autoupdate; do
        /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$CHATTER_EMBEDDED_SPARKLE/$component"
    done
    /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$CHATTER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
    /usr/bin/codesign --force --options runtime --timestamp --sign "$CODE_SIGNING_IDENTITY" "$CHATTER_APP_BUNDLE"
    verify_signing_certificate
elif [[ -n "${CODE_SIGNING_IDENTITY:-}" ]]; then
    /usr/bin/codesign --force --sign "$CODE_SIGNING_IDENTITY" "$CHATTER_APP_BUNDLE"
    verify_signing_certificate
    printf 'Signed with %s\n' "$CODE_SIGNING_IDENTITY"
else
    # Ad-hoc signatures change with every build, which drops the app's
    # Accessibility permission. The local identity keeps it.
    CHATTER_LOCAL_IDENTITY_HASH="$(find_local_identity)"
    if [[ -n "$CHATTER_LOCAL_IDENTITY_HASH" ]]; then
        /usr/bin/codesign --force --sign "$CHATTER_LOCAL_IDENTITY_HASH" "$CHATTER_APP_BUNDLE"
        printf 'Signed with local identity %s\n' "$CHATTER_LOCAL_SIGNING_IDENTITY"
    else
        /usr/bin/codesign --force --sign - "$CHATTER_APP_BUNDLE"
        printf 'No "%s" identity found; signed ad-hoc.\n' "$CHATTER_LOCAL_SIGNING_IDENTITY"
    fi
fi

/usr/bin/codesign --verify --deep --strict --verbose=2 "$CHATTER_APP_BUNDLE"
printf 'Built %s\n' "$CHATTER_APP_BUNDLE"

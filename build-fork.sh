#!/bin/bash

# FluidVoice Fork Release Build Script
# Builds an optimized Release app ("FluidVoice Fork.app") with an isolated
# bundle identifier (com.FluidApp.app.fork) so it can coexist alongside the
# upstream/vendor FluidVoice.app without sharing preferences or TCC permissions.
#
# Usage:
#   ./build-fork.sh             # signed Release build (requires Apple Development cert)
#   ./build-fork.sh unsigned    # unsigned Release build (fallback)

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
SIGNING_MODE="${1:-signed}"
DERIVED_DATA_PATH="${FLUIDVOICE_DERIVED_DATA_PATH:-${PROJECT_DIR}/DerivedData}"
FORK_APP_NAME="${FLUIDVOICE_FORK_APP_NAME:-FluidVoice Fork}"
FORK_BUNDLE_ID="${FLUIDVOICE_FORK_BUNDLE_ID:-com.FluidApp.app.fork}"

case "${SIGNING_MODE}" in
    signed|release)
        SIGNING_MODE="signed"
        ;;
    unsigned)
        SIGNING_MODE="unsigned"
        ;;
    *)
        echo "Unknown mode: ${SIGNING_MODE}" >&2
        echo "Usage: ./build-fork.sh [signed|unsigned]" >&2
        exit 1
        ;;
esac

resolve_development_team() {
    local identity
    identity="$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' \
        | awk 'NR == 1 { identity = $0 } END { print identity }')"
    [ -n "${identity}" ] || return 0

    if [ -n "${FLUIDVOICE_DEVELOPMENT_TEAM:-}" ]; then
        printf '%s\n' "${FLUIDVOICE_DEVELOPMENT_TEAM}"
        return
    fi

    security find-certificate -c "${identity}" -p 2>/dev/null \
        | openssl x509 -noout -subject -nameopt RFC2253 2>/dev/null \
        | sed -n 's/.*OU=\([^,]*\).*/\1/p'
}

resolve_development_identity_hash() {
    security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.* \([[:xdigit:]]\{40\}\) "Apple Development:[^"]*".*/\1/p' \
        | awk 'NR == 1 { print; exit }'
}

replace_with_symlink() {
    local path="$1"
    local target="$2"

    if [ -L "${path}" ] || [ -f "${path}" ]; then
        rm -f "${path}"
    elif [ -d "${path}" ]; then
        rm -R "${path}"
    elif [ -e "${path}" ]; then
        echo "Unexpected file type at ${path}" >&2
        return 1
    fi

    ln -s "${target}" "${path}"
}

normalize_ctranscribe_framework() {
    local app_path="$1"
    local ctranscribe_framework="${app_path}/Contents/Frameworks/CTranscribe.framework"
    local ctranscribe_versions="${ctranscribe_framework}/Versions"
    local ctranscribe_version_a="${ctranscribe_versions}/A"
    local ctranscribe_version_a_binary="${ctranscribe_version_a}/CTranscribe"
    local ctranscribe_version_a_resources="${ctranscribe_version_a}/Resources"
    local ctranscribe_current="${ctranscribe_versions}/Current"
    local ctranscribe_root_binary="${ctranscribe_framework}/CTranscribe"
    local ctranscribe_root_resources="${ctranscribe_framework}/Resources"

    if [ ! -d "${ctranscribe_framework}" ]; then
        echo "CTranscribe.framework is missing: ${ctranscribe_framework}" >&2
        exit 1
    fi
    if [ ! -d "${ctranscribe_versions}" ] || [ -L "${ctranscribe_versions}" ]; then
        echo "CTranscribe.framework has no regular Versions directory: ${ctranscribe_versions}" >&2
        exit 1
    fi
    if [ ! -d "${ctranscribe_version_a}" ] || [ -L "${ctranscribe_version_a}" ]; then
        echo "CTranscribe.framework has no regular Versions/A directory: ${ctranscribe_version_a}" >&2
        exit 1
    fi
    if [ ! -f "${ctranscribe_version_a_binary}" ] || [ -L "${ctranscribe_version_a_binary}" ]; then
        echo "CTranscribe.framework Versions/A/CTranscribe is not a regular file: ${ctranscribe_version_a_binary}" >&2
        exit 1
    fi
    if [ ! -d "${ctranscribe_version_a_resources}" ] || [ -L "${ctranscribe_version_a_resources}" ]; then
        echo "CTranscribe.framework Versions/A/Resources is not a regular directory: ${ctranscribe_version_a_resources}" >&2
        exit 1
    fi

    echo "Normalizing CTranscribe.framework layout..."
    replace_with_symlink "${ctranscribe_current}" "A"
    replace_with_symlink "${ctranscribe_root_binary}" "Versions/Current/CTranscribe"
    replace_with_symlink "${ctranscribe_root_resources}" "Versions/Current/Resources"
}

cd "${PROJECT_DIR}"

BUILD_ARGS=(
    -project Fluid.xcodeproj
    -scheme Fluid
    -configuration Release
    -destination 'platform=macOS'
    -derivedDataPath "${DERIVED_DATA_PATH}"
    build
)

SIGNING_IDENTITY_HASH=""
DEVELOPMENT_TEAM=""

if [ "${SIGNING_MODE}" = "signed" ]; then
    SIGNING_IDENTITY_HASH="$(resolve_development_identity_hash)"
    DEVELOPMENT_TEAM="$(resolve_development_team)"

    if [ -z "${DEVELOPMENT_TEAM}" ] || [ -z "${SIGNING_IDENTITY_HASH}" ]; then
        printf >&2 'No valid Apple Development signing identity was found.\n\n'
        cat >&2 <<'EOF'
For stable Accessibility permission across rebuilds, ensure an Apple Development
certificate and the Apple WWDR G3 intermediate certificate are valid in Keychain:
  Xcode > Settings > Accounts > Manage Certificates...

To build an unsigned Release version instead, run:
  ./build-fork.sh unsigned
EOF
        exit 1
    fi

    echo "Building signed Release FluidVoice Fork (team: ${DEVELOPMENT_TEAM})..."
    xcodebuild "${BUILD_ARGS[@]}" DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM}"
else
    echo "Building unsigned Release FluidVoice Fork..."
    xcodebuild "${BUILD_ARGS[@]}" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
fi

RELEASE_PRODUCTS_DIR="${DERIVED_DATA_PATH}/Build/Products/Release"
SOURCE_APP_PATH="${RELEASE_PRODUCTS_DIR}/FluidVoice.app"
FORK_APP_PATH="${RELEASE_PRODUCTS_DIR}/${FORK_APP_NAME}.app"

if [ ! -d "${SOURCE_APP_PATH}" ]; then
    echo "Release build product is missing: ${SOURCE_APP_PATH}" >&2
    exit 1
fi

echo "Packaging ${FORK_APP_NAME}.app (${FORK_BUNDLE_ID})..."
rm -rf "${FORK_APP_PATH}"
ditto "${SOURCE_APP_PATH}" "${FORK_APP_PATH}"

FORK_INFO_PLIST="${FORK_APP_PATH}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName ${FORK_APP_NAME}" "${FORK_INFO_PLIST}"
/usr/libexec/PlistBuddy -c "Set :CFBundleName ${FORK_APP_NAME}" "${FORK_INFO_PLIST}"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${FORK_BUNDLE_ID}" "${FORK_INFO_PLIST}"

normalize_ctranscribe_framework "${FORK_APP_PATH}"

if [ ! -x "${FORK_APP_PATH}/Contents/Helpers/fluidvoice" ]; then
    echo "fluidvoice is missing from the built app: ${FORK_APP_PATH}" >&2
    exit 1
fi
if [ ! -L "${FORK_APP_PATH}/Contents/Helpers/fv-serve" ]; then
    echo "The fv-serve alias is missing from the built app: ${FORK_APP_PATH}" >&2
    exit 1
fi

if [ "${SIGNING_MODE}" = "signed" ]; then
    CT_FRAMEWORK="${FORK_APP_PATH}/Contents/Frameworks/CTranscribe.framework"
    echo "Re-sealing CTranscribe.framework..."
    codesign --force --sign "${SIGNING_IDENTITY_HASH}" \
        --options runtime --timestamp=none \
        --preserve-metadata=identifier,requirements,flags "${CT_FRAMEWORK}"

    ENTITLEMENTS_FILE="$(mktemp -t fluidvoice-fork-entitlements)"
    if ! codesign --display --entitlements :- "${SOURCE_APP_PATH}" > "${ENTITLEMENTS_FILE}" 2>/dev/null; then
        rm -f "${ENTITLEMENTS_FILE}"
        echo "Unable to read app entitlements from ${SOURCE_APP_PATH}" >&2
        exit 1
    fi

    echo "Re-signing ${FORK_APP_NAME}.app with bundle ID ${FORK_BUNDLE_ID}..."
    if [ -s "${ENTITLEMENTS_FILE}" ]; then
        codesign --force --sign "${SIGNING_IDENTITY_HASH}" \
            --options runtime --timestamp=none \
            --preserve-metadata=requirements,flags \
            --entitlements "${ENTITLEMENTS_FILE}" "${FORK_APP_PATH}"
    else
        codesign --force --sign "${SIGNING_IDENTITY_HASH}" \
            --options runtime --timestamp=none \
            --preserve-metadata=requirements,flags "${FORK_APP_PATH}"
    fi
    rm -f "${ENTITLEMENTS_FILE}"

    echo "Verifying signed app..."
    codesign --verify --deep --strict "${FORK_APP_PATH}"
fi

echo "Done! Built: ${FORK_APP_PATH}"

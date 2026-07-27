#!/usr/bin/env bash
set -euo pipefail

PROJECT="Enjoyable.xcodeproj"
SCHEME="Enjoyable"
CONFIG="Release"
DERIVED_DATA="${PWD}/build"
APP_NAME="Enjoyable.app"
OUTPUT_DIR="${DERIVED_DATA}"
PRODUCT_PATH="${DERIVED_DATA}/Build/Products/${CONFIG}/${APP_NAME}"

# Pick a code-signing identity at build time rather than hardcoding one
# in the project (which is machine-specific and shouldn't be committed).
#
# macOS keys Accessibility / Input Monitoring permissions on the app's
# code-signature designated requirement. An ad-hoc signature ("-") is
# keyed on the cdhash, which changes on every build, so the permission
# has to be re-granted each time. A real "Apple Development" identity
# has a stable designated requirement, so the permission persists across
# rebuilds. We therefore sign with one if the keychain has it, and fall
# back to ad-hoc otherwise (still runs, just re-prompts each build).
SIGN_ARGS=()
IDENTITY_LINE="$(security find-identity -v -p codesigning 2>/dev/null \
  | grep "Apple Development:" | head -n1 || true)"

if [[ -n "${IDENTITY_LINE}" ]]; then
  IDENTITY_HASH="$(awk '{print $2}' <<<"${IDENTITY_LINE}")"
  IDENTITY_NAME="$(sed -E 's/^[^"]*"([^"]*)".*/\1/' <<<"${IDENTITY_LINE}")"
  # The team (Organizational Unit) has to match the identity, otherwise
  # xcodebuild rejects the certificate. Read it straight off the cert.
  TEAM="$(security find-certificate -c "${IDENTITY_NAME}" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null \
    | grep -oE 'OU ?= ?[A-Z0-9]+' | head -n1 \
    | grep -oE '[A-Z0-9]+$' || true)"
  echo "Signing with: ${IDENTITY_NAME}"
  SIGN_ARGS+=(
    "CODE_SIGN_STYLE=Manual"
    "CODE_SIGN_IDENTITY=${IDENTITY_HASH}"
  )
  [[ -n "${TEAM}" ]] && SIGN_ARGS+=("DEVELOPMENT_TEAM=${TEAM}")
else
  echo "No Apple Development identity found; signing ad-hoc." \
       "(Accessibility permission will need re-granting each build.)"
  SIGN_ARGS+=("CODE_SIGN_STYLE=Manual" "CODE_SIGN_IDENTITY=-")
fi

echo "Building ${SCHEME} (${CONFIG})..."
xcodebuild \
  -project "${PROJECT}" \
  -scheme "${SCHEME}" \
  -configuration "${CONFIG}" \
  -derivedDataPath "${DERIVED_DATA}" \
  "${SIGN_ARGS[@]}" \
  build

mkdir -p "${OUTPUT_DIR}"

echo "Copying app bundle to ${OUTPUT_DIR}/${APP_NAME}..."
rm -rf "${OUTPUT_DIR}/${APP_NAME}"
ditto "${PRODUCT_PATH}" "${OUTPUT_DIR}/${APP_NAME}"

echo "Done. App available at ${OUTPUT_DIR}/${APP_NAME}"


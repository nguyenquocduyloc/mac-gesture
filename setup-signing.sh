#!/bin/bash
# ============================================================================
# MacGesture — One-time local code-signing setup
# ============================================================================
# Creates a self-signed code-signing certificate in a dedicated keychain.
# Signing every build with the same identity keeps the app's designated
# requirement stable, so macOS Accessibility permission survives rebuilds.
#
# Usage:
#   ./setup-signing.sh
#
# You may see one Keychain / trust prompt; approve it once.
# ============================================================================

set -euo pipefail

CERT_NAME="MacGesture Local Signing"
KEYCHAIN_DIR="${HOME}/Library/Keychains"
KEYCHAIN="${KEYCHAIN_DIR}/macgesture-signing.keychain-db"
KEYCHAIN_PASS="macgesture-local-signing"
P12_PASS="${KEYCHAIN_PASS}"
# Homebrew's OpenSSL writes PKCS#12 files that macOS `security import`
# rejects with "MAC verification failed". Use the system LibreSSL instead.
OPENSSL="/usr/bin/openssl"
[ -x "${OPENSSL}" ] || OPENSSL="$(command -v openssl)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "========================================"
echo "  MacGesture signing setup"
echo "========================================"
echo ""

if security find-identity -v -p codesigning 2>/dev/null | grep -q "${CERT_NAME}"; then
    echo "✅ Identity already exists: ${CERT_NAME}"
    echo "   Nothing to do."
    exit 0
fi

echo "🔐 Creating keychain: ${KEYCHAIN}"
if [ -f "${KEYCHAIN}" ]; then
    security unlock-keychain -p "${KEYCHAIN_PASS}" "${KEYCHAIN}" 2>/dev/null || true
else
    security create-keychain -p "${KEYCHAIN_PASS}" "${KEYCHAIN}"
fi
security set-keychain-settings -lut 21600 "${KEYCHAIN}"
security unlock-keychain -p "${KEYCHAIN_PASS}" "${KEYCHAIN}"

# ── Generate a self-signed code-signing certificate ──
echo "📜 Generating self-signed certificate..."
cat > "${TMP_DIR}/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = ${CERT_NAME}

[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

${OPENSSL} req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "${TMP_DIR}/key.pem" \
    -out "${TMP_DIR}/cert.pem" \
    -config "${TMP_DIR}/openssl.cnf" >/dev/null 2>&1

${OPENSSL} pkcs12 -export \
    -inkey "${TMP_DIR}/key.pem" \
    -in "${TMP_DIR}/cert.pem" \
    -out "${TMP_DIR}/identity.p12" \
    -passout "pass:${P12_PASS}" >/dev/null 2>&1

echo "📥 Importing identity into the keychain..."
security import "${TMP_DIR}/identity.p12" \
    -k "${KEYCHAIN}" \
    -P "${P12_PASS}" \
    -T /usr/bin/codesign \
    -T /usr/bin/security >/dev/null

# Allow codesign to use the private key without an interactive prompt.
security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s -k "${KEYCHAIN_PASS}" "${KEYCHAIN}" >/dev/null 2>&1 || true

# ── Trust the certificate for code signing (user domain) ──
echo "🤝 Trusting certificate for code signing..."
if ! security add-trusted-cert \
        -r trustRoot \
        -p codeSign \
        -k "${KEYCHAIN}" \
        "${TMP_DIR}/cert.pem" 2>/dev/null; then
    echo "   ⚠️  Automatic trust failed. macOS may ask you to confirm."
    echo "      If needed: open Keychain Access → ${CERT_NAME} → Trust →"
    echo "      set 'Code Signing' to 'Always Trust'."
fi

# ── Add the keychain to the user search list ──
CURRENT_KEYCHAINS="$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
# shellcheck disable=SC2086
security list-keychains -d user -s "${KEYCHAIN}" ${CURRENT_KEYCHAINS}

echo ""
if security find-identity -v -p codesigning 2>/dev/null | grep -q "${CERT_NAME}"; then
    echo "✅ Signing identity ready: ${CERT_NAME}"
    echo "   Now run: GLOBAL_MODE=1 ./build.sh"
else
    echo "⚠️  Identity was created but is not listed as valid for code signing."
    echo "   Open Keychain Access, select '${CERT_NAME}', open Trust and set"
    echo "   'Code Signing' to 'Always Trust', then run this script again."
    exit 1
fi

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

SKIP_BUILD=false
OUTPUT_DIR="artifacts"
VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-build)
      SKIP_BUILD=true
      shift
      ;;
    --output-dir)
      OUTPUT_DIR="${2:-}"
      shift 2
      ;;
    --version)
      VERSION="${2:-}"
      shift 2
      ;;
    -h|--help)
      cat <<'USAGE'
Usage: scripts/build_deb.sh [--skip-build] [--output-dir <dir>] [--version <ver>]
Builds an amd64 .deb package for AmniShield Desktop from build/linux/x64/release/bundle.
USAGE
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v dpkg-deb >/dev/null 2>&1; then
  echo "[ERROR] dpkg-deb is required to build a .deb package." >&2
  exit 1
fi

if [[ -z "${VERSION}" ]]; then
  if [[ ! -f "pubspec.yaml" ]]; then
    echo "[ERROR] pubspec.yaml not found in ${REPO_ROOT}." >&2
    exit 1
  fi
  VERSION="$(grep -m1 '^version:' pubspec.yaml | awk '{print $2}' | tr -d '\r' | sed 's/+.*//')"
fi

if [[ -z "${VERSION}" ]]; then
  echo "[ERROR] Could not determine version from pubspec.yaml." >&2
  exit 1
fi

if [[ "${SKIP_BUILD}" == false ]]; then
  echo "[INFO] Building Linux release bundle..."
  flutter build linux --release
fi

BUNDLE_DIR="build/linux/x64/release/bundle"
if [[ ! -f "${BUNDLE_DIR}/amnshield_flutter" ]]; then
  echo "[ERROR] Missing release binary at ${BUNDLE_DIR}/amnshield_flutter." >&2
  exit 1
fi

if [[ ! -f "assets/images/app_logo.png" ]]; then
  echo "[ERROR] Missing application icon at assets/images/app_logo.png." >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "[INFO] Staging AmniShield ${VERSION} .deb package in ${STAGE_DIR}..."

mkdir -p \
  "${STAGE_DIR}/DEBIAN" \
  "${STAGE_DIR}/opt/amnishield" \
  "${STAGE_DIR}/usr/bin" \
  "${STAGE_DIR}/usr/share/applications" \
  "${STAGE_DIR}/usr/share/icons/hicolor/256x256/apps" \
  "${STAGE_DIR}/usr/share/pixmaps"

cp -a "${BUNDLE_DIR}/." "${STAGE_DIR}/opt/amnishield/"
chmod 0755 "${STAGE_DIR}/opt/amnishield/amnshield_flutter"

cat > "${STAGE_DIR}/usr/bin/amnishield" <<'EOF'
#!/usr/bin/env bash
exec /opt/amnishield/amnshield_flutter "$@"
EOF
chmod 0755 "${STAGE_DIR}/usr/bin/amnishield"

cat > "${STAGE_DIR}/usr/share/applications/com.alhaq.amnishield.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=AmniShield
GenericName=Focus & Content Blocker
Comment=Privacy-first desktop app blocker, website filter, and screen time guardian
Exec=/usr/bin/amnishield %u
Icon=amnishield
Terminal=false
Categories=Utility;Security;
StartupWMClass=com.alhaq.amnishield
MimeType=x-scheme-handler/amnishield;x-scheme-handler/amnshield;
EOF
chmod 0644 "${STAGE_DIR}/usr/share/applications/com.alhaq.amnishield.desktop"

install -m 0644 "assets/images/app_logo.png" "${STAGE_DIR}/usr/share/icons/hicolor/256x256/apps/amnishield.png"
install -m 0644 "assets/images/app_logo.png" "${STAGE_DIR}/usr/share/pixmaps/amnishield.png"

INSTALLED_SIZE="$(du -sk "${STAGE_DIR}/opt" "${STAGE_DIR}/usr" | awk '{sum += $1} END {print sum}')"

cat > "${STAGE_DIR}/DEBIAN/control" <<EOF
Package: amnishield
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: amd64
Installed-Size: ${INSTALLED_SIZE}
Maintainer: Al-Haq Studio <support@alhaq.uk>
Homepage: https://amnishield.com
Depends: libgtk-3-0 | libgtk-3-0t64, libglib2.0-0 | libglib2.0-0t64, liblzma5, libepoxy0, libfontconfig1
Description: AmniShield Desktop Guardian
 Privacy-first, zero-knowledge desktop distraction blocker, website filter,
 and screen time guardian with local browser extension sync and offline
 NIST P-256 ECDSA license verification.
EOF
chmod 0644 "${STAGE_DIR}/DEBIAN/control"

cat > "${STAGE_DIR}/DEBIAN/postinst" <<'EOF'
#!/usr/bin/env bash
set -e
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
EOF
chmod 0755 "${STAGE_DIR}/DEBIAN/postinst"

cat > "${STAGE_DIR}/DEBIAN/postrm" <<'EOF'
#!/usr/bin/env bash
set -e
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
EOF
chmod 0755 "${STAGE_DIR}/DEBIAN/postrm"

mkdir -p "${OUTPUT_DIR}"
DEB_PATH="${OUTPUT_DIR}/AmniShield-Linux-v${VERSION}-x64.deb"

dpkg-deb --root-owner-group --build "${STAGE_DIR}" "${DEB_PATH}"

echo "[INFO] Verifying generated .deb package metadata and contents..."
dpkg-deb --info "${DEB_PATH}"
CONTENTS="$(dpkg-deb --contents "${DEB_PATH}")"

for required in \
  "./opt/amnishield/amnshield_flutter" \
  "./usr/bin/amnishield" \
  "./usr/share/applications/com.alhaq.amnishield.desktop" \
  "./usr/share/icons/hicolor/256x256/apps/amnishield.png"; do
  if ! grep -qF "${required}" <<< "${CONTENTS}"; then
    echo "[ERROR] Missing required entry in .deb archive: ${required}" >&2
    exit 1
  fi
done

echo "[OK] Built and verified ${DEB_PATH}"

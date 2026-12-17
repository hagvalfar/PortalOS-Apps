#!/usr/bin/env bash
ID=jukahub VERSION=1.0.0.1  # 1.0.0 + PortalOS revision 1: app bridge
source "$(dirname "$0")/../common.sh"
[[ "${ARCH}" == "aarch64" ]] || { echo "jukahub: aarch64 only" >&2; exit 0; }

JUKA_CACHE="${CACHE}/jukahub"
JUKA_ZIP="${JUKA_CACHE}/JukaHub-Trimui.zip"
JUKA_SRC="${JUKA_CACHE}/JukaHub-Trimui"

mkdir -p "${JUKA_CACHE}"
if [[ ! -f "${JUKA_ZIP}" ]]; then
  echo "[jukahub] Downloading latest JukaHub-Trimui.zip from jukaLang/JukaHubV2..."
  gh release download --repo jukaLang/JukaHubV2 --pattern "JukaHub-Trimui.zip" --dir "${JUKA_CACHE}" --clobber
fi
rm -rf "${JUKA_SRC}"
unzip -qo "${JUKA_ZIP}" -d "${JUKA_CACHE}"

stage
# Copy JukaHub app payload (excluding OS/fastboot files that are not used under PortalOS)
for item in JukaHub launch.sh jukaconfig.json background.jpg Inter-Regular.ttf setterm \
            release-info.json bin lib JukaPlayer.png icon.png SECURITY.md; do
  if [[ -e "${JUKA_SRC}/${item}" ]]; then
    cp -a "${JUKA_SRC}/${item}" "${STAGE}/${item}"
  fi
done

# Patch launch.sh for clean PortalOS integration:
# 1. Never respawn stock Trimui MainUI on exit when running under PortalOS
# 2. Never hand SD card over via USB mass storage while PortalOS runs on /mnt/SDCARD
# 3. Include PortalOS CA bundle fallback for TLS downloads (TG3040/TG5040)
python3 - "${STAGE}/launch.sh" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()

# 1. Disable stock MainUI respawn watcher under PortalOS
marker = 'KEEPERS="$ANCESTOR_LOOPS $RESUMED_PIDS"'
assert marker in s, "Expected KEEPERS marker not found in JukaHub launch.sh"
s = s.replace(
    marker,
    '# PortalOS: never launch stock Trimui MainUI after JukaHub exits\n'
    'if [ -n "${PORTAL_SDCARD:-}" ] || [ -f /mnt/SDCARD/PortalOS/runportal.sh ]; then\n'
    '    rm -f /mnt/SDCARD/System/starts/jukahub-autostart.sh 2>/dev/null || true\n'
    '    exit 0\n'
    'fi\n'
    + marker,
    1,
)

# 2. Disable USB storage handoff when PortalOS is present
usb_marker = 'if [ "${JUKAHUB_HOST:-}" = nextui ] || [ -n "${SHARED_USERDATA_PATH:-}" ]; then'
if usb_marker in s:
    s = s.replace(
        usb_marker,
        'if [ "${JUKAHUB_HOST:-}" = nextui ] || [ -n "${SHARED_USERDATA_PATH:-}" ] || [ -n "${PORTAL_SDCARD:-}" ] || [ -f /mnt/SDCARD/PortalOS/runportal.sh ]; then',
        1,
    )

# 3. Add PortalOS CA bundle fallback
ca_marker = 'elif [ -r /mnt/SDCARD/System/etc/ssl/certs/ca-certificates.crt ]; then'
if ca_marker in s:
    s = s.replace(
        ca_marker,
        'elif [ -r /mnt/SDCARD/PortalOS/certs/cacert.pem ]; then\n'
        '        SSL_CERT_FILE=/mnt/SDCARD/PortalOS/certs/cacert.pem\n    ' + ca_marker,
        1,
    )

# 4. Show PortalOS apps in JukaHub's Apps screen (portalos-bridge.sh)
first_nl = s.index("\n") + 1
s = (s[:first_nl] +
     '# PortalOS: link the PortalOS apps into Apps/ for JukaHub (portalos-bridge.sh)\n'
     'if [ -n "${PORTAL_SDCARD:-}" ] && [ -f "$(dirname "$0")/portalos-bridge.sh" ]; then\n'
     '    sh "$(dirname "$0")/portalos-bridge.sh" sync </dev/null >/dev/null 2>&1 || true\n'
     'fi\n' + s[first_nl:])

open(p, "w", encoding="utf-8", newline="\n").write(s)
PY

chmod +x "${STAGE}/launch.sh" "${STAGE}/JukaHub" "${STAGE}/setterm" 2>/dev/null || true
chmod +x "${STAGE}/bin/"* 2>/dev/null || true

# License notice (AGPL-3.0)
cat > "${STAGE}/licenses/jukahub-AGPL-3.0.txt" <<'LIC'
JukaHub (https://github.com/jukaLang/JukaHubV2) is licensed under the GNU Affero General Public License v3.0 (AGPL-3.0).
Full source code and license text: https://github.com/jukaLang/JukaHubV2/blob/main/LICENSE
LIC

# Use JukaHub's own icon if present, otherwise generate one
if [[ ! -s "${STAGE}/icon.png" ]]; then
  "${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "JH" "#0ea5e9" "#1e1b4b"
fi

finish

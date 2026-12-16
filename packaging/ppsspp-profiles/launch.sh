#!/bin/sh
# PortalOS PPSSPP Game Profiles — downloads curated per-game .ini performance
# profiles (cobaltgit/TSP-PPSSPP) without overwriting user-edited configs.
set -u

SDCARD="${PORTAL_SDCARD:-/mnt/SDCARD}"
LANG_CODE="${PORTAL_LANG:-en}"
MSG_FILE="${PORTAL_MESSAGE_FILE:-/tmp/portal_app_message}"
DEST_DIR="${SDCARD}/.config/ppsspp/PSP/SYSTEM"
BASE_URL="https://raw.githubusercontent.com/cobaltgit/TSP-PPSSPP/main/configs"

say() {
  if [ "${LANG_CODE}" = "de" ]; then
    printf '%b\n' "$2" > "${MSG_FILE}"
  else
    printf '%b\n' "$1" > "${MSG_FILE}"
  fi
}

if ! command -v curl >/dev/null 2>&1; then
  say "PPSSPP Profiles failed:\ncurl is missing." \
      "PPSSPP-Profile fehlgeschlagen:\ncurl fehlt."
  exit 1
fi

mkdir -p "${DEST_DIR}" 2>/dev/null || true

FILES="
UCES01245_ppsspp.ini
UCUS98633_ppsspp.ini
UCUS98634_ppsspp.ini
UCUS98653_ppsspp.ini
ULES00918_ppsspp.ini
ULUS10019_ppsspp.ini
ULUS10021_ppsspp.ini
ULUS10037_ppsspp.ini
ULUS10064_ppsspp.ini
ULUS10094_ppsspp.ini
ULUS10304_ppsspp.ini
ULUS10345_ppsspp.ini
ULUS10377_ppsspp.ini
ULUS10466_ppsspp.ini
ULUS10469_ppsspp.ini
ULUS10476_ppsspp.ini
"

added=0
skipped=0
failed=0

for f in ${FILES}; do
  dst="${DEST_DIR}/${f}"
  if [ -f "${dst}" ]; then
    skipped=$((skipped + 1))
    continue
  fi
  tmp="/tmp/${f}.part"
  rm -f "${tmp}"
  if curl -fsSL --connect-timeout 8 --max-time 20 -o "${tmp}" "${BASE_URL}/${f}" && [ -s "${tmp}" ]; then
    mv -f "${tmp}" "${dst}"
    added=$((added + 1))
    echo "[PPSSPP Profiles] installed ${f}"
  else
    rm -f "${tmp}"
    failed=$((failed + 1))
    echo "[PPSSPP Profiles] failed ${f}"
  fi
done

sync
if [ "${added}" -eq 0 ] && [ "${failed}" -gt 0 ] && [ "${skipped}" -eq 0 ]; then
  say "Profile download failed.\nCheck your Wi-Fi connection and try again." \
      "Profil-Download fehlgeschlagen.\nBitte WLAN-Verbindung prüfen und erneut versuchen."
  exit 1
fi

say "PPSSPP Game Profiles ready!\nInstalled: ${added} new · Kept: ${skipped} existing\nPer-game configs active automatically." \
    "PPSSPP Spiele-Profile bereit!\nNeu geladen: ${added} · Behalten: ${skipped}\nProfile greifen automatisch beim Spielstart."
exit 0

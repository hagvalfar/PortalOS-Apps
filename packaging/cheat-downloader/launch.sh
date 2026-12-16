#!/bin/sh
# PortalOS Cheat Downloader — works on both TG5050 & TG5040 (pure sh + curl).
set -u

SDCARD="${PORTAL_SDCARD:-/mnt/SDCARD}"
LANG_CODE="${PORTAL_LANG:-en}"
MSG_FILE="${PORTAL_MESSAGE_FILE:-/tmp/portal_app_message}"
CHEAT_URL="https://raw.githubusercontent.com/Saramagrean/CWCheat-Database-Plus-/master/cheat.db"

say() {
  if [ "${LANG_CODE}" = "de" ]; then
    printf '%b\n' "$2" > "${MSG_FILE}"
  else
    printf '%b\n' "$1" > "${MSG_FILE}"
  fi
}

echo "[Cheat Downloader] Downloading PSP cheat.db from ${CHEAT_URL}..."

TMP_DB="/tmp/portal_cheat.db.part"
rm -f "${TMP_DB}"

if ! command -v curl >/dev/null 2>&1; then
  echo "[Cheat Downloader] curl not found"
  say "Cheat Downloader failed:\ncurl is missing on this system." \
      "Cheat Downloader fehlgeschlagen:\ncurl ist nicht installiert."
  exit 1
fi

if ! curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 -o "${TMP_DB}" "${CHEAT_URL}"; then
  rm -f "${TMP_DB}"
  echo "[Cheat Downloader] Download failed (check Wi-Fi)"
  say "Cheat download failed.\nCheck your Wi-Fi connection and try again." \
      "Cheat-Download fehlgeschlagen.\nBitte WLAN-Verbindung prüfen und erneut versuchen."
  exit 1
fi

SIZE="$(wc -c < "${TMP_DB}" 2>/dev/null || echo 0)"
GAMES="$(grep -c '^_S ' "${TMP_DB}" 2>/dev/null || echo 0)"
if [ "${SIZE:-0}" -lt 50000 ] || [ "${GAMES:-0}" -lt 10 ]; then
  rm -f "${TMP_DB}"
  echo "[Cheat Downloader] Invalid cheat.db (size=${SIZE}, games=${GAMES})"
  say "Downloaded cheat.db looks incomplete.\nPlease try again later." \
      "Heruntergeladene cheat.db ist unvollständig.\nBitte später erneut versuchen."
  exit 1
fi

# Install to both standard PPSSPP cheat locations (TG5050 & TG5040)
mkdir -p "${SDCARD}/PSP/Cheats" "${SDCARD}/.config/ppsspp/PSP/Cheats" 2>/dev/null || true
cp -f "${TMP_DB}" "${SDCARD}/PSP/Cheats/cheat.db.tmp" && \
  mv -f "${SDCARD}/PSP/Cheats/cheat.db.tmp" "${SDCARD}/PSP/Cheats/cheat.db"
cp -f "${TMP_DB}" "${SDCARD}/.config/ppsspp/PSP/Cheats/cheat.db.tmp" && \
  mv -f "${SDCARD}/.config/ppsspp/PSP/Cheats/cheat.db.tmp" "${SDCARD}/.config/ppsspp/PSP/Cheats/cheat.db"
rm -f "${TMP_DB}"

# Enable cheats in ppsspp.ini if present
PPSSPP_INI="${SDCARD}/.config/ppsspp/PSP/SYSTEM/ppsspp.ini"
if [ -f "${PPSSPP_INI}" ]; then
  if grep -q '^EnableCheats = ' "${PPSSPP_INI}"; then
    sed -i 's/^EnableCheats = .*/EnableCheats = True/' "${PPSSPP_INI}"
  else
    printf '\nEnableCheats = True\n' >> "${PPSSPP_INI}"
  fi
fi

sync
echo "[Cheat Downloader] Installed cheat.db (${SIZE} bytes, ${GAMES} games)"
say "PSP cheat.db updated (${GAMES} games)!\nCheats enabled in PPSSPP.\nIn-game: MENU -> Cheats -> Import from cheat.db" \
    "PSP cheat.db aktualisiert (${GAMES} Spiele)!\nCheats in PPSSPP aktiviert.\nIm Spiel: MENU -> Cheats -> Aus cheat.db importieren"
exit 0

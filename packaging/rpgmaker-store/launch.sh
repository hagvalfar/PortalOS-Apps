#!/bin/sh
APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
export LD_LIBRARY_PATH="${APP_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export PORTAL_SDCARD="${SD}"
export PORTAL_APP_DIR="${APP_DIR}"
export HOME="${SD}/Data/home"
mkdir -p "${HOME}" "${SD}/Roms/RPGMaker" "${SD}/Roms/RPG2000" "${SD}/Data/ports"
chmod +x "${APP_DIR}/bin/rpgmaker-store" 2>/dev/null || true
echo 1 >/tmp/stay_awake
"${APP_DIR}/bin/rpgmaker-store"
rc=$?
rm -f /tmp/stay_awake
exit "${rc}"

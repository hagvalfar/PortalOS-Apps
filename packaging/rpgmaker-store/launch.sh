#!/bin/sh
APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
export PATH="/usr/trimui/bin:/usr/local/bin:/usr/bin:/bin:${PATH}"
export LD_LIBRARY_PATH="${APP_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
if [ -f "${SD}/PortalOS/certs/cacert.pem" ]; then
  export CURL_CA_BUNDLE="${SD}/PortalOS/certs/cacert.pem"
  export SSL_CERT_FILE="${SD}/PortalOS/certs/cacert.pem"
fi
export PORTAL_SDCARD="${SD}"
export PORTAL_APP_DIR="${APP_DIR}"
export HOME="${SD}/Data/home"
mkdir -p "${HOME}" "${SD}/Roms/RPGMaker" "${SD}/Roms/RPG2000" "${SD}/Data/ports" "${SD}/PortalOS/logs"
chmod +x "${APP_DIR}/bin/rpgmaker-store" 2>/dev/null || true
echo 1 >/tmp/stay_awake
"${APP_DIR}/bin/rpgmaker-store" >>"${SD}/PortalOS/logs/rpgmaker-store.log" 2>&1
rc=$?
rm -f /tmp/stay_awake
exit "${rc}"

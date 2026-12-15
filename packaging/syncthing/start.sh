#!/bin/sh
# Syncthing with its configuration and database in appdata. The web GUI on
# port 8384 is protected with user "portal" and the generated password.
# Add folders (e.g. /mnt/SDCARD/PSP/SAVEDATA) in the web GUI.
. ./bin/portal-service.sh
svc_running && exit 0
pw="$(svc_password)"
home="${PORTAL_DATA_DIR}/config"
mkdir -p "${home}"
export STNOUPGRADE=1 STNODEFAULTFOLDER=1
./bin/syncthing generate --home="${home}" --gui-user=portal --gui-password="${pw}" \
  >>"${PORTAL_LOG_FILE}" 2>&1 || exit 1
svc_start ./bin/syncthing serve --home="${home}" --no-browser \
  --gui-address="0.0.0.0:8384" || exit 1
svc_info "http://{ip}:8384  ·  $(svc_text User Benutzer) portal  ·  $(svc_text Password Passwort) ${pw}"

#!/bin/sh
# File Browser on port 8080 for the whole SD card. The database (users,
# settings) lives in appdata; user "portal" gets the generated password,
# which is re-applied at every start so editing appdata/filebrowser/password
# changes it.
. ./bin/portal-service.sh
svc_running && exit 0
pw="$(svc_password)"
db="${PORTAL_DATA_DIR}/filebrowser.db"
fb() { ./bin/filebrowser -d "${db}" "$@" >>"${PORTAL_LOG_FILE}" 2>&1; }
if [ ! -f "${db}" ]; then
  fb config init --minimumPasswordLength 8 --address 0.0.0.0 --port 8080 --root "${PORTAL_SDCARD}" || exit 1
  fb users add portal "${pw}" --perm.admin || exit 1
else
  fb config set --minimumPasswordLength 8 --address 0.0.0.0 --port 8080 --root "${PORTAL_SDCARD}"
  fb users update portal --password "${pw}" || fb users add portal "${pw}" --perm.admin
fi
svc_start ./bin/filebrowser -d "${db}" || exit 1
svc_info "http://{ip}:8080  ·  $(svc_text User Benutzer) portal  ·  $(svc_text Password Passwort) ${pw}"

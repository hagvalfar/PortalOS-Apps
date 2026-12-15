#!/bin/sh
# ftpserver on port 2121 (passive ports 2122-2130) for the whole SD card,
# user "portal" with the generated password.
. ./bin/portal-service.sh
svc_running && exit 0
pw="$(svc_password)"
conf="${PORTAL_DATA_DIR}/ftpserver.json"
cat >"${conf}" <<EOF
{
  "version": 1,
  "listen_address": "0.0.0.0:2121",
  "passive_transfer_port_range": { "start": 2122, "end": 2130 },
  "accesses": [
    { "user": "portal", "pass": "${pw}", "fs": "os", "params": { "basePath": "${PORTAL_SDCARD}" } }
  ]
}
EOF
svc_start ./bin/ftpserver -conf "${conf}" || exit 1
svc_info "ftp://{ip}:2121  ·  $(svc_text User Benutzer) portal  ·  $(svc_text Password Passwort) ${pw}"

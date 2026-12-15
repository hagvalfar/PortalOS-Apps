#!/bin/sh
# dufs serves the SD card on port 5000; user "portal" with the generated
# password may upload, delete and rename.
. ./bin/portal-service.sh
pw="$(svc_password)"
svc_start ./bin/dufs "${PORTAL_SDCARD}" --port 5000 --bind 0.0.0.0 \
  --auth "portal:${pw}@/:rw" --allow-all --hidden '.userdata,.tmp_update' || exit 1
svc_info "http://{ip}:5000  ·  $(svc_text User Benutzer) portal  ·  $(svc_text Password Passwort) ${pw}"

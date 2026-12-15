#!/bin/sh
# ttyd on port 7681: a login shell in the browser, protected with user
# "portal" and the generated password (basic auth).
. ./bin/portal-service.sh
svc_running && exit 0
pw="$(svc_password)"
shell=/bin/sh
[ -x /bin/bash ] && shell=/bin/bash
cd "${PORTAL_SDCARD}" || cd /
svc_start "${PORTAL_APP_DIR}/bin/ttyd" --port 7681 --writable --credential "portal:${pw}" \
  "${shell}" -l || exit 1
svc_info "http://{ip}:7681  ·  $(svc_text User Benutzer) portal  ·  $(svc_text Password Passwort) ${pw}"

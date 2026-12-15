#!/bin/bash
# Runs one PortMaster port for PortalOS (called by runportal.sh, run_port):
#   run_port.sh <port script in /Data/ports>
# The cwd is the script's folder and the output goes to PortalOS/logs/ports.log.
# Fills in what the ports expect from a TrimUI system but the stock firmware
# lacks: pkill, sdl2imgshow on PATH and RetroArch at /usr/bin/retroarch.
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
PM="${SD}/Apps/PortMaster"
RA_DIR="${SD}/RetroArch"
script="$1"
BIN=/tmp/portal-port-bin
RUN_DIR=/tmp/portal-port

message() {
  if [ "${PORTAL_LANG:-en}" = de ]; then printf '%s\n' "$1" "$2" >/tmp/portal_app_message
  else printf '%s\n' "$3" "$4" >/tmp/portal_app_message; fi
}

rm -rf "${BIN}" "${RUN_DIR}"
mkdir -p "${BIN}" "${RUN_DIR}"

# pkill [-SIG] [-f] <name>: funcs.txt and many ports use it; busybox has
# killall only, which matches the process name.
cat >"${BIN}/pkill" <<'EOF'
#!/bin/sh
sig=""
name=""
for a in "$@"; do
  case "$a" in
    -f|-x|-e) ;;
    -[0-9]*|-[A-Z]*) sig="$a" ;;
    *) name="$a" ;;
  esac
done
[ -n "${name}" ] || exit 1
name="${name%% *}"
killall ${sig} "$(basename "${name}")" 2>/dev/null
EOF

# The "Launching <port>" splash of control.txt.
cat >"${BIN}/sdl2imgshow" <<EOF
#!/bin/sh
exec "${PM}/PortMaster/sdl2imgshow.aarch64" "\$@"
EOF

# RetroArch based ports run the TrimUI RetroArch of the SD card.
cat >"${BIN}/retroarch" <<EOF
#!/bin/sh
if [ ! -f "${RA_DIR}/ra64.trimui" ]; then
  echo "RetroArch not found: ${RA_DIR}/ra64.trimui" >&2
  exit 127
fi
cd "${RA_DIR}" || exit 1
HOME="${RA_DIR}" exec ./ra64.trimui "\$@"
EOF
chmod +x "${BIN}"/* "${PM}/PortMaster/sdl2imgshow.aarch64" 2>/dev/null
export PATH="${BIN}:${PATH}"

# Ports call RetroArch as $raloc/retroarch with raloc=/usr/bin; run a copy
# that uses the one on PATH instead (same file name: control.txt takes the
# port name from $0).
run="${script}"
if grep -q '\$raloc/retroarch' "${script}"; then
  if [ ! -f "${RA_DIR}/ra64.trimui" ]; then
    message "Dieser Port braucht RetroArch." "/RetroArch/ra64.trimui fehlt auf der Karte." \
      "This port needs RetroArch." "/RetroArch/ra64.trimui is missing on the card."
    exit 1
  fi
  run="${RUN_DIR}/$(basename "${script}")"
  sed 's|\$raloc/retroarch|retroarch|g' "${script}" >"${run}"
  echo "running ${script} with RetroArch from ${RA_DIR}" >&2
fi

bash "${run}"
rc=$?
rm -rf "${RUN_DIR}"
exit "${rc}"

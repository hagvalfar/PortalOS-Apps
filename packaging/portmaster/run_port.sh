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

# funcs.txt and many ports use pkill.
cat >"${BIN}/pkill" <<'EOF'
#!/bin/sh
# pkill [-SIG] [-f] <pattern> with busybox pgrep (the stock firmware has no pkill).
sig=""
full=""
name=""
for a in "$@"; do
  case "$a" in
    -f) full="-f" ;;
    -x|-e) ;;
    -[0-9]*|-[A-Z]*) sig="$a" ;;
    *) name="$a" ;;
  esac
done
[ -n "${name}" ] || exit 1
hit=1
for pid in $(pgrep ${full} "${name}"); do
  # Not this script (its own command line matches -f patterns too).
  grep -q "portal-port-bin/pkill" "/proc/${pid}/cmdline" 2>/dev/null && continue
  kill ${sig} "${pid}" 2>/dev/null && hit=0
done
exit "${hit}"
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
# Firmware without python3 (Smart Pro TG5040): the one launch.sh installed.
if ! command -v python3 >/dev/null 2>&1 && [ -x "${PM}/python/bin/python3" ]; then
  export PATH="${PM}/python/bin:${PATH}"
fi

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

# Celeste Classic (ccleste) writes ccleste-input-cfg.txt on its first start
# with the header only, and then reads no controller buttons at all. Give it
# its default mapping, with pause on L3 instead of START (gptokeyb already
# turns START into Esc = pause; both together cancel each other). Only when
# the file has no mapping yet, so own changes stay.
CCL_DIR="${SD}/Data/ports/ccleste"
CCL_CFG="${CCL_DIR}/ccleste-input-cfg.txt"
if grep -q 'ccleste' "${script}" && [ -d "${CCL_DIR}" ] &&
   ! grep -qvE '^[[:space:]]*(#.*)?$' "${CCL_CFG}" 2>/dev/null; then
  echo "writing the controller mapping of ccleste" >&2
  printf '%s \t%s\n' "# in-game" "controller" \
    left dpleft right dpright up dpup down dpdown jump a dash b \
    save leftshoulder load rightshoulder exit guide pause leftstick >"${CCL_CFG}"
fi

# Input diagnostics for ports.log: devices, their udev properties and, a
# few seconds in, which process has which input device open.
input_devices() {
  grep -E '^(N|H):' /proc/bus/input/devices 2>/dev/null | sed 's/^/  /'
}
{
  echo "--- input devices (udevd: $(pidof udevd || echo none))"
  input_devices
  for e in /dev/input/event*; do
    echo "  ${e}: $(udevadm info -q property -n "${e}" 2>/dev/null | grep '^ID_INPUT' | tr '\n' ' ')"
  done
} >&2
(
  sleep 6
  {
    echo "--- after 6 s"
    input_devices
    for p in /proc/[0-9]*; do
      for f in "${p}"/fd/*; do
        l="$(readlink "${f}" 2>/dev/null)"
        case "${l}" in
          /dev/input/*|/dev/uinput) echo "  ${p#/proc/} $(tr '\0' ' ' <"${p}/cmdline" 2>/dev/null | cut -c1-60) -> ${l}" ;;
        esac
      done
    done
  } >&2
) &
diag_pid=$!

bash "${run}"
rc=$?
kill "${diag_pid}" 2>/dev/null
rm -rf "${RUN_DIR}"
exit "${rc}"

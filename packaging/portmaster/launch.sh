#!/bin/sh
# PortMaster for PortalOS: installs the official TrimUI edition of
# PortMaster (bundled here, MIT) to /Apps/PortMaster, where it has to live,
# adds the TrimUI files it expects and starts it. PortMaster updates itself;
# ports go to /Data/ports and appear in PortalOS under Game.
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
PM="${SD}/Apps/PortMaster"

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}
fail() {
  if [ "${PORTAL_LANG:-en}" = de ]; then message "PortMaster konnte nicht eingerichtet werden." "$1" "Details: PortalOS/logs/portmaster.log"
  else message "PortMaster could not be set up." "$2" "Details: PortalOS/logs/portmaster.log"; fi
  exit 1
}

install_portmaster() {
  if [ -d "${PM}" ] && [ ! -d "${PM}/PortMaster/trimui" ]; then
    # A PortMaster of another kind (e.g. the old store's pak): keep it aside.
    old="${SD}/Apps/.PortMaster-old-$(date +%Y%m%d%H%M%S)"
    echo "moving the existing ${PM} to ${old}" >&2
    mv "${PM}" "${old}" || return 1
  fi
  if [ ! -f "${PM}/PortMaster/pugwash" ]; then
    echo "unpacking PortMaster to ${SD}/Apps" >&2
    unzip -o -q ./trimui.portmaster.zip -d "${SD}" || return 1
  fi
  : >"${PM}/.portalos-managed"
  sync
}

if [ ! -f "${PM}/.portalos-managed" ] || [ ! -f "${PM}/PortMaster/pugwash" ]; then
  install_portmaster || fail "Entpacken nach /Apps/PortMaster fehlgeschlagen (voll?)." "Unpacking to /Apps/PortMaster failed (card full?)."
fi

# Files of the TrimUI layout PortMaster reads; created once, never replaced.
mkdir -p "${SD}/System/etc" "${SD}/System/resources" "${SD}/Data/ports" "${SD}/Data/home" "${SD}/Roms/PORTS"
[ -f "${SD}/System/etc/ex_config" ] || cp ./ex_config "${SD}/System/etc/ex_config"
[ -f "${SD}/System/resources/background.png" ] ||
  cp "${PM}/PortMaster/resources/background.png" "${SD}/System/resources/background.png" 2>/dev/null
[ -f "${SD}/System/resources/DejaVuSans.ttf" ] ||
  unzip -p "${PM}/PortMaster/pylibs.zip" pylibs/resources/DejaVuSans.ttf >"${SD}/System/resources/DejaVuSans.ttf" 2>/dev/null
# PortMaster copies its control.txt to /roms/ports/PortMaster on TrimUI.
mkdir -p /roms/ports/PortMaster 2>/dev/null || echo "note: /roms is not writable" >&2

# The TrimUI launcher points pysdl2 at /usr/trimui/lib, but on the Smart Pro
# S SDL2 is in /usr/lib (and there is no ldconfig to find it otherwise).
# PortMaster rewrites launch.sh when it updates, so patch a copy each time.
sed 's|^export PYSDL2_DLL_PATH=.*|export PYSDL2_DLL_PATH="/usr/lib"|' "${PM}/launch.sh" >/tmp/portmaster-launch.sh ||
  fail "launch.sh von PortMaster fehlt." "PortMaster's launch.sh is missing."

echo 1 >/tmp/stay_awake
cd "${PM}" || exit 1
HOME="${SD}/Data/home" bash /tmp/portmaster-launch.sh
rc=$?
rm -f /tmp/stay_awake /tmp/portmaster-launch.sh
echo "PortMaster exited with ${rc}" >&2
exit "${rc}"

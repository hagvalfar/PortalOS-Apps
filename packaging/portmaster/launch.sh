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

# pugwash unpacks pylibs.zip and then the Noto fonts (NotoSans.tar.xz) with
# python's lzma module, which the stock python3.10 does not have, and the
# busybox tar of funcs.txt cannot read xz either. Do both here, with the 7zz
# PortMaster ships; after a PortMaster update this runs again.
PMC="${PM}/PortMaster"
if [ -f "${PMC}/pylibs.zip" ]; then
  echo "unpacking pylibs.zip" >&2
  rm -rf "${PMC}/pylibs" "${PMC}/exlibs"
  if unzip -o -q "${PMC}/pylibs.zip" -d "${PMC}"; then
    printf '%s' "$(md5sum "${PMC}/pylibs.zip" | cut -d' ' -f1)" >"${PMC}/pylibs.zip.md5"
    rm -f "${PMC}/pylibs.zip"
  fi
fi
RES="${PMC}/pylibs/resources"
if [ -f "${RES}/NotoSans.tar.xz" ] && [ ! -f "${RES}/NotoSansTC-Regular.ttf" ]; then
  echo "unpacking the Noto fonts" >&2
  Z="${PMC}/7zzs.aarch64"
  chmod +x "${Z}" 2>/dev/null
  "${Z}" x -so "${RES}/NotoSans.tar.xz" 2>/dev/null | "${Z}" x -si -ttar -y -o"${RES}" >/dev/null ||
    fail "Schriften konnten nicht entpackt werden (Karte voll?)." "Could not unpack the fonts (card full?)."
fi
[ -f "${RES}/NotoSansJP-Regular.ttf" ] && rm -f "${RES}/NotoSans.tar.xz"
[ -f "${SD}/System/resources/DejaVuSans.ttf" ] ||
  cp "${RES}/DejaVuSans.ttf" "${SD}/System/resources/DejaVuSans.ttf" 2>/dev/null

# harbourmaster (TrimUI) copies each port script to /Roms/PORTS, but checks
# os.path.samefile() first, which raises while the copy does not exist yet,
# so every port install failed. Patched again after each PortMaster update.
PLAT="${PMC}/pylibs/harbourmaster/platform.py"
if grep -q 'if not os.path.samefile(port_script, target_file):' "${PLAT}" 2>/dev/null; then
  echo "patching harbourmaster add_port_script" >&2
  sed 's/if not os.path.samefile(port_script, target_file):/if not (target_file.exists() and os.path.samefile(port_script, target_file)):/' \
    "${PLAT}" >"${PLAT}.tmp" && mv "${PLAT}.tmp" "${PLAT}"
fi

# The stock python 3.10 lacks the xml package and pyexpat, which harbourmaster
# imports. Both ship in pyext/ and go to the user site-packages of the HOME
# PortMaster and the ports use (mod_TrimUI.txt), where python finds them.
SITE="${SD}/Data/home/.local/lib/python3.10/site-packages"
if [ ! -f "${SITE}/.portalos-pyext-1" ]; then
  echo "installing xml/pyexpat to ${SITE}" >&2
  mkdir -p "${SITE}" && rm -rf "${SITE}/xml" &&
    cp -r ./pyext/xml ./pyext/pyexpat.cpython-310-aarch64-linux-gnu.so "${SITE}/" &&
    : >"${SITE}/.portalos-pyext-1" ||
    fail "Python-Module konnten nicht kopiert werden (Karte voll?)." "Could not copy the python modules (card full?)."
fi

# The PortalOS theme (XMB look). It is refreshed when the app brings a new
# one, and chosen once, only while PortMaster still uses its default theme.
TH_SRC="./theme/portalos"
TH_DST="${PMC}/themes/portalos"
if [ -f "${TH_SRC}/theme.json" ]; then
  if [ "$(md5sum <"${TH_SRC}/theme.json")" != "$(md5sum 2>/dev/null <"${TH_DST}/theme.json")" ]; then
    echo "installing the PortalOS theme" >&2
    mkdir -p "${PMC}/themes" && rm -rf "${TH_DST}" && cp -r "${TH_SRC}" "${TH_DST}"
  fi
  CFG="${PMC}/config/config.json"
  if [ -f "${CFG}" ] && [ ! -f "${PMC}/config/.portalos-theme" ]; then
    python3 - "${CFG}" <<'PY' && : >"${PMC}/config/.portalos-theme"
import json, sys
p = sys.argv[1]
with open(p) as f:
    cfg = json.load(f)
if cfg.get("theme", "default_theme") == "default_theme":
    cfg["theme"] = "portalos"
    cfg["theme-scheme"] = "PortalOS"
    with open(p + ".tmp", "w") as f:
        json.dump(cfg, f, indent=4, sort_keys=True)
    import os
    os.replace(p + ".tmp", p)
    print("PortMaster theme set to PortalOS", file=sys.stderr)
PY
  fi
fi

# PortMasterDialog keeps its pipes in /dev/shm, which the stock firmware lacks.
if [ ! -d /dev/shm ]; then
  mkdir -p /dev/shm && mount -t tmpfs -o mode=1777,size=16m tmpfs /dev/shm 2>/dev/null
fi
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

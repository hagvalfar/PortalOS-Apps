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

# PortMaster is python. The Smart Pro S firmware has python 3.10; the Smart
# Pro (TG5040) firmware has none. There a portable CPython (python-build-
# standalone, PSF license) goes to /Apps/PortMaster/python once: from
# PortalOS/cache/ if a copy is there, else downloaded, checked by SHA-256.
PY_TGZ="cpython-3.11.18+20261215-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz"
PY_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.11.18%2B20261215-aarch64-unknown-linux-gnu-install_only_stripped.tar.gz"
PY_SHA="d7724ebe89a9e37ebd1e973f618c691dc434dd588994b41847215689a2e3bba0"
PYDIR="${PM}/python"
if ! command -v python3 >/dev/null 2>&1; then
  if [ ! -x "${PYDIR}/bin/python3" ]; then
    CACHE="${SD}/PortalOS/cache"
    mkdir -p "${CACHE}"
    if [ ! -f "${CACHE}/${PY_TGZ}" ]; then
      echo "no python3 on this firmware: downloading ${PY_TGZ}" >&2
      curl -fsSL --connect-timeout 15 --max-time 900 -o "${CACHE}/${PY_TGZ}.part" "${PY_URL}" &&
        mv "${CACHE}/${PY_TGZ}.part" "${CACHE}/${PY_TGZ}" ||
        { rm -f "${CACHE}/${PY_TGZ}.part"
          fail "Python konnte nicht geladen werden. WLAN einschalten und erneut starten." \
               "Could not download python. Turn on Wi-Fi and start again."; }
    fi
    if [ "$(sha256sum "${CACHE}/${PY_TGZ}" | cut -d' ' -f1)" != "${PY_SHA}" ]; then
      rm -f "${CACHE}/${PY_TGZ}"
      fail "Python-Download beschädigt (Prüfsumme). Bitte erneut starten." "Python download damaged (checksum). Please start again."
    fi
    # FAT has no symlinks (the archive has a few): unpack in RAM, trim,
    # replace the links, then copy to the card.
    echo "unpacking python to ${PYDIR}" >&2
    T=/tmp/portal-python
    rm -rf "${T}" "${PYDIR}" "${PM}/python.tmp" && mkdir -p "${T}" &&
      gzip -dc "${CACHE}/${PY_TGZ}" | tar -xf - -C "${T}" ||
      { rm -rf "${T}"; fail "Python konnte nicht entpackt werden (zu wenig RAM?)." "Could not unpack python (out of memory?)."; }
    # Not needed by PortMaster: tests, IDLE, Tk, headers, terminfo, man pages.
    L="${T}/python/lib/python3.11"
    rm -rf "${L}/test" "${L}/idlelib" "${L}/tkinter" "${L}/turtledemo" "${L}/lib2to3" "${L}/ensurepip" \
      "${L}"/lib-dynload/_tkinter* "${T}/python/lib/"libtcl* "${T}/python/lib/"libtk* \
      "${T}/python/include" "${T}/python/share" 2>/dev/null
    find "${T}/python" -type l -exec rm -f {} \; 2>/dev/null
    for n in python3 python; do
      printf '#!/bin/sh\nexec "${0%%/*}/python3.11" "$@"\n' > "${T}/python/bin/${n}"
    done
    chmod +x "${T}/python/bin/"* 2>/dev/null
    cp -r "${T}/python" "${PM}/python.tmp" && mv "${PM}/python.tmp" "${PYDIR}" ||
      { rm -rf "${T}" "${PM}/python.tmp"; fail "Python konnte nicht kopiert werden (Karte voll?)." "Could not copy python (card full?)."; }
    rm -rf "${T}"
    rm -f "${CACHE}/${PY_TGZ}"
    sync
  fi
  export PATH="${PYDIR}/bin:${PATH}"
  "${PYDIR}/bin/python3" -c 'import sys; print("python", sys.version.split()[0])' >&2 ||
    fail "Python startet nicht." "Python does not start."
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

# The PortalOS themes: "portalos" (XMB look) and "portalretro" (PortalRetro
# look, one colour scheme per PortalRetro theme). They are refreshed when the
# app brings new ones. PortMaster follows the interface of PortalOS: the
# PortalRetro theme and its scheme on PortalRetro (always on the Brick), the
# XMB theme on the XMB. A theme the user picked in PortMaster stays.
for th in portalos portalretro; do
  TH_SRC="./theme/${th}"
  TH_DST="${PMC}/themes/${th}"
  [ -f "${TH_SRC}/theme.json" ] || continue
  if [ "$(md5sum <"${TH_SRC}/theme.json")" != "$(md5sum 2>/dev/null <"${TH_DST}/theme.json")" ]; then
    echo "installing the PortMaster theme ${th}" >&2
    mkdir -p "${PMC}/themes" && rm -rf "${TH_DST}" && cp -r "${TH_SRC}" "${TH_DST}"
  fi
done
CFG="${PMC}/config/config.json"
PCONF="${PORTAL_SDCARD:-/mnt/SDCARD}/PortalOS/portal.conf"
PDEV="$(cat "${PORTAL_SDCARD:-/mnt/SDCARD}/PortalOS/ota_device.txt" 2>/dev/null)"
UI="$(sed -n 's/^boot_ui=//p' "${PCONF}" 2>/dev/null | head -n 1)"
RETRO_THEME="$(sed -n 's/^brick_theme=//p' "${PCONF}" 2>/dev/null | head -n 1)"
[ "${PDEV}" = tg3040 ] && UI=brick
if [ -f "${CFG}" ] && [ -f "${PMC}/themes/portalretro/theme.json" ]; then
  python3 - "${CFG}" "${UI}" "${RETRO_THEME}" <<'PY'
import json, os, sys
p, ui, retro = sys.argv[1], sys.argv[2], sys.argv[3] or "portal"
# PortalRetro theme ids of PortalOS -> colour schemes of the theme.
schemes = {
    "portal": "Portal", "pixel": "Pixel 16", "lcd": "Green LCD", "pocket": "Pocket Grey",
    "redcream": "Red & Cream", "super": "Super Lilac", "mega": "Mega Black", "disc": "Grey Disc",
    "swirl": "Swirl Orange", "redvision": "Red Vision", "neon": "Arcade Neon", "outrun": "Outrun",
    "amber": "CRT Amber", "phosphor": "CRT Phosphor", "wood": "Woodgrain",
}
with open(p) as f:
    cfg = json.load(f)
if cfg.get("theme", "default_theme") not in ("default_theme", "portalos", "portalretro"):
    sys.exit(0)
if ui == "brick":
    want = ("portalretro", schemes.get(retro, "Portal"))
else:
    want = ("portalos", "PortalOS")
if (cfg.get("theme"), cfg.get("theme-scheme")) != want:
    cfg["theme"], cfg["theme-scheme"] = want
    with open(p + ".tmp", "w") as f:
        json.dump(cfg, f, indent=4, sort_keys=True)
    os.replace(p + ".tmp", p)
    print("PortMaster theme set to %s (%s)" % want, file=sys.stderr)
PY
fi

# PortMasterDialog keeps its pipes in /dev/shm, which the stock firmware lacks.
if [ ! -d /dev/shm ]; then
  mkdir -p /dev/shm && mount -t tmpfs -o mode=1777,size=16m tmpfs /dev/shm 2>/dev/null
fi
# PortMaster copies its control.txt to /roms/ports/PortMaster on TrimUI.
mkdir -p /roms/ports/PortMaster 2>/dev/null || echo "note: /roms is not writable" >&2

# The TrimUI launcher points pysdl2 at /usr/trimui/lib, but on the Smart Pro
# S SDL2 is in /usr/lib (and there is no ldconfig to find it otherwise).
# Use the folder that has it. PortMaster rewrites launch.sh when it updates,
# so patch a copy each time.
SDL_DIR=/usr/trimui/lib
[ -e /usr/trimui/lib/libSDL2-2.0.so.0 ] || SDL_DIR=/usr/lib
sed "s|^export PYSDL2_DLL_PATH=.*|export PYSDL2_DLL_PATH=\"${SDL_DIR}\"|" "${PM}/launch.sh" >/tmp/portmaster-launch.sh ||
  fail "launch.sh von PortMaster fehlt." "PortMaster's launch.sh is missing."

echo 1 >/tmp/stay_awake
cd "${PM}" || exit 1
HOME="${SD}/Data/home" bash /tmp/portmaster-launch.sh
rc=$?
rm -f /tmp/stay_awake /tmp/portmaster-launch.sh
echo "PortMaster exited with ${rc}" >&2
exit "${rc}"

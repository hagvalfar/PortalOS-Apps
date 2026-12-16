#!/bin/sh
# Standalone EasyRPG Player launcher for PortalOS (TG5040, TG5050, TG3040).
# Games live in /Roms/RPG2000/<Game>/, optional RTP in /Bios/RPGMaker/RTP/{2000,2003}.

APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
ROMS_DIR="${SD}/Roms/RPG2000"
RTP2K="${SD}/Bios/RPGMaker/RTP/2000"
RTP2K3="${SD}/Bios/RPGMaker/RTP/2003"
PORTS_DIR="${SD}/Data/ports"
BIN="${APP_DIR}/bin/easyrpg-player"

export LD_LIBRARY_PATH="${APP_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export HOME="${SD}/Data/home"
export RPG2K_RTP_PATH="${RTP2K}"
export RPG2K3_RTP_PATH="${RTP2K3}"

mkdir -p "${ROMS_DIR}" "${RTP2K}" "${RTP2K3}" "${PORTS_DIR}" "${HOME}"
chmod +x "${BIN}" 2>/dev/null || true

# Direct game launch (from /Data/ports/<Game>.sh)
if [ -n "${1:-}" ] && [ -d "$1" ]; then
  echo 1 >/tmp/stay_awake
  "${BIN}" --fullscreen --project-path "$1"
  rc=$?
  rm -f /tmp/stay_awake
  exit "${rc}"
fi

# Sync /Data/ports stubs for every RPG Maker 2000/2003 game in /Roms/RPG2000
for stub in "${PORTS_DIR}"/*.sh; do
  [ -f "${stub}" ] || continue
  if grep -q '^# portalos-easyrpg$' "${stub}" 2>/dev/null; then
    rm -f "${stub}"
  fi
done

for entry in "${ROMS_DIR}"/*; do
  [ -d "${entry}" ] || continue
  if [ -f "${entry}/RPG_RT.ldb" ] || [ -f "${entry}/RPG_RT.ini" ] || [ -f "${entry}/rpg_rt.ldb" ]; then
    name="$(basename "${entry}")"
    stub="${PORTS_DIR}/${name}.sh"
    cat >"${stub}" <<EOF
#!/bin/sh
# portalos-easyrpg
exec "${APP_DIR}/launch.sh" "${entry}"
EOF
    chmod +x "${stub}" 2>/dev/null || true
  fi
done

# Launch EasyRPG's built-in game browser in /Roms/RPG2000
echo 1 >/tmp/stay_awake
"${BIN}" --fullscreen --project-path "${ROMS_DIR}"
rc=$?
rm -f /tmp/stay_awake
exit "${rc}"

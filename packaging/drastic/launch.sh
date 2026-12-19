#!/bin/sh
# Optimized DraStic (Nintendo DS) launcher for PortalOS (TG5050, TG5040, TG3040).
# Uses the stock DraStic binary already present in /Emus/NDS/drastic(.original),
# applies A133P/A523 performance tweaks (Threaded 3D, Auto-Frameskip, performance
# CPU governor), and registers all /Roms/NDS games (also in sub folders) in /Data/ports/.

APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
ROMS_DIR="${SD}/Roms/NDS"
PORTS_DIR="${SD}/Data/ports"
PLAT="${PORTAL_PLATFORM:-tg5040}"

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}

# Locate stock DraStic folder on SD card
DRASTIC_DIR=""
for d in "${SD}/Emus/NDS/drastic" "${SD}/Emus/NDS/drastic.original"; do
  if [ -x "${d}/drastic" ] || [ -f "${d}/drastic" ]; then
    DRASTIC_DIR="${d}"
    break
  fi
done

if [ -z "${DRASTIC_DIR}" ]; then
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message "DraStic wurde unter /Emus/NDS/drastic nicht gefunden." "Es ist im offiziellen PortalOS/Trimui-SD-Image enthalten."
  else
    message "DraStic was not found in /Emus/NDS/drastic." "It comes with the official PortalOS/Trimui SD image."
  fi
  exit 1
fi

apply_tweaks() {
  cfg="${DRASTIC_DIR}/config/drastic.cfg"
  mark="${DRASTIC_DIR}/config/.portalos_tuned_v1"
  [ -f "${mark}" ] && return 0
  mkdir -p "${DRASTIC_DIR}/config"
  # Set optimal defaults per hardware platform without wiping existing user settings
  HIRES=0
  ORIENT=2
  [ "${PLAT}" = "tg5050" ] && HIRES=1
  [ "${PLAT}" = "tg3040" ] && ORIENT=0
  set_kv() {
    k="$1"; v="$2"
    if [ -f "${cfg}" ] && grep -q "^${k}[[:space:]]*=" "${cfg}"; then
      sed -i "s|^${k}[[:space:]]*=.*|${k} = ${v}|" "${cfg}"
    else
      printf '%s = %s\n' "${k}" "${v}" >>"${cfg}"
    fi
  }
  set_kv "threaded_3d" "1"
  set_kv "frameskip_type" "2"
  set_kv "frameskip_value" "1"
  set_kv "hires_3d" "${HIRES}"
  set_kv "screen_orientation" "${ORIENT}"
  : >"${mark}"
}

run_nds() {
  rom="$1"
  apply_tweaks
  chmod +x "${DRASTIC_DIR}/drastic" 2>/dev/null || true

  # Performance CPU governor for smooth 60 FPS NDS + audio
  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    [ -w "$g" ] && echo "performance" >"$g" 2>/dev/null || true
  done

  # TG5050 DSI display rotation hook (matches stock Emus/NDS/launch.sh)
  if [ -w /sys/class/drm/card0-DSI-1/rotate ]; then
    echo 1 >/sys/class/drm/card0-DSI-1/rotate 2>/dev/null || true
    echo 1 >/sys/class/drm/card0-DSI-1/force_rotate 2>/dev/null || true
  fi

  export HOME="${SD}"
  export LD_LIBRARY_PATH="${DRASTIC_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
  if [ -f "${DRASTIC_DIR}/libSDL2-2.0.so.0.2600.1" ]; then
    export LD_PRELOAD="${DRASTIC_DIR}/libSDL2-2.0.so.0.2600.1"
  fi

  echo 1 >/tmp/stay_awake
  cd "${DRASTIC_DIR}" || exit 1
  ./drastic "${rom}"
  rc=$?
  rm -f /tmp/stay_awake

  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    [ -w "$g" ] && echo "ondemand" >"$g" 2>/dev/null || true
  done
  exit "${rc}"
}

# Lists the ROMs in ROMS_DIR and up to 3 sub folder levels below it
# (Roms/NDS/Pokemon/x.nds), one per line, sorted. Hidden and cover folders
# (Imgs, media, images, boxart, covers) are skipped.
list_roms() {
  if command -v find >/dev/null 2>&1; then
    find "${ROMS_DIR}" -maxdepth 4 -type f 2>/dev/null
  else
    for f in "${ROMS_DIR}"/*; do [ -f "$f" ] && printf '%s\n' "$f"; done
  fi | while IFS= read -r f; do
    case "/${f#"${ROMS_DIR}"/}" in
      */.*|*/[Ii]mgs/*|*/[Mm]edia/*|*/[Ii]mages/*|*/[Bb]oxart/*|*/[Cc]overs/*) continue ;;
    esac
    case "$(printf '%s' "${f##*.}" | tr '[:upper:]' '[:lower:]')" in
      nds|zip|7z) printf '%s\n' "$f" ;;
    esac
  done | sort
}

# Direct ROM launch (from /Data/ports/<Game>.sh)
if [ -n "${1:-}" ] && [ -f "$1" ]; then
  run_nds "$1"
fi

# App-tab launch: apply tweaks, scan /Roms/NDS/ (with sub folders), register stubs in /Data/ports/
mkdir -p "${ROMS_DIR}" "${PORTS_DIR}"
apply_tweaks

for stub in "${PORTS_DIR}"/*.sh; do
  [ -f "${stub}" ] || continue
  if grep -q '^# portalos-drastic$' "${stub}" 2>/dev/null; then
    rm -f "${stub}"
  fi
done

count=0
first_rom=""
while IFS= read -r f; do
  [ -f "$f" ] || continue
  count=$((count + 1))
  [ -z "${first_rom}" ] && first_rom="$f"
  base="$(basename "$f")"
  name="${base%.*}"
  stub="${PORTS_DIR}/${name} (NDS).sh"
  cat >"${stub}" <<EOF
#!/bin/sh
# portalos-drastic
exec "${APP_DIR}/launch.sh" "${f}"
EOF
  chmod +x "${stub}" 2>/dev/null || true
done <<ROMS
$(list_roms)
ROMS

if [ "${count}" -eq 0 ]; then
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message "DraStic wurde optimiert (Threaded 3D & Performance-Modus)." "Kopiere deine Nintendo-DS-Spiele (.nds / .zip) nach:" "  /Roms/NDS/"
  else
    message "DraStic optimized (Threaded 3D & Performance mode)." "Copy your Nintendo DS games (.nds / .zip) to:" "  /Roms/NDS/"
  fi
  exit 0
fi

if [ "${count}" -eq 1 ]; then
  run_nds "${first_rom}"
fi

if [ "${PORTAL_LANG:-en}" = de ]; then
  message "${count} Nintendo-DS-Spiele gefunden und im Game-Tab eingetragen!" "Du kannst jedes Spiel jetzt direkt unter Game starten."
else
  message "Found ${count} Nintendo DS games and added them to the Game tab!" "You can now launch each game directly under Game."
fi
exit 0

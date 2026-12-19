#!/bin/sh
# High-performance Flycast Standalone v2.7 launcher for PortalOS (TG5050, TG5040, TG3040).
# Applies CPU performance governor + GPU/DRAM devfreq boost + tuned A133P/A523 emu.cfg
# and registers all /Roms/DC games (.chd/.cdi/.gdi/.cue/.zip, also in sub folders) in /Data/ports/.

APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
ROMS_DIR="${SD}/Roms/DC"
BIOS_DIR="${SD}/Bios/dc"
PORTS_DIR="${SD}/Data/ports"
CFG_DIR="${SD}/Data/home/.config/flycast"
DATA_DIR="${SD}/Data/home/.local/share/flycast"
BIN="${APP_DIR}/bin/flycast"

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}

boost_on() {
  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    [ -w "$g" ] && echo "performance" >"$g" 2>/dev/null || true
  done
  for df in /sys/class/devfreq/*gpu* /sys/class/devfreq/*mali* /sys/class/devfreq/*dmc*; do
    [ -d "$df" ] || continue
    [ -w "$df/governor" ] && echo "performance" >"$df/governor" 2>/dev/null || true
  done
}

boost_off() {
  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    [ -w "$g" ] && echo "ondemand" >"$g" 2>/dev/null || true
  done
  for df in /sys/class/devfreq/*gpu* /sys/class/devfreq/*mali* /sys/class/devfreq/*dmc*; do
    [ -d "$df" ] || continue
    [ -w "$df/governor" ] && echo "simple_ondemand" >"$df/governor" 2>/dev/null || true
  done
}

prepare_cfg() {
  mkdir -p "${ROMS_DIR}" "${BIOS_DIR}" "${CFG_DIR}" "${DATA_DIR}" "${PORTS_DIR}"
  [ -f "${CFG_DIR}/emu.cfg" ] || cp "${APP_DIR}/emu.cfg" "${CFG_DIR}/emu.cfg"
  # Symlink Dreamcast BIOS (dc_boot.bin / dc_flash.bin) if placed in /Bios/dc or /Bios
  for f in dc_boot.bin dc_flash.bin naomi.zip awbios.zip; do
    if [ -f "${BIOS_DIR}/${f}" ] && [ ! -e "${DATA_DIR}/${f}" ]; then
      ln -sf "${BIOS_DIR}/${f}" "${DATA_DIR}/${f}" 2>/dev/null || cp "${BIOS_DIR}/${f}" "${DATA_DIR}/${f}"
    elif [ -f "${SD}/Bios/${f}" ] && [ ! -e "${DATA_DIR}/${f}" ]; then
      ln -sf "${SD}/Bios/${f}" "${DATA_DIR}/${f}" 2>/dev/null || cp "${SD}/Bios/${f}" "${DATA_DIR}/${f}"
    fi
  done
}

run_dc() {
  rom="$1"
  prepare_cfg
  chmod +x "${BIN}" 2>/dev/null || true
  export LD_LIBRARY_PATH="${APP_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
  export HOME="${SD}/Data/home"
  export XDG_CONFIG_HOME="${SD}/Data/home/.config"
  export XDG_DATA_HOME="${SD}/Data/home/.local/share"
  export SDL_OPENGL_ES_DRIVER=1

  boost_on
  echo 1 >/tmp/stay_awake
  if [ -n "${rom}" ] && [ -f "${rom}" ]; then
    "${BIN}" "${rom}"
  else
    "${BIN}"
  fi
  rc=$?
  rm -f /tmp/stay_awake
  boost_off
  exit "${rc}"
}

# Lists the ROMs in ROMS_DIR and up to 3 sub folder levels below it
# (Roms/DC/Shenmue/disc.gdi), one per line, sorted. Hidden and cover folders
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
      chd|cdi|gdi|cue|zip) printf '%s\n' "$f" ;;
    esac
  done | sort
}

# Direct ROM launch (from /Data/ports/<Game>.sh)
if [ -n "${1:-}" ] && [ -f "$1" ]; then
  run_dc "$1"
fi

# App-tab launch: prepare config, scan /Roms/DC/ (with sub folders), register stubs in /Data/ports/
prepare_cfg
for stub in "${PORTS_DIR}"/*.sh; do
  [ -f "${stub}" ] || continue
  if grep -q '^# portalos-flycast$' "${stub}" 2>/dev/null; then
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
  stub="${PORTS_DIR}/${name} (DC).sh"
  cat >"${stub}" <<EOF
#!/bin/sh
# portalos-flycast
exec "${APP_DIR}/launch.sh" "${f}"
EOF
  chmod +x "${stub}" 2>/dev/null || true
done <<ROMS
$(list_roms)
ROMS

if [ "${count}" -eq 0 ]; then
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message "Flycast Standalone (Max-Performance-Tweaks) ist bereit." "Kopiere Dreamcast-Spiele (.chd / .cdi / .gdi) nach:" "  /Roms/DC/" "Optionales BIOS (dc_boot.bin) nach /Bios/dc/."
  else
    message "Flycast Standalone (Max-Performance tweaks) is ready." "Copy Dreamcast games (.chd / .cdi / .gdi) to:" "  /Roms/DC/" "Optional BIOS (dc_boot.bin) goes into /Bios/dc/."
  fi
  exit 0
fi

if [ "${count}" -eq 1 ]; then
  run_dc "${first_rom}"
fi

# Open Flycast's own UI / game browser (and games are also in Game tab!)
run_dc ""

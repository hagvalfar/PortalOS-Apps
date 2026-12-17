#!/bin/sh
# Standalone mkxp-z launcher for PortalOS (TG5040 & TG5050).
# Games go in /Roms/RPGMaker/<Game>/, optional RTP in /Bios/RPGMaker/RTP.
# Launching mkxp-z from Apps scans /Roms/RPGMaker and registers every game in
# /Data/ports so it appears directly in PortalOS's Game tab; if only 1 game is
# installed it launches right away. Calling `launch.sh "<game_dir>"` starts
# that game directly.

APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SD="${PORTAL_SDCARD:-/mnt/SDCARD}"
ROMS_DIR="${SD}/Roms/RPGMaker"
RTP_DIR="${SD}/Bios/RPGMaker/RTP"
PORTS_DIR="${SD}/Data/ports"
BIN="${APP_DIR}/bin/mkxp-z"

message() {
  [ -n "${PORTAL_MESSAGE_FILE:-}" ] && printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE}"
  printf '%s\n' "$@" >&2
}

is_rpgmaker_game() {
  d="$1"
  [ -d "$d" ] || return 1
  for f in Game.ini Game.rxproj Game.rvproj Game.rvproj2 Game.rgssad Game.rgss2a Game.rgss3a \
           Data/Scripts.rxdata Data/Scripts.rvdata Data/Scripts.rvdata2; do
    [ -f "${d}/${f}" ] && return 0
  done
  [ -n "$(exec_name "$d")" ]
}

# Games renamed by their makers (Pokemon Uranium: Uranium.exe, Uranium.ini,
# Uranium.rgssad) need mkxp-z's execName: the name of the .ini that has an
# encrypted archive or an .exe of the same name. Empty for Game.*.
exec_name() {
  [ -f "$1/Game.ini" ] && return 0
  for ini in "$1"/*.ini "$1"/*.INI; do
    [ -f "${ini}" ] || continue
    base="${ini%.*}"
    for ext in rgssad rgss2a rgss3a exe EXE; do
      if [ -f "${base}.${ext}" ]; then
        printf '%s' "${base##*/}"
        return 0
      fi
    done
  done
  return 0
}

# mkxp-z picks the KMSDRM video driver when SDL_VIDEODRIVER is unset, which
# the TrimUI firmware does not have ("kmsdrm not available"). Use the
# driver of the firmware's SDL instead: mali on the Smart Pro / Smart Pro S.
pick_video_driver() {
  [ -n "${SDL_VIDEODRIVER:-}" ] && return 0
  for lib in /usr/trimui/lib/libSDL2-2.0.so.0 /usr/lib/libSDL2-2.0.so.0; do
    [ -f "${lib}" ] || continue
    if grep -q -i "mali sdl video" "${lib}" 2>/dev/null || grep -q "MALI_" "${lib}" 2>/dev/null; then
      export SDL_VIDEODRIVER=mali
    fi
    echo "mkxp-z: SDL ${lib}, video driver ${SDL_VIDEODRIVER:-default}" >&2
    return 0
  done
}

run_game() {
  game_dir="$1"
  if [ ! -x "${BIN}" ]; then
    chmod +x "${BIN}" 2>/dev/null || true
  fi
  if [ ! -x "${BIN}" ]; then
    if [ "${PORTAL_LANG:-en}" = de ]; then
      message "mkxp-z Binary nicht gefunden oder nicht ausführbar."
    else
      message "mkxp-z binary missing or not executable."
    fi
    exit 1
  fi

  export LD_LIBRARY_PATH="${APP_DIR}/lib:/usr/trimui/lib:/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
  export SDL_OPENGL_ES_DRIVER=1
  pick_video_driver
  export HOME="${SD}/Data/home"
  mkdir -p "${HOME}"

  # Keep PortalOS awake while playing.
  echo 1 >/tmp/stay_awake

  exe="$(exec_name "${game_dir}")"
  [ -n "${exe}" ] && echo "mkxp-z: execName ${exe}" >&2
  if [ -f "${game_dir}/mkxp.json" ]; then
    cd "${game_dir}" || exit 1
    "${BIN}"
    rc=$?
  else
    RUN_DIR="/tmp/mkxp-z-run"
    rm -rf "${RUN_DIR}"
    mkdir -p "${RUN_DIR}"
    # Inject gameFolder into default mkxp.json without modifying the game folder.
    escaped_dir="$(printf '%s' "${game_dir}" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    extra=""
    [ -n "${exe}" ] && extra="\n    \"execName\": \"$(printf '%s' "${exe}" | sed 's/\\/\\\\/g; s/"/\\"/g')\","
    sed "s|^{|{\n    \"gameFolder\": \"${escaped_dir}\",${extra}|" "${APP_DIR}/mkxp.json" >"${RUN_DIR}/mkxp.json"
    cd "${RUN_DIR}" || exit 1
    "${BIN}"
    rc=$?
    rm -rf "${RUN_DIR}"
  fi

  rm -f /tmp/stay_awake
  echo "mkxp-z exited with ${rc} (${game_dir})" >&2
  exit "${rc}"
}

# Direct game launch (invoked from /Data/ports/<Game>.sh or CLI)
if [ -n "${1:-}" ] && [ -d "$1" ]; then
  run_game "$1"
fi

# App-tab launch: prepare folders, scan /Roms/RPGMaker, sync /Data/ports stubs.
mkdir -p "${ROMS_DIR}" "${RTP_DIR}" "${PORTS_DIR}"

# Remove stale stubs previously created by mkxp-z.
for stub in "${PORTS_DIR}"/*.sh; do
  [ -f "${stub}" ] || continue
  if grep -q '^# portalos-mkxp-z$' "${stub}" 2>/dev/null; then
    rm -f "${stub}"
  fi
done

count=0
first_game=""
for entry in "${ROMS_DIR}"/*; do
  if is_rpgmaker_game "${entry}"; then
    count=$((count + 1))
    [ -z "${first_game}" ] && first_game="${entry}"
    name="$(basename "${entry}")"
    stub="${PORTS_DIR}/${name}.sh"
    cat >"${stub}" <<EOF
#!/bin/sh
# portalos-mkxp-z
exec "${APP_DIR}/launch.sh" "${entry}"
EOF
    chmod +x "${stub}" 2>/dev/null || true
  fi
done

if [ "${count}" -eq 0 ]; then
  if [ "${PORTAL_LANG:-en}" = de ]; then
    message \
      "Keine RPG-Maker-Spiele gefunden." \
      "Kopiere Spiele (XP / VX / VX Ace) nach:" \
      "  /Roms/RPGMaker/<Spielname>/" \
      "Optionales RTP nach /Bios/RPGMaker/RTP."
  else
    message \
      "No RPG Maker games found." \
      "Copy games (XP / VX / VX Ace) to:" \
      "  /Roms/RPGMaker/<GameName>/" \
      "Optional RTP goes into /Bios/RPGMaker/RTP."
  fi
  exit 0
fi

if [ "${count}" -eq 1 ]; then
  run_game "${first_game}"
fi

if [ "${PORTAL_LANG:-en}" = de ]; then
  message \
    "${count} RPG-Maker-Spiele gefunden und im Game-Tab eingetragen!" \
    "Du kannst jedes Spiel jetzt direkt unter Game starten."
else
  message \
    "Found ${count} RPG Maker games and added them to the Game tab!" \
    "You can now launch each game directly under Game."
fi
exit 0

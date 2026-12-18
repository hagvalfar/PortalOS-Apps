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
  printf '%s\n' "$@" >"${PORTAL_MESSAGE_FILE:-/tmp/portal_app_message}"
  printf '%s\n' "$@" >&2
}

is_rpgmaker_game() {
  d="$1"
  [ -d "$d" ] || return 1
  for f in Game.ini Game.rxproj Game.rvproj Game.rvproj2 Game.rgssad Game.rgss2a Game.rgss3a \
           Data/Scripts.rxdata Data/Scripts.rvdata Data/Scripts.rvdata2; do
    [ -f "${d}/${f}" ] && return 0
  done
  [ -n "$(exec_name "$d")" ] && return 0
  for exe in "$d"/*.exe "$d"/*.EXE; do
    [ -f "${exe}" ] && grep -q "RGSS.CabStub" "${exe}" 2>/dev/null && return 0
  done
  return 1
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

# RPG Maker games are plain Ruby (no JIT on aarch64 with Ruby 3.1): they run
# as fast as the CPU clock. While a game runs, CPU and GPU/DRAM devfreq use
# the performance governor; the governors found before are put back after.
BOOST_SAVE=/tmp/mkxp-z-governors
boost_on() {
  : >"${BOOST_SAVE}"
  for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor /sys/class/devfreq/*/governor; do
    [ -w "$g" ] || continue
    old="$(cat "$g" 2>/dev/null)"
    [ -n "${old}" ] && [ "${old}" != performance ] || continue
    echo performance >"$g" 2>/dev/null && printf '%s %s\n' "$g" "${old}" >>"${BOOST_SAVE}"
  done
  c=/sys/devices/system/cpu/cpu0/cpufreq
  echo "mkxp-z: boost cpu0 $(cat $c/scaling_governor 2>/dev/null) $(cat $c/scaling_cur_freq 2>/dev/null)/$(cat $c/cpuinfo_max_freq 2>/dev/null) kHz;$(for d in /sys/class/devfreq/*; do [ -f "$d/cur_freq" ] && printf ' %s %s %s' "${d##*/}" "$(cat "$d/governor" 2>/dev/null)" "$(cat "$d/cur_freq" 2>/dev/null)"; done)" >&2
}
boost_off() {
  [ -f "${BOOST_SAVE}" ] || return 0
  while read -r g old; do
    [ -n "$g" ] && echo "${old}" >"$g" 2>/dev/null
  done <"${BOOST_SAVE}"
  rm -f "${BOOST_SAVE}"
}

# Memory while a game runs, every 15 s: mkxp-z's resident memory, free RAM,
# swap in use (zram) and whether the PortalOS menu still runs. The log gets
# the highest and the last sample.
MEM_LOG="/tmp/mkxp-z-mem.log"
mem_watch() {
  name="$(basename "${BIN}")"
  while sleep 15; do
    pid="$(pidof "${name}" 2>/dev/null | cut -d' ' -f1)"
    [ -n "${pid}" ] || continue
    rss="$(awk '/^VmRSS/{print int($2/1024)}' "/proc/${pid}/status" 2>/dev/null)"
    set -- $(awk '/^MemAvailable/{a=$2} /^SwapTotal/{t=$2} /^SwapFree/{f=$2} END{print int(a/1024), int((t-f)/1024)}' /proc/meminfo)
    menu=no
    pidof portal-xmb >/dev/null 2>&1 && menu=yes
    echo "${rss:-0} available=${1}MB swap_used=${2}MB menu_running=${menu}"
  done
}
mem_report() {
  [ -s "${MEM_LOG}" ] || return 0
  echo "mkxp-z memory peak: rss=$(sort -n "${MEM_LOG}" | tail -n 1 | sed 's/^\([0-9]*\)/\1MB/')" >&2
  echo "mkxp-z memory last: rss=$(tail -n 1 "${MEM_LOG}" | sed 's/^\([0-9]*\)/\1MB/')" >&2
  rm -f "${MEM_LOG}"
}

# Games packed by RPG Maker XP's "compress game data" option are one .exe:
# a self-extracting CAB (LZX) with Game.ini, Game.rgssad, Audio, ... inside
# (Ao Oni). Unpacked once into the game folder with 7-Zip (bin/7zzs).
unpack_rgss_exe() {
  d="$1"
  [ -f "$d/Game.ini" ] && return 0
  [ -n "$(exec_name "$d")" ] && return 0
  for exe in "$d"/*.exe "$d"/*.EXE; do
    [ -f "${exe}" ] || continue
    grep -q "RGSS.CabStub" "${exe}" 2>/dev/null || continue
    echo "mkxp-z: unpacking ${exe}" >&2
    chmod +x "${APP_DIR}/bin/7zzs" 2>/dev/null
    if "${APP_DIR}/bin/7zzs" x -y -o"$d" "${exe}" >&2 && [ -f "$d/Game.ini" ]; then
      rm -f "${exe}"
      return 0
    fi
    return 1
  done
  return 0
}

# The game's engine: XP, VX or VXAce.
rgss_engine() {
  d="$1"
  if [ -f "$d/Game.rgss3a" ] || [ -f "$d/Data/Scripts.rvdata2" ] || ls "$d"/*.rgss3a >/dev/null 2>&1; then
    echo VXAce
  elif [ -f "$d/Game.rgss2a" ] || [ -f "$d/Data/Scripts.rvdata" ] || ls "$d"/*.rgss2a >/dev/null 2>&1; then
    echo VX
  else
    echo XP
  fi
}

# The installed RTP folders for the game's engine (mkxp-z quits when a
# configured one is missing), as JSON list items. RTP/<engine> comes from the
# RPG Maker Catalog's RTP tab; an RTP copied straight into RTP/ counts too.
rtp_json() {
  first=1
  for r in "${RTP_DIR}/$(rgss_engine "$1")" "${RTP_DIR}"; do
    [ -d "$r/Graphics" ] || [ -d "$r/Audio" ] || continue
    [ "${first}" = 1 ] || printf ', '
    printf '"%s"' "$r"
    first=0
  done
}

# The game names an RTP (Game.ini: RTP1=Standard ...) but none is installed.
needs_missing_rtp() {
  ini="$1/Game.ini"
  exe="$(exec_name "$1")"
  [ -n "${exe}" ] && ini="$1/${exe}.ini"
  grep -q -i '^RTP[0-9]*=..*' "${ini}" 2>/dev/null || grep -q -i '^RTP=..*' "${ini}" 2>/dev/null || return 1
  [ -z "$(rtp_json "$1")" ]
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
  # Windows names some game scripts read (Pokemon Essentials: Dir.chdir(ENV["TEMP"])).
  export TEMP=/tmp TMP=/tmp
  mkdir -p "${HOME}"

  # Keep PortalOS awake while playing.
  echo 1 >/tmp/stay_awake

  if ! unpack_rgss_exe "${game_dir}"; then
    rm -f /tmp/stay_awake
    if [ "${PORTAL_LANG:-en}" = de ]; then
      message "Das Spiel konnte nicht entpackt werden." "Ist die Karte voll? Siehe PortalOS/logs/ports.log."
    else
      message "Could not unpack the game." "Is the card full? See PortalOS/logs/ports.log."
    fi
    exit 1
  fi
  exe="$(exec_name "${game_dir}")"
  [ -n "${exe}" ] && echo "mkxp-z: execName ${exe}" >&2
  OUT_LOG="/tmp/mkxp-z-out.log"
  boost_on
  rm -f "${MEM_LOG}"
  mem_watch >"${MEM_LOG}" 2>/dev/null &
  MEM_PID=$!
  # Ended from outside (quit hotkey, power off): keep mkxp-z's output in the log.
  trap 'kill "${MEM_PID}" 2>/dev/null; boost_off; rm -f /tmp/stay_awake; cat "${OUT_LOG}" >&2 2>/dev/null; mem_report; echo "mkxp-z: stopped from outside" >&2; exit 143' TERM INT HUP
  if [ -f "${game_dir}/mkxp.json" ]; then
    cd "${game_dir}" || { boost_off; exit 1; }
    "${BIN}" >"${OUT_LOG}" 2>&1
    rc=$?
  else
    RUN_DIR="/tmp/mkxp-z-run"
    rm -rf "${RUN_DIR}"
    mkdir -p "${RUN_DIR}"
    # Inject gameFolder into default mkxp.json without modifying the game folder.
    escaped_dir="$(printf '%s' "${game_dir}" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    extra="\n    \"RTP\": [$(rtp_json "${game_dir}")],"
    [ -n "${exe}" ] && extra="${extra}\n    \"execName\": \"$(printf '%s' "${exe}" | sed 's/\\/\\\\/g; s/"/\\"/g')\","
    # Preloads: game messages into the log; Ruby 1.8 methods (ruby_classic_wrap);
    # Win32API calls emulated (win32_wrap); Ruby 1.8 regex escapes (rgss_compat).
    pre=""
    for f in portal.rb ruby_classic_wrap.rb win32_wrap.rb rgss_compat.rb; do
      [ -f "${APP_DIR}/preload/${f}" ] && pre="${pre}${pre:+, }\"${APP_DIR}/preload/${f}\""
    done
    [ -n "${pre}" ] && extra="${extra}\n    \"preloadScript\": [${pre}],"
    # FPS once a second into the log, only while this marker file exists.
    [ -f "${SD}/PortalOS/appdata/mkxp-z/printfps" ] && extra="${extra}\n    \"printFPS\": true,"
    sed "s|^{|{\n    \"gameFolder\": \"${escaped_dir}\",${extra}|" "${APP_DIR}/mkxp.json" >"${RUN_DIR}/mkxp.json"
    cd "${RUN_DIR}" || { boost_off; exit 1; }
    "${BIN}" >"${OUT_LOG}" 2>&1
    rc=$?
    cd / && rm -rf "${RUN_DIR}"
  fi

  kill "${MEM_PID}" 2>/dev/null
  boost_off
  rm -f /tmp/stay_awake
  cat "${OUT_LOG}" >&2
  mem_report
  echo "mkxp-z exited with ${rc} (${game_dir})" >&2
  # mkxp-z exits with 0 after an error too: explain the usual ones.
  if grep -q -i "No such file\|ENOENT\|Unable to find\|Failed to mount\|^\[game message\]\|Error)" "${OUT_LOG}" 2>/dev/null; then
    if needs_missing_rtp "${game_dir}"; then
      if [ "${PORTAL_LANG:-en}" = de ]; then
        message "Dieses Spiel braucht das RPG Maker $(rgss_engine "${game_dir}") RTP." \
          "Installiere es im RPG Maker Katalog, Tab RTP," \
          "oder kopiere es nach /Bios/RPGMaker/RTP/$(rgss_engine "${game_dir}")."
      else
        message "This game needs the RPG Maker $(rgss_engine "${game_dir}") RTP." \
          "Install it in the RPG Maker Catalog, RTP tab," \
          "or copy it to /Bios/RPGMaker/RTP/$(rgss_engine "${game_dir}")."
      fi
    else
      gm="$(grep -a '^\[game message\]' "${OUT_LOG}" | tail -n 1 | cut -c16- | cut -c1-120)"
      if [ "${PORTAL_LANG:-en}" = de ]; then
        message "Das Spiel wurde mit einem Fehler beendet." ${gm:+"${gm}"} "Details: PortalOS/logs/ports.log"
      else
        message "The game stopped with an error." ${gm:+"${gm}"} "Details: PortalOS/logs/ports.log"
      fi
    fi
  fi
  rm -f "${OUT_LOG}"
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

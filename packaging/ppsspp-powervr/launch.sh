#!/bin/sh
# PPSSPP 2.0 (PPSSPPSDL_TrimUI, PowerVR build) for the Trimui Brick.
#   launch.sh <game>   started by PortalRetro for a game in /Roms/PSP
#   launch.sh          started from My Apps: opens the PPSSPP menu
# Settings and saves: <SD>/.config/ppsspp (the same place PortalOS uses on
# the Smart Pro). portal.conf can set ppsspp_backend (Vulkan / OpenGL ES),
# ppsspp_resolution (1-3) and cpu_profile (Powersave / Balanced / Max).
set -u

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
PSP_DIR="${APP_DIR}/PSP"
SDCARD="${PORTAL_SDCARD:-/mnt/SDCARD}"
CFG_FILE="${SDCARD}/PortalOS/portal.conf"
CONF_DIR="${SDCARD}/.config/ppsspp/PSP/SYSTEM"
PPSSPP_INI="${CONF_DIR}/ppsspp.ini"
GAME="${1:-}"

read_conf() {
  val=""
  [ -f "${CFG_FILE}" ] && val="$(grep -E "^$1=" "${CFG_FILE}" | tail -n 1 | cut -d= -f2- | tr -d '\r')"
  [ -n "${val}" ] && printf '%s' "${val}" || printf '%s' "$2"
}

CPU_PROFILE="$(read_conf cpu_profile Performance)"
BACKEND="$(read_conf ppsspp_backend Vulkan)"
RES="$(read_conf ppsspp_resolution 1)"
LANG_NAME="$(read_conf language English)"

# A133P: PSP needs all four cores near full clock.
set_cpu() {
  for c in 0 1 2 3; do
    p="/sys/devices/system/cpu/cpu${c}"
    [ -w "${p}/online" ] && echo 1 > "${p}/online" 2>/dev/null
    [ -w "${p}/cpufreq/scaling_governor" ] && echo "$1" > "${p}/cpufreq/scaling_governor" 2>/dev/null
    [ -w "${p}/cpufreq/scaling_min_freq" ] && echo "$2" > "${p}/cpufreq/scaling_min_freq" 2>/dev/null
    [ -w "${p}/cpufreq/scaling_max_freq" ] && echo "$3" > "${p}/cpufreq/scaling_max_freq" 2>/dev/null
  done
  return 0
}
case "${CPU_PROFILE}" in
  Powersave) set_cpu ondemand 600000 1416000 ;;
  Max)       set_cpu performance 2000000 2000000 ;;
  *)         set_cpu performance 1800000 2000000 ;;
esac

# Keep the PowerVR GPU and DRAM from idling at their lowest clock.
DEVFREQ_SAVED="/tmp/portal_ppsspp_devfreq"
rm -f "${DEVFREQ_SAVED}"
if [ "${CPU_PROFILE}" != "Powersave" ]; then
  for df in /sys/class/devfreq/*; do
    [ -w "${df}/governor" ] || continue
    case "${df}" in
      *gpu*|*pvr*|*rgx*|*dram*|*dmc*|*ddrfreq*)
        printf '%s|%s\n' "${df}/governor" "$(cat "${df}/governor" 2>/dev/null)" >> "${DEVFREQ_SAVED}"
        echo performance > "${df}/governor" 2>/dev/null
        ;;
    esac
  done
fi

# First start: the Brick defaults of the PowerVR build.
mkdir -p "${CONF_DIR}"
if [ ! -f "${PPSSPP_INI}" ] && [ -f "${PSP_DIR}/default_configs/SYSTEM/ppsspp-Brick.ini" ]; then
  cp "${PSP_DIR}/default_configs/SYSTEM/ppsspp-Brick.ini" "${PPSSPP_INI}"
fi
if [ -f "${PPSSPP_INI}" ]; then
  if [ "${BACKEND}" = "OpenGL ES" ]; then
    sed -i 's/^GraphicsBackend = .*/GraphicsBackend = 0 (OPENGL)/' "${PPSSPP_INI}"
  else
    sed -i 's/^GraphicsBackend = .*/GraphicsBackend = 3 (VULKAN)/' "${PPSSPP_INI}"
  fi
  case "${RES}" in 1|2|3) sed -i "s/^InternalResolution = .*/InternalResolution = ${RES}/" "${PPSSPP_INI}" ;; esac
  case "${LANG_NAME}" in
    German)     loc=de_DE; sys=4 ;;
    Spanish)    loc=es_ES; sys=3 ;;
    French)     loc=fr_FR; sys=2 ;;
    Italian)    loc=it_IT; sys=5 ;;
    Portuguese) loc=pt_BR; sys=7 ;;
    Polish)     loc=pl_PL; sys=1 ;;
    Japanese)   loc=ja_JP; sys=0 ;;
    *)          loc=en_US; sys=1 ;;
  esac
  sed -i -e "s/^Language = [a-z][a-z]_[A-Z][A-Z].*/Language = ${loc}/" \
         -e "s/^Language = [0-9][0-9]*/Language = ${sys}/" "${PPSSPP_INI}"
fi

# MENU arrives as SDL Guide (10-4) or as a key from portal-powerd: open the
# PPSSPP pause menu with any of them.
CONTROLS_INI="${CONF_DIR}/controls.ini"
PAUSE_KEYS='Pause = 1-111,10-4,10-198,10-110,1-122,1-82'
if [ ! -f "${CONTROLS_INI}" ]; then
  printf '[ControlMapping]\n%s\n' "${PAUSE_KEYS}" > "${CONTROLS_INI}"
elif grep -q '^Pause = ' "${CONTROLS_INI}"; then
  sed -i "s/^Pause = .*/${PAUSE_KEYS}/" "${CONTROLS_INI}"
else
  printf '\n%s\n' "${PAUSE_KEYS}" >> "${CONTROLS_INI}"
fi

BIN="${PSP_DIR}/PPSSPPSDL_TrimUI"
chmod +x "${BIN}" 2>/dev/null
cd "${PSP_DIR}" || exit 1
export HOME="${SDCARD}"
export SDL_GAMECONTROLLERCONFIG_FILE="${PSP_DIR}/assets/gamecontrollerdb.txt"
export LD_LIBRARY_PATH="${PSP_DIR}:/usr/trimui/lib:/lib:/usr/lib"

run() {
  if [ -n "${GAME}" ]; then "${BIN}" --pause-menu-exit "${GAME}"; else "${BIN}"; fi
}
echo "[ppsspp] ${BACKEND}, ${RES}x, ${CPU_PROFILE}: ${GAME:-menu}"
t0="$(date +%s 2>/dev/null || echo 0)"
run
rc=$?
# Vulkan that fails right away: once more with OpenGL ES.
if [ "${rc}" -ne 0 ] && [ "${BACKEND}" != "OpenGL ES" ] && \
   [ $(( $(date +%s 2>/dev/null || echo 0) - t0 )) -le 3 ] && [ -f "${PPSSPP_INI}" ]; then
  echo "[ppsspp] Vulkan failed (${rc}), retrying with OpenGL ES"
  sed -i 's/^GraphicsBackend = .*/GraphicsBackend = 0 (OPENGL)/' "${PPSSPP_INI}"
  run
  rc=$?
fi
echo "[ppsspp] exit ${rc}"

# Back to normal clocks in the background so PortalRetro comes up at once.
(
  set_cpu ondemand 600000 1608000
  if [ -f "${DEVFREQ_SAVED}" ]; then
    while IFS='|' read -r path gov; do
      [ -n "${gov}" ] && echo "${gov}" > "${path}" 2>/dev/null
    done < "${DEVFREQ_SAVED}"
    rm -f "${DEVFREQ_SAVED}"
  fi
) &
exit "${rc}"

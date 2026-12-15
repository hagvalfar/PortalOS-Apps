#!/usr/bin/env bash
# make-icon.sh <out.png> <label> <top colour> <bottom colour>
# 128x128 rounded tile with a vertical gradient and a white label, the look
# of the PortalOS-packaged apps. Needs ImageMagick.
set -euo pipefail
out="$1" label="$2" c1="$3" c2="$4"
font="$(fc-match -f '%{file}' 'DejaVu Sans:bold' 2>/dev/null || true)"
size=46
[[ ${#label} -ge 4 ]] && size=34
[[ ${#label} -ge 5 ]] && size=28
convert -size 128x128 "gradient:${c1}-${c2}" \
  \( -size 128x128 xc:none -fill white -draw "roundrectangle 4,4 123,123 26,26" \) \
  -compose DstIn -composite \
  \( -size 128x128 xc:none -fill none -stroke 'rgba(255,255,255,0.35)' -strokewidth 2 \
     -draw "roundrectangle 5,5 122,122 25,25" \) -compose Over -composite \
  ${font:+-font "$font"} -fill white -pointsize "${size}" -gravity center \
  -annotate +0+2 "${label}" "${out}"

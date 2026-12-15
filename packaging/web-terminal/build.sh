#!/usr/bin/env bash
ID=web-terminal VERSION=1.7.7
source "$(dirname "$0")/../common.sh"
stage
bin="$(fetch "$(pick https://github.com/tsl0922/ttyd/releases/download/1.7.7/ttyd.aarch64 \
                     https://github.com/tsl0922/ttyd/releases/download/1.7.7/ttyd.x86_64)" \
  "$(pick b38acadd89d1d396a0f5649aa52c539edbad07f4bc7348b27b4f4b7219dd4165 \
          8a217c968aba172e0dbf3f34447218dc015bc4d5e59bf51db2f2cd12b7be4f55)" "ttyd-${ARCH}")"
cp "${bin}" "${STAGE}/bin/ttyd"
chmod +x "${STAGE}/bin/ttyd"
lic="$(fetch https://raw.githubusercontent.com/tsl0922/ttyd/1.7.7/LICENSE \
  "$(cat "$(dirname "$0")/LICENSE.sha256")" ttyd-LICENSE)"
cp "${lic}" "${STAGE}/licenses/ttyd-MIT.txt"
rm -f "${STAGE}/LICENSE.sha256"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" ">_" "#3b4252" "#151821"
finish

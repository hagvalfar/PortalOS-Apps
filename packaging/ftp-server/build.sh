#!/usr/bin/env bash
ID=ftp-server VERSION=0.16.10
source "$(dirname "$0")/../common.sh"
stage
tgz="$(fetch "$(pick \
  https://github.com/fclairamb/ftpserver/releases/download/v0.16.10/ftpserver-v0.16.10-linux-arm64.tar.gz \
  https://github.com/fclairamb/ftpserver/releases/download/v0.16.10/ftpserver-v0.16.10-linux-amd64.tar.gz)" \
  "$(pick bf2ab26e0e5c7672785bd6ba7d40d7df37a4586ea33d8b95c68c62e31bd4fff1 \
          48a12cc1a7ce59f84936fafd368028e62884de4c99068bcb9202da0fbad02640)" "ftpserver-${ARCH}.tar.gz")"
tar -xzf "${tgz}" -C "${STAGE}/bin" ftpserver
tar -xzOf "${tgz}" LICENSE > "${STAGE}/licenses/ftpserver-MIT.txt"
"${REPO_ROOT}/packaging/lib/make-icon.sh" "${STAGE}/icon.png" "FTP" "#7b5cd6" "#43299a"
finish

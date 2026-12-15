# Packaging recipes

Apps that the PortalOS project packages itself have a folder here:

| Folder | Upstream | Kind |
|---|---|---|
| `dufs` | [sigoden/dufs](https://github.com/sigoden/dufs) | service, port 5000 |
| `filebrowser` | [filebrowser/filebrowser](https://github.com/filebrowser/filebrowser) | service, port 8080 |
| `syncthing` | [syncthing/syncthing](https://github.com/syncthing/syncthing) | service, port 8384 |
| `ftp-server` | [fclairamb/ftpserver](https://github.com/fclairamb/ftpserver) | service, port 2121 |
| `web-terminal` | [tsl0922/ttyd](https://github.com/tsl0922/ttyd) | service, port 7681 |
| `ssh-server` | Dropbear (build of [josegonzalez/minui-dropbear-server-pak](https://github.com/josegonzalez/minui-dropbear-server-pak)) | service, port 22 |
| `grout`, `itchio` | the upstream NextUI pak, unchanged, plus `portal-launch.sh` | app |
| `audiobookshelf` | launcher only: downloads the upstream pak on first start (no license to redistribute) | app |
| `retroarch` | launcher for `/RetroArch` of the PortalOS SD image | app |
| `moonlight` | launcher for the Moonlight client of the TrimUI firmware (`/usr/trimui/apps/moonlight`) | app |
| `pico8` | launcher (configs from [josegonzalez/minui-pico-8-pak](https://github.com/josegonzalez/minui-pico-8-pak)); PICO-8 itself comes from the user (`/Bios/PICO`) | app |
| `pocket-controller` | [fnune/pocket-controller](https://github.com/fnune/pocket-controller) upstream binary and assets (AGPL, see `SOURCE.txt`) | app |
| `portmaster` | [PortsMaster/PortMaster-GUI](https://github.com/PortsMaster/PortMaster-GUI) TrimUI edition, plus what the stock firmware lacks: `xml`/`pyexpat` for its Python (`pyext/build-pyext.sh`, docker toolchain), the PortalOS theme (`theme/`) and `run_port.sh`, which PortalOS uses to start ports | app |

Each folder holds the PortalOS files (`app.json`, scripts) and `build.sh`,
which downloads the pinned upstream release, checks its SHA-256 and builds
`build/aarch64/<id>-<version>.zip` plus its catalog entry
`build/aarch64/<id>.json`:

```sh
bash packaging/dufs/build.sh                         # device package
PORTALAPP_ARCH=x86_64 bash packaging/dufs/build.sh   # test build for a Linux PC
```

## Services

Services use `lib/service.sh` (copied into the package as
`bin/portal-service.sh`): start detached in their own process group, stop
the whole group, and a password generated on first start
(`PortalOS/appdata/<id>/password`, edit it to choose your own). The start
script writes the line My Apps shows (address, user `portal`, password) to
`$PORTAL_DATA_DIR/service-info.txt`. Everything a service stores lives in
`PortalOS/appdata/<id>` and survives updates.

## Publishing a new version

1. Raise the version in `app.json` and `build.sh` (also for a change of
   the PortalOS scripts only: add a fourth number, e.g. `0.47.0.1`).
2. Build, then create the release `<id>-v<version>` with the zip and the
   icon (`icon-<id>.png`).
3. Copy `build/aarch64/<id>.json` to `apps/<id>/app.json`, keep `icon_url`
   and `featured`, and push. CI downloads and verifies the package.

Never replace the zip of an existing release: GitHub caches downloads for a
few minutes and devices would get a file that does not match the checksum.

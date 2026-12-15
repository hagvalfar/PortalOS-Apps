# Packaging recipes

Apps that the PortalOS project packages itself (mostly programs that were
available in the former NextUI-based store) get a folder here with:

- `build.sh`: fetches the upstream release (pinned version and checksum) and
  assembles the app folder,
- the PortalOS files (`app.json`, scripts, `icon.png`),
- `LICENSE` / notes for the upstream program.

The resulting zip is published as a release of this repository and listed in
`apps/<id>/app.json` like any other app.

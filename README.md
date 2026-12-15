# PortalOS Apps

The app catalog of [PortalOS](https://github.com/hagvalfar/PortalOS), the PSP-style interface for the Trimui Smart Pro S.

PortalOS devices download [`catalog.json`](catalog.json) and show it in *Store → App Store*. The catalog is built automatically from the entries in [`apps/`](apps/).

## Make an app

The package format is specified in [APP_FORMAT.md](https://github.com/hagvalfar/PortalOS/blob/main/docs/APP_FORMAT.md) in the PortalOS repository. In short: a zip with an `app.json` manifest, an `icon.png` and either a `launch.sh` (fullscreen app) or start/stop scripts (background service).

```sh
# Start from a template (needs Python 3, nothing else)
python3 tools/portalapp.py init my-app --id my-app            # fullscreen app
python3 tools/portalapp.py init my-ftp --id my-ftp --service  # background service

# Check it
python3 tools/portalapp.py validate my-app
```

Test it on the device: copy the folder to `/mnt/SDCARD/PortalOS/apps/my-app/` (for example over *USB File Transfer*) and open *Store → My Apps*. What the app prints ends up in `PortalOS/logs/my-app.log`.

## Publish an app

1. **Pack it.** The tool zips the folder and writes the catalog entry with the checksum:

   ```sh
   python3 tools/portalapp.py pack my-app \
     --url https://github.com/<you>/<repo>/releases/download/v1.0.0/my-app-1.0.0.zip \
     --entry apps/my-app/app.json
   ```

2. **Upload the zip** to a release of your own GitHub repository, at exactly that URL.
3. **Open a pull request** here with `apps/<id>/app.json` (and `apps/<id>/icon.png`, 128×128 PNG, shown before the app is installed). CI downloads your package, checks the checksum and the manifest, and that `id`, `version` and `type` match the zip.
4. After the merge, CI rebuilds `catalog.json`; devices see the app the next time the store loads.

**Updates:** publish a new release, then change `version` and `download` in your `apps/<id>/app.json` (running `pack` again with `--entry` does both). Devices offer the update when the version is higher.

### Rules

- Only software you may redistribute. Put the license into `app.json` (`"license": "MIT"`).
- No proprietary binaries the user has to own (bring-your-own files are fine, see PICO-8).
- The app quits back to PortalOS with the gamepad and stores its data in `$PORTAL_DATA_DIR`.
- `featured` (offered in the setup wizard) is set by the maintainers.

## Repository layout

| Path | Content |
|---|---|
| `apps/<id>/app.json` | catalog entry: the app's manifest plus `download` (`url`, `sha256`, `size`); entries without `download` are shown as *Coming soon* |
| `apps/<id>/icon.png` | store icon (optional) |
| `catalog.json` | generated, do not edit |
| `tools/portalapp.py` | init / validate / pack / check-entry / build-catalog |
| `template/` | starting points for an app and a service |
| `packaging/` | build recipes for apps the project packages itself |

## License

The tools, templates, recipes and scripts of this repository are under the [MIT License](LICENSE). Every app keeps the license of its authors; packages carry them in `licenses/`, and each catalog entry names it in `license`.

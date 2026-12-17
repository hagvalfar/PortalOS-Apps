#!/usr/bin/env python3
"""portalapp: create, check and pack PortalOS apps, and build the catalog.

The rules match what PortalOS enforces on the device (src/apps/apps.cpp in
hagvalfar/PortalOS; specification: docs/APP_FORMAT.md there).

  portalapp.py init <dir> --id my-app [--service]   new app from the template
  portalapp.py validate <dir|zip>                   check a package
  portalapp.py pack <dir> [-o out.zip] [--url URL] [--entry FILE]
                                                    validate + zip, write/print the catalog entry
  portalapp.py check-entry [--download] <apps/<id>/app.json ...>
  portalapp.py build-catalog [-o catalog.json] [--check]

Only the Python standard library is used.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

MANIFEST_SCHEMA = 1
CATALOG_SCHEMA = 1
ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{1,47}$")
VERSION_RE = re.compile(r"^[0-9][0-9A-Za-z.+-]{0,31}$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")
LANGS = {"en", "de", "es", "fr", "it", "pt", "pl", "ja"}
CATEGORIES = {"Games", "Emulation", "Media", "Streaming", "ROM Management",
              "File Transfer", "Sync", "Tools", "Developer Tools"}
MAX_PACKAGE = 512 * 1024 * 1024
MAX_ICON = 512 * 1024
REPO_ROOT = Path(__file__).resolve().parent.parent
RAW_BASE = "https://raw.githubusercontent.com/hagvalfar/PortalOS-Apps/main"


class Problems:
    """Collects errors (fatal) and warnings for one item."""

    def __init__(self, label: str):
        self.label = label
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, msg: str) -> None:
        self.errors.append(msg)

    def warn(self, msg: str) -> None:
        self.warnings.append(msg)

    def report(self) -> bool:
        for w in self.warnings:
            print(f"  warning: {self.label}: {w}")
        for e in self.errors:
            print(f"  ERROR:   {self.label}: {e}")
        return not self.errors


def safe_rel_path(p: str) -> bool:
    if not p or p.startswith("/") or "\\" in p:
        return False
    return ".." not in PurePosixPath(p).parts


def check_localized(value, field: str, required: bool, pr: Problems) -> None:
    if value is None:
        if required:
            pr.error(f'missing "{field}"')
        return
    if isinstance(value, str):
        if not value.strip():
            pr.error(f'"{field}" is empty')
        return
    if not isinstance(value, dict) or not value:
        pr.error(f'"{field}" must be a string or {{"en": ..., "de": ...}}')
        return
    for lang, text in value.items():
        if lang not in LANGS:
            pr.warn(f'"{field}" has unknown language "{lang}" (known: {", ".join(sorted(LANGS))})')
        if not isinstance(text, str) or not text.strip():
            pr.error(f'"{field}.{lang}" must be a non-empty string')
    if "en" not in value:
        pr.warn(f'"{field}" has no "en" text (used when the user\'s language is missing)')


def version_key(v: str) -> list:
    """Numeric comparison like PortalOS' is_newer_version (1.10 > 1.9)."""
    return [int(x) for x in re.findall(r"\d+", v)]


def check_manifest(m, pr: Problems) -> None:
    """Rules of parse_app_manifest() in PortalOS."""
    if not isinstance(m, dict):
        pr.error("manifest is not a JSON object")
        return
    schema = m.get("schema")
    if not isinstance(schema, int) or schema < 1:
        pr.error('missing or invalid "schema" (use 1)')
    elif schema > MANIFEST_SCHEMA:
        pr.error(f"schema {schema} is newer than this tool knows ({MANIFEST_SCHEMA})")
    app_id = m.get("id")
    if not isinstance(app_id, str) or not ID_RE.match(app_id):
        pr.error('invalid "id": 2-48 chars, lower-case letters, digits and "-", starting with a letter or digit')
    version = m.get("version")
    if not isinstance(version, str) or not VERSION_RE.match(version):
        pr.error('invalid "version" (starts with a digit, e.g. 1.2.0)')
    check_localized(m.get("name"), "name", True, pr)
    check_localized(m.get("description"), "description", False, pr)
    if m.get("description") is None:
        pr.warn('no "description"')
    cat = m.get("category")
    if cat is not None and cat not in CATEGORIES:
        pr.warn(f'category "{cat}" is not translated on the device (known: {", ".join(sorted(CATEGORIES))})')
    for f in ("author", "license", "homepage", "min_portalos", "category"):
        if f in m and not isinstance(m[f], str):
            pr.error(f'"{f}" must be a string')
    if "min_portalos" in m and isinstance(m["min_portalos"], str) and not version_key(m["min_portalos"]):
        pr.error('"min_portalos" must be a version like 0.45')
    if "needs" in m and not (isinstance(m["needs"], list) and all(isinstance(x, str) for x in m["needs"])):
        pr.error('"needs" must be a list of strings')
    if "devices" in m:
        devs = m["devices"]
        if not (isinstance(devs, list) and devs and all(d in ("tg5040", "tg5050", "tg3040") for d in devs)):
            pr.error('"devices" must be a non-empty list of tg5040, tg5050, tg3040')
        elif "min_portalos" not in m or version_key(m.get("min_portalos", "")) < version_key("0.52"):
            pr.warn('"devices" is only honoured from PortalOS 0.52: set "min_portalos" to 0.52')

    typ = m.get("type", "app")
    if typ == "app":
        launch = m.get("launch", "launch.sh")
        if not isinstance(launch, str) or not safe_rel_path(launch):
            pr.error('invalid "launch" path')
        if "service" in m:
            pr.warn('"service" is ignored for type "app"')
    elif typ == "service":
        svc = m.get("service")
        if not isinstance(svc, dict):
            pr.error('a service needs a "service" object with "start" and "stop"')
            return
        for key in ("start", "stop"):
            if not isinstance(svc.get(key), str) or not safe_rel_path(svc[key]):
                pr.error(f'"service.{key}" must be a relative script path')
        if "status" in svc and (not isinstance(svc["status"], str) or not safe_rel_path(svc["status"])):
            pr.error('"service.status" must be a relative script path')
        if "info" in svc and not isinstance(svc["info"], str):
            pr.error('"service.info" must be a string')
    else:
        pr.error('"type" must be "app" or "service"')


def scripts_of(m: dict) -> list[str]:
    if m.get("type", "app") == "service":
        svc = m.get("service", {})
        return [svc[k] for k in ("start", "stop", "status") if isinstance(svc.get(k), str)]
    return [m.get("launch", "launch.sh")]


def read_package(path: Path, pr: Problems):
    """Returns (manifest, file names relative to the package root) or (None, None)."""
    names: list[str] = []
    if path.is_dir():
        for root, _dirs, files in os.walk(path):
            for f in files:
                names.append((Path(root) / f).relative_to(path).as_posix())
        manifest_text = (path / "app.json").read_text(encoding="utf-8") if (path / "app.json").exists() else None
    else:
        try:
            with zipfile.ZipFile(path) as z:
                entries = [i.filename for i in z.infolist() if not i.is_dir()]
                for n in entries:
                    if not safe_rel_path(n):
                        pr.error(f"unsafe path in zip: {n}")
                        return None, None
                prefix = ""
                if "app.json" not in entries:
                    tops = {n.split("/", 1)[0] for n in entries if "/" in n}
                    root_files = [n for n in entries if "/" not in n]
                    if len(tops) == 1 and not root_files and f"{next(iter(tops))}/app.json" in entries:
                        prefix = next(iter(tops)) + "/"
                names = [n[len(prefix):] for n in entries if n.startswith(prefix)]
                manifest_text = z.read(prefix + "app.json").decode("utf-8") if "app.json" in names else None
        except zipfile.BadZipFile:
            pr.error("not a valid zip file")
            return None, None
    if manifest_text is None:
        pr.error("app.json not found at the package root")
        return None, None
    try:
        manifest = json.loads(manifest_text)
    except json.JSONDecodeError as e:
        pr.error(f"app.json: {e}")
        return None, None
    return manifest, names


def validate_package(path: Path, quiet: bool = False):
    pr = Problems(str(path))
    manifest, names = read_package(path, pr)
    if manifest is not None:
        check_manifest(manifest, pr)
        if not pr.errors:
            for s in scripts_of(manifest):
                if s not in names:
                    pr.error(f"script missing in package: {s}")
        if not manifest.get("license"):
            pr.warn('no "license"')
        if "icon.png" not in names:
            pr.warn("no icon.png (128x128 PNG recommended)")
        for n in ("download", "icon_url", "featured"):
            if isinstance(manifest, dict) and n in manifest:
                pr.warn(f'"{n}" belongs in the catalog entry, not in the package')
    ok = pr.report()
    if ok and not quiet:
        print(f"ok: {path} ({manifest['id']} {manifest['version']})")
    return manifest if ok else None


def check_entry_fields(entry: dict, pr: Problems, expect_id: str | None) -> None:
    check_manifest(entry, pr)
    if entry.get("download") and not entry.get("license"):
        pr.warn('no "license"')
    if expect_id and entry.get("id") != expect_id:
        pr.error(f'"id" is "{entry.get("id")}" but the folder is apps/{expect_id}/')
    dl = entry.get("download")
    if dl is not None:
        if not isinstance(dl, dict):
            pr.error('"download" must be an object')
            return
        url = dl.get("url")
        allowed = ("https://", "file://") if os.environ.get("PORTALAPP_TEST_FILE_URLS") else ("https://",)
        if not isinstance(url, str) or not url.startswith(allowed):
            pr.error('"download.url" must be an https:// URL')
        if not isinstance(dl.get("sha256"), str) or not SHA_RE.match(dl["sha256"]):
            pr.error('"download.sha256" must be 64 lower-case hex characters')
        if "size" in dl and not (isinstance(dl["size"], int) and dl["size"] > 0):
            pr.error('"download.size" must be the size in bytes')
    if "icon_url" in entry and not (isinstance(entry["icon_url"], str) and entry["icon_url"].startswith("https://")):
        pr.error('"icon_url" must be an https:// URL')
    if "featured" in entry and not isinstance(entry["featured"], bool):
        pr.error('"featured" must be true or false')


def download(url: str, dest: Path, limit: int) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": "PortalOS-Apps-CI"})
    with urllib.request.urlopen(req, timeout=60) as r, open(dest, "wb") as out:
        total = 0
        while True:
            chunk = r.read(1 << 16)
            if not chunk:
                break
            total += len(chunk)
            if total > limit:
                raise ValueError(f"larger than {limit} bytes")
            out.write(chunk)


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def check_entry(path: Path, fetch: bool) -> bool:
    pr = Problems(str(path))
    try:
        entry = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as e:
        pr.error(str(e))
        return pr.report()
    expect_id = path.parent.name if path.parent.parent.name == "apps" else None
    check_entry_fields(entry, pr, expect_id)
    icon = path.parent / "icon.png"
    if icon.exists():
        data = icon.read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            pr.error("icon.png is not a PNG")
        elif len(data) > MAX_ICON:
            pr.error(f"icon.png is larger than {MAX_ICON // 1024} KB")
    if fetch and not pr.errors and isinstance(entry.get("download"), dict):
        dl = entry["download"]
        with tempfile.TemporaryDirectory() as tmp:
            pkg = Path(tmp) / "package.zip"
            try:
                download(dl["url"], pkg, MAX_PACKAGE)
            except Exception as e:  # noqa: BLE001 - report any download problem
                pr.error(f"download failed: {e}")
                return pr.report()
            actual = sha256_of(pkg)
            if actual != dl["sha256"]:
                pr.error(f"sha256 mismatch: package is {actual}")
            if "size" in dl and pkg.stat().st_size != dl["size"]:
                pr.error(f"size mismatch: package is {pkg.stat().st_size} bytes")
            ppr = Problems(f"{path} (package)")
            manifest, names = read_package(pkg, ppr)
            if manifest is not None:
                check_manifest(manifest, ppr)
                for key in ("id", "version", "type"):
                    if manifest.get(key, "app" if key == "type" else None) != entry.get(key, "app" if key == "type" else None):
                        ppr.error(f'"{key}" in the package ({manifest.get(key)}) differs from the catalog entry ({entry.get(key)})')
                for s in scripts_of(manifest):
                    if s not in names:
                        ppr.error(f"script missing in package: {s}")
            if not ppr.report():
                pr.error("package check failed")
    ok = pr.report()
    if ok:
        state = "verified" if fetch and entry.get("download") else ("coming soon" if not entry.get("download") else "ok")
        print(f"ok: {path} ({entry['id']} {entry['version']}, {state})")
    return ok


def build_catalog(apps_dir: Path) -> tuple[dict, bool]:
    ok = True
    apps = []
    for entry_path in sorted(apps_dir.glob("*/app.json")):
        pr = Problems(str(entry_path))
        entry = json.loads(entry_path.read_text(encoding="utf-8"))
        check_entry_fields(entry, pr, entry_path.parent.name)
        if not pr.report():
            ok = False
            continue
        if "icon_url" not in entry and (entry_path.parent / "icon.png").exists():
            entry["icon_url"] = f"{RAW_BASE}/apps/{entry['id']}/icon.png"
        apps.append(entry)

    def sort_key(a):
        name = a["name"] if isinstance(a["name"], str) else a["name"].get("en", next(iter(a["name"].values())))
        return (not a.get("featured", False), not bool(a.get("download")), name.lower())

    apps.sort(key=sort_key)
    return {"schema": CATALOG_SCHEMA, "apps": apps}, ok


def dump_json(obj) -> str:
    return json.dumps(obj, indent=2, ensure_ascii=False) + "\n"


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

def cmd_init(args) -> int:
    dest = Path(args.dir)
    if dest.exists() and any(dest.iterdir()):
        print(f"{dest} exists and is not empty")
        return 1
    if not ID_RE.match(args.id):
        print("invalid id: lower-case letters, digits and '-', 2-48 chars")
        return 1
    src = REPO_ROOT / "template" / ("service" if args.service else "app")
    shutil.copytree(src, dest, dirs_exist_ok=True)
    manifest_path = dest / "app.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest["id"] = args.id
    manifest_path.write_text(dump_json(manifest), encoding="utf-8")
    print(f"created {dest} ({'service' if args.service else 'app'} \"{args.id}\"). Edit app.json, then: portalapp.py validate {dest}")
    return 0


def cmd_validate(args) -> int:
    results = [validate_package(Path(p)) is not None for p in args.paths]
    return 0 if all(results) else 1


def cmd_pack(args) -> int:
    src = Path(args.dir)
    manifest = validate_package(src, quiet=True)
    if manifest is None:
        return 1
    out = Path(args.output or f"{manifest['id']}-{manifest['version']}.zip")
    skip = {".git", ".DS_Store", "__pycache__"}
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(src):
            dirs[:] = sorted(d for d in dirs if d not in skip)
            for f in sorted(files):
                if f in skip:
                    continue
                full = Path(root) / f
                rel = full.relative_to(src).as_posix()
                info = zipfile.ZipInfo(rel, date_time=(2020, 1, 1, 0, 0, 0))
                info.external_attr = (0o755 if (rel.endswith(".sh") or rel.startswith("bin/")) else 0o644) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(info, full.read_bytes())
    entry = dict(manifest)
    entry["download"] = {
        "url": args.url or f"https://github.com/<you>/<repo>/releases/download/v{manifest['version']}/{out.name}",
        "sha256": sha256_of(out),
        "size": out.stat().st_size,
    }
    print(f"packed {out} ({entry['download']['size']} bytes, sha256 {entry['download']['sha256']})")
    if args.entry:
        Path(args.entry).parent.mkdir(parents=True, exist_ok=True)
        Path(args.entry).write_text(dump_json(entry), encoding="utf-8")
        print(f"wrote catalog entry {args.entry}")
    else:
        print(f"\nCatalog entry for apps/{manifest['id']}/app.json:\n")
        print(dump_json(entry))
    return 0


def cmd_check_entry(args) -> int:
    paths = [Path(p) for p in args.paths] or sorted((REPO_ROOT / "apps").glob("*/app.json"))
    results = [check_entry(p, args.download) for p in paths]
    print(f"{sum(results)}/{len(results)} entries ok")
    return 0 if all(results) else 1


def cmd_build_catalog(args) -> int:
    catalog, ok = build_catalog(REPO_ROOT / "apps")
    if not ok:
        return 1
    text = dump_json(catalog)
    out = Path(args.output)
    if args.check:
        current = out.read_text(encoding="utf-8") if out.exists() else ""
        if current != text:
            print(f"{out} is out of date: run tools/portalapp.py build-catalog")
            return 1
        print(f"{out} is up to date ({len(catalog['apps'])} apps)")
        return 0
    out.write_text(text, encoding="utf-8")
    print(f"wrote {out} ({len(catalog['apps'])} apps)")
    return 0


def main() -> int:
    p = argparse.ArgumentParser(prog="portalapp.py", description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("init", help="create a new app from the template")
    s.add_argument("dir")
    s.add_argument("--id", required=True)
    s.add_argument("--service", action="store_true", help="a background service instead of a fullscreen app")
    s.set_defaults(func=cmd_init)

    s = sub.add_parser("validate", help="check an app folder or zip")
    s.add_argument("paths", nargs="+")
    s.set_defaults(func=cmd_validate)

    s = sub.add_parser("pack", help="validate and zip an app folder, print its catalog entry")
    s.add_argument("dir")
    s.add_argument("-o", "--output")
    s.add_argument("--url", help="download URL to put into the catalog entry")
    s.add_argument("--entry", help="write the catalog entry to this file (e.g. apps/<id>/app.json)")
    s.set_defaults(func=cmd_pack)

    s = sub.add_parser("check-entry", help="check catalog entries (apps/<id>/app.json)")
    s.add_argument("paths", nargs="*")
    s.add_argument("--download", action="store_true", help="download each package and verify it")
    s.set_defaults(func=cmd_check_entry)

    s = sub.add_parser("build-catalog", help="build catalog.json from apps/*/app.json")
    s.add_argument("-o", "--output", default=str(REPO_ROOT / "catalog.json"))
    s.add_argument("--check", action="store_true", help="fail if catalog.json is out of date")
    s.set_defaults(func=cmd_build_catalog)

    args = p.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())

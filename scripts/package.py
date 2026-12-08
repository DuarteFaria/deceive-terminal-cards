"""Build the Briefcase server package (dist/TerminalCards-windows-x64-<version>.zip, dist/catalog.json) and
the HUD client mod (dist/TerminalCardsHUD-windows-x64-<version>.zip).

    python scripts/package.py 0.1.0 --repo owner/name
    python scripts/package.py 0.1.0 --repo owner/name --install "%LOCALAPPDATA%/Briefcase/ServerApp/servers/<id>"
    python scripts/package.py 0.1.0 --repo owner/name --install-hud "<game>/DeceiveInc/Binaries/Win64"

--install extracts the server package into a stopped server's folder and enables it, as Briefcase does.
--install-hud extracts the HUD into a Briefcase client's Win64 folder; its enabled.txt turns it on.
"""

import argparse
import hashlib
import json
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD_ID, HUD_ID = "terminalcards", "terminalcardshud"


def build(version: str, repo: str, out: Path) -> Path:
    mod = ROOT / f"mod/ue4ss/Mods/{MOD_ID}"
    # Briefcase refuses a package without a UE4SS C++ mod; native/stub.c builds a no-op one.
    if not (mod / "dlls/main.dll").is_file():
        raise SystemExit("build dlls/main.dll first (see README, Develop)")
    out.mkdir(exist_ok=True)
    archive = out / f"TerminalCards-windows-x64-{version}.zip"
    files = {f"Scripts/{path.name}": path for path in mod.glob("Scripts/*.lua")}
    files |= {"dlls/main.dll": mod / "dlls/main.dll"} | {name: ROOT / name for name in ("README.md", "DECK.md", "DESIGN.md", "LICENSE")}
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as package:
        for name, path in sorted(files.items()):
            package.write(path, f"ue4ss/Mods/{MOD_ID}/{name}")
        # The mod writes to Data, which must exist; Briefcase skips folder entries, so it gets a file.
        # Nothing else goes there, so a host's config.json survives an update.
        package.writestr(f"ue4ss/Mods/{MOD_ID}/Data/.keep", "")
    home = f"https://github.com/{repo}"
    catalog = {
        "schemaVersion": 3,
        "mods": [{
            "id": MOD_ID,
            "name": "Terminal Cards",
            "description": "Every vault terminal a spy completes deals them a power-up card for the rest of the match. Needs Hot Balance.",
            "version": version,
            "author": repo.split("/")[0],
            "documentationUrl": f"{home}#readme",
            "homepageUrl": home,
            "packages": {"windows-x64": {
                "downloadUrl": f"{home}/releases/download/v{version}/{archive.name}",
                "archiveSha256": hashlib.sha256(archive.read_bytes()).hexdigest(),
            }},
        }],
    }
    (out / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n", encoding="utf-8")
    return archive


def build_hud(version: str, out: Path) -> Path:
    out.mkdir(exist_ok=True)
    archive = out / f"TerminalCardsHUD-windows-x64-{version}.zip"
    files = {f"Scripts/{path.name}": path for path in (ROOT / f"mod/ue4ss/Mods/{HUD_ID}").glob("Scripts/*.lua")}
    files["Scripts/json.lua"] = ROOT / f"mod/ue4ss/Mods/{MOD_ID}/Scripts/json.lua"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as package:
        for name, path in sorted(files.items()):
            package.write(path, f"ue4ss/Mods/{HUD_ID}/{name}")
        package.writestr(f"ue4ss/Mods/{HUD_ID}/enabled.txt", "")
    return archive


def install(archive: Path, server: Path) -> None:
    with zipfile.ZipFile(archive) as package:
        package.extractall(server)
    mods = server / "ue4ss" / "Mods" / "mods.txt"
    lines = [line for line in mods.read_text(encoding="utf-8").splitlines() if line.split(":")[0].strip() != MOD_ID]
    mods.write_text("\n".join(lines + [f"{MOD_ID} : 1"]) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("--repo", required=True, help="GitHub owner/name the release is published to")
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    parser.add_argument("--install", type=Path, help="server folder (the one holding ue4ss) to install into")
    parser.add_argument("--install-hud", type=Path, help="Briefcase client Win64 folder to install the HUD into")
    options = parser.parse_args()
    archive, hud = build(options.version, options.repo, options.out), build_hud(options.version, options.out)
    print(archive)
    print(hud)
    if options.install:
        install(archive, options.install)
        print(f"installed into {options.install}")
    if options.install_hud:
        with zipfile.ZipFile(hud) as package:
            package.extractall(options.install_hud)
        print(f"HUD installed into {options.install_hud}")

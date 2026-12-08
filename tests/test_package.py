import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

from package import build, build_hud, install  # noqa: E402


class PackageTest(unittest.TestCase):
    def test_shipped_lua_compiles(self):
        from lupa import lua54
        compile_error = lua54.LuaRuntime().eval("function(source, name) return select(2, load(source, '=' .. name)) end")
        for script in (ROOT / "mod").rglob("*.lua"):
            with self.subTest(script=script.name):
                self.assertIsNone(compile_error(script.read_text(encoding="utf-8"), script.name))

    def test_the_hud_ships_its_scripts_the_shared_json_and_turns_itself_on(self):
        with zipfile.ZipFile(build_hud("1.2.3", Path(tempfile.mkdtemp()))) as package:
            self.assertEqual(sorted(name.removeprefix("ue4ss/Mods/terminalcardshud/") for name in package.namelist()),
                             ["Scripts/hand.lua", "Scripts/json.lua", "Scripts/main.lua", "enabled.txt"])

    @unittest.skipUnless((ROOT / "mod/ue4ss/Mods/terminalcards/dlls/main.dll").is_file(), "stub DLL not built")
    def test_build_and_install_enable_the_mod_like_briefcase(self):
        folder = Path(tempfile.mkdtemp())
        archive = build("1.2.3", "someone/terminalcards", folder / "dist")
        with zipfile.ZipFile(archive) as package:
            self.assertEqual(sorted(name.removeprefix("ue4ss/Mods/terminalcards/") for name in package.namelist()),
                             ["DECK.md", "DESIGN.md", "Data/.keep", "LICENSE", "README.md", "Scripts/cards.lua", "Scripts/json.lua",
                              "Scripts/main.lua", "dlls/main.dll"])
        mods = folder / "server" / "ue4ss" / "Mods" / "mods.txt"
        config = mods.parent / "terminalcards" / "Data" / "config.json"
        config.parent.mkdir(parents=True)
        config.write_text('{"bots_get_cards": true}')
        mods.write_text("dihotbalance : 1\nterminalcards : 0\n")
        install(archive, folder / "server")
        self.assertEqual(mods.read_text().splitlines(), ["dihotbalance : 1", "terminalcards : 1"])
        self.assertEqual(config.read_text(), '{"bots_get_cards": true}')


if __name__ == "__main__":
    unittest.main()

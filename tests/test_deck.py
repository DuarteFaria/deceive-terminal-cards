import sys
import unittest
from pathlib import Path

from lupa import lua54

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import deck  # noqa: E402


class DeckTest(unittest.TestCase):
    def test_prints_each_cards_chance_and_levels_and_refuses_what_the_server_would(self):
        default = deck.deck("{}")
        self.assertIn("Intel Dump (intel_dump): 11.2% per draw\n    I-III   +5 intel\n", default)
        self.assertIn("Hollow Points (hollow_points): never drawn", default)
        self.assertIn("Getaway (getaway): dealt with the package", default)
        self.assertIn("Getaway (getaway): 2.2% per draw, dealt with the package", deck.deck('{"pool": {"getaway": {"weight": 1}}}'))
        # An empty tier's draws roll down: with no civilians, staff gets its own odds plus theirs.
        no_civilians = deck.deck('{"pool": {"intel_dump": false, "vitality": false, "extended_mag": false, "second_wind": false}}')
        self.assertIn("Overclock (overclock): 24.0% per draw", no_civilians)
        self.assertIn("CIVILIAN: 0% of draws", no_civilians)
        self.assertIn("STAFF: 72% of draws", no_civilians)
        with self.assertRaisesRegex(lua54.LuaError, "unknown setting tier"):
            deck.deck('{"tier": {"vip": 0}}')


if __name__ == "__main__":
    unittest.main()

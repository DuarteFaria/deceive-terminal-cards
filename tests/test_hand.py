"""The HUD client mod's view logic (hand.lua) against messages shaped like the server's."""

import json
import unittest
from pathlib import Path

from lupa import lua54

MODS = Path(__file__).resolve().parent.parent / "mod/ue4ss/Mods"


def card(id, tier, kind="stat", level=1, max_level=3, **extra):
    return {"id": id, "name": id.replace("_", " ").title(), "tier": tier, "kind": kind, "level": level, "max_level": max_level,
            "text": "", **extra}


class HandTest(unittest.TestCase):
    def setUp(self):
        self.lua = lua54.LuaRuntime()
        self.hand = self.lua.execute((MODS / "terminalcardshud/Scripts/hand.lua").read_text())
        self.json = self.lua.execute((MODS / "terminalcards/Scripts/json.lua").read_text())
        self.view = self.hand.new()

    def receive(self, now, cards, drawn=None, prefix="TC1 "):
        message = {"cards": cards, **({"drawn": drawn} if drawn else {})}
        return self.hand.receive(self.view, prefix + json.dumps(message), now, self.json.decode)

    def frame(self, now):
        frame = self.hand.frame(self.view, now)
        listed = lambda entries: [(e.card.id, e.left, e.spent) for e in entries.values()]
        return frame, listed(frame.strip), listed(frame.all)

    def test_a_dealt_card_flies_in_holds_and_tucks_away_then_the_next_one_comes(self):
        self.assertFalse(self.receive(0, [], prefix="BT1 "))
        with self.assertRaises(Exception):
            self.hand.receive(self.view, 'TC1 {"cards": false}', 0, self.json.decode)
        self.assertEqual(len(self.view.cards), 0)  # a bad message leaves the hand as it was
        vitality, master_key = card("vitality", "civilian"), card("master_key", "staff", kind="instant")
        self.assertTrue(self.receive(10, [vitality, master_key], [{"id": "vitality", "source": "terminal", "terminal": 1},
                                                                  {"id": "master_key", "source": "bounty"}]))
        hand = self.hand
        frame, _, _ = self.frame(10)
        self.assertEqual((frame.reveal.card.id, frame.reveal.opacity, frame.reveal.slide), ("vitality", 0, 90))
        self.assertEqual(hand.source(frame.reveal), "TERMINAL 1")
        frame, _, _ = self.frame(10 + hand.ENTER)
        self.assertEqual((frame.reveal.opacity, frame.reveal.angle, frame.reveal.slide), (1, -3, 0))
        frame, _, _ = self.frame(10 + hand.ENTER + hand.HOLD + hand.LEAVE)
        self.assertEqual(frame.reveal.card.id, "master_key")  # starts as the first one ends
        self.assertEqual((frame.reveal.opacity, hand.source(frame.reveal)), (0, "BOUNTY"))
        frame, _, _ = self.frame(30)
        self.assertIsNone(frame.reveal)

    def test_the_strip_keeps_working_cards_rarest_first_and_a_boost_until_it_wears_off(self):
        cards = [card("vitality", "civilian", level=2), card("last_stand", "elite", kind="armed", max_level=2),
                 card("intel_dump", "civilian", kind="instant"), card("adrenaline", "guard", kind="instant", seconds=20)]
        self.receive(100, cards, [{"id": "adrenaline", "source": "terminal", "terminal": 3}])
        frame, strip, everything = self.frame(100.5)
        self.assertEqual(strip, [("last_stand", None, False), ("adrenaline", 20, False), ("vitality", None, False)])
        self.assertEqual(everything[-1], ("intel_dump", None, True))
        shape = frame.shape
        frame, strip, _ = self.frame(119.2)
        self.assertEqual((strip[1], frame.shape), (("adrenaline", 1, False), shape))  # a ticking clock isn't a new shape
        frame, strip, everything = self.frame(120)
        self.assertEqual([entry[0] for entry in strip], ["last_stand", "vitality"])
        self.assertIn(("adrenaline", None, True), everything)
        self.assertNotEqual(frame.shape, shape)

    def test_the_magazine_multiplier_counts_stat_cards_and_boosts_with_time_left(self):
        self.receive(100, [card("extended_mag", "civilian", effects={"magazine": 1.2}),
                           card("adrenaline", "guard", kind="instant", seconds=20, boost={"cooldown": 0.25, "magazine": 1.5})],
                     [{"id": "adrenaline", "source": "terminal", "terminal": 2}])
        self.assertAlmostEqual(self.hand.magazine(self.view, 110), 1.8)
        self.assertAlmostEqual(self.hand.magazine(self.view, 120), 1.2)

    def test_the_full_hand_opens_on_the_key_and_closes_on_it_or_by_itself(self):
        self.hand.toggle(self.view, 0)
        self.assertTrue(self.frame(1)[0].open)
        self.hand.toggle(self.view, 2)
        self.assertFalse(self.frame(3)[0].open)
        self.hand.toggle(self.view, 5)
        self.assertFalse(self.frame(5 + self.hand.OPEN)[0].open)

    def test_labels(self):
        level = lambda **c: self.hand.level(self.lua.table_from(card("x", "staff", **c)))
        self.assertEqual([level(level=2), level(kind="armed", level=1, max_level=2), level(kind="armed", level=2, max_level=2),
                          level(max_level=1)], ["LEVEL II", "1 CHARGE", "2 CHARGES", ""])
        self.assertEqual([self.hand.clock(45), self.hand.clock(60)], ["0:45", "1:00"])
        self.assertEqual(self.hand.source(self.lua.table_from({"source": "package"})), "PACKAGE")


if __name__ == "__main__":
    unittest.main()

import unittest
from pathlib import Path

from lupa import lua54

SCRIPTS = Path(__file__).resolve().parent.parent / "mod/ue4ss/Mods/terminalcards/Scripts"


class CardsTest(unittest.TestCase):
    def setUp(self):
        self.lua = lua54.LuaRuntime()
        self.cards = self.lua.execute((SCRIPTS / "cards.lua").read_text())
        self.config = self.configure()

    def configure(self, **user):
        return self.cards.configure(self.lua.table_from(user, recursive=True))

    def player(self, **held):
        return self.lua.table_from({"key": "p1", "spy": "ace-1", "cards": held, "history": {}}, recursive=True)

    def draw(self, player, *rolls, config=None, lowest=None):
        """rolls: the tier roll, then the card roll (default tiers: civilian < 0.45 < staff < 0.72 < guard < 0.88 < elite < 0.97 < vip)."""
        rolls = iter(rolls)
        return tuple(self.cards.draw(config or self.config, player, lambda: next(rolls), lowest))

    def step(self, match, players, global_count=None, config=None):
        snapshot = self.lua.table_from({"global": global_count, "players": players}, recursive=True)
        return [(e.kind, e.player and e.player.key, e.card, e.level, e.reason)
                for e in self.cards.step(config or self.config, match, snapshot, lambda: 0.0).values()]

    def test_configure_overrides_cards_and_tiers_and_rejects_bad_values(self):
        config = self.configure(pool={"vitality": False, "overclock": {"stats": {"cooldown": [0.8, 0.7, 0.6]}}}, tiers={"vip": 50})
        self.assertIsNone(config.pool.vitality)
        self.assertEqual(config.pool.overclock.name, "Overclock")
        self.assertEqual(config.pool.overclock.stats.cooldown[3], 0.6)
        self.assertEqual(config.pool.intel_dump.give.Intel[3], 5)  # one number stands for every level
        self.assertEqual((config.tiers.vip, config.tiers.civilian), (50, 45))
        self.assertIs(config.bots_get_cards, False)
        for user, message in (({"pool": {"hollow_points": {"stats": {"damage_dealt": [1.1, 0.9, 1.2]}}}}, "can only go up"),
                              ({"pool": {"vitality": {"stats": {"max_health": [1.1, 1.2]}}}}, "one number per level"),
                              ({"pool": {"vitality": {"stats": {"speed": [1, 1, 1]}}}}, "unknown stat"),
                              ({"pool": {"intel_dump": {"give": {"Intel": [1, 1.5, 2]}}}}, "whole numbers"),
                              ({"pool": {"intel_dump": {"weight": -1}}}, "weight"),
                              ({"pool": {"vitality": {"tier": "boss"}}}, "tier must be"),
                              ({"pool": {"field_kit": {"run": ["fly"]}}}, "unknown action"),
                              ({"pool": {"adrenaline": {"boost": {}}}}, "boost needs a stat"),
                              ({"pool": {"body_double": {"armed": {"below": 1.5, "does": "swap"}}}}, "armed needs"),
                              ({"tiers": {"mythic": 1}}, "unknown tier"),
                              ({"bounty_tier": "boss"}, "bounty_tier must be"),
                              ({"pool": {"vitality": {"carrier": True}}}, "carrier card must be armed"),
                              ({"bots_get_cards": "yes"}, "must be a boolean"),
                              ({"tier": {"vip": 0}}, "unknown setting tier"),
                              ({"tiers": {"civilian": 0, "staff": 0, "guard": 0, "elite": 0, "vip": 0}}, "at least one"),
                              ({"pool": {"vitality": {"stat": {"max_health": 2}}}}, "unknown field stat"),
                              ({"pool": {"vitality": {"seconds": 20}}}, "seconds only goes with boost"),
                              ({"pool": {"pep": {"name": "Pep", "tier": "staff", "shuffle": False}}}, "needs one of"),
                              ({"pool": {"body_double": {"give": {"Intel": 2}}}}, "armed card can't do anything else")):
            with self.subTest(message=message), self.assertRaisesRegex(Exception, message):
                self.configure(**user)

    def test_draw_rolls_a_tier_then_a_card_in_it(self):
        for rolls, card in (((0.0, 0.0), "extended_mag"), ((0.5, 0.0), "field_kit"), ((0.8, 0.999), "power_surge"),
                            ((0.9, 0.5), "last_stand"), ((0.99, 0.0), "executive_access")):
            with self.subTest(card=card):
                self.assertEqual(self.draw(self.player(), *rolls), (card, 1))
        self.assertEqual(self.draw(self.player(), 0.0, 0.0, lowest="guard"), ("adrenaline", 1))  # a bounty rolls guard or rarer

    def test_draw_upgrades_and_drops_cards_at_their_top_level_or_the_cap(self):
        # Elite: body_double held (0.6 of 2.6) is drawn below 0.6 / 2.6, then last_stand.
        self.assertEqual(self.draw(self.player(body_double=1), 0.9, 0.23), ("body_double", 2))
        self.assertEqual(self.draw(self.player(body_double=1), 0.9, 0.24), ("last_stand", 1))
        self.assertEqual(self.draw(self.player(body_double=2), 0.9, 0.0), ("last_stand", 1))       # 2 charges at most
        self.assertEqual(self.draw(self.player(intel_dump=3), 0.0, 0.35), ("intel_dump", 3))       # instant cards repeat III
        roomy = self.configure(stat_level_cap=9)
        self.assertEqual(self.draw(self.player(vitality=3), 0.0, 0.999, config=roomy), ("second_wind", 1))  # stat cards stop at III
        capped = self.player(overclock=2, extended_mag=1)
        self.assertEqual(self.draw(capped, 0.0, 0.0), ("intel_dump", 1))                           # no stat cards past the cap
        self.assertEqual(self.draw(capped, 0.8, 0.999), ("power_surge", 1))                        # Juggernaut is a stat card too
        vip = self.player(executive_access=1, scramble=1, vip_treatment=1)
        self.assertEqual(self.draw(vip, 0.99, 0.0), ("body_double", 1))                            # VIP once each, then rolls down
        only_vip = self.configure(pool={id: False for id in self.config.order.values() if id != "scramble"})
        self.assertEqual(self.draw(self.player(), 0.0, 0.0, config=only_vip), ("scramble", 1))    # nothing below rolls up

    @staticmethod
    def alice(terminals, state=1):
        return {"key": "p1", "state": state, "name": "Alice", "bot": False, "eliminated": False, "spy": "ace-1", "terminals": terminals}

    @staticmethod
    def bob(terminals):
        return {"key": "p2", "state": 2, "name": "Bob", "bot": False, "eliminated": False, "spy": "hans-1", "terminals": terminals}

    def polls(self, match, players, count, times=1):
        return [(e[0], e[1]) for _ in range(times) for e in self.step(match, players, count)]

    def test_step_pays_a_terminal_on_the_xp_rise_and_audits_it_against_the_match_count(self):
        alice, bob, polls = self.alice, self.bob, self.polls
        patience, grace = int(self.cards.PATIENCE), int(self.cards.GRACE)
        match = self.cards.new_match("m1", 1, "LVL_Test")
        self.assertEqual(polls(match, [alice(2), bob(0)], 2), [])                    # a baseline
        self.assertEqual(polls(match, [alice(3), bob(0)], 2), [("grant", "p1")])     # paid at once
        self.assertEqual(polls(match, [alice(3), bob(0)], 2, 15) + polls(match, [alice(3), bob(0)], 3, patience), [])  # the count follows late
        self.assertEqual(polls(match, [alice(0), bob(0)], 3) + polls(match, [alice(3), bob(0)], 3), [])  # a low read pays nothing
        self.assertEqual(polls(match, [alice(4), bob(0)], 3, patience + 1), [("grant", "p1"), ("unbacked", "p1")])
        self.assertEqual(polls(match, [alice(0, state=2), bob(0)], 4) + polls(match, [alice(1, state=2), bob(0)], 5),
                         [("grant", "p1")])                                         # a new player state is a new baseline
        self.assertEqual(polls(match, [alice(1, state=2)], 5, grace), [("end", "p2")])
        self.assertEqual(polls(match, [alice(1, state=2), bob(2)], 6) + polls(match, [alice(1, state=2), bob(3)], 7),
                         [("grant", "p2")])                                         # so is a return after leaving
        # The count backs terminals in total, oldest first; one it never reaches is reported.
        fifo = self.cards.new_match("m2", 2, "LVL_Test")
        self.assertEqual(polls(fifo, [alice(0), bob(0)], 0) + polls(fifo, [alice(1), bob(1)], 0) + polls(fifo, [alice(1), bob(1)], 1, patience),
                         [("grant", "p1"), ("grant", "p2"), ("unbacked", "p2")])

    def test_bots_draw_only_when_enabled_and_cards_end_once(self):
        match = self.cards.new_match("m1", 1, "LVL_Test")
        bot = lambda terminals: {"key": "s1", "state": 1, "name": "Bot", "bot": True, "eliminated": False, "spy": "ace-2", "terminals": terminals}
        alice = lambda eliminated=False: {"key": "p1", "state": 2, "name": "Alice", "bot": False, "eliminated": eliminated, "spy": "ace-1", "terminals": 0}
        enabled = self.configure(bots_get_cards=True)
        self.step(match, [bot(0), alice()], 0)
        self.assertEqual(self.step(match, [bot(1), alice()], 1), [])
        self.assertEqual(self.step(match, [bot(2), alice()], 2, enabled), [("grant", "s1", "extended_mag", 1, None)])
        self.assertEqual(self.step(match, [bot(2), alice(True)], 2), [("end", "p1", None, None, "eliminated")])
        for _ in range(int(self.cards.GRACE) - 1):
            self.assertEqual(self.step(match, [alice(True)], 2), [])
        self.assertEqual(self.step(match, [alice(True)], 2), [("end", "s1", None, None, "left")])
        self.assertEqual(len(self.cards.effects(self.config, match)), 0)

    def test_an_armed_card_fires_below_its_mark_once_per_drop(self):
        match = self.cards.new_match("m1", 1, "LVL_Test")
        alice = lambda health: {**self.alice(0), "health": health}
        bob = {**self.bob(0), "health": 1.0}

        def fires(*players):
            snapshot = self.lua.table_from({"players": list(players)}, recursive=True)
            return [(e.card, e.level, e.partner) for e in self.cards.step(self.config, match, snapshot, lambda: 0.0).values()]

        fires(alice(1.0), bob)
        match.players.p1.cards.body_double, match.players.p1.cards.last_stand = 2, 1
        self.assertEqual(fires(alice(0.2), bob), [("body_double", 1, "hans-1"), ("last_stand", 0, None)])
        self.assertEqual(fires(alice(0.2), bob), [])   # still the same drop
        self.assertEqual(fires(alice(0.5), bob), [])   # back above the mark
        self.assertEqual(fires(alice(0.1)), [])        # nobody to swap with
        self.assertEqual(fires(alice(0.1), bob), [("body_double", 0, "hans-1")])
        self.assertEqual(len(match.players.p1.cards), 0)
        match.players.p1.cards.body_double = 1             # drawn again while still low
        self.assertEqual(fires(alice(0.1), bob), [("body_double", 0, "hans-1")])

    def test_the_package_arms_getaway_and_a_single_killer_of_its_carrier_draws_a_bounty(self):
        match = self.cards.new_match("m1", 1, "LVL_Test")
        alice = lambda carrying=False, down=False, kills=0: {**self.alice(0), "carrying": carrying, "kills": kills,
                                                    "spy": None if down else "ace-1", "health": None if down else 1.0}
        bob = lambda kills=0, carrying=False, down=False: {**self.bob(0), "kills": kills, "carrying": carrying,
                                                          "spy": None if down else "hans-1", "health": None if down else 1.0}
        carol = lambda carrying=False, down=False: {"key": "p3", "state": 3, "name": "Carol", "bot": False, "eliminated": False, "terminals": 0,
                                                    "kills": 0, "carrying": carrying, "spy": None if down else "octo-1", "health": None if down else 1.0}

        def events(*players):
            snapshot = self.lua.table_from({"players": list(players)}, recursive=True)
            return [(e.kind, e.player.key, e.card, e.source)
                    for e in self.cards.step(self.config, match, snapshot, lambda: 0.0).values()]

        events(alice(), bob(), carol())
        self.assertEqual(events(alice(True), bob(), carol()), [("grant", "p1", "getaway", "package")])
        self.assertEqual(events(alice(), bob(), carol()), [])                     # delivered: disarmed, no bounty
        self.assertIsNone(match.players.p1.cards.getaway)
        events(alice(True), bob(), carol())
        window = int(self.cards.BOUNTY_WINDOW)
        self.assertEqual([events(alice(down=True), bob(kills=1), carol()) for _ in range(window + 1)],
                         [[]] * window + [[("grant", "p2", "adrenaline", "bounty")]])  # settled once the window closes
        # Two kills around the carrier going down: nobody can be named, so it goes unclaimed.
        events(alice(down=True), bob(1), carol(carrying=True))
        for _ in range(window):
            self.assertEqual(events(alice(down=True, kills=1), bob(2), carol(down=True)), [])
        self.assertEqual(events(alice(down=True, kills=1), bob(2), carol(down=True)), [("unclaimed", "p3", None, None)])

    def test_effects_payouts_and_published_text(self):
        config = self.configure(pool={"glass_cannon": {"weight": 1}})
        player = self.player(glass_cannon=2, vitality=1, adrenaline=1)
        match = self.lua.table_from({"order": [player]}, recursive=True)
        effects = {id: dict(args) for id, args in self.cards.effects(config, match).items()}
        self.assertEqual(effects["tc-p1-glass_cannon-damage_taken"],
                         {"player": "ace-1", "stat": "damage_taken", "multiply": 1.15, "id": "tc-p1-glass_cannon-damage_taken"})
        self.assertEqual(len(effects), 3)  # timed boosts aren't standing effects

        def payout(card, level=1, keycard=0, others=(), **fire):
            grant = self.lua.table_from({"key": "p1", "card": card, "level": level, **fire})
            holding = self.lua.table_from({"keycard": keycard})
            return [(a.cmd, dict(a.args), a.self)
                    for a in self.cards.payout(self.config, grant, holding, self.lua.table_from(list(others))).values()]

        give = lambda resource, amount: ("action", {"action": "give", "resource": resource, "amount": amount}, True)
        self.assertEqual(payout("master_key"), [give("Keycard_Green", 1)])
        self.assertEqual(payout("master_key", 3, keycard=2), [give("Keycard_Orange", 1)])
        self.assertEqual(payout("master_key", keycard=4), [give("Intel", 2)])
        self.assertEqual(payout("second_wind"), [("action", {"action": "heal", "amount": 20}, True), give("Charge_HealthConsumable", 1)])
        self.assertEqual(payout("executive_access"), [give("Intel", 10), give("Keycard_Orange", 1)])
        self.assertEqual(payout("field_kit"), [("action", {"action": "reset_cooldowns"}, True), ("action", {"action": "refill"}, True)])
        self.assertEqual(payout("field_kit", 2)[0], ("action", {"action": "heal", "amount": 15}, True))
        self.assertEqual(payout("power_surge", 2, others=["hans-1", "octo-2"]),
                         [("action", {"action": "hurt", "amount": 30, "player": spy}, False) for spy in ("hans-1", "octo-2")])
        self.assertEqual(payout("sabotage", others=["hans-1"]), [("effect", {
            "stat": "cooldown", "multiply": 1.5, "duration": 45, "id": "tc-p1-sabotage-cooldown-boost-hans-1", "player": "hans-1"}, False)])
        self.assertEqual(payout("adrenaline", 2)[0],
                         ("effect", {"stat": "cooldown", "multiply": 0.25, "duration": 30, "id": "tc-p1-adrenaline-cooldown-boost"}, True))
        self.assertEqual(payout("scramble"), [("shuffle", {"all": True}, False)])
        self.assertEqual(payout("body_double"), [])  # armed cards pay when they fire
        self.assertEqual(payout("body_double", fire=True, partner="hans-1"), [("swap_places", {"with": "hans-1"}, True)])
        self.assertEqual(payout("last_stand", fire=True), [("action", {"action": "heal"}, True)])

        held = {card.id: card for card in self.cards.state(self.config, self.lua.table_from({"order": [
            self.player(body_double=2, adrenaline=1, power_surge=3, second_wind=1, sabotage=1)]}, recursive=True), None).players[1].cards.values()}
        self.assertEqual({id: card.text for id, card in held.items()},
                         {"adrenaline": "cooldowns x0.25, magazine x1.5 for 20 s",
                          "body_double": "below 30% health: swap places with a random spy (2 charges)",
                          "power_surge": "every other spy: 40 damage",
                          "sabotage": "every other spy: cooldowns x1.5 for 45 s",
                          "second_wind": "+20 health, +1 medkit"})
        self.assertEqual(dict(held["adrenaline"].boost), {"cooldown": 0.25, "magazine": 1.5})
        self.assertIsNone(held["sabotage"].boost)  # it boosts the others, not the holder


if __name__ == "__main__":
    unittest.main()

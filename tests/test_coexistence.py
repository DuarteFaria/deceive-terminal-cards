"""Wildcards and the real Hot Balance (tests/vendor) running together against a fake match."""

import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path

from lupa import lua54

TESTS = Path(__file__).resolve().parent
MOD = TESTS.parent / "mod/ue4ss/Mods/terminalcards"
PROFILE_HEALTH = [("HealthPool", 110), ("HealthPool_FirstRez", 90), ("HealthPool_SecondRez", 70), ("HealthPool_ThirdRez", 50)]


class Match:
    def __init__(self, test, pool, hot_balance=True, **config):
        folder = Path(tempfile.mkdtemp())
        test.addCleanup(shutil.rmtree, folder, ignore_errors=True)
        mods = folder / "server/ue4ss/Mods"
        shutil.copytree(TESTS / "vendor/dihotbalance", mods / "dihotbalance/Scripts")
        shutil.copytree(MOD / "Scripts", mods / "terminalcards/Scripts")
        for name in ("dihotbalance", "terminalcards"):
            (mods / name / "Data").mkdir()
        everything = lua54.LuaRuntime().execute((MOD / "Scripts/cards.lua").read_text()).DEFAULTS.pool
        config["pool"] = {card: False for card in everything if card not in pool}
        (mods / "terminalcards/Data/config.json").write_text(json.dumps(config))
        (mods / "mods.txt").write_text(f"dihotbalance : {int(hot_balance)}\nterminalcards : 1\n")
        (folder / "server/CommunityBalanceProfile.json").write_text('{"overrides": []}')
        catalog = folder / "Community Balance Template/CommunityBalanceProfile.default.json"
        catalog.parent.mkdir()
        catalog.write_text(json.dumps({"overrides": [
            {"table": "DT_SpyShared_HealthPool", "row": "HealthPool_Low", "field": field, "value": value}
            for field, value in PROFILE_HEALTH]}))
        # Hot Balance finds the balance catalog relative to the working directory (Win64).
        (folder / "Binaries/Win64").mkdir(parents=True)
        cwd = os.getcwd()
        os.chdir(folder / "Binaries/Win64")
        test.addCleanup(os.chdir, cwd)

        self.data = mods / "terminalcards/Data"
        self.commands = mods / "dihotbalance/Data/commands.jsonl"
        self.lua = lua54.LuaRuntime()
        self.fake = self.lua.execute((TESTS / "fake_ue4ss.lua").read_text())
        self.fake.new_map("LVL_Test")
        self.alice = self.fake.player("Alice", "Ace", False, 1111)
        if hot_balance:
            self.fake.load(str(mods / "dihotbalance/Scripts/main.lua").replace("\\", "/"))
        self.fake.load(str(mods / "terminalcards/Scripts/main.lua").replace("\\", "/"))
        self.panel_requests = 0
        self.run(1)  # counts seen on the first poll are a baseline

    def run(self, seconds=6):
        self.fake.run(seconds)

    def panel(self, cmd, **args):
        self.panel_requests += 1
        with self.commands.open("a") as file:
            file.write(json.dumps({"rid": f"panel-{self.panel_requests}", "cmd": cmd, "args": args}) + "\n")

    def health(self, state=None):
        return (state or self.alice).OwnedSpy._components.HealthComponent.MaxHealth

    def cooldown(self, state=None):
        spy = (state or self.alice).OwnedSpy
        return next(o for o in self.fake.objects.values() if o._owner and o._owner._address == spy._address and o._cooldown)._cooldown.CooldownDuration

    def state(self):
        return json.loads((self.data / "cards.json").read_text())

    def logs(self):
        return list(self.fake.logs.values())


class CoexistenceTest(unittest.TestCase):
    def test_a_card_composes_with_a_hot_balance_effect_and_upgrades_in_place(self):
        match = Match(self, {"vitality"})
        match.panel("effect", player="Alice", stat="max_health", multiply=2, id="boost")
        (match.data / "cards.json").unlink()
        (match.data / "cards.json").mkdir()  # the state file can't be replaced for a while
        match.fake.hack(match.alice)
        match.run(10)
        self.assertAlmostEqual(match.health(), 110 * 2 * 1.10)
        (match.data / "cards.json").rmdir()
        match.run(2)
        self.assertEqual(match.state()["players"][0]["cards"][0]["level"], 1)
        match.fake.hack(match.alice)
        match.run(10)
        self.assertAlmostEqual(match.health(), 110 * 2 * 1.2)
        card = match.state()["players"][0]["cards"][0]
        self.assertEqual((card["id"], card["level"], card["effects"]), ("vitality", 2, {"max_health": 1.2}))

    def test_two_levels_of_a_boost_dealt_in_one_tick_are_sent_in_draw_order(self):
        match = Match(self, {"adrenaline"})
        match.fake.hack(match.alice)
        match.fake.hack(match.alice)
        match.run(2)
        sent = [json.loads(line) for line in match.commands.read_text().splitlines()]
        self.assertEqual([c["args"]["duration"] for c in sent if c["cmd"] == "effect" and c["args"]["stat"] == "cooldown"], [20, 30])

    def test_a_card_survives_hot_balance_clear_and_reload(self):
        for clear in ({"all": True}, {"id": "tc-p1111-overclock-cooldown"}):
            with self.subTest(clear=clear):
                match = Match(self, {"overclock"})
                match.fake.hack(match.alice)
                match.panel("effect", player="Alice", stat="cooldown", multiply=0.5, id="fast")
                match.run()
                self.assertAlmostEqual(match.cooldown(), 20 * 0.9 * 0.5)
                match.panel("clear", **clear)
                match.run()
                self.assertAlmostEqual(match.cooldown(), 20 * 0.9 * (1 if "all" in clear else 0.5))
                match.panel("reload")
                match.run()
                self.assertAlmostEqual(match.cooldown(), 20 * 0.9 * (1 if "all" in clear else 0.5))

    def test_cards_follow_a_respawn_and_end_on_elimination_or_leaving(self):
        match = Match(self, {"vitality"})
        bob = match.fake.player("Bob", "Hans", False, 2222)
        match.run()
        match.fake.hack(match.alice)
        match.fake.hack(bob)
        match.run()
        match.fake.spawn(match.alice, "Ace")
        bob._valid = False  # one missed poll is not leaving
        match.run(1)
        bob._valid = True
        match.run(5)
        self.assertAlmostEqual(match.health(), 110 * 1.10)
        self.assertAlmostEqual(match.health(bob), 110 * 1.10)
        match.alice.bIsFactionEliminated = True
        bob._owner._valid = bob.OwnedSpy._valid = False  # Bob leaves; the game keeps his player state
        match.commands.unlink()
        match.commands.mkdir()  # the clear can't be written for a while
        match.run(2)
        match.commands.rmdir()
        match.commands.touch()
        match.run(6)
        self.assertEqual(match.health(), 110)
        self.assertEqual([(p["active"], p["ended"], p["cards"]) for p in match.state()["players"]],
                         [(False, "eliminated", []), (False, "left", [])])
        bob = match.fake.player("Bob", "Hans", False, 2222)  # back under the same Bandit id
        match.run(1)
        match.fake.hack(bob)
        match.run()
        self.assertAlmostEqual(match.health(bob), 110 * 1.10)
        self.assertEqual([(p["active"], len(p["cards"])) for p in match.state()["players"]], [(False, 0), (True, 1)])

    def test_cards_drawn_while_the_event_log_cant_be_written_still_pay(self):
        match = Match(self, {"intel_dump"})
        bob = match.fake.player("Bob", "Hans", False, 2222)
        match.run(1)
        (match.data / "events.jsonl").unlink()
        (match.data / "events.jsonl").mkdir()
        match.fake.hack(match.alice)
        match.fake.hack(bob)
        match.run()
        intel = match.fake.RESOURCES.Intel
        for state in (match.alice, bob):
            resources = state.OwnedSpy.GameplayResourcesComponent
            self.assertEqual(resources.GetResourceAmount(resources, intel), 5)

    def test_a_map_change_starts_every_player_fresh(self):
        match = Match(self, {"vitality"})
        match.fake.hack(match.alice)
        match.run()
        match.fake.new_map("LVL_Next")
        alice = match.fake.player("Alice", "Ace", False)  # her Bandit id arrives a moment after her state
        match.run(1)
        alice.BanditIDCRC = 1111
        match.run()
        self.assertEqual(match.health(alice), 110)
        match.fake.hack(alice)
        match.run()
        self.assertAlmostEqual(match.health(alice), 110 * 1.10)
        state = match.state()
        self.assertEqual([(p["key"], p["cards"][0]["level"]) for p in state["players"]], [("p1111", 1)])
        self.assertEqual(state["map"], "LVL_Next")
        events = [json.loads(line) for line in (match.data / "events.jsonl").read_text().splitlines()]
        self.assertEqual([(e["kind"], e["seq"], e["terminal"]) for e in events], [("grant", 1, 1), ("grant", 1, 1)])
        self.assertNotEqual(events[0]["match"], events[1]["match"])

    def test_config_json_is_reloaded_at_a_map_change_and_a_bad_one_keeps_the_last_good_one(self):
        match = Match(self, {"vitality"})
        config = json.loads((match.data / "config.json").read_text())
        config["pool"]["vitality"] = {"stats": {"max_health": 1.5}}
        for map, text in (("LVL_Next", json.dumps(config)), ("LVL_Third", '{"tier": {}}')):
            (match.data / "config.json").write_text(text)
            match.fake.new_map(map)
            alice = match.fake.player("Alice", "Ace", False, 1111)
            match.run(1)
            match.fake.hack(alice)
            match.run()
            self.assertAlmostEqual(match.health(alice), 110 * 1.5)
        self.assertIn("[TerminalCards] config.json reloaded; 1 cards in the pool\n", match.logs())
        self.assertIn("[TerminalCards] config.json not loaded, keeping the last good one: unknown setting tier\n", match.logs())

    def test_an_instant_card_waits_out_failed_reads_without_holding_up_others(self):
        match = Match(self, {"master_key"}, xp_popup_event="LimitedEvent1")
        bob = match.fake.player("Bob", "Hans", False, 2222)
        match.run(1)
        resources, bobs = match.alice.OwnedSpy.GameplayResourcesComponent, bob.OwnedSpy.GameplayResourcesComponent
        resources._max[match.fake.RESOURCES.Keycard_Blue] = 1
        resources._amount[match.fake.RESOURCES.Keycard_Blue] = 1
        resources._broken = 1000  # Alice's inventory can't be read for now
        match.fake.hack(match.alice)
        match.fake.hack(bob)
        match.run(8)
        self.assertEqual(bobs.GetResourceAmount(bobs, match.fake.RESOURCES.Keycard_Green), 1)
        resources._broken = 0
        match.run(4)
        self.assertEqual(resources.GetResourceAmount(resources, match.fake.RESOURCES.Keycard_Purple), 1)
        self.assertEqual([(p.event, p.amount) for p in match.fake.popups.values()], [(39, 1), (39, 1)])
        payouts = [json.loads(line) for line in (match.data / "events.jsonl").read_text().splitlines()]
        self.assertEqual(sorted((e["name"], e["resource"], e["outcome"]) for e in payouts if e["kind"] == "payout"),
                         [("Alice", "Keycard_Purple", "applied"), ("Bob", "Keycard_Green", "applied")])

    def test_an_instant_card_waits_while_the_spy_is_down_and_pays_the_next_one(self):
        match = Match(self, {"second_wind"})
        match.alice.OwnedSpy._components.HealthComponent.bIsDead = True
        match.fake.hack(match.alice)
        match.run(4)
        spy = match.fake.spawn(match.alice, "Ace")
        spy._components.HealthComponent.Health = 50
        match.run(8)
        self.assertEqual(spy._components.HealthComponent.Health, 70)
        consumable = match.fake.RESOURCES.Charge_HealthConsumable
        self.assertEqual(spy.GameplayResourcesComponent.GetResourceAmount(spy.GameplayResourcesComponent, consumable), 1)

    def test_an_unclear_payout_is_not_sent_again(self):
        match = Match(self, {"intel_dump"})
        resources = match.alice.OwnedSpy.GameplayResourcesComponent
        resources._break_after_add = True  # Hot Balance's give errors after it has paid
        match.fake.hack(match.alice)
        match.run(10)
        self.assertEqual(resources.GetResourceAmount(resources, match.fake.RESOURCES.Intel), 5)

    def test_a_payout_hot_balance_applied_is_recorded_as_applied_when_the_player_is_out(self):
        match = Match(self, {"intel_dump"})
        match.fake.hack(match.alice)
        events = match.data / "events.jsonl"
        for _ in range(100):
            if '"grant"' in events.read_text():
                break
            match.run(0.1)
        match.alice.bIsFactionEliminated = True  # seen on the same poll as Hot Balance's reply
        match.run(2)
        payouts = [e for e in map(json.loads, events.read_text().splitlines()) if e["kind"] == "payout"]
        self.assertEqual([(p["resource"], p["outcome"]) for p in payouts], [("Intel", "applied")])

    def test_armed_cards_fire_through_hot_balance(self):
        for card in ("last_stand", "body_double"):
            with self.subTest(card=card):
                match = Match(self, {card})
                bob = match.fake.player("Bob", "Hans", False, 2222)
                match.run(1)
                match.fake.hack(match.alice)
                match.run(2)
                alice_at, bob_at = match.alice.OwnedSpy._location, bob.OwnedSpy._location
                match.alice.OwnedSpy._components.HealthComponent.Health = 20  # 18% of 110
                match.run(3)
                if card == "last_stand":
                    self.assertEqual(match.alice.OwnedSpy._components.HealthComponent.Health, 110)
                else:
                    self.assertEqual((match.alice.OwnedSpy._location.X, bob.OwnedSpy._location.X), (bob_at.X, alice_at.X))
                self.assertEqual(match.state()["players"][0]["cards"], [])  # its one charge is spent

    def test_the_package_carrier_gets_away_and_their_killer_draws_a_bounty(self):
        match = Match(self, {"getaway", "adrenaline"})
        bob = match.fake.player("Bob", "Hans", False, 2222)
        match.run(1)
        match.fake.carry(match.alice)
        match.run(2)
        alice_at, bob_at = match.alice.OwnedSpy._location, bob.OwnedSpy._location
        match.alice.OwnedSpy._components.HealthComponent.Health = 20
        match.run(3)
        self.assertEqual((match.alice.OwnedSpy._location.X, bob.OwnedSpy._location.X), (bob_at.X, alice_at.X))
        match.alice.OwnedSpy._components.HealthComponent.bIsDead = True
        match.fake.carry(None)
        match.fake.kill(bob)
        match.run(5)
        self.assertAlmostEqual(match.cooldown(bob), 20 * 0.25)
        self.assertEqual([(c["id"], c["level"]) for c in match.state()["players"][1]["cards"]], [("adrenaline", 1)])

    def test_moment_cards_reach_the_other_spies_once_and_boosts_wear_off(self):
        match = Match(self, {"power_surge"})
        bob = match.fake.player("Bob", "Hans", False, 2222)
        match.run(1)
        match.fake.hack(match.alice)
        match.run(10)
        self.assertEqual([match.alice.OwnedSpy._components.HealthComponent.Health, bob.OwnedSpy._components.HealthComponent.Health], [110, 90])
        match = Match(self, {"adrenaline"})
        match.fake.hack(match.alice)
        match.run(2)
        self.assertAlmostEqual(match.cooldown(), 20 * 0.25)
        match.run(20)
        self.assertEqual(match.cooldown(), 20)

    def test_each_human_is_told_their_hand_once_per_change(self):
        match = Match(self, {"adrenaline"})
        bot = match.fake.player("Bot", "Hans", True)
        match.run(1)

        def told():
            return [(m.to, m.kind, json.loads(m.text.removeprefix("TC1 "))) for m in match.fake.messages.values()]
        self.assertEqual(told(), [(match.alice._owner._address, "TC1", {"cards": []})])
        match.fake.hack(match.alice)
        match.fake.hack(bot)
        match.run(5)
        (_, _, message), = told()[1:]  # bots and unchanged hands are never told
        self.assertEqual(message["drawn"], [{"id": "adrenaline", "source": "terminal", "terminal": 1}])
        self.assertEqual([(c["id"], c["tier"], c["level"], c["seconds"]) for c in message["cards"]], [("adrenaline", "guard", 1, 20)])
        match.alice._owner = bot._owner  # a new controller for the same player state
        match.run(1)
        self.assertEqual(told()[-1][:2], (bot._owner._address, "TC1"))
        match.fake.new_map("LVL_Next")
        alice = match.fake.player("Alice", "Ace", False, 1111)
        match.run(2)
        self.assertEqual(told()[-1], (alice._owner._address, "TC1", {"cards": []}))  # a new player state hears it again

    def test_it_stays_off_without_hot_balance(self):
        match = Match(self, {"vitality"}, hot_balance=False)
        self.assertEqual(len(match.fake.loops), 0)
        self.assertTrue(any("needs it and stays off" in line for line in match.logs()))


if __name__ == "__main__":
    unittest.main()

# Where we left off (2026-12-07)

The tiered deck (DECK.md) is built, audited and installed on the Briefcase server. It loads on the next server restart, with the full deck (`config.json` is `{}`).

1. **Run Pass D** (LIVE-TEST.md): the new cards through Terminal Cards, above all Body Double and Last Stand firing below 30% / 25% health. Watch `UE4SS.log` for `tick failed` and `gave up on`.
2. ~~Juggernaut deviations~~ kept (2026-12-08): it levels up, and the stat cap counts it.
3. **Popup spike (Pass C):** does `Client_ReceivedXPEvent` with `Powerup_Civilian` show "Field Upgrades" on a retail client, and does it touch XP?
4. ~~Showing text to players~~ answered (2026-12-08): no game RPC shows our text on a stock client (the existing header dump and the cooked HUD settle it), so the card's name needs the HUD (item 7).
5. **Hot Balance changes proposed, not made** (each needs a yes first):
   - `watch_map` acts only on a different *valid* game state address
   - `give` refuses a dead spy before changing anything
   - an exact-id player selector
   - a replay signal for hop terminal replays (S12)
6. **Package carrier pair (built 2026-12-08; live check is Pass E in LIVE-TEST.md):**
   - **Getaway:** picking up the package arms one Body Double charge for the carrier: the first drop below 30% health while carrying swaps them with a random living spy. Disarmed when they drop the package. Carrier from the game state's `ObjectiveCarrier`.
   - **Bounty:** whoever eliminates the carrier draws a card of Guard tier or better. Kill attribution: the one player whose Kill XP (`DIXPEvent` Kill) rose within 3 polls either side of the carrier going down, settled 3 polls later; needs a live check of how reliable that match is.
7. **The HUD client mod (built 2026-12-08, branch `client-hud`; Pass F live-checked 2026-12-08: deals, strip, hand, Extended Mag reloads, several matches with no crash).** The server tells each human their hand through `ClientMessage`; `terminalcardshud` deals it like a calling card, keeps a strip and shows the hand on H. A modded game copy is ready at `C:\Users\Duarte\Games\DeceiveInc-Briefcase` (hard links to Steam; rerun its `sync.ps1` after a game update). Then Pass C with `Powerup_Civilian` for players without the HUD.
8. More cards later: the deck takes new ones through `pool` entries; `config.json` reloads at each map change and `scripts/deck.py` checks it.
9. **Hot Balance's 500 ms loop** queues `ExecuteInGameThread` without waiting for the last tick, the UE4SS 3.0.1 race that crashed DIRadar (2026-12-07/08). The fix is Terminal Cards' `queued_at` guard; it needs a yes first.

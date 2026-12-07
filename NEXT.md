# Where we left off (2026-12-07)

The tiered deck (DECK.md) is built, audited and installed on the Briefcase server. It loads on the next server restart, with the full deck (`config.json` is `{}`).

1. **Run Pass D** (LIVE-TEST.md): the new cards through Terminal Cards, above all Body Double and Last Stand firing below 30% / 25% health. Watch `UE4SS.log` for `tick failed` and `gave up on`.
2. **Confirm two deviations from the agreed deck:** Juggernaut levels up (max health ×1.3 / ×1.4 / ×1.5, cooldowns ×1.3), and the stat cap counts Juggernaut.
3. **Popup spike (Pass C):** does `Client_ReceivedXPEvent` show anything on a retail client, and does it touch XP?
4. **Showing text to players:** decide whether to run UE4SS's header dump on the server to look for another client RPC (kill feed, objective notices).
5. **Hot Balance changes proposed, not made** (each needs a yes first):
   - `watch_map` acts only on a different *valid* game state address
   - `give` refuses a dead spy before changing anything
   - an exact-id player selector
   - a replay signal for hop terminal replays (S12)
6. More cards later: the deck takes new ones through `pool` entries (`cards.lua` documents the fields).

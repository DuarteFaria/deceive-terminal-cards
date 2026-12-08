# Live test plan

Run this on a test server, or on the Briefcase server while nobody else is playing. Every step that installs, starts or stops the server is yours to run. When you share `UE4SS.log`, keep only lines that start with `[TerminalCards]` or `[DIHotBalance]`. Some other lines hold auth tokens.

Each pass exercises a single thing and doesn't depend on a lucky draw: one stat card, instant cards, the deck's new cards, the package, the popup spike, then the HUD client mod.

## Setup

1. Stop the server.
2. Make sure Hot Balance is installed and set to `dihotbalance : 1` in `ue4ss\Mods\mods.txt`. On the Briefcase server it is currently `0`.
3. Build the stub DLL (README → Develop), then install from PowerShell:
   `python scripts/package.py 0.1.0 --repo <owner>/<name> --install "$env:LOCALAPPDATA\Briefcase\ServerApp\servers\<id>"`
4. Copy a pass's config (below) into `ue4ss\Mods\terminalcards\Data\config.json`. It's read again at the next map (`config.json reloaded` in the log), so passes need no restart.
5. Start the server. Check that `UE4SS.log` has `[TerminalCards] ready; … cards in the pool` and no `tick failed`.

Check the effects with the Hot Balance CLI on the server machine: `python -m dihotbalance --server <id> effects` and `python -m dihotbalance --server <id> players detail=true` (`--server` takes the Briefcase server id or folder, and can be left out when only one server has Hot Balance). If it isn't installed: `python -m pip install "git+https://github.com/DuarteFaria/deceive-hot-balance#subdirectory=companion"`. The panel at http://127.0.0.1:8790 shows the same under Running.

## Pass A: one stat card

Config: Vitality only, upgraded deterministically.

A config with one card enabled: `{"pool": {<every other card id from DECK.md>: false}}`. Ask for the file; it's long.


| # | Do | Expect |
|---|---|---|
| A1 | Join a Solo match and wait for the intro | Log: `new map LVL_…`. `Data\cards.json` lists 8 players with no cards (S3: `p…` keys for you, `s…` for bots) |
| A2 | Hack one terminal | Within 2 s, the log shows `<you> drew vitality 1 on terminal 1`. `effects` lists `tc-p<id>-vitality-max_health` ×1.1, and `players detail=true` shows max health ×1.1 (S1, S7) |
| A3 | Hack a second terminal | `vitality 2`. Still one `tc-…` effect, now ×1.2 |
| A4 | Panel or CLI: `effect player=<you> stat=max_health multiply=1.5 id=boost` | Max health = base × 1.2 × 1.5, steady for 30 s with no creep |
| A5 | `clear id=boost`, then `clear id=tc-p<id>-vitality-max_health`, then `clear all=true` | After each, within 2 s, only the card effect is listed and max health = base × 1.2 |
| A6 | `reload` | Max health still base × 1.2 |
| A10 | Get eliminated for good (S2) | Log: `<you>'s cards ended: eliminated`. No `tc-…` effect for you is left, and `cards.json` shows `active: false` |
| A11 | Play into the next map; if the rotation allows, replay the same map | Log: `new map …`. Everyone starts with no cards, and no `tc-…` effect is left. On a same-map replay, check the log shows `new map` (S9) |
| A12 | Hack 1–2 terminals, then a panel map hop | Cards end, like on any map change (known limit). Note who Hot Balance places for each replay (`completing terminal … with …`) and whether a `drew` line follows (S12) |

Watch the log throughout for `wasn't followed by a rise of the match count` (S7) and `Hot Balance refused` or `Hot Balance unknown`.

Solo has no revive and no rejoin, so the down, respawn and reconnect cases are covered only by the unit tests. Try them in Duos or Trios if you run those.

## Pass B: instant cards, one per match

Run one match per instant card, with only that card enabled, like Pass A.

| # | Card | Do | Expect |
|---|---|---|---|
| B1 | Second Wind | Take some damage, then hack | +20 health and +1 health consumable |
| B4 | Master Key | Hack with no keycard, then hack holding Orange | A Green keycard, then +2 Intel instead of a keycard |
| B5 | Intel Dump | Hack | +5 Intel (S5) |

Watch the log for `Hot Balance unknown …` or `gave up on …`. Each one is a card that may not have paid; its `payout` line in `events.jsonl` says why.

## Pass D: the deck's new cards

Run each with only that card enabled. Every card's Hot Balance command already worked from the panel on 2026-12-07; this pass checks Terminal Cards sends them.

| # | Card | Do | Expect |
|---|---|---|---|
| D1 | Field Kit | Use your gadgets, then hack | They come off cooldown and your clip is full. Log: `drew field_kit 1` |
| D2 | Adrenaline | Hack | Cooldowns ×0.25 and magazine ×1.5 for 20 s, then back to normal. `effects` shows `tc-p<id>-adrenaline-…` with seconds left |
| D3 | Power Surge | Hack with bots alive | Every other spy loses 20 health; you don't. `events.jsonl` has one `payout` line per spy with its `target` |
| D4 | Sabotage | Hack | `effects` lists `tc-p<id>-sabotage-cooldown-<spy>` for every other living spy, 45 s each |
| D5 | Last Stand | Hack, then drop below 25% health without dying | Within 1 s you're at full health. Log: `<you>'s last_stand fired; 0 charges left` |
| D6 | Body Double | Hack, then drop below 30% health | Within 1 s you swap places with a random living spy. Log: `<you>'s body_double fired (swap with <spy>)` |
| D7 | Scramble, Executive Access, VIP Treatment | One match each | As on the panel. A second hack draws a different card: a VIP card comes once a match |
| D8 | the full deck (empty `config.json`) | Play normally | `drew` lines span the tiers; no `tick failed` or `gave up on` |

## Pass E: the package

Full deck. Needs someone to pick up the package.

| # | Do | Expect |
|---|---|---|
| E1 | Pick up the package | Log: `<you> picked up the package; getaway armed` (S13) |
| E2 | Carrying, drop below 30% health | You swap with a random living spy. Log: `getaway fired`. **Passed 2026-12-08** (default profile; the Glass Cannon test profile one-shots a 45-health carrier before a poll sees them low) |
| E3 | Kill a bot that carries the package | Log: `<you> drew <card> <level> as the bounty on <bot>`, a Guard card or rarer (S14) |
| E4 | Get killed while carrying | Your killer draws the bounty, or the log says `no bounty (…)` with the reason |

## Pass C: popup spike

Use a disposable match. Config: `{"xp_popup_event": "Powerup_Civilian"}`.

| # | Do | Expect |
|---|---|---|
| C1 | Hack a terminal and watch the screen (S6) | Within ~2 s of the log's `drew` line, a "Field Upgrades +1 XP" popup. The end-of-match report shows no Field Upgrades XP you didn't earn, and total XP matches a match with the popup off |

Remove `xp_popup_event` afterwards unless C1 shows a clean popup with no XP side effect.

## Pass F: the HUD

Play from a game copy with the Briefcase client and the HUD (on this PC: `C:\Users\Duarte\Games\DeceiveInc-Briefcase`, started with `DeceiveInc\Binaries\Win64\Briefcase.ClientLauncher.exe`). Full deck. If you can, have a second player on a stock client. When you share the client's `UE4SS.log` (in that `Win64\ue4ss` folder), keep only lines that start with `[TerminalCardsHUD]`.

| # | Do | Expect |
|---|---|---|
| F1 | Start the game | Log: `[TerminalCardsHUD] ready; H shows your hand`. No `missing game asset` or `style step … failed` lines (S15) |
| F2 | Join a match and hack a terminal | Within ~2 s a card flies in left of the right edge, holds 3 s and fades: tier band, name, rules text, level, `TERMINAL 1`. Then a strip chip for it at the right edge (S16) |
| F3 | Draw a boost (Adrenaline) | Its chip counts down and goes away when the boost ends |
| F4 | Press H, then H again; then press H and wait 10 s | The whole hand opens over a dimmed screen and closes; it also closes by itself. Spent one-shot cards are faded, marked `USED` |
| F5 | Pick up the package; kill a package carrier | Getaway is dealt with `PACKAGE`; a bounty card with `BOUNTY` |
| F6 | Play into the next map | The strip empties at the map change, and the HUD works in the new match |
| F7 | The stock client | Nothing new on screen, and the game plays the same |
| F8 | Take a screenshot with the strip and a dealt card showing | Placement doesn't cover the game's HUD. Positions are constants at the top of the HUD's `main.lua` |
| F9 | Play a second match and draw a card of a tier you drew in the first; then go back to the main menu | No crash, and the cards look the same as in the first match. A path lookup once returned a freed object from UE4SS's cache (DESIGN.md) |
| F10 | Draw Extended Mag (or Adrenaline), empty the clip and reload, twice | Every reload fills to the bigger magazine (Ace: 6 at level I). After Adrenaline ends, reloads go back to the card-only size. A stock client gets only the one free reload |

## Open spikes

| # | Question | Where it shows | If it fails |
|---|---|---|---|
| S1 | Does `DIXPEvent` resolve by name through `ForEachName`, and does `EventType` read as a number? | A2 | The log stays silent after a hack. Fix `enum` or `terminals_of` in `main.lua` |
| S2 | Does `bIsFactionEliminated` flip only on the final elimination? **Answered for Solo 2026-12-07: yes (A10).** Untested in Duos and Trios | A10 | Cards end on a revivable down. Switch to another signal |
| S3 | Are `bIsABot` and `BanditIDCRC` right for humans and bots? **Seen 2026-12-07: right, but a human's Bandit id is 0 for the first seconds of a map; humans are now tracked once it's set** | A1 | Bots get cards with the option off, or humans share keys |
| S4 | ~~Gadget Cache charges~~ **Answered 2026-12-07:** a charge of a placed gadget only helps once the placed one breaks. Gadget Cache was dropped | — | — |
| S5 | Is +5 Intel a sensible amount? | B5 | Tune `pool.intel_dump.give.Intel` |
| S6 | Does `Client_ReceivedXPEvent` show anything on a retail client, and does it change XP or rewards? | C1 | Leave it off. Players without the HUD get no cue |
| S7 | Does the match count follow every terminal's XP within 30 s? **Measured 2026-12-07: 14–15 s after the XP, every time**, so cards now pay on the XP and the count only audits | The log, `events.jsonl` | An `unbacked` line means the count fell behind: a terminal stopped during its 15 s hack, or XP that wasn't a terminal. The count backs terminals in total, so it doesn't say whose |
| S8 | Do weapon and cooldown changes from Hot Balance show on a retail client, e.g. Extended Mag's clip (and its free reload) and Overclock's timer? | Pass A with `overclock` or `extended_mag` as the only card | The server and the client disagree. Drop the card |
| S9 | Does a same-map replay get a new game state address? | A11 | Both mods miss the map change; cards and Hot Balance effects carry into the next match |
| S10 | Is `HealthComponent.bIsDead` true while a spy is downed? | Duos or Trios only | Payouts to a downed spy can be lost on a respawn |
| S11 | Not built: rewriting `EquippedDeck.EquippedPowerups` to show cards in the native power-up HUD | — | Needs a test of loot side effects first (see DESIGN.md) |
| S12 | Does Hot Balance's hop replay (`ExternalServerCompleteInteraction`) give the completing spy `VaultComputer` XP? | A12 | If a human placed for a replay draws a card, replays pay; Hot Balance would need to tell Terminal Cards which completions are replays |
| S13 | Does `ObjectiveCarrier` on the match game state name the carrier's spy, and clear when it's dropped or delivered? **Seen 2026-12-08: it names the carrier (E1).** Clearing on a drop or delivery is still unseen | E1 | Getaway never arms. Find another carrier signal |
| S14 | Is the `DIXPEvent` for a kill named `Kill`, and does it rise within 3 s of the victim going down? **Open, 2026-12-08:** E4 named the right killer once, but that bot also killed a non-carrier 2.6 s later, which alone explains its Kill XP. A second carrier death (a bot's one-shot) found no Kill XP rise at all | E3 | Every bounty goes unclaimed. Fix the name or widen `BOUNTY_WINDOW` |
| S15 | Do the game textures and the Otterco font load by path (`LoadAsset`, never `StaticFindObject`) and take their brush and font settings? | F1, F2 | The card draws in flat colours and the default font. Fix the path or the step the log names |
| S16 | Do `SetRenderOpacity`, `SetRenderTransformAngle` and `SetRenderTranslation` move a widget on this client? | F2 | Without translation the card fades in place (logged once); without opacity it pops in and out |

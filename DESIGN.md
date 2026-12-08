# Terminal Cards: design note

## Why

In ranked Solo, doing nothing is often the best play. A terminal is a public good: the hacker takes the risk, everyone gets the open vault, and the vault opens on the IRIS timer anyway. A terminal is worth +2 Mission Points, the same as a kill. Cards give the hacker a private reward that lasts the match, so terminals are worth contesting. Two things keep that from turning into a deathmatch:

- The default cards reward survival and utility, not raw damage.
- A killer gets nothing from the victim's cards.

## Trigger

- Each poll (1 s) reads every player's `XpData.PlayerXpEventInfo` and finds the `VaultComputer` row. The event is looked up by name in `DIXPEvent`, not by its number (22). No hooks: hooking `HandleXPEvent` or `HandleVaultTerminalDeactivation` crashed this server.
- One card per +1 on a player's count, paid on the poll it's seen: about 1 s after the hack. The first count seen for a player, on a new player state (a reconnect), or on a return after leaving is a baseline, so loading the mod mid-match pays nothing retroactively. A count that reads lower for a moment doesn't move the baseline, so it can't pay twice.
- A human is tracked once their Bandit id is set. It arrives a moment after their player state at the start of a map.
- **The match count only audits.** Measured live (2026-12-07, LVL_Hardsell, 4 hacks), `GetVaultTerminalUnlockedCount()` rises 14–15 s after the hacker's XP, every time: the XP comes when the player finishes interacting, and the count when the terminal's own 15 s hack ends (Hot Balance notes the terminal's `UseDelay`). Waiting for the count made each card arrive 18 s after the hack. So the count only audits, in total: each rise backs the oldest terminal still waiting, and one left waiting 30 polls (`cards.PATIENCE`) is logged and written to `events.jsonl` as `unbacked`. It's a timeout, not proof of who did what: a late count can back another player's terminal.
  - **The trade-off.** The brief asked for a cross-check that blocks payment. Paying on XP pays before the terminal's 15 s hack finishes, and pays for any `VaultComputer` XP that isn't a finished terminal; `unbacked` lines are how either would show. None was seen live.
- **The package.** Each poll reads the match's `ObjectiveCarrier`. A pickup arms Getaway for the carrier; a drop or delivery takes it away, used or not. A carrier who goes down with the package (no live spy, or eliminated) is a bounty. It's settled 3 polls (`cards.BOUNTY_WINDOW`) later: the killer is the one player whose `Kill` XP count rose within 3 polls either side, and they draw from `bounty_tier` (Guard) or rarer. Kills elsewhere in the same seconds make it ambiguous, and an ambiguous bounty goes unclaimed rather than paying the wrong player. A bounty rewards the fight the endgame is about, and Getaway gives the hunted one escape, so neither side gets stronger for long.
- Bots draw cards only with `bots_get_cards: true`. It's off by default: bots don't play around cards, and in Solo they would add five more card holders.

## The deck

[DECK.md](DECK.md) lists every card with its tier, its numbers for levels I / II / III, and what was tested live. A draw rolls a tier (civilian 45, staff 27, guard 16, elite 9, vip 3), then a card in it. A duplicate raises the level and replaces the values; it never multiplies them together.

Card kinds:

- **Stat** cards (Vitality, Extended Mag, Overclock, Juggernaut) are Hot Balance effects that last the match.
- **Instant** cards pay once per draw: heals and resources, Field Kit's cooldown reset and refill, Power Surge's damage to every other living spy, Scramble's shuffle.
- **Boosts** are effects with a duration: Adrenaline and VIP Treatment on the holder, Sabotage on every other living spy.
- **Armed** cards (Body Double, Last Stand) fire when the holder's health, read every poll, drops below their mark. One fire per drop: the next charge waits until health has been back above the mark. Body Double needs another living spy and waits for one.

How the numbers were chosen:

- **Health.** The ranked pool is 100/110/120 and drops by 15–20 per revive. Vitality III is +33 health on a normal spy, about one Ace or Chavez body shot (30–32 damage). It scales the revive pool, so it keeps paying after a revive. It makes the hacker harder to kill, not better at killing. It does move breakpoints: a 110-health spy with Vitality II has 132, more than four Ace body shots (128), so Ace needs a fifth shot. A high-health spy gets there with Vitality I.
- **Cooldowns.** ×0.75 at level III is the brief's number; the lower levels step toward it.
- **Magazine.** Rounded to whole rounds: Ace's 5 rounds become 6 / 7 / 8. A 1-round weapon variant gains only at level III (2 rounds). That's acceptable for a card that is rarely decisive. Hot Balance refills the clip when it changes the magazine, so the draw and each upgrade also give one free reload. Hot Balance only changes the server's weapon, and a player's game reloads to its own size (seen live 2026-12-08: a 5-round Ace got 6 once, then 5 on every reload). So the HUD sets the same size on the player's own weapons. A player without the HUD gets only the free reload, from Extended Mag and from the magazine part of Adrenaline and VIP Treatment.
- **Second Wind** heals less than a full pool, so it can't undo a fight on its own; the consumable is the part that lasts.
- **Master Key** stops at Orange. A player already holding Orange gets +2 Intel instead, because a second Orange keycard only raises the maximum.
- **Instant cards** pay out once per draw, and a duplicate pays the next level. Their levels don't count toward the cap.
- **Juggernaut** trades gadgets for health: ×1.3 / ×1.4 / ×1.5 max health, cooldowns ×1.3 at every level. It stacks with Vitality (both are max health effects, and Hot Balance multiplies them).
- **Power Surge** can't kill: Hot Balance's `hurt` leaves at least 1 health. It's fixed damage, so it hits harder under a low-health balance profile.
- **Armed cards** read health once a second, so a burst that kills inside one poll beats Last Stand, and Body Double fires after the hit that crossed the mark.

### Damage cards are off by default

Hollow Points and Glass Cannon are in the guard tier with `weight: 0`, so they are never drawn until a host sets a weight. They are off for two reasons:

- **They move kill breakpoints.** Ace deals 32 per body shot. Glass Cannon I (×1.05) makes three shots 100.8, enough to kill a 100-health spy in 3 shots instead of 4. Every damage card shifts some weapon's breakpoint against some health pool.
- **They pull toward fighting.** A hacker who hits harder is a reason to fight, which is the opposite of what the cards are for.

Damage can only go up: each player's game computes its own damage, and the anti-cheat kicks a player whose damage is above the server's. Turn the damage cards on after a live pass with the defaults, e.g. `"pool": {"glass_cannon": {"weight": 1}}`.

## Upgrades, caps and anti-snowball

- A stat card at level III, an armed card at 2 charges and a VIP card already drawn leave the draw. Other cards repeat their top level, so a draw always has something to give. A tier with nothing left for the player rolls down, then up.
- **Stat level cap: 3.** Once a player holds 3 levels of stat cards (one card at III, or three cards at I), they draw no more stat cards. A fourth terminal is worth less than a first. Level III is still reachable.
- **Upgrade weight 0.6.** Inside a tier, a card the player already holds is drawn at 0.6× the weight of a new one, so early terminals tend to widen a hand instead of stacking one card.
- No weighting by terminal count. The cap and the upgrade weight already make later terminals worth less.

## Lifetime

- Cards stay through revives and respawns. A respawn makes a new spy, and the card effects move to it.
- While a spy is down, its instant payouts wait for the player to be up again. If they respawn, the payout goes to the new spy.
- Cards end when the player is eliminated (`bIsFactionEliminated`), is missing for 5 polls in a row (left the match), or the map changes. A player state whose owner is gone counts as missing: the game keeps a disconnected player's state. One missed poll ends nothing. A player who left and comes back starts again with an empty hand and can earn cards.
- A killer never inherits a victim's cards. Inheriting would reward hunting the hacker, which is the deathmatch this design avoids.
- A Hot Balance map hop counts as a map change, so cards end on a hop. If the game state can't be found for a poll, Hot Balance takes it for a map change and drops its effects, so Terminal Cards ends the match's cards too. That keeps the two mods' views the same.
- **Hop replays.** A hop rebuilds the match on the next map, and Hot Balance completes the saved terminals again with a bot's spy, or a human's when no bot is alive. Those replays give XP like any terminal. With `bots_get_cards` off, a bot's replay pays nothing; a human placed for a replay draws a card for it. Telling replays apart needs a signal from Hot Balance (S12); an earlier version guessed from the counts and could swallow real hacks.

## Coexistence with Hot Balance

Each mod re-enforces the stats it changes and rebases on any value it didn't write. If both enforced the same stat on the same player, they would ping-pong upward forever.

So Terminal Cards writes nothing in the game. Every card is a Hot Balance command appended to `dihotbalance/Data/commands.jsonl`. Hot Balance is the only mod that writes these properties. The cost is a hard dependency: Terminal Cards stays off when Hot Balance isn't enabled.

- **Stat cards** are `effect` commands, with `player` set to Hot Balance's spy id and `multiply` set, and with the id `tc-<player>-<card>-<stat>`.
  - An upgrade resends the same id with the new value, and Hot Balance replaces the effect in place.
  - Effects are idempotent, so one that gets no reply is sent again.
- **Instant cards, boosts and fires** are `action`, `effect` (with `duration`), `shuffle` and `swap_places` commands. Those for the holder go to their current spy. A Master Key payout waits while the same player has one in flight, so a second one is built on what the first paid.
  - Commands for other spies (Power Surge, Sabotage) and for everyone (Scramble) name their targets by spy id when the card is paid and go once: they are a moment, not something owed. Body Double names its partner by spy id too, so bots that share a display name don't stop it.
  - A boost's effect id is `tc-<player>-<card>-<stat>-boost`, plus `-<spy>` on another spy, so it never replaces a stat card's effect. A second Adrenaline replaces the first with the new level and a fresh duration.
  - They are sent again only after a refusal that proves nothing changed: `no player named …` or `no living player named …` (the spy was gone or down), no player reached, or a player result of `false` (a heal on a downed spy). That's up to 10 tries, 3 s apart, each to the player's current spy. A retried Master Key is rebuilt from the new spy's keycards.
  - Any other error, or no reply within 30 s, might come after the payout (`give` reads the inventory back after adding), so it is logged as `unknown` and never retried. Paying twice is worse than not paying.
  - Inventory is read (for Master Key) only when a payout is built. A failed read delays that card; it doesn't lose it or hold up anyone else's.
  - Every command's outcome (`applied`, `unknown`, `refused`, `ended`) is a `payout` line in `events.jsonl`, with `target` set when it went to another spy or everyone. A reply seen on the same poll as an elimination still counts. On a map change, actions still waiting are dropped without a line.
- **Composition.** Hot Balance multiplies all effects on a stat, so a card ×1.10 and a host ×2 make ×2.2. A host `value` (set) effect sent after a card wins until the card is sent again.
- **Survival.** Terminal Cards reads Hot Balance's command and result files.
  - When someone else's `clear` removes a card effect, it is sent again within a second. That covers `all=true` and the panel's End now on a `tc-…` id, including the panel's `args_text` form.
  - A balance `reload` resets weapon and tool stats, and Hot Balance re-applies every effect, cards included.
- **Ends.** On elimination or leaving, Terminal Cards sends `clear id=…` for each card effect, again every 3 s until Hot Balance confirms it (an effect already gone counts as cleared). Unpaid instant actions are dropped. On a map change Hot Balance drops every effect itself.
- **Known limit: a Hot-Balance-only game-state gap.** Hot Balance treats any poll without a game state as a map change. It forgets its effects and their baselines but leaves the stats as they were. If that happens mid-match (not seen yet), the next card send rebases on the stale value and compounds once. This affects Hot Balance's own effects the same way. The fix belongs in Hot Balance: in `watch_map`, act only on a *different valid* address (`if address and address ~= game_state then`). That is a one-line change to propose, not one made here.
- **Known limit: downed between send and apply.** Hot Balance's `give` doesn't check whether the spy is down. A spy downed in the ≤1 s between Terminal Cards' send and Hot Balance's apply can receive a charge and then lose it on a respawn. The fix belongs in Hot Balance: `give` refuses a dead spy before changing anything, with a player result of `false`, which Terminal Cards already retries.
- **Known limit: name collision.** Hot Balance's `player` selector matches a spy id *or* a display name. A player whose display name equals another spy's id (like `ace-83001`) would get that spy's card effects too. Ids change with each spy, so this is impractical to exploit. Fixing it needs an exact-id selector in Hot Balance.

## Telling the player

- **The HUD client mod** (`mod/ue4ss/Mods/terminalcardshud`) is the only way to show a player which card they drew. The server tells each human their hand with `APlayerController::ClientMessage("TC1 " .. JSON)`: the hand as in `cards.json` (with a boost's `seconds`), and the cards just drawn with their source. It's sent when the hand or the player state changes, and with every draw; bots are never told.
  - Why ClientMessage: no game RPC carries text a stock HUD shows (the XP popup's label comes from the client's own data), but a client mod can hook this one, as Briefcase Tactical's HUD did live. A stock client prints it to its hidden console, so players without the mod see nothing and play the same game.
  - The HUD draws a dealt card like a calling card (it flies in, holds 3 s, tucks away), keeps working cards (stat, armed, boosts with time left) in a strip, and shows the whole hand on a key. Its one write to the game is the magazine size of the player's own weapons (see Magazine above). It is built from stock UMG classes and the game's own textures (patterns, the power-up UI's rounded frame) and Otterco font. It draws in the game's power-up tier colours. The HUD keeps no deck of its own, so a host's renamed or retuned cards show as the host set them.
  - **No lookups by path.** UE4SS's `StaticFindObject(path)` answers from its own path cache and returns what it holds without checking it (read from the client's UE4SS.dll, 2026-12-08). After a map change frees the object, that is freed memory. Every client crash so far, including Briefcase Tactical's in October, stopped in that call, and once another texture lived at the old address, so a card drew a character skin. Naming a class skips the cache, but then UE4SS compares names across every object, which froze the game on a card. So the HUD keeps each object it uses with its full name and checks both before use. It gets textures and the font with `LoadAsset`, which asks the engine, and keeps them for the map. Only classes and class defaults, which are never freed, use `StaticFindObject`.
  - Styles only reach Slate before a widget is on screen (Briefcase Tactical, live), so the HUD rebuilds a widget when what it shows changes and only sets text, visibility, opacity and angle afterwards.
  - It needs the Briefcase client, which starts the game without Easy Anti-Cheat: community servers only.

The rest of the record is on the server:

- **`Data/cards.json`** is replaced whole whenever its content changes, so a reader never sees half a file. Windows Lua can't rename over a file, so it can be missing for an instant: a reader should retry. It reads `{"schema": 1, "players": []}` while there's no match. It holds the match id, the map, the terminal counts, and each player with their active state, cards (`id`, `name`, `tier`, `level`, `max_level`, `kind`, `effects`, `seconds` for a boost, `boost` for one on its holder, `text`; an armed card's level is its charges) and history (`card`, `level`, `terminal`). Card ids and fields are stable, so the HUD, the Hot Balance panel or a Discord bot can show it as is.
- **`Data/events.jsonl`** gets one line per grant (with its `source`: `terminal`, `package` or `bounty`), armed fire, end, unclaimed bounty, unbacked terminal, and payout (what was given and whether Hot Balance applied it). Each line has the `match` id and a per-match `seq`, so a tailer can tell matches on the same map apart.
- **Keep it private during a match.** Each player's cards are for them and the host. Publishing everyone's hand live (on a stream or in Discord) tells opponents whom to hunt, which brings back the incentive the design removes. Post it after the match.
- **Spike: `xp_popup_event`.** When this is set to a `DIXPEvent` name, every grant calls the client RPC `ADIPlayerState::Client_ReceivedXPEvent(event, level)` on that player. If the client shows its XP popup, the player sees that a card arrived and its level, but not which card: it's the cue for players without the HUD. Use `Powerup_Civilian`: the game's cooked XP data labels it "Field Upgrades" (all five `Powerup_*` events share that label and colour), while `LimitedEvent1` is "Event Points Bundle", tied to a holiday event's XP. It is off until tested live (Pass C), and it may count toward XP.
- **Rejected: rewriting `EquippedDeck.EquippedPowerups`.** The deck decides which power-up module each security level grants (`GetPowerupForLevel`), so changing it changes the loot as well as the HUD.
- **Rejected: `UAnnouncementSubsystem::ShowAnnouncement`.** It is a game-instance subsystem with no RPC, so on a dedicated server it shows nothing to players.

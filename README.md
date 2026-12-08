# Wildcards

A Deceive Inc. dedicated server mod: every vault terminal a spy completes deals them a random **card**, a power-up for the rest of the match. Cards come in five tiers, from common Civilian cards to ultra-rare VIP ones. Drawing a card you already hold upgrades it, up to level III. Made for Solo (8 spies, with bots filling the empty slots).

![An Elite card, Getaway, dealt after picking up the package, with the working cards in a strip at the right edge](docs/images/dealt-card.jpg)

[DECK.md](DECK.md) has the cards, their tiers and numbers; [DESIGN.md](DESIGN.md) has the reasoning behind them.

## Install

Wildcards was called Terminal Cards until v0.2.0. Its folders (`terminalcards`, `terminalcardshud`) and log lines (`[TerminalCards]`) keep that name, so installs and configs carry over.

**Wildcards needs [Hot Balance](https://github.com/DuarteFaria/deceive-hot-balance).** Every card effect is a Hot Balance command, so install and enable Hot Balance first. Without it, Wildcards logs a line and stays off.

- **Briefcase:** add this mod's `catalog.json` release URL as a marketplace source, stop the server, then install **Wildcards** from **Mods → Available Mods**. The catalog uses schema 3, like Hot Balance's, so Briefcase must be recent enough to install Hot Balance from its catalog.
- **By hand:** extract the release zip next to the server's `ue4ss` folder, then add `terminalcards : 1` to `ue4ss/Mods/mods.txt`, after `dihotbalance : 1`.

## The HUD (optional, for players)

<img src="docs/images/extended-mag.jpg" alt="A Civilian card, Extended Mag level I, dealt from the second terminal" width="240" align="right">

Players who install the **Wildcards HUD** client mod see each card as it's dealt, like a calling card, styled by its tier with the game's own colours, patterns and font. Their working cards stay in a strip at the right edge, with boost timers, and **H** shows every card they've drawn this match. Players without it play the same game and see nothing new, but a magazine card gives them only one free reload: their game reloads to its own magazine size, and the HUD is what sets it.

It runs in the [BriefcaseNative](https://github.com/EnoPM/BriefcaseNative) client, which starts the game without Easy Anti-Cheat, so it only works on community servers that run with anti-cheat off. Briefcase must never go into the Steam copy you play official matches with, so the HUD lives in a second copy of the game.

### Install the HUD

1. **Make a community copy of the game.** In Steam, right-click Deceive Inc. → **Manage → Browse local files**. Go up one folder and copy the whole `DeceiveInc` folder somewhere else, for example `C:\Games\DeceiveInc-Community` (about 16 GB).
2. **Add the Briefcase client.** Download `BriefcaseNative-Client-windows-x64-<version>.zip` from [its latest release](https://github.com/EnoPM/BriefcaseNative/releases/latest) and extract it into the copy's `DeceiveInc\Binaries\Win64` folder. The HUD is tested with Briefcase 0.8.5.
3. **Add the HUD.** Download `WildcardsHUD-windows-x64-<version>.zip` from [this mod's latest release](https://github.com/DuarteFaria/deceive-terminal-cards/releases/latest) and extract it into the same `Win64` folder. Its `enabled.txt` turns it on.
4. **Make a launcher.** In the copy's top folder (next to `DeceiveInc` and `Engine`), create `Play.cmd` with:

   ```bat
   @echo off
   set SteamAppId=820520
   set SteamGameId=820520
   cd /d "%~dp0DeceiveInc\Binaries\Win64"
   start "" Briefcase.ClientLauncher.exe
   ```

   The Steam variables let the game reach its online services when it isn't started from Steam.
5. **Play.** With Steam running, double-click `Play.cmd` and join a community server. Hack a terminal: the card flies in at the right edge, and **H** shows your hand.

**After a game update,** copy the Steam `DeceiveInc` folder over your community copy again. Briefcase and the HUD are extra files, so they stay. **For a new HUD version,** extract its zip over the old one. To use another key than H, put `{"key": "J"}` (a UE4SS key name) in `ue4ss\Mods\terminalcardshud\Data\config.json`.

## Configure

The default deck is `cards.DEFAULTS` in `Scripts/cards.lua`. A server changes it with the mod's `Data/config.json`, which holds only what differs: Briefcase keeps that file across updates, and missing keys use the defaults. The deck in play is the two together, built in memory when the config loads; `Data/cards.json` is the current match, not the deck.

```json
{
  "bots_get_cards": false,
  "stat_level_cap": 3,
  "upgrade_weight": 0.6,
  "xp_popup_event": "",
  "tiers": { "vip": 5 },
  "pool": {
    "glass_cannon": { "weight": 1 },
    "extended_mag": false,
    "vitality": { "stats": { "max_health": [1.05, 1.1, 1.15] } }
  }
}
```

| Key | Default | What it does |
|---|---|---|
| `bots_get_cards` | `false` | Bots draw cards too |
| `stat_level_cap` | `3` | Stat card levels a player can hold; past it they draw no more stat cards |
| `upgrade_weight` | `0.6` | Draw weight of a card the player already holds, relative to a new one |
| `bounty_tier` | `"guard"` | Whoever takes out the package carrier draws from this tier or rarer. `""` turns bounties off. **Experimental:** kill attribution missed the killer live (LIVE-TEST.md S14), so most bounties go unclaimed for now |
| `xp_popup_event` | `""` | Spike: a `DIXPEvent` name sent to the player's screen on each card, as an XP popup: `Powerup_Civilian` shows "Field Upgrades +level". The cue for players without the HUD. `""` is off |
| `tiers.<tier>` | `civilian` 45, `staff` 27, `guard` 16, `elite` 9, `vip` 3 | Relative odds of each tier |
| `pool.<card>` | see DECK.md | `false` removes a card. An object replaces that card's fields: `name`, `tier`, `weight` within the tier (0 = never drawn; the damage cards start at 0), and what it does: `stats`, `boost` with `seconds`, `heal`, `hurt`, `give`, `run`, `shuffle`, `armed`, `target`. A value is one number, or one per level; `cards.lua` documents each |

Damage values (`damage_dealt`, `damage_taken`) can only go up, so every level must be ≥ 1. `give` amounts must be whole numbers. Unknown keys are refused, so a typo isn't silently ignored, and at least one tier needs a weight above 0.

### Changing the cards

1. Edit `Data/config.json` on the server.
2. Check it from a checkout of this repo: `python scripts/deck.py <path to config.json>` (needs `pip install lupa`). It loads the file exactly as the server does and prints the deck it makes: each tier's odds, each card's chance per draw for an empty hand, and what it does at each level. A config the server would refuse prints the reason instead. Without a path, it prints the default deck.
3. Play on. The server reads `config.json` again at each map change, when nobody holds a card, so the next match uses it with no restart, and the log says `config.json reloaded`. A config that fails to load at a map change is logged and the last good one stays; at server start it stops the mod. Either way the reason is in `UE4SS.log`.

A new card is a `pool` entry with an unused id, a `name`, a `tier` and at least one of the effects above, for example `"big_heal": { "name": "Big Heal", "tier": "staff", "heal": [30, 45, 60] }`. The server writes each card's text from its effects, so the HUD shows a new card with no change. A new kind of effect needs code in `cards.lua`, and often a Hot Balance command.

## What it writes

- `Data/cards.json` holds the current match: each player's cards, levels, effects and history. It's meant for the Hot Balance panel, a Discord bot, or a future client mod. Don't publish other players' cards during a match: that tells opponents whom to hunt.
- `Data/events.jsonl` gets one line per card dealt (from a terminal, the package or a bounty), armed card fired, unclaimed bounty, hand ended, terminal the match count never backed, or payout and its outcome, with a match id and sequence number. It's emptied when the server starts.
- `UE4SS.log` has lines starting `[TerminalCards]`.
- Each human's game gets their own hand through the stock `ClientMessage` call, as a `TC1 ` line of JSON, when it changes. The HUD reads it; a game without the HUD only prints it to its hidden console.
- Card effects show in the Hot Balance panel as `tc-…`. Ending one there doesn't stick: cards last the match.

## Develop

```powershell
pip install lupa
python -m unittest discover -s tests          # rules, Hot Balance coexistence, packaging
python scripts/deck.py [config.json]          # check a config and print its deck
python scripts/package.py 0.1.0 --repo <owner>/<name>
python scripts/package.py 0.0.0-dev --repo <owner>/<name> --install "<server folder>"   # into a stopped server
python scripts/package.py 0.0.0-dev --repo <owner>/<name> --install-hud "<game>/DeceiveInc/Binaries/Win64"
```

- The coexistence tests run the real Hot Balance scripts (`tests/vendor/dihotbalance`, see `SOURCE.txt` there) and Wildcards together against a fake match (`tests/fake_ue4ss.lua`).
- Briefcase only installs packages that have a UE4SS C++ mod, so the package carries a no-op `dlls/main.dll`. Build it from a Visual Studio developer prompt:

```bat
mkdir mod\ue4ss\Mods\terminalcards\dlls
cl /nologo /LD /O2 native\stub.c /Fe:mod\ue4ss\Mods\terminalcards\dlls\main.dll /link /NOIMPLIB /NOEXP
```

- Pushing a `v*` tag runs the tests, builds the DLL and publishes the release.
- [LIVE-TEST.md](LIVE-TEST.md) is the in-match test plan and lists the open spikes.

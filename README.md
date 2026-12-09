# Wildcards

A Deceive Inc. server mod. Every vault terminal you hack deals you a random **card**, a power-up that lasts the rest of the match. There are five tiers, from common Civilian cards to rare VIP ones. Draw a card you already have and it levels up, up to level III. It's made for Solo (8 spies, bots fill the empty slots).

![An Elite card, Getaway, dealt after picking up the package, with the working cards in a strip at the right edge](docs/images/dealt-card.jpg)

The full card list with odds and numbers is in [DECK.md](DECK.md). Why each card works the way it does is in [DESIGN.md](DESIGN.md).

## Install

**You need [Hot Balance](https://github.com/DuarteFaria/deceive-hot-balance) first.** Every card effect runs through it. Without it, Wildcards logs a warning and does nothing.

- **With Briefcase:** add `https://raw.githubusercontent.com/DuarteFaria/deceive-mods/main/catalog.json` under **Marketplace catalog sources**. It lists both mods. Stop the server, then install **Hot Balance** and **Wildcards** from **Mods → Available Mods**.
- **By hand:** extract the release zip next to the server's `ue4ss` folder, then add `terminalcards : 1` to `ue4ss/Mods/mods.txt`, below `dihotbalance : 1`.

Wildcards was called Terminal Cards until v0.2.0. The folders (`terminalcards`, `terminalcardshud`) and log lines (`[TerminalCards]`) still use the old name, so existing installs and configs keep working.

## The HUD (optional, for players)

<img src="docs/images/extended-mag.jpg" alt="A Civilian card, Extended Mag level I, dealt from the second terminal" width="240" align="right">

The **Wildcards HUD** shows your cards. Each new card pops up on screen in its tier's colours, your active cards sit on the right with their timers, and **H** shows every card you've drawn this match.

You can play without it. Your cards still work, but you won't see which ones you got, and a magazine card only lasts one reload: your game refills to its normal magazine size, and the HUD is what changes it.

The HUD runs in the [BriefcaseNative](https://github.com/EnoPM/BriefcaseNative) client, which starts the game without Easy Anti-Cheat. That means it only works on community servers with anti-cheat off, and it needs its own copy of the game. Never put Briefcase in the Steam copy you use for official matches.

### Install the HUD

1. **Copy the game.** In Steam, right-click Deceive Inc. → **Manage → Browse local files**. Go up one folder and copy the whole `DeceiveInc` folder somewhere else, like `C:\Games\DeceiveInc-Community`. It's about 16 GB.
2. **Add the Briefcase client.** Download `BriefcaseNative-Client-windows-x64-<version>.zip` from [its latest release](https://github.com/EnoPM/BriefcaseNative/releases/latest) and extract it into the copy's `DeceiveInc\Binaries\Win64` folder. The HUD is tested with Briefcase 0.8.5.
3. **Add the HUD.** Download `WildcardsHUD-windows-x64-<version>.zip` from [the latest release](https://github.com/DuarteFaria/deceive-wildcards/releases/latest) and extract it into the same `Win64` folder.
4. **Make a launcher.** In the copy's top folder (where `DeceiveInc` and `Engine` are), create `Play.cmd` with:

   ```bat
   @echo off
   set SteamAppId=820520
   set SteamGameId=820520
   cd /d "%~dp0DeceiveInc\Binaries\Win64"
   start "" Briefcase.ClientLauncher.exe
   ```

   The two Steam lines let the game connect to its online services when you don't start it from Steam.
5. **Play.** With Steam open, double-click `Play.cmd` and join a community server. Hack a terminal and the card pops up on the right. Press **H** to see your hand.

**After a game update,** copy the Steam `DeceiveInc` folder over your copy again. Briefcase and the HUD are separate files, so they survive. **To update the HUD,** extract the new zip over the old one. **To change the H key,** put `{"key": "J"}` (any UE4SS key name) in `ue4ss\Mods\terminalcardshud\Data\config.json`.

## Configure

The server's `Data/config.json` only holds what you want to change from the default deck. Anything you leave out uses the default, and Briefcase keeps the file when the mod updates. The defaults live in `cards.DEFAULTS` in `Scripts/cards.lua`.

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
| `stat_level_cap` | `3` | How many stat card levels a player can hold. After that, they stop drawing stat cards |
| `upgrade_weight` | `0.6` | How likely a card you already have is to come up again, compared to a new one |
| `bounty_tier` | `"guard"` | Whoever takes out the package carrier draws a card of this tier or rarer. `""` turns it off. **Experimental:** the game often doesn't report who got the kill, so most bounties go unclaimed for now |
| `xp_popup_event` | `""` | Experimental. Shows an XP popup on each card, like `Powerup_Civilian` for "Field Upgrades +level", so players without the HUD get some cue. `""` turns it off |
| `tiers.<tier>` | `civilian` 45, `staff` 27, `guard` 16, `elite` 9, `vip` 3 | Odds of each tier, relative to each other |
| `pool.<card>` | see DECK.md | `false` removes a card. An object overrides that card's fields: `name`, `tier`, `weight` inside its tier (0 means never drawn; the damage cards start at 0), and its effects: `stats`, `boost` with `seconds`, `heal`, `hurt`, `give`, `run`, `shuffle`, `armed`, `target`. Each value is one number, or one per level. `cards.lua` explains each one |

A few rules the server checks:
- Damage values (`damage_dealt`, `damage_taken`) can only go up, so every level must be at least 1.
- `give` amounts must be whole numbers.
- `seconds` only goes with `boost`, and an `armed` card can't have other effects.
- At least one tier needs odds above 0.
- Unknown keys are rejected, so a typo doesn't get silently ignored.

### Changing the cards

1. Edit `Data/config.json` on the server.
2. Check it: from a copy of this repo, run `python scripts/deck.py <path to config.json>` (needs `pip install lupa`). It loads the file the same way the server does and prints the deck you'll get: each tier's odds, each card's chance per draw, and what it does at each level. If the server would reject the config, it tells you why. Run it without a path to see the default deck.
3. Keep playing. The server reloads `config.json` on every map change, so the next match uses it without a restart, and the log says `config.json reloaded`. If the new config is broken, the server logs why and keeps the last good one. At server start, a broken config turns the mod off. Either way, the reason is in `UE4SS.log`.

To add a card, add a `pool` entry with a new id, a `name`, a `tier` and at least one effect. For example: `"big_heal": { "name": "Big Heal", "tier": "staff", "heal": [30, 45, 60] }`. The card text is generated from its effects, so the HUD shows new cards without any changes. A new kind of effect needs code in `cards.lua`, and usually a new Hot Balance command.

## What it writes

- **`Data/cards.json`:** the current match. Each player's cards, levels, effects and history. It's there for the Hot Balance panel, a Discord bot or another mod. Don't show other players' cards during a match, since that tells everyone who to hunt.
- **`Data/events.jsonl`:** one line per event, with a match id and sequence number. That covers every card dealt (from a terminal, the package or a bounty), armed card fired, unclaimed bounty, hand ended, payout, and terminals the match count didn't back up. It's cleared when the server starts.
- **`UE4SS.log`:** lines starting with `[TerminalCards]`.
- **Each player's game** gets their hand as a `TC1 ` JSON line through the game's `ClientMessage` call whenever it changes. The HUD reads it. Without the HUD, it just goes to the game's hidden console.
- **The Hot Balance panel** shows card effects as `tc-…`. Ending one there doesn't stick, because cards last the whole match.

## Develop

```powershell
pip install lupa
python -m unittest discover -s tests          # rules, Hot Balance coexistence, packaging
python scripts/deck.py [config.json]          # check a config and print its deck
python scripts/package.py 0.1.0 --repo <owner>/<name>
python scripts/package.py 0.0.0-dev --repo <owner>/<name> --install "<server folder>"   # into a stopped server
python scripts/package.py 0.0.0-dev --repo <owner>/<name> --install-hud "<game>/DeceiveInc/Binaries/Win64"
```

- The coexistence tests run the real Hot Balance scripts (`tests/vendor/dihotbalance`, see `SOURCE.txt`) together with Wildcards against a fake match (`tests/fake_ue4ss.lua`).
- Briefcase only installs packages that include a UE4SS C++ mod, so the package ships an empty `dlls/main.dll`. Build it from a Visual Studio developer prompt:

```bat
mkdir mod\ue4ss\Mods\terminalcards\dlls
cl /nologo /LD /O2 native\stub.c /Fe:mod\ue4ss\Mods\terminalcards\dlls\main.dll /link /NOIMPLIB /NOEXP
```

- Pushing a `v*` tag runs the tests, builds the DLL and publishes the release.

# Terminal Cards

A Deceive Inc. dedicated server mod: every vault terminal a spy completes deals them a random **card**, a power-up for the rest of the match. Cards come in five tiers, from common Civilian cards to ultra-rare VIP ones. Drawing a card you already hold upgrades it, up to level III. Made for Solo (8 spies, with bots filling the empty slots).

[DECK.md](DECK.md) has the cards, their tiers and numbers; [DESIGN.md](DESIGN.md) has the reasoning behind them.

## Install

**Terminal Cards needs [Hot Balance](https://github.com/DuarteFaria/deceive-hot-balance).** Every card effect is a Hot Balance command, so install and enable Hot Balance first. Without it, Terminal Cards logs a line and stays off.

- **Briefcase:** add this mod's `catalog.json` release URL as a marketplace source, stop the server, then install **Terminal Cards** from **Mods → Available Mods**. The catalog uses schema 3, like Hot Balance's, so Briefcase must be recent enough to install Hot Balance from its catalog.
- **By hand:** extract the release zip next to the server's `ue4ss` folder, then add `terminalcards : 1` to `ue4ss/Mods/mods.txt`, after `dihotbalance : 1`.

## Configure

Put any of these in the mod's `Data/config.json` (Briefcase keeps that file across updates). Missing keys use the defaults.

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
| `xp_popup_event` | `""` | Spike: a `DIXPEvent` name (e.g. `LimitedEvent1`) sent to the player's screen on each card. `""` is off |
| `tiers.<tier>` | `civilian` 45, `staff` 27, `guard` 16, `elite` 9, `vip` 3 | Relative odds of each tier |
| `pool.<card>` | see DECK.md | `false` removes a card. An object replaces that card's fields: `name`, `tier`, `weight` within the tier (0 = never drawn; the damage cards start at 0), and what it does: `stats`, `boost` with `seconds`, `heal`, `hurt`, `give`, `run`, `shuffle`, `armed`, `target`. A value is one number, or one per level; `cards.lua` documents each |

Damage values (`damage_dealt`, `damage_taken`) can only go up, so every level must be ≥ 1. `give` amounts must be whole numbers. A bad config stops the mod at load, with the reason in `UE4SS.log`.

## What it writes

- `Data/cards.json` holds the current match: each player's cards, levels, effects and history. It's meant for the Hot Balance panel, a Discord bot, or a future client mod. Don't publish other players' cards during a match: that tells opponents whom to hunt.
- `Data/events.jsonl` gets one line per card dealt (from a terminal, the package or a bounty), armed card fired, unclaimed bounty, hand ended, terminal the match count never backed, or payout and its outcome, with a match id and sequence number. It's emptied when the server starts.
- `UE4SS.log` has lines starting `[TerminalCards]`.
- Card effects show in the Hot Balance panel as `tc-…`. Ending one there doesn't stick: cards last the match.

## Develop

```powershell
pip install lupa
python -m unittest discover -s tests          # rules, Hot Balance coexistence, packaging
python scripts/package.py 0.1.0 --repo <owner>/<name>
```

- The coexistence tests run the real Hot Balance scripts (`tests/vendor/dihotbalance`, see `SOURCE.txt` there) and Terminal Cards together against a fake match (`tests/fake_ue4ss.lua`).
- Briefcase only installs packages that have a UE4SS C++ mod, so the package carries a no-op `dlls/main.dll`. Build it from a Visual Studio developer prompt:

```bat
mkdir mod\ue4ss\Mods\terminalcards\dlls
cl /nologo /LD /O2 native\stub.c /Fe:mod\ue4ss\Mods\terminalcards\dlls\main.dll /link /NOIMPLIB /NOEXP
```

- Pushing a `v*` tag runs the tests, builds the DLL and publishes the release.
- [LIVE-TEST.md](LIVE-TEST.md) is the in-match test plan and lists the open spikes.

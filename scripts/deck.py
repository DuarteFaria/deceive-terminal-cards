"""Check a Terminal Cards config.json the way the server loads it, and print the deck it makes.

    python scripts/deck.py                     # the default deck
    python scripts/deck.py <server>/ue4ss/Mods/terminalcards/Data/config.json

Each card shows its chance per draw for a player who holds nothing yet, and what it does at each level.
A config the server would refuse prints the server's reason and exits 1. Needs lupa (pip install lupa).
"""

import sys
from itertools import groupby
from pathlib import Path

from lupa import lua54

SCRIPTS = Path(__file__).resolve().parent.parent / "mod/ue4ss/Mods/terminalcards/Scripts"
LEVELS = ("I", "II", "III")


def odds(config, cards) -> dict:
    """cards.draw for an empty hand: roll a tier by weight; an empty tier rolls down, then up."""
    tiers = list(cards.TIERS.values())
    drawable = {tier: {} for tier in tiers}
    for id in config.order.values():
        card = config.pool[id]
        weight = 1 if card.weight is None else card.weight
        if weight > 0 and not (card.stats and config.stat_level_cap <= 0):
            drawable[card.tier][id] = weight
    total, chances = sum(config.tiers[tier] for tier in tiers), {}
    for index, tier in enumerate(tiers):
        if not config.tiers[tier]:
            continue
        order = tiers[index::-1] + tiers[index + 1:]
        landed = next((drawable[t] for t in order if drawable[t]), {})
        for id, weight in landed.items():
            chances[id] = chances.get(id, 0) + config.tiers[tier] / total * weight / sum(landed.values())
    return chances


def deck(text: str) -> str:
    lua = lua54.LuaRuntime()
    json, cards = lua.execute((SCRIPTS / "json.lua").read_text()), lua.execute((SCRIPTS / "cards.lua").read_text())
    config = cards.configure(json.decode(text))
    chances, total, lines = odds(config, cards), sum(config.tiers.values()), []
    for tier in cards.TIERS.values():
        ids = [id for id in config.order.values() if config.pool[id].tier == tier]
        lines.append(f"{tier.upper()}: {config.tiers[tier] / total:.0%} of draws")
        if not ids:
            lines.append("  no cards")
        for id in ids:
            card = config.pool[id]
            ways = ([f"{chances[id]:.1%} per draw"] if id in chances else []) + (["dealt with the package"] if card.carrier else [])
            how = ", ".join(ways) or "never drawn"
            lines.append(f"  {card.name} ({id}): {how}")
            level = 0
            for text, same in groupby(cards.describe(card, level) for level in range(1, cards.max_level(card) + 1)):
                count = len(list(same))
                label = LEVELS[level] + (f"-{LEVELS[level + count - 1]}" if count > 1 else "")
                lines.append(f"    {label:<7} {text}")
                level += count
        lines.append("")
    return "\n".join(lines)


if __name__ == "__main__":
    source = Path(sys.argv[1]).read_text(encoding="utf-8-sig") if len(sys.argv) > 1 else "{}"
    try:
        print(deck(source))
    except lua54.LuaError as error:
        sys.exit(f"the server would refuse this config: {str(error).splitlines()[0]}")

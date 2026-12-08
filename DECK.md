# The deck

Every terminal draws one card. The draw rolls a **tier** first, then a card inside that tier. Rarer tiers have fewer, bigger cards. [DESIGN.md](DESIGN.md) has the reasoning; this file is the card list.

## Tier odds

| Tier | Feel | Odds per draw | Cards | Each card |
|---|---|---|---|---|
| Civilian | small, safe, stacks | 45% | 4 | 11.3% |
| Staff | utility | 27% | 3 | 9.0% |
| Guard | a swing in a fight | 16% | 3 | 5.3% |
| Elite | a play-making moment | 9% | 3 | 3.0% |
| VIP | changes the match | 3% | 3 | 1.0% |

A player who hacks 4 terminals sees at least one Elite or VIP card 40% of the time, and a VIP card 11% of the time.

## Cards

### Civilian (45%)

| Card | I | II | III |
|---|---|---|---|
| Intel Dump | +5 Intel | +5 | +5 |
| Vitality | max health ×1.10 | ×1.20 | ×1.30 |
| Extended Mag | magazine ×1.2 | ×1.35 | ×1.5 |
| Second Wind | heal 20, +1 health consumable | 30, +1 | 40, +1 |

### Staff (27%)

| Card | I | II | III |
|---|---|---|---|
| Overclock | cooldowns ×0.90 | ×0.83 | ×0.75 |
| Master Key | keycard 1 tier above your best | 2 tiers | 3 tiers |
| Field Kit | all gadgets off cooldown, full clip | + heal 15 | + heal 30 |

### Guard (16%)

| Card | I | II | III |
|---|---|---|---|
| Adrenaline | for 20 s: cooldowns ×0.25, magazine ×1.5 | 30 s | 40 s |
| Juggernaut | max health ×1.3, cooldowns ×1.3, for the match | health ×1.4 | health ×1.5 |
| Power Surge | every other living spy takes 20 damage, never lethal | 30 | 40 |

### Elite (9%)

Armed cards fire when your health drops below their mark, checked every second. A duplicate adds a second charge (max 2); the second fires on a later drop, after your health has been back above the mark.

| Card | Fires | Does |
|---|---|---|
| Body Double | below 30% health | you swap places with a random living spy |
| Last Stand | below 25% health | full heal. A burst that kills inside one second beats it |
| Sabotage | on draw | every other living spy's cooldowns ×1.5 for 45 s |

### VIP (3%)

Each pays once, on draw. A player gets each VIP card at most once per match: a VIP roll deals one they don't have yet, and rolls Elite once they have all three.

| Card | Does |
|---|---|
| Scramble | every living spy moves to another spy's spot |
| Executive Access | an Orange keycard and +10 Intel |
| VIP Treatment | for 60 s: max health ×1.5, cooldowns ×0.25, magazine ×2 |

## The package

Two cards come from the package instead of a terminal. Like Last Stand, Getaway can't beat a burst that kills inside one second. Bounty is experimental: kill attribution often misses, so most bounties go unclaimed for now.

| Card | When | Does |
|---|---|---|
| Getaway | Picking up the package arms it; dropping or delivering the package disarms it | The first drop below 30% health while carrying swaps you with a random living spy, like Body Double |
| Bounty | The carrier goes down with the package | 3 s later, the one player whose Kill XP rose within 3 s either side of it draws a card of Guard tier or rarer. If no single killer can be named, it goes unclaimed |

## Rules

- **Tier first, then card.** Inside a tier, a held card is drawn at 0.6× weight.
- **Top levels.** A stat card at III, an armed card at 2 charges and a VIP card already drawn leave the draw. Other cards repeat their top level.
- **Stat cap.** Once a player holds 3 levels of stat cards (Juggernaut included), they draw no more stat cards.
- **An empty tier rolls down,** then up if nothing below is left. Civilian always has Intel Dump and Second Wind.
- **Dropped:** Gadget Cache. An extra charge of a placed gadget (Bounce Pad) only works once the placed one breaks, and a second Shieldbrella costs the one you placed. Field Kit gives the same "gadgets again" moment cleanly.
- **Dropped:** Fast Track. `add_time -30` changed nothing, and once the vault is open it would only shorten the match.
- **Dropped:** Spare Active. An agent's expertise runs on a cooldown, so a charge does nothing.
- **Benched:** Hollow Points and Glass Cannon are in the guard tier with weight 0 (they move kill breakpoints and pull the hacker toward fights).
- **Not possible yet:** a real extra life in Solo, and speed. Both need new Hot Balance features.
- Hosts change tier odds with `tiers` and move or disable cards with `pool` in `config.json` (README). `python scripts/deck.py <config.json>` prints the deck a config makes.

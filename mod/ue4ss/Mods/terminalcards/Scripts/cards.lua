-- Wildcards rules, free of game objects so they can be tested: the deck, draws, upgrades, armed
-- cards, the terminal audit, the published state, and the Hot Balance commands each card becomes.
local cards = {}

cards.MAX_LEVEL = 3
cards.PATIENCE = 30      -- polls the match count may lag a paid terminal before it's reported (live: 14-15)
cards.GRACE = 5         -- polls a player may stay unseen before their cards end
cards.BOUNTY_WINDOW = 3 -- polls between the package carrier going down and their killer's Kill XP
cards.TIERS = { "civilian", "staff", "guard", "elite", "vip" } -- common to ultra rare

-- A card does one or more of:
--   stats   Hot Balance effects that last the match
--   boost   effects that last `seconds`
--   heal, hurt, run (actions), give (resources), shuffle (every living spy)
--   armed   fires once when the holder's health drops below `below`: swap places or a full heal
-- carrier = true: an armed card picking up the package arms (never drawn); dropping it disarms.
-- target = "others" sends heal, hurt, run and boost to every other living spy instead of the holder.
-- A value is a number, or one number per level (I, II, III). A duplicate replaces the values.
-- The damage cards start with weight 0 (never drawn): see DESIGN.md.
cards.DEFAULTS = {
    bots_get_cards = false,
    stat_level_cap = 3,   -- stat card levels one player can hold; past it they draw other cards
    upgrade_weight = 0.6, -- a card the player already holds is drawn this much less often
    xp_popup_event = "",  -- spike: a DIXPEvent name to pop on the player's screen per card, "" = off
    bounty_tier = "guard", -- whoever takes out the package carrier draws from this tier or rarer, "" = off
    tiers = { civilian = 45, staff = 27, guard = 16, elite = 9, vip = 3 },
    pool = {
        intel_dump       = { tier = "civilian", name = "Intel Dump", give = { Intel = 5 } },
        vitality         = { tier = "civilian", name = "Vitality", stats = { max_health = { 1.10, 1.20, 1.30 } } },
        extended_mag     = { tier = "civilian", name = "Extended Mag", stats = { magazine = { 1.2, 1.35, 1.5 } } },
        second_wind      = { tier = "civilian", name = "Second Wind", heal = { 20, 30, 40 }, give = { Charge_HealthConsumable = 1 } },
        overclock        = { tier = "staff", name = "Overclock", stats = { cooldown = { 0.90, 0.83, 0.75 } } },
        master_key       = { tier = "staff", name = "Master Key", give = { keycard = { 1, 2, 3 } } },
        field_kit        = { tier = "staff", name = "Field Kit", run = { "reset_cooldowns", "refill" }, heal = { 0, 15, 30 } },
        adrenaline       = { tier = "guard", name = "Adrenaline", boost = { cooldown = 0.25, magazine = 1.5 }, seconds = { 20, 30, 40 } },
        juggernaut       = { tier = "guard", name = "Juggernaut", stats = { max_health = { 1.3, 1.4, 1.5 }, cooldown = 1.3 } },
        power_surge      = { tier = "guard", name = "Power Surge", target = "others", hurt = { 20, 30, 40 } },
        hollow_points    = { tier = "guard", name = "Hollow Points", weight = 0, stats = { damage_dealt = { 1.03, 1.05, 1.08 } } },
        glass_cannon     = { tier = "guard", name = "Glass Cannon", weight = 0, stats = { damage_dealt = { 1.05, 1.08, 1.12 }, damage_taken = { 1.10, 1.15, 1.20 } } },
        body_double      = { tier = "elite", name = "Body Double", armed = { below = 0.30, does = "swap" } },
        last_stand       = { tier = "elite", name = "Last Stand", armed = { below = 0.25, does = "heal" } },
        getaway          = { tier = "elite", name = "Getaway", weight = 0, carrier = true, armed = { below = 0.30, does = "swap" } },
        sabotage         = { tier = "elite", name = "Sabotage", target = "others", boost = { cooldown = 1.5 }, seconds = 45 },
        scramble         = { tier = "vip", name = "Scramble", shuffle = true },
        executive_access = { tier = "vip", name = "Executive Access", give = { Keycard_Orange = 1, Intel = 10 } },
        vip_treatment    = { tier = "vip", name = "VIP Treatment", boost = { max_health = 1.5, cooldown = 0.25, magazine = 2 }, seconds = 60 },
    },
}

local STATS = { max_health = "max health", cooldown = "cooldowns", magazine = "magazine", damage_dealt = "damage dealt", damage_taken = "damage taken" }
local KEYCARDS = { "Keycard_Green", "Keycard_Blue", "Keycard_Purple", "Keycard_Orange" }
local SETTINGS = { bots_get_cards = "boolean", stat_level_cap = "number", upgrade_weight = "number", xp_popup_event = "string", bounty_tier = "string" }
local KINDS = { "stats", "boost", "heal", "hurt", "run", "give", "shuffle", "armed" }
local RUN = { reset_cooldowns = "gadgets ready", refill = "full clip" }
local ARMED = { swap = "swap places with a random spy", heal = "full heal" }
local GIVES = { Intel = "intel", Charge_HealthConsumable = "medkit", Keycard_Orange = "orange keycard" }
local FIELDS = { name = true, tier = true, weight = true, seconds = true, target = true, carrier = true }
for _, kind in ipairs(KINDS) do FIELDS[kind] = true end

local function sorted_keys(map)
    local keys = {}
    for key in pairs(map) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

local function finite(value) return type(value) == "number" and value == value and math.abs(value) ~= math.huge end

-- One value per level from a number or a list; `zero` allows 0 (a level that skips that part).
local function levels(where, values, whole, zero)
    if type(values) == "number" then values = { values, values, values } end
    if type(values) ~= "table" or #values ~= cards.MAX_LEVEL then error(where .. " needs a number or one number per level", 0) end
    for _, value in ipairs(values) do
        if not finite(value) or value < 0 or (value == 0 and not zero) then error(where .. " values must be positive numbers", 0) end
        if whole and value % 1 ~= 0 then error(where .. " values must be whole numbers", 0) end
    end
    return values
end

-- A card from config.json, checked, with every value as one number per level.
local function check(id, card)
    local out = {}
    for key, value in pairs(card) do
        if not FIELDS[key] then error("card " .. id .. ": unknown field " .. key, 0) end
        out[key] = value
    end
    if type(card.name) ~= "string" then error("card " .. id .. " needs a name", 0) end
    if not cards.DEFAULTS.tiers[card.tier] then error("card " .. id .. ": tier must be one of " .. table.concat(cards.TIERS, ", "), 0) end
    local kinds = 0
    for _, kind in ipairs(KINDS) do if card[kind] then kinds = kinds + 1 end end
    if kinds == 0 then error("card " .. id .. " needs one of " .. table.concat(KINDS, ", "), 0) end
    -- cards.payout pays an armed card only when it fires.
    if card.armed and kinds > 1 then error("card " .. id .. ": an armed card can't do anything else", 0) end
    if card.weight ~= nil and not (finite(card.weight) and card.weight >= 0) then error("card " .. id .. ": weight must be 0 or more", 0) end
    for _, group in ipairs({ "stats", "boost" }) do
        if card[group] then
            if next(card[group]) == nil then error("card " .. id .. ": " .. group .. " needs a stat", 0) end
            out[group] = {}
            for stat, values in pairs(card[group]) do
                if not STATS[stat] then error("card " .. id .. ": unknown stat " .. stat, 0) end
                out[group][stat] = levels(id .. "." .. stat, values)
                -- Players' games compute their own damage; Hot Balance refuses to lower either one.
                for _, value in ipairs(out[group][stat]) do
                    if stat:match("^damage") and value < 1 then error(id .. "." .. stat .. " can only go up", 0) end
                end
            end
        end
    end
    if card.boost then out.seconds = levels(id .. ".seconds", card.seconds)
    elseif card.seconds ~= nil then error(id .. ".seconds only goes with boost", 0) end
    if card.heal then out.heal = levels(id .. ".heal", card.heal, false, true) end
    if card.hurt then out.hurt = levels(id .. ".hurt", card.hurt) end
    if card.give then
        out.give = {}
        for resource, values in pairs(card.give) do out.give[resource] = levels(id .. ".give." .. resource, values, true) end
    end
    for _, action in ipairs(card.run or {}) do
        if not RUN[action] then error(id .. ".run: unknown action " .. tostring(action), 0) end
    end
    if card.armed and not (ARMED[card.armed.does] and finite(card.armed.below) and card.armed.below > 0 and card.armed.below < 1) then
        error(id .. ".armed needs does (swap or heal) and below (between 0 and 1)", 0)
    end
    if card.target ~= nil and card.target ~= "others" then error(id .. ".target can only be \"others\"", 0) end
    if card.carrier and not card.armed then error("card " .. id .. ": a carrier card must be armed", 0) end
    return out
end

-- Data/config.json over the defaults. A pool entry replaces that card's fields; `false` removes it.
function cards.configure(user)
    local config = { pool = {}, tiers = {} }
    for key in pairs(user) do
        if not (SETTINGS[key] or key == "tiers" or key == "pool") then error("unknown setting " .. key, 0) end
    end
    for key, kind in pairs(SETTINGS) do
        if user[key] == nil then config[key] = cards.DEFAULTS[key]
        elseif type(user[key]) == kind and (kind ~= "number" or finite(user[key]) and user[key] >= 0) then config[key] = user[key]
        else error(key .. " must be a " .. (kind == "number" and "number, 0 or more" or kind), 0) end
    end
    if config.bounty_tier ~= "" and not cards.DEFAULTS.tiers[config.bounty_tier] then error("bounty_tier must be a tier or \"\"", 0) end
    for tier, weight in pairs(user.tiers or {}) do
        if not cards.DEFAULTS.tiers[tier] then error("unknown tier " .. tostring(tier), 0) end
        if not (finite(weight) and weight >= 0) then error("tiers." .. tier .. " must be a number, 0 or more", 0) end
    end
    local total = 0
    for tier, weight in pairs(cards.DEFAULTS.tiers) do
        config.tiers[tier] = (user.tiers or {})[tier] or weight
        total = total + config.tiers[tier]
    end
    if total == 0 then error("tiers: at least one needs a weight above 0", 0) end
    for id, card in pairs(cards.DEFAULTS.pool) do config.pool[id] = card end
    for id, card in pairs(user.pool or {}) do
        if card == false then
            config.pool[id] = nil
        else
            local merged = {}
            for key, value in pairs(config.pool[id] or {}) do merged[key] = value end
            for key, value in pairs(card) do merged[key] = value end
            config.pool[id] = merged
        end
    end
    for id, card in pairs(config.pool) do config.pool[id] = check(id, card) end
    config.order = sorted_keys(config.pool)
    return config
end

-- Levels for most cards, charges for armed ones, and a VIP card comes once.
function cards.max_level(card) return card.armed and 2 or card.tier == "vip" and 1 or cards.MAX_LEVEL end

local function stat_levels(config, player)
    local total = 0
    for id, level in pairs(player.cards) do
        if config.pool[id].stats then total = total + level end
    end
    return total
end

-- Deal one card: roll a tier (`lowest` or rarer), then a card in it. A card at its top level leaves
-- the draw if it lasts (stat or armed) or is VIP; cards that pay on each draw repeat their top level.
-- Stat cards leave it at the cap. An empty tier rolls down, then up. Returns the card id and its new
-- level, or nil.
function cards.draw(config, player, random, lowest)
    local room = stat_levels(config, player) < config.stat_level_cap
    local tiers = {}
    for _, id in ipairs(config.order) do
        local card, level = config.pool[id], player.cards[id] or 0
        local weight = (card.weight or 1) * (level > 0 and config.upgrade_weight or 1)
        local top = level >= cards.max_level(card) and (card.stats or card.armed or card.tier == "vip")
        if weight > 0 and not top and not (card.stats and not room) then
            local tier = tiers[card.tier] or { total = 0 }
            tiers[card.tier] = tier
            tier[#tier + 1] = { id = id, weight = weight }
            tier.total = tier.total + weight
        end
    end
    local first = 1
    for index, name in ipairs(cards.TIERS) do
        if name == lowest then first = index end
    end
    local total, rolled = 0, first
    for index = first, #cards.TIERS do total = total + config.tiers[cards.TIERS[index]] end
    local roll = random() * total
    for index = first, #cards.TIERS do
        roll = roll - config.tiers[cards.TIERS[index]]
        if roll < 0 then rolled = index break end
    end
    local order = {}
    for index = rolled, first, -1 do order[#order + 1] = cards.TIERS[index] end
    for index = rolled + 1, #cards.TIERS do order[#order + 1] = cards.TIERS[index] end
    for _, name in ipairs(order) do
        local tier = tiers[name]
        if tier then
            roll = random() * tier.total
            for _, option in ipairs(tier) do
                roll = roll - option.weight
                if roll < 0 or option == tier[#tier] then
                    local level = math.min((player.cards[option.id] or 0) + 1, cards.max_level(config.pool[option.id]))
                    player.cards[option.id] = level
                    return option.id, level
                end
            end
        end
    end
end

function cards.new_match(id, game, map)
    return { id = id, game = game, map = map, players = {}, order = {}, unbacked = {}, bounties = {}, poll = 0, paid = 0, events = 0 }
end

local function finish(player, reason, events)
    events[#events + 1] = { kind = "end", player = player, reason = reason }
    player.active, player.ended, player.cards = false, reason, {}
end

-- One poll. snapshot = { global = vault terminals unlocked or nil, players = { { key, state, name,
-- bot, eliminated, terminals, kills, carrying, spy, health } } }, where state is the player state's
-- address, terminals and kills its VaultComputer and Kill XP counts, carrying whether they hold the
-- package, spy Hot Balance's id for their live spy and health its share of max health (both nil
-- while down or unseen).
--
-- A terminal pays as soon as the player's count rises. Counts seen first, on a new player state, or
-- on a return after leaving are a baseline. The match's own count comes about 15 s after the XP, so
-- it only audits, in total: each rise backs the oldest terminal still waiting, and one left waiting
-- PATIENCE polls is reported as unbacked.
--
-- An armed card fires when health is below its mark and spends a charge; the next charge waits until
-- health has been back above the mark. Picking up the package arms the carrier cards.
--
-- A carrier who goes down with the package is a bounty, settled BOUNTY_WINDOW polls later: the one
-- player whose Kill XP rose within that many polls either side of it draws from bounty_tier or
-- rarer. With no single killer it goes unclaimed.
-- Returns grants, fires, ends, unclaimed bounties and unbacked terminals, in order.
function cards.step(config, match, snapshot, random)
    match.poll = match.poll + 1
    local global = snapshot.global
    local events, seen = {}, {}
    for _, now in ipairs(snapshot.players) do
        local player = match.players[now.key]
        if not player then
            player = { key = now.key, cards = {}, history = {}, tripped = {}, active = true }
            match.players[now.key] = player
            match.order[#match.order + 1] = player
        end
        if player.ended == "left" or player.state ~= now.state then
            player.terminals, player.kills, player.carrying = now.terminals, now.kills, nil
        end
        if player.ended == "left" then player.active, player.ended = true, nil end
        player.state, player.name, player.bot, player.spy, player.missing = now.state, now.name, now.bot, now.spy, 0
        seen[now.key] = true
        if player.active and now.eliminated then finish(player, "eliminated", events) end
        for terminal = player.terminals + 1, now.terminals do
            match.paid = match.paid + 1
            match.unbacked[#match.unbacked + 1] = { player = player, terminal = terminal, poll = match.poll }
            local id, level
            if player.active and (config.bots_get_cards or not player.bot) then id, level = cards.draw(config, player, random) end
            if id then
                player.history[#player.history + 1] = { card = id, level = level, terminal = terminal, source = "terminal" }
                events[#events + 1] = { kind = "grant", player = player, card = id, level = level, terminal = terminal, source = "terminal" }
            end
        end
        player.terminals = math.max(player.terminals, now.terminals)
        if (now.kills or 0) > (player.kills or 0) then player.killed, player.kills = match.poll, now.kills end
        if now.carrying and not player.carrying and player.active and (config.bots_get_cards or not player.bot) then
            for _, id in ipairs(config.order) do
                if config.pool[id].carrier and not player.cards[id] then
                    player.cards[id] = 1
                    player.history[#player.history + 1] = { card = id, level = 1, source = "package" }
                    events[#events + 1] = { kind = "grant", player = player, card = id, level = 1, source = "package" }
                end
            end
        elseif player.carrying and not now.carrying then
            for id, card in pairs(config.pool) do
                if card.carrier then player.cards[id], player.tripped[id] = nil, nil end
            end
            if not now.spy or now.eliminated then match.bounties[#match.bounties + 1] = { victim = player, poll = match.poll } end
        end
        player.carrying = now.carrying
        for _, id in ipairs(sorted_keys(player.cards)) do
            local armed = config.pool[id].armed
            if armed and now.health and now.health >= armed.below then
                player.tripped[id] = nil
            elseif armed and now.health and not player.tripped[id] then
                local partners = {}
                for _, other in ipairs(snapshot.players) do
                    if other.key ~= now.key and other.spy then partners[#partners + 1] = other.spy end
                end
                if armed.does ~= "swap" or #partners > 0 then
                    local left = player.cards[id] - 1
                    -- A spent card is gone, so nothing would clear its trip: a new draw starts armed.
                    player.tripped[id], player.cards[id] = left > 0 or nil, left > 0 and left or nil
                    events[#events + 1] = { kind = "fire", player = player, card = id, level = left,
                                            partner = armed.does == "swap" and partners[math.floor(random() * #partners) + 1] or nil }
                end
            end
        end
    end
    while match.bounties[1] and match.poll - match.bounties[1].poll >= cards.BOUNTY_WINDOW do
        local bounty = table.remove(match.bounties, 1)
        local killers = {}
        for _, other in ipairs(match.order) do
            if other ~= bounty.victim and (other.killed or -math.huge) >= bounty.poll - cards.BOUNTY_WINDOW then killers[#killers + 1] = other end
        end
        local killer, id, level = #killers == 1 and killers[1] or nil, nil, nil
        if killer and killer.active and config.bounty_tier ~= "" and (config.bots_get_cards or not killer.bot) then
            id, level = cards.draw(config, killer, random, config.bounty_tier)
        end
        if id then
            killer.history[#killer.history + 1] = { card = id, level = level, source = "bounty" }
            events[#events + 1] = { kind = "grant", player = killer, card = id, level = level, source = "bounty", victim = bounty.victim }
        else
            events[#events + 1] = { kind = "unclaimed", player = bounty.victim, reason = killer and (killer.name .. " can't draw") or (#killers .. " killers") }
        end
    end
    if global then
        for _ = 1, math.min(global - (match.counted or global), #match.unbacked) do table.remove(match.unbacked, 1) end
        match.counted = math.max(match.counted or global, global)
    end
    while match.unbacked[1] and match.poll - match.unbacked[1].poll >= cards.PATIENCE do
        local rise = table.remove(match.unbacked, 1)
        events[#events + 1] = { kind = "unbacked", player = rise.player, terminal = rise.terminal }
    end
    for _, player in ipairs(match.order) do
        if player.active and not seen[player.key] then
            player.missing, player.spy = player.missing + 1, nil
            if player.missing >= cards.GRACE then finish(player, "left", events) end
        end
    end
    return events
end

function cards.effect_id(player, card, stat) return "tc-" .. player.key .. "-" .. card .. "-" .. stat end

-- The Hot Balance effects every active player's stat cards need right now: { id = args }.
function cards.effects(config, match)
    local wanted = {}
    for _, player in ipairs(match.order) do
        for id, level in pairs(player.cards) do
            for stat, values in pairs(config.pool[id].stats or {}) do
                local effect = cards.effect_id(player, id, stat)
                wanted[effect] = { player = player.spy, stat = stat, multiply = values[level], id = effect }
            end
        end
    end
    return wanted
end

-- Whether paying this card needs to know what the spy holds.
function cards.needs_holding(config, id) return (config.pool[id].give or {}).keycard ~= nil end

-- Hot Balance commands that pay out a draw or an armed card's fire (grant = { key, card, level,
-- fire?, partner? }): { part, cmd, args, self }. A `self` command has no target yet: it goes to the
-- holder's current spy and again after a refusal. The rest name their target and go once. others =
-- the other living spies; holding = { keycard = highest tier held (0-4) }. A Master Key over Orange
-- pays Intel instead: a second Orange card only raises the maximum.
function cards.payout(config, grant, holding, others)
    local card, level, list = config.pool[grant.card], grant.level, {}
    local function add(part, cmd, args, to)
        args.player = to
        list[#list + 1] = { part = part, cmd = cmd, args = args, self = to == nil }
    end
    if card.armed then
        if grant.fire and card.armed.does == "swap" then add("swap", "swap_places", { with = grant.partner })
        elseif grant.fire then add("heal", "action", { action = "heal" }) end
        return list
    end
    if card.shuffle then list[#list + 1] = { part = "shuffle", cmd = "shuffle", args = { all = true }, self = false } end
    for _, to in ipairs(card.target == "others" and others or { false }) do -- false: the holder
        to = to or nil
        if card.heal and card.heal[level] > 0 then add("heal", "action", { action = "heal", amount = card.heal[level] }, to) end
        if card.hurt then add("hurt", "action", { action = "hurt", amount = card.hurt[level] }, to) end
        for _, action in ipairs(card.run or {}) do add(action, "action", { action = action }, to) end
        for _, stat in ipairs(sorted_keys(card.boost or {})) do
            add(stat, "effect", { stat = stat, multiply = card.boost[stat][level], duration = card.seconds[level],
                                  id = cards.effect_id(grant, grant.card, stat) .. "-boost" .. (to and "-" .. to or "") }, to)
        end
    end
    for _, part in ipairs(sorted_keys(card.give or {})) do
        local amount, resource = card.give[part][level], part
        if part == "keycard" and holding.keycard == #KEYCARDS then amount, resource = 2, "Intel"
        elseif part == "keycard" then amount, resource = 1, KEYCARDS[math.min(#KEYCARDS, holding.keycard + amount)] end
        add(part, "action", { action = "give", resource = resource, amount = amount })
    end
    return list
end

-- What a card does at a level, as the HUD and scripts/deck.py show it.
function cards.describe(card, level)
    local parts = {}
    for _, group in ipairs({ "stats", "boost" }) do
        for _, stat in ipairs(sorted_keys(card[group] or {})) do
            parts[#parts + 1] = string.format("%s x%g", STATS[stat], card[group][stat][level])
        end
    end
    if card.boost then parts[#parts] = parts[#parts] .. string.format(" for %g s", card.seconds[level]) end
    if card.heal and card.heal[level] > 0 then parts[#parts + 1] = string.format("+%g health", card.heal[level]) end
    if card.hurt then parts[#parts + 1] = string.format("%g damage", card.hurt[level]) end
    for _, action in ipairs(card.run or {}) do parts[#parts + 1] = RUN[action] end
    if card.shuffle then parts[#parts + 1] = "every living spy moves to another spy's spot" end
    if card.armed then
        parts[#parts + 1] = string.format("below %g%% health: %s (%d charge%s)", card.armed.below * 100, ARMED[card.armed.does], level, level > 1 and "s" or "")
    end
    for _, resource in ipairs(sorted_keys(card.give or {})) do
        local amount = card.give[resource][level]
        parts[#parts + 1] = resource == "keycard" and string.format("keycard %d tier%s up", amount, amount > 1 and "s" or "")
            or string.format("+%g %s", amount, GIVES[resource] or resource)
    end
    local text = table.concat(parts, ", ")
    return card.target == "others" and "every other spy: " .. text or text
end

-- Each stat's value at this level, or nil without the group.
local function at_level(group, level)
    if not group then return nil end
    local values = {}
    for stat, per_level in pairs(group) do values[stat] = per_level[level] end
    return values
end

-- Data/cards.json: what tools and the HUD client mod show. Card ids, levels and effects are stable.
-- boost: what a boost does to its holder for `seconds` (the HUD mirrors the magazine part).
function cards.state(config, match, global)
    local players = {}
    for _, player in ipairs(match.order) do
        local held = {}
        for _, id in ipairs(sorted_keys(player.cards)) do
            local card, level = config.pool[id], player.cards[id]
            held[#held + 1] = {
                id = id, name = card.name, tier = card.tier, level = level, max_level = cards.max_level(card),
                kind = card.armed and "armed" or card.stats and "stat" or "instant", effects = at_level(card.stats, level),
                boost = card.target ~= "others" and at_level(card.boost, level) or nil,
                seconds = card.seconds and card.seconds[level], text = cards.describe(card, level),
            }
        end
        players[#players + 1] = {
            key = player.key, name = player.name, bot = player.bot, active = player.active, ended = player.ended,
            terminals = player.terminals, cards = held, history = player.history,
        }
    end
    return { schema = 1, match = match.id, map = match.map, terminals_unlocked = global, terminals_paid = match.paid, players = players }
end

return cards

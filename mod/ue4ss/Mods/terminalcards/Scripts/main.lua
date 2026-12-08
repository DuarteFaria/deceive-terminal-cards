-- Wildcards: each vault terminal a player completes deals them a card, a power-up for the rest
-- of the match. The rules are in cards.lua; DESIGN.md explains them.
--
-- Safety, learned on this server (DIScore, BriefcaseTactical):
-- - No hooks. A RegisterHook on HandleXPEvent or HandleVaultTerminalDeactivation crashed the server
--   the first time a terminal was hacked, so terminals are found by polling each player's XP events.
-- - All engine reads happen in one game-thread tick from LoopAsync, on objects found that tick; only
--   numbers and strings are kept between ticks.
-- - No FindFirstOf or FindAllOf per tick: each walks every object in the game, 15-40 ms of a 33 ms
--   server frame. The game state and its PlayerArray come through the game instance, like Hot Balance. A new game state address marks a map change
--   (RegisterLoadMapPreHook never fires on this server).
-- - This mod writes nothing in the game. Every card effect is a Hot Balance command, so the two mods
--   never fight over a property and Hot Balance composes cards with its own effects. The only game
--   calls besides getters are ClientMessage (each player's hand, for the HUD client mod) and the
--   opt-in xp_popup_event spike.
local root = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)[/\\][Ss]cripts[/\\]")
package.path = root .. "/Scripts/?.lua;" .. package.path
local json = require("json")
local cards = require("cards")

local function log(text) print("[TerminalCards] " .. text .. "\n") end

local function read(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return (text:gsub("^\239\187\191", ""))
end

local function write(path, text, mode)
    local file = assert(io.open(path, mode or "wb"))
    file:write(text)
    file:close()
end

local DATA = root .. "/Data/"
local MODS = root:match("^(.*)[/\\][^/\\]+$")
local HOT_BALANCE = MODS .. "/dihotbalance/Data/"
local COMMANDS, RESULTS = HOT_BALANCE .. "commands.jsonl", HOT_BALANCE .. "results.jsonl"
local STATE, EVENTS = DATA .. "cards.json", DATA .. "events.jsonl"
local RETRY_SECONDS, INSTANT_TRIES, REPLY_SECONDS = 3, 10, 30

if not ("\n" .. (read(MODS .. "/mods.txt") or "")):find("\n%s*dihotbalance%s*:%s*1") then
    log("Hot Balance (dihotbalance) is not enabled in mods.txt; Wildcards needs it and stays off")
    return
end

local config_text = read(DATA .. "config.json") or "{}"
local config = cards.configure(json.decode(config_text))
write(EVENTS, "")

-- Engine reads -----------------------------------------------------------------------------------

local enums = {}
local function enum(path)
    if not enums[path] then
        local values = {}
        StaticFindObject(path):ForEachName(function(name, value)
            values[name:ToString():match("([^:]+)$")] = value
        end)
        enums[path] = values
    end
    return enums[path]
end
local function xp_events() return enum("/Script/DeceiveInc.DIXPEvent") end
local function resource_types() return enum("/Script/DeceiveInc.EGameplayResourcesType") end

local function name_of(object) return object:GetFName():ToString() end

-- Must match Hot Balance's spies(): the agent and the end of the spy's object name.
local function spy_id(spy)
    return (name_of(spy:GetClass()):match("^BPSpy_([^_]+)") or "spy"):lower() .. "-" .. name_of(spy):match("(%d%d?%d?%d?%d?)$")
end

local function xp_count(state, event)
    local list, wanted = state.XpData.PlayerXpEventInfo, xp_events()[event]
    for index = 1, #list do
        local entry = list[index]
        if entry.EventType == wanted then return entry.TriggerAmount end
    end
    return 0
end

-- Bots have no Bandit id, and the player state lives the whole match, so it keys them.
local function key_of(state)
    if state.bIsABot then return string.format("s%x", state:GetAddress()) end
    return "p" .. state.BanditIDCRC
end

local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
local MATCH_STATE = StaticFindObject("/Script/DeceiveInc.DeceiveIncMatchGameState")
local game_instance -- lives as long as the process
local function game_state()
    if not (game_instance and game_instance:IsValid()) then game_instance = FindFirstOf("GameInstance") end
    return statics:GetGameState(game_instance)
end

local function snapshot(game)
    local players, states, list = {}, {}, game.PlayerArray
    local match_state = game:IsA(MATCH_STATE)
    local carrier = match_state and game.ObjectiveCarrier
    local carrier_state = carrier and carrier:IsValid() and carrier.PlayerState:IsValid() and carrier.PlayerState:GetAddress()
    for index = 1, list:GetArrayNum() do
        local state = list[index]
        -- The game may keep a state for a player who left, and a human's Bandit id arrives a moment
        -- after their state does.
        if state:IsValid() and state:GetOwner():IsValid() and (state.bIsABot or state.BanditIDCRC ~= 0) then
            local key, spy = key_of(state), state.OwnedSpy
            local health = spy:IsValid() and spy.HealthComponent
            -- A downed spy is no target: a payout would be lost if it respawns as a new spy.
            local alive = health and health:IsValid() and not health.bIsDead
            players[#players + 1] = {
                key = key, state = state:GetAddress(), name = state.PlayerNamePrivate:ToString(), bot = state.bIsABot,
                eliminated = state.bIsFactionEliminated, terminals = xp_count(state, "VaultComputer"), kills = xp_count(state, "Kill"),
                carrying = state:GetAddress() == carrier_state,
                spy = alive and spy_id(spy) or nil, health = alive and health.Health / health.MaxHealth or nil,
            }
            states[key] = state
        end
    end
    return { players = players, global = match_state and game:GetVaultTerminalUnlockedCount() or nil }, states
end

-- What a Master Key needs to know about the spy: their best keycard. nil when the read fails, so
-- that card waits a tick without holding up anyone else's.
local NOTHING_HELD = { keycard = 0 }
local function holding(spy)
    local ok, result = pcall(function()
        local result, resources, types = { keycard = 0 }, spy.GameplayResourcesComponent, resource_types()
        for tier, name in ipairs({ "Keycard_Green", "Keycard_Blue", "Keycard_Purple", "Keycard_Orange" }) do
            if resources:GetResourceAmount(types[name]) > 0 then result.keycard = tier end
        end
        return result
    end)
    return ok and result or nil
end

-- Hot Balance --------------------------------------------------------------------------------------

local session, next_rid = tostring(os.time()), 0
local match         -- the current match (cards.new_match), keyed to the game state address
local sent = {}     -- effect id -> { sig | clearing, rid, outcome, at }: card effects we asked Hot Balance for or to clear
local grants = {}   -- draws and armed fires not yet turned into commands: { key, card, level, fire?, partner? }
local actions = {}  -- their Hot Balance commands: { key, card, level, part, cmd, args, self, tries, rid, outcome, at }
local requests = {} -- rid -> the entry waiting for its reply

local function send(entry, cmd, args)
    next_rid = next_rid + 1
    local rid = "tc-" .. session .. "-" .. next_rid
    if entry.rid then requests[entry.rid] = nil end -- a late reply to the last try must not settle this one
    write(COMMANDS, json.encode({ rid = rid, cmd = cmd, args = args }) .. "\n", "ab")
    entry.rid, entry.outcome, entry.at = rid, nil, os.time()
    requests[rid] = entry
end

local function waited(entry) return os.time() - entry.at >= RETRY_SECONDS end

local function tailer(path)
    local file = io.open(path, "rb")
    local offset = file and file:seek("end") or 0
    if file then file:close() end
    return function()
        local lines = {}
        file = io.open(path, "rb")
        if not file then return lines end
        local size = file:seek("end")
        if size < offset then offset = 0 end -- Hot Balance empties its files when it starts
        if size > offset then
            file:seek("set", offset)
            local complete = file:read(size - offset):match("^.*\n")
            if complete then
                offset = offset + #complete
                for line in complete:gmatch("[^\r\n]+") do
                    local ok, decoded = pcall(json.decode, line)
                    if ok and type(decoded) == "table" then lines[#lines + 1] = decoded end
                end
            end
        end
        file:close()
        return lines
    end
end
local new_commands, new_results = tailer(COMMANDS), tailer(RESULTS)

-- "refused" only when Hot Balance provably changed nothing: the spy was gone, nobody was reached,
-- or a player was turned down before any change (a heal on a downed spy). Any other error may come
-- after the change (`give` reads the inventory back), so it is "unknown".
local function outcome(reply)
    if not reply.ok then
        local error = tostring(reply.error)
        if error:match("^no effect") then return "applied" end -- a clear of an effect already gone
        return (error:match("^no player named") or error:match("^no living player named")) and "refused" or "unknown"
    end
    local players = type(reply.result) == "table" and reply.result.players
    if not players then return "applied" end
    for _, player in ipairs(players) do
        if player.result == false then return "refused" end
    end
    return #players > 0 and "applied" or "refused"
end

local function read_replies()
    -- Someone else's clear (the panel's End now, `clear all=true`) also ends card effects; they're
    -- sent again below, since cards last the match.
    for _, request in ipairs(new_commands()) do
        if request.cmd == "clear" and not tostring(request.rid):match("^tc%-") then
            local args = request.args
            if type(request.args_text) == "string" then args = select(2, pcall(json.decode, request.args_text)) end
            if type(args) == "table" then
                if args.all == true then sent = {} elseif args.id then sent[tostring(args.id)] = nil end
            end
        end
    end
    for _, reply in ipairs(new_results()) do
        local entry = requests[reply.rid]
        if entry then
            requests[reply.rid] = nil
            entry.outcome = outcome(reply)
            if entry.outcome ~= "applied" then log("Hot Balance " .. entry.outcome .. " " .. reply.rid .. ": " .. tostring(reply.error or "no player took it")) end
        end
    end
end

-- Bring Hot Balance's card effects to what the cards want: new, upgraded, moved to a respawned spy,
-- cleared by someone else, or ended. Effects and clears are idempotent, so one without a reply is
-- sent again until Hot Balance confirms it.
local function sync_effects(wanted)
    for id, args in pairs(wanted) do
        local sig = tostring(args.player) .. "|" .. args.stat .. "|" .. args.multiply
        local entry = sent[id]
        if not entry or entry.sig ~= sig then
            entry = { sig = sig }
            sent[id] = entry
        end
        if args.player and (entry.rid == nil or (entry.outcome ~= "applied" and waited(entry))) then
            send(entry, "effect", args)
        end
    end
    for id, entry in pairs(sent) do
        if not wanted[id] then
            if not entry.clearing then
                entry = { clearing = true }
                sent[id] = entry
            end
            if entry.outcome == "applied" then
                sent[id] = nil
            elseif entry.rid == nil or waited(entry) then
                send(entry, "clear", { id = id })
            end
        end
    end
end

local function note(lines, fields)
    match.events = match.events + 1
    fields.match, fields.seq, fields.at, fields.map = match.id, match.events, os.time(), match.map
    lines[#lines + 1] = json.encode(fields) .. "\n"
end

-- Pay draws and armed fires. A command for the holder goes to their current spy, and is sent again
-- only after a refusal: a lost or unclear reply could mean it was paid, and paying twice is worse
-- than once. A command for other spies, or everyone, is a moment and goes once. Each command's
-- outcome goes to events.jsonl.
local function pay(states, now)
    -- One keycard payout per player at a time, so the next is built on what the first paid.
    local busy, lines = {}, {}
    for _, entry in ipairs(actions) do
        if entry.part == "keycard" then busy[entry.key] = true end
    end
    local function others(key)
        local list = {}
        for _, other in ipairs(now.players) do
            if other.key ~= key and other.spy then list[#list + 1] = other.spy end
        end
        return list
    end
    for _, grant in ipairs(grants) do
        local player, needs = match.players[grant.key], cards.needs_holding(config, grant.card)
        if not player.active then
            grant.done = true
        elseif player.spy and not (needs and busy[grant.key]) then
            local held = NOTHING_HELD
            if needs then held, busy[grant.key] = holding(states[grant.key].OwnedSpy), true end
            if held then
                grant.done = true
                for _, action in ipairs(cards.payout(config, grant, held, others(grant.key))) do
                    actions[#actions + 1] = { key = grant.key, card = grant.card, level = grant.level, part = action.part,
                                              cmd = action.cmd, args = action.args, self = action.self, tries = 0 }
                end
            end
        end
    end
    local waiting = {}
    for _, grant in ipairs(grants) do
        if not grant.done then waiting[#waiting + 1] = grant end
    end
    grants = waiting
    local function finish(entry, result)
        local player = match.players[entry.key]
        if result ~= "applied" then log("gave up on " .. entry.part .. " from " .. player.name .. "'s " .. entry.card .. " (" .. result .. ")") end
        note(lines, { kind = "payout", player = entry.key, name = player.name, card = entry.card, level = entry.level, cmd = entry.cmd,
                      target = not entry.self and (entry.args.player or "all") or nil,
                      resource = entry.args.resource or entry.part, amount = entry.args.amount, outcome = result })
        return true
    end
    -- In draw order: two levels of a boost share an effect id, so the later level must be sent last.
    local open = {}
    for _, entry in ipairs(actions) do
        local player, done = match.players[entry.key], false
        local refused = entry.outcome == "refused" and waited(entry)
        if entry.rid and not entry.outcome and os.time() - entry.at >= REPLY_SECONDS then entry.outcome = "unknown" end
        if entry.outcome == "applied" or entry.outcome == "unknown" or (entry.outcome and not entry.self)
            or (refused and entry.tries == INSTANT_TRIES) then
            done = finish(entry, entry.outcome)
        elseif entry.rid and not entry.outcome then -- waiting for Hot Balance
        elseif not player.active then
            done = finish(entry, "ended")
        elseif not entry.self then
            entry.tries = 1
            send(entry, entry.cmd, entry.args)
        elseif player.spy and (entry.rid == nil or refused) then
            -- What a keycard pays depends on what the spy holds, and a refusal can mean a new spy, so
            -- it is rebuilt. held is nil when the read failed: try again next tick.
            local held = true
            if refused and entry.part == "keycard" then
                held = holding(states[entry.key].OwnedSpy)
                for _, action in ipairs(held and cards.payout(config, entry, held, {}) or {}) do
                    if action.part == "keycard" then entry.args = action.args end
                end
            end
            if held then
                entry.tries, entry.args.player = entry.tries + 1, player.spy
                send(entry, entry.cmd, entry.args)
            end
        end
        if not done then open[#open + 1] = entry end
    end
    actions = open
    if #lines > 0 then write(EVENTS, table.concat(lines), "ab") end
end

-- Tick ---------------------------------------------------------------------------------------------

local published, matches = nil, 0

-- config.json is read again at each map change, when nobody holds a card; a bad one keeps the last good one.
local function reload_config()
    local text = read(DATA .. "config.json") or "{}"
    if text == config_text then return end
    config_text = text
    local ok, result = pcall(function() return cards.configure(json.decode(text)) end)
    if ok then
        config = result
        log("config.json reloaded; " .. #config.order .. " cards in the pool")
    else
        log("config.json not loaded, keeping the last good one: " .. tostring(result))
    end
end

-- Replace cards.json whole, so a reader never sees half a file; a failed replace is tried again.
local function publish(state)
    local text = json.encode(state)
    if text == published then return end
    write(STATE .. ".tmp", text)
    os.remove(STATE)
    published = os.rename(STATE .. ".tmp", STATE) and text or nil
end

local function popup(state, level)
    local event = xp_events()[config.xp_popup_event]
    if event then state:Client_ReceivedXPEvent(event, level) else log("xp_popup_event: no DIXPEvent " .. config.xp_popup_event) end
end

-- Each human's hand, for the Wildcards HUD client mod: sent when it changes, on a new player
-- state or controller, and with every card they draw. ClientMessage is a stock client RPC that a stock client only
-- prints to its hidden console, so players without the mod see nothing.
local told = {} -- player key -> player state and controller addresses and hand last sent
local function tell(states, current, events)
    local drawn = {}
    for _, event in ipairs(events) do
        if event.kind == "grant" then
            local list = drawn[event.player.key] or {}
            list[#list + 1] = { id = event.card, source = event.source, terminal = event.terminal }
            drawn[event.player.key] = list
        end
    end
    for _, player in ipairs(current.players) do
        local state = states[player.key]
        local sent = state and not player.bot and state:GetAddress() .. state:GetOwner():GetAddress() .. json.encode(player.cards)
        if sent and (sent ~= told[player.key] or drawn[player.key]) then
            state:GetOwner():ClientMessage("TC1 " .. json.encode({ cards = player.cards, drawn = drawn[player.key] }), FName("TC1"), 0)
            told[player.key] = sent
        end
    end
end

local function tick()
    read_replies()
    local game = game_state()
    if not game:IsValid() then
        -- Hot Balance takes a missing game state for a map change too, and drops its effects.
        publish({ schema = 1, players = {} })
        match = nil
        return
    end
    local map = name_of(game:GetOuter():GetOuter())
    if not match or match.game ~= game:GetAddress() or match.map ~= map then
        -- Hot Balance drops every effect on a map change, so nothing is cleared or sent again.
        reload_config()
        matches = matches + 1
        match = cards.new_match(session .. "-" .. matches, game:GetAddress(), map)
        sent, grants, actions, requests = {}, {}, {}, {}
        log("new map " .. map)
    end
    local now, states = snapshot(game)
    local events = cards.step(config, match, now, math.random)
    -- Queued before any file write or further engine call, so a failure can delay a card but not lose it.
    local lines = {}
    for _, event in ipairs(events) do
        local player = event.player
        if event.kind == "grant" or event.kind == "fire" then
            grants[#grants + 1] = { key = player.key, card = event.card, level = event.level, fire = event.kind == "fire", partner = event.partner }
        end
        if event.source == "package" then
            log(player.name .. " picked up the package; " .. event.card .. " armed")
        elseif event.source == "bounty" then
            log(string.format("%s drew %s %d as the bounty on %s", player.name, event.card, event.level, event.victim.name))
        elseif event.kind == "grant" then
            log(string.format("%s drew %s %d on terminal %d", player.name, event.card, event.level, event.terminal))
        elseif event.kind == "unclaimed" then
            log(player.name .. " went down carrying the package; no bounty (" .. event.reason .. ")")
        elseif event.kind == "fire" then
            log(string.format("%s's %s fired%s; %d charge%s left", player.name, event.card,
                event.partner and " (swap with " .. event.partner .. ")" or "", event.level, event.level == 1 and "" or "s"))
        elseif event.kind == "end" then
            log(player.name .. "'s cards ended: " .. event.reason)
        else
            log(string.format("%s's terminal %d XP wasn't followed by a rise of the match count within %d s", player.name, event.terminal, cards.PATIENCE))
        end
        note(lines, { kind = event.kind, player = player.key, name = player.name, card = event.card, level = event.level,
                      terminal = event.terminal, reason = event.reason, partner = event.partner, source = event.source,
                      victim = event.victim and event.victim.key })
    end
    if #lines > 0 then write(EVENTS, table.concat(lines), "ab") end
    local current = cards.state(config, match, now.global)
    publish(current)
    sync_effects(cards.effects(config, match))
    if config.xp_popup_event ~= "" then
        for _, event in ipairs(events) do
            local state = states[event.player.key]
            if event.kind == "grant" and state and not event.player.bot then popup(state, event.level) end
        end
    end
    pay(states, now)
    tell(states, current, events)
end

math.randomseed(os.time())
local last_error, turn
LoopAsync(1000, function()
    -- One tick at a time: ExecuteInGameThread changes this mod's Lua state from this thread, and in UE4SS 3.0.1
    -- that corrupts it while a tick still runs on the game thread (DIRadar's crashes, 2026-12-07/08). A tick
    -- that never ran is replaced after 10 s; if it runs after all, it leaves the newer tick's turn alone.
    if turn and os.time() - turn.at < 10 then return false end
    local mine = { at = os.time() }
    turn = mine
    -- UE4SS's ExecuteInGameThread itself sometimes throws ("lua state has no instance"); uncaught,
    -- that ends this loop for good, as it did Hot Balance's tick on 2026-12-08.
    local queued, err = pcall(ExecuteInGameThread, function()
        local ok, err = pcall(tick)
        if not ok and err ~= last_error then log("tick failed: " .. tostring(err)) end
        last_error = not ok and err or nil
        if turn == mine then turn = nil end
    end)
    if not queued then
        turn = nil
        log("queueing the tick failed: " .. tostring(err))
    end
    return false
end)

log("ready; " .. #config.order .. " cards in the pool")

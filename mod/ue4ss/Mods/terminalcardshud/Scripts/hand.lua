-- Terminal Cards HUD: what to show, free of game objects so it can be tested. main.lua draws it.
--
-- The server sends "TC1 " .. JSON { cards = the player's hand (cards.lua's cards.state entries),
-- drawn = { { id, source, terminal } } for the cards just dealt } whenever the hand changes.
local hand = {}

hand.PREFIX = "TC1 "
hand.TIERS = { "civilian", "staff", "guard", "elite", "vip" } -- common to ultra rare
hand.ENTER, hand.HOLD, hand.LEAVE = 0.35, 3.2, 0.45 -- seconds of a reveal: fly in, show, tuck away
hand.OPEN = 10 -- seconds the full hand stays open

local RANK = {}
for rank, tier in ipairs(hand.TIERS) do RANK[tier] = rank end
local ROMAN = { "I", "II", "III" }

function hand.new() return { cards = {}, reveals = {}, ends = {} } end

-- Takes a ClientMessage text; returns whether it was a Terminal Cards message.
function hand.receive(view, text, now, decode)
    if text:sub(1, #hand.PREFIX) ~= hand.PREFIX then return false end
    local message = decode(text:sub(#hand.PREFIX + 1))
    assert(type(message.cards) == "table", "no cards")
    view.cards = message.cards
    for _, drawn in ipairs(message.drawn or {}) do
        for _, card in ipairs(message.cards) do
            if card.id == drawn.id then
                view.reveals[#view.reveals + 1] = { card = card, source = drawn.source, terminal = drawn.terminal }
                if card.seconds then view.ends[card.id] = now + card.seconds end
            end
        end
    end
    return true
end

-- What the server's card effects multiply this player's magazine by: stat cards, and boosts with time left.
function hand.magazine(view, now)
    local multiply = 1
    for _, card in ipairs(view.cards) do
        multiply = multiply * ((card.effects or {}).magazine or 1)
        if (view.ends[card.id] or 0) > now then multiply = multiply * ((card.boost or {}).magazine or 1) end
    end
    return multiply
end

function hand.toggle(view, now) view.open_until = not view.open_until and now + hand.OPEN or nil end

local function ease(p) return 1 - (1 - p) ^ 3 end

-- Working cards before spent ones, then rarest first.
local function rarest_first(a, b)
    if a.spent ~= b.spent then return b.spent end
    if RANK[a.card.tier] ~= RANK[b.card.tier] then return RANK[a.card.tier] > RANK[b.card.tier] end
    return a.card.name < b.card.name
end

-- What to draw at `now` (seconds):
--   reveal: the card being dealt, with opacity, angle (degrees) and slide (px to the right), or nil
--   strip:  the cards still working (stat and armed cards, boosts with time left), rarest first
--   all:    every card this match, the spent one-shot cards last
--   open:   whether the full hand is shown
--   shape:  a string that changes when strip or all need drawing again (not when only a timer ticks)
-- Each entry is { card, left = whole seconds of boost left or nil, spent }.
function hand.frame(view, now)
    local reveal = view.reveals[1]
    while reveal do
        reveal.at = reveal.at or now
        local t = now - reveal.at
        if t < hand.ENTER + hand.HOLD + hand.LEAVE then
            local p, q = ease(math.min(t / hand.ENTER, 1)), math.max(0, t - hand.ENTER - hand.HOLD) / hand.LEAVE
            reveal.opacity, reveal.angle, reveal.slide = p * (1 - q), -14 + 11 * p + 3 * q, 90 * (1 - p) + 60 * q
            break
        end
        table.remove(view.reveals, 1)
        reveal = view.reveals[1]
    end
    local strip, all, shape = {}, {}, {}
    for _, card in ipairs(view.cards) do
        local left = view.ends[card.id] and math.ceil(view.ends[card.id] - now)
        if left and left <= 0 then left = nil end
        local entry = { card = card, left = left, spent = card.kind == "instant" and not left }
        all[#all + 1] = entry
        if not entry.spent then strip[#strip + 1] = entry end
        shape[#shape + 1] = card.id .. card.level .. (entry.spent and "-" or "+")
    end
    table.sort(strip, rarest_first)
    table.sort(all, rarest_first)
    table.sort(shape)
    if view.open_until and now >= view.open_until then view.open_until = nil end
    return { reveal = reveal, strip = strip, all = all, open = view.open_until ~= nil, shape = table.concat(shape, " ") }
end

-- "LEVEL II", "2 CHARGES", or "" for a card that has one level.
function hand.level(card)
    if card.kind == "armed" then return card.level .. (card.level == 1 and " CHARGE" or " CHARGES") end
    return card.max_level > 1 and "LEVEL " .. ROMAN[card.level] or ""
end

function hand.source(reveal)
    return reveal.source == "terminal" and "TERMINAL " .. reveal.terminal or reveal.source:upper()
end

function hand.clock(left) return string.format("%d:%02d", left // 60, left % 60) end

return hand

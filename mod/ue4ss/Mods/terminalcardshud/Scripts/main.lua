-- Wildcards HUD (client): deals the card a Wildcards server gives you onto your screen like a
-- calling card, keeps your working cards in a strip at the right edge, and shows every card on a key
-- (H). Built at runtime from stock UMG classes, the game's own textures and its Otterco font.
-- hand.lua decides what to show; this file draws it. Without a Wildcards server it does nothing.
-- Its one write to the game: the player's own magazine size, which a card changes on the server only.
--
-- Learned on this client by Briefcase Tactical's HUD:
-- - Styles (colours, fonts, brushes, layout) only reach Slate when written before AddToViewport, and
--   struct parameters built from Lua tables don't marshal. So a widget is built whole and rebuilt when
--   what it shows changes; after AddToViewport only SetText, SetVisibility and the render opacity and
--   angle are set.
-- - Game objects are kept with their full name and checked before use, never looked up by path: UE4SS's
--   StaticFindObject(path) answers from a cache that keeps freed objects, and with a class it scans every
--   object (2026-12-08: crashes, a card drawn with a character skin, then a frozen game).
-- - Nothing touches the game during a map load: every travel signal starts a quiet period.
local root = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)[/\\][Ss]cripts[/\\]")
package.path = root .. "/Scripts/?.lua;" .. package.path
local json = require("json")
local hand = require("hand")

local function log(text) print("[TerminalCardsHUD] " .. text .. "\n") end

local function read(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text
end

local config = json.decode(read(root .. "/Data/config.json") or "{}")
local KEY = config.key or "H"
if not Key[KEY] then
    log("config.json: no key named " .. tostring(KEY) .. "; using H")
    KEY = "H"
end

-- Look --------------------------------------------------------------------------------------------

local TEXTURES = "/Game/Textures/UI/"
local function texture(path) return TEXTURES .. path .. "." .. path:match("([^/]+)$") end
local ART = {
    body = texture("MENUs/T_UI_SquareButton_RoundedCorner"),
    frame = texture("MENUs/T_UI_SquareButton_RoundedCorner_Border"),
    font = "/Game/Fonts/Otterco.Otterco",
}
-- Colours are the game's power-up tier tints.
local TIER = { -- wash: pattern strength, lower for bright colours
    civilian = { label = "CIVILIAN", color = "E9DEC0", pattern = "Dots", tile = { 32, 32 }, wash = 0.05 },
    staff = { label = "STAFF", color = "5AD345", pattern = "DiagonalRibbon", tile = { 64, 64 }, wash = 0.14 },
    guard = { label = "GUARD", color = "3D81C7", pattern = "Diamonds", tile = { 128, 93 }, wash = 0.14 },
    elite = { label = "ELITE", color = "E554F8", pattern = "Tortoise", tile = { 150, 255 }, wash = 0.14 },
    vip = { label = "VIP", color = "FFB400", pattern = "DIMonogram", tile = { 128, 128 }, wash = 0.08 },
}
for _, tier in pairs(TIER) do
    tier.pattern = texture("T_UI_Pattern_" .. tier.pattern)
end
local INK, CREAM, MUTED = "1E1C18", "F4F0D8", "B9B29C"

-- Layout in Slate units: the strip at the right edge, the dealt card left of it, the hand centred.
local EDGE, GAP = 28, 8
local STRIP_BOTTOM = -10 -- px from the screen's middle: the strip grows up from above the game's target timer
local CHIP_W, CHIP_H = 230, 50
local CARD_W, CARD_H = 240, 336
local HAND_SCALE, HAND_COLUMNS = 0.85, 5
local REVEAL_Y = 0.42 -- of the screen height

local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE = 0, 1, 3
local BOX, TILED = 1, 3 -- ESlateBrushDrawType::Box, ESlateBrushTileType::Both

-- sRGB hex to UMG's linear colour.
local function rgb(hex, alpha)
    local function channel(i)
        local c = tonumber(hex:sub(i, i + 1), 16) / 255
        return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
    end
    return { channel(1), channel(3), channel(5), alpha or 1 }
end

-- Game objects ------------------------------------------------------------------------------------

local function valid(object)
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end

local function ref(object) return { object = object, name = object:GetFullName() } end

-- The object while it's alive and still the same one: a freed object's memory can hold another by now.
local function find(entry)
    if entry and valid(entry.object) and entry.object:GetFullName() == entry.name then return entry.object end
end

-- LoadAsset asks the engine, which loads the asset or returns the one it holds. Kept for the current map.
local loaded, missing = {}, {}
local function asset(path)
    local object = find(loaded[path])
    if object then return object end
    local ok, found = pcall(LoadAsset, path)
    if ok and valid(found) then
        loaded[path] = ref(found)
        return found
    end
    if not missing[path] then
        missing[path] = true
        log("missing game asset " .. path .. "; drawing without it")
    end
end

-- A style step that fails is logged once per kind and skipped, so a card still shows.
local failed = {}
local function step(kind, fn)
    local ok, err = pcall(fn)
    if not ok and not failed[kind] then
        failed[kind] = true
        log("style step '" .. kind .. "' failed: " .. tostring(err))
    end
end

-- FText(string) exists in newer UE4SS builds; the Kismet text library works in all of them.
local texts = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
local function to_text(value)
    local ok, text = pcall(FText, value)
    return ok and text or texts:Conv_StringToText(value)
end

local function tint(target, color)
    target.R, target.G, target.B, target.A = color[1], color[2], color[3], color[4]
end

-- Widgets -----------------------------------------------------------------------------------------

-- A pen draws into one new UserWidget, at scale s. Every style is written before show().
local function pen(pc, s)
    local classes = {}
    for _, name in ipairs({ "UserWidget", "CanvasPanel", "TextBlock", "Image" }) do classes[name] = StaticFindObject("/Script/UMG." .. name) end
    local widget = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc, classes.UserWidget, pc)
    local tree, count = widget.WidgetTree, 0
    local font = asset(ART.font)
    local p = { s = s or 1 }

    local function make(class)
        count = count + 1
        return StaticConstructObject(classes[class], tree, FName("TerminalCards" .. class .. count))
    end

    -- Put a widget on a canvas at (x, y) of size (w, h), in unscaled units. anchor = { x, y } is both
    -- the screen point it hangs from and the point of the widget that sits there (default top left).
    local function place(canvas, child, x, y, w, h, anchor)
        local slot = canvas:AddChildToCanvas(child)
        local ax, ay = anchor and anchor[1] or 0, anchor and anchor[2] or 0
        step("layout", function()
            local layout = slot.LayoutData
            layout.Anchors.Minimum.X, layout.Anchors.Minimum.Y = ax, ay
            layout.Anchors.Maximum.X, layout.Anchors.Maximum.Y = ax, ay
            layout.Alignment.X, layout.Alignment.Y = ax, ay
            layout.Offsets.Left, layout.Offsets.Top = x * p.s, y * p.s
            layout.Offsets.Right, layout.Offsets.Bottom = w * p.s, h * p.s
        end)
        child:SetVisibility(HIT_TEST_INVISIBLE)
        return child
    end

    p.root = make("CanvasPanel")
    tree.RootWidget = p.root

    function p.canvas(parent, x, y, w, h, anchor) return place(parent, make("CanvasPanel"), x, y, w, h, anchor) end

    -- An image: a flat tint without a texture; with one, drawn as a 9-slice box or tiled.
    function p.image(parent, x, y, w, h, color, path, mode)
        local image = make("Image")
        local resource = path and asset(path)
        if resource then
            step("brush", function()
                image:SetBrushFromTexture(resource, false)
                if mode == BOX then
                    image.Brush.DrawAs = BOX
                    image.Brush.Margin.Left, image.Brush.Margin.Top, image.Brush.Margin.Right, image.Brush.Margin.Bottom = 0.25, 0.25, 0.25, 0.25
                elseif mode then
                    image.Brush.Tiling = TILED
                    image.Brush.ImageSize.X, image.Brush.ImageSize.Y = mode[1] * p.s, mode[2] * p.s
                end
            end)
        end
        step("image colour", function() tint(image.ColorAndOpacity, color) end)
        return place(parent, image, x, y, w, h)
    end

    -- opts: size, color, face (Otterco typeface), right (justify), wrap (width)
    function p.text(parent, x, y, w, h, value, opts)
        local text = make("TextBlock")
        step("font", function()
            if font then
                text.Font.FontObject = font
                text.Font.TypefaceFontName = FName(opts.face or "Otterco Display Bold")
            end
            text.Font.Size = math.floor(opts.size * p.s + 0.5)
        end)
        step("text colour", function()
            tint(text.ColorAndOpacity.SpecifiedColor, opts.color)
            text.ColorAndOpacity.ColorUseRule = 0
            text.ShadowOffset.X, text.ShadowOffset.Y = 1, 1
            tint(text.ShadowColorAndOpacity, { 0, 0, 0, 0.55 })
        end)
        if opts.right then step("justify", function() text.Justification = 2 end) end
        if opts.wrap then step("wrap", function() text.WrapTextAt = opts.wrap * p.s end) end
        text:SetText(to_text(value))
        place(parent, text, x, y, w, h)
        return { ref = ref(text), value = value }
    end

    function p.show(z)
        widget:SetVisibility(HIT_TEST_INVISIBLE)
        widget:AddToViewport(z)
        return ref(widget)
    end
    return p
end

local function set_text(record, value)
    if record.value == value then return end
    local text = find(record.ref)
    if text then
        text:SetText(to_text(value))
        record.value = value
    end
end

local function remove(entry)
    local widget = find(entry)
    if widget then widget:RemoveFromParent() end
end

-- A full card, top left at (x, y) on parent. foot is the right-hand footer text.
local function card(p, parent, x, y, entry, foot)
    local c, tier = entry.card, TIER[entry.card.tier]
    local color = rgb(tier.color)
    local W, H = CARD_W, CARD_H
    local holder = p.canvas(parent, x, y, W, H)
    if entry.spent then step("opacity", function() holder.RenderOpacity = 0.45 end) end
    p.image(holder, 6, 9, W, H, { 0, 0, 0, 0.5 }, ART.body, BOX)
    p.image(holder, 0, 0, W, H, rgb(INK, 0.97), ART.body, BOX)
    p.image(holder, 8, 8, W - 16, H - 16, rgb(tier.color, tier.wash), tier.pattern, tier.tile)
    p.image(holder, 10, 10, W - 20, 40, color, ART.body, BOX)
    p.text(holder, 22, 19, W - 44, 24, tier.label, { size = 15, color = rgb(INK) })
    p.text(holder, 18, 62, W - 36, 86, c.name:upper(), { size = 27, color = rgb(CREAM), face = "Otterco Display ExtraBold", wrap = W - 36 })
    p.image(holder, 18, 152, W - 36, 2, rgb(tier.color, 0.8)) -- below a name on two lines
    p.text(holder, 18, 162, W - 36, 124, c.text, { size = 15, color = rgb("D9D2BA"), face = "Otterco Display", wrap = W - 36 })
    p.text(holder, 18, H - 40, W / 2, 24, hand.level(c), { size = 17, color = color })
    local footer = p.text(holder, W / 2, H - 38, W / 2 - 18, 24, foot or "", { size = 13, color = rgb(MUTED), right = true })
    p.image(holder, 0, 0, W, H, color, ART.frame, BOX)
    return holder, footer
end

-- A strip chip, top left at (x, y).
local function chip(p, parent, x, y, entry)
    local tier = TIER[entry.card.tier]
    local color = rgb(tier.color)
    local holder = p.canvas(parent, x, y, CHIP_W, CHIP_H)
    p.image(holder, 0, 0, CHIP_W, CHIP_H, rgb(INK, 0.92), ART.body, BOX)
    p.image(holder, 4, 4, CHIP_W - 8, CHIP_H - 8, rgb(tier.color, tier.wash), tier.pattern, tier.tile)
    p.text(holder, 18, 6, CHIP_W - 30, 24, entry.card.name:upper(), { size = 17, color = rgb(CREAM), face = "Otterco Display ExtraBold" })
    local sub = p.text(holder, 18, 27, CHIP_W - 30, 20, entry.left and hand.clock(entry.left) or hand.level(entry.card), { size = 13, color = color })
    p.image(holder, 0, 0, CHIP_W, CHIP_H, rgb(tier.color, 0.85), ART.frame, BOX)
    return sub
end

-- State -------------------------------------------------------------------------------------------

local SETTLE = 3      -- seconds a new controller is watched before anything is drawn
local QUIET = 20      -- seconds after a travel signal that nothing touches the game (BriefcaseTactical's tested value)
local SEARCH = 2      -- seconds between controller searches

local view = hand.new()
local inbox, keys = {}, {}
local ui = {}         -- owner, since, reveal = { widget, card, of }, hand = { widget, shape, panel, timers }
local quiet_until, searched_at, translation = os.time() + 45, -100, true -- the boot screen loads a map unannounced

local controller_ref
local magazines, magazines_at = {}, 0 -- weapon address -> { own = the game's magazine size, set = the size we wrote }
-- Forgets every object of the old world: touching one while it is unloaded, even to check it, crashes the game.
local function drop(reason)
    view, inbox, keys, ui, controller_ref, magazines, magazines_at, loaded = hand.new(), {}, {}, {}, nil, {}, 0, {}
    quiet_until = os.time() + QUIET
    log("dropped the HUD: " .. reason)
end

local function controller()
    local pc = find(controller_ref)
    if pc or os.time() - searched_at < SEARCH then return pc end
    searched_at = os.time()
    for _, candidate in ipairs(FindAllOf("DeceiveIncPlayerController") or {}) do
        local ok, mine = pcall(function() return candidate:IsLocalController() end)
        if ok and mine and not candidate:GetFullName():find("Default__", 1, true) then
            controller_ref = ref(candidate)
            return candidate
        end
    end
end

local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")

-- Drawing -----------------------------------------------------------------------------------------

local function draw_reveal(pc, reveal)
    local shown = ui.reveal
    if shown and shown.of ~= reveal then
        remove(shown.widget)
        ui.reveal, shown = nil, nil
    end
    if not reveal then return end
    if not shown then
        shown = { of = reveal }
        ui.reveal = shown -- before building, so a build that fails isn't tried again every frame
        local p = pen(pc)
        local stage = p.canvas(p.root, -(EDGE + CHIP_W + 40), 0, CARD_W, CARD_H, { 1, REVEAL_Y })
        local holder = card(p, stage, 0, 0, { card = reveal.card }, hand.source(reveal))
        shown.card, shown.widget = ref(holder), p.show(1001)
    end
    local holder = find(shown.card)
    if not holder then return end
    holder:SetRenderOpacity(reveal.opacity)
    holder:SetRenderTransformAngle(reveal.angle)
    if translation then
        translation = pcall(function() holder:SetRenderTranslation({ X = reveal.slide, Y = 0 }) end)
        if not translation then log("SetRenderTranslation failed; the dealt card fades without sliding") end
    end
end

local function draw_hand(pc, frame)
    local drawn = ui.hand
    -- Building is a heavy frame, so a new hand waits until the dealt card has tucked away.
    if drawn and drawn.shape ~= frame.shape and not frame.reveal then
        remove(drawn.widget)
        ui.hand, drawn = nil, nil
    end
    if not drawn and #frame.all > 0 and not frame.reveal then
        drawn = { shape = frame.shape, timers = {} }
        ui.hand = drawn -- before building, like the reveal
        local p = pen(pc)
        if #frame.strip > 0 then
            local height = #frame.strip * (CHIP_H + GAP) + 26
            local strip = p.canvas(p.root, -EDGE, STRIP_BOTTOM - height / 2, CHIP_W, height, { 1, 0.5 })
            p.text(strip, 0, 0, CHIP_W, 20, "CARDS   [" .. KEY .. "]", { size = 13, color = rgb(MUTED), right = true })
            for index, entry in ipairs(frame.strip) do
                local sub = chip(p, strip, 0, 26 + (index - 1) * (CHIP_H + GAP), entry)
                if entry.left then drawn.timers[entry.card.id] = sub end
            end
        end
        local columns, rows = math.min(#frame.all, HAND_COLUMNS), math.ceil(#frame.all / HAND_COLUMNS)
        local width, height = columns * (CARD_W + 24) - 24, rows * (CARD_H + 24) - 24 + 80
        local panel = p.canvas(p.root, 0, 0, 4000, 3000, { 0.5, 0.5 })
        p.image(panel, 0, 0, 4000, 3000, { 0, 0, 0, 0.55 })
        p.s = HAND_SCALE
        local board = p.canvas(panel, 0, 0, width, height, { 0.5, 0.5 })
        p.text(board, 0, 0, width, 50, "YOUR HAND", { size = 34, color = rgb(TIER.vip.color), face = "Otterco Display ExtraBold" })
        p.text(board, 0, 46, width, 24, #frame.strip .. " WORKING  |  " .. #frame.all .. " THIS MATCH", { size = 15, color = rgb(MUTED) })
        for index, entry in ipairs(frame.all) do
            local column, row = (index - 1) % HAND_COLUMNS, (index - 1) // HAND_COLUMNS
            local _, footer = card(p, board, column * (CARD_W + 24), 80 + row * (CARD_H + 24), entry, entry.spent and "USED" or nil)
            if entry.left then drawn.timers[entry.card.id .. "+"] = footer end
        end
        pcall(function() panel:SetVisibility(COLLAPSED) end)
        drawn.panel, drawn.open = ref(panel), false
        drawn.widget = p.show(1000)
    end
    if not drawn then return end
    for _, entry in ipairs(frame.all) do
        if entry.left then
            local clock = hand.clock(entry.left)
            if drawn.timers[entry.card.id] then set_text(drawn.timers[entry.card.id], clock) end
            if drawn.timers[entry.card.id .. "+"] then set_text(drawn.timers[entry.card.id .. "+"], clock .. " LEFT") end
        end
    end
    if drawn.open ~= frame.open then
        local panel = find(drawn.panel)
        if panel then
            panel:SetVisibility(frame.open and HIT_TEST_INVISIBLE or COLLAPSED)
            drawn.open = frame.open
        end
    end
end

-- Hot Balance sets a card's magazine size on the server's weapon only, and this game reloads to its own size,
-- so the player's weapons get the same size here. A size we didn't write means the game set its own again.
local function mirror_magazine(pc, multiply)
    if multiply == 1 and next(magazines) == nil then return end
    local mine, kept = { [pc:GetAddress()] = true }, {}
    if pc.Pawn:IsValid() then mine[pc.Pawn:GetAddress()] = true end
    for _, weapon in ipairs(FindAllOf("ProjectileWeapon") or {}) do
        local owner = weapon:GetOwner()
        if owner:IsValid() and mine[owner:GetAddress()] then
            local key, size = weapon:GetAddress(), weapon.MagazineSize
            local record = magazines[key]
            if not record or size ~= record.set then record = { own = size } end
            record.set = math.floor(record.own * multiply + 0.5) -- rounded like Hot Balance
            if record.set ~= size then weapon.MagazineSize = record.set end
            if multiply ~= 1 then kept[key] = record end
        end
    end
    magazines = kept
end

local function update()
    local pc = controller()
    if not pc then return end
    local owner = pc:GetFullName()
    local now = statics:GetRealTimeSeconds(pc)
    if owner ~= ui.owner then
        if ui.owner then -- same world, so its widgets are still ours to remove and queued messages are for this player
            remove(ui.reveal and ui.reveal.widget)
            remove(ui.hand and ui.hand.widget)
            local pending = inbox
            drop("new player controller")
            inbox = pending
        end
        ui.owner, ui.since = owner, now
    end
    if now - ui.since < SETTLE then return end
    for _, text in ipairs(inbox) do
        local ok, err = pcall(hand.receive, view, text, now, json.decode)
        if not ok then log("unreadable message from the server: " .. tostring(err)) end
    end
    inbox = {}
    for _ = 1, #keys do hand.toggle(view, now) end
    keys = {}
    local frame = hand.frame(view, now)
    draw_reveal(pc, frame.reveal)
    draw_hand(pc, frame)
    if now >= magazines_at then -- every 250 ms: scanning the weapons every frame would stutter a dealt card
        magazines_at = now + 0.25
        mirror_magazine(pc, hand.magazine(view, now))
    end
end

-- Signals -----------------------------------------------------------------------------------------

-- Server to client: the stock ClientMessage RPC. The callback only keeps the text.
RegisterHook("/Script/Engine.PlayerController:ClientMessage", function(_, message)
    local ok, text = pcall(function() return message:get():ToString() end)
    if ok and text:sub(1, #hand.PREFIX) == hand.PREFIX and #inbox < 64 then inbox[#inbox + 1] = text end
end)

for path, label in pairs({
    ["/Script/Engine.PlayerController:ClientTravelInternal"] = "server sent client travel",
    ["/Script/Engine.PlayerController:ClientReturnToMainMenuWithTextReason"] = "returned to main menu",
    ["/Script/Engine.GameplayStatics:OpenLevel"] = "level opened",
}) do
    local ok, err = pcall(RegisterHook, path, function() drop(label) end)
    if not ok then log("travel hook " .. path .. " failed: " .. tostring(err)) end
end
pcall(RegisterLoadMapPreHook, function() drop("map loading") end)

RegisterKeyBind(Key[KEY], function()
    if os.time() >= quiet_until and #keys < 4 then keys[#keys + 1] = true end
end)

-- Every frame while a card is moving or something waits, every 250 ms otherwise. One update at a time, until
-- it has finished: ExecuteInGameThread changes this mod's Lua state from this thread, and in UE4SS 3.0.1 that
-- corrupts it while an update still runs on the game thread. An update that never ran is replaced after 10 s;
-- if it runs after all, it leaves the newer update's turn alone.
local ticks, queued_at, done = 0, -1000, true
LoopAsync(5, function()
    ticks = ticks + 1
    local busy = ui.reveal or #inbox > 0 or #keys > 0
    if os.time() < quiet_until or not (done and (busy or ticks - queued_at >= 50) or ticks - queued_at >= 2000) then return false end
    local mine = ticks
    queued_at, done = mine, false
    local queued, err = pcall(ExecuteInGameThread, function()
        local ok, update_err = pcall(update)
        if not ok and update_err ~= ui.error then log("update failed: " .. tostring(update_err)) end
        ui.error = not ok and update_err or nil
        if queued_at == mine then done = true end
    end)
    if not queued then
        done = true
        log("queueing the update failed: " .. tostring(err))
    end
    return false
end)

log("ready; " .. KEY .. " shows your hand")

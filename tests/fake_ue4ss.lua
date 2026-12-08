-- A stand-in for UE4SS and the game objects Hot Balance and Terminal Cards touch, so both mods run
-- unchanged against one match. Time is fake: fake.run(seconds) drives every LoopAsync.
local fake = { clock = 0, loops = {}, logs = {}, objects = {}, popups = {}, messages = {} }
local next_address, next_spy = 0x1000, 0

local Object = {}
Object.__index = Object
local INVALID = setmetatable({ _valid = false, _classes = {} }, Object)

local function fname(name) return { ToString = function() return name end } end

local function object(classes, name, fields)
    next_address = next_address + 0x10
    local o = setmetatable(fields or {}, Object)
    o._classes, o._name, o._address, o._valid = classes, name, next_address, true
    fake.objects[#fake.objects + 1] = o
    return o
end

function Object:IsValid() return self._valid end
function Object:GetAddress() return self._address end
function Object:GetFName() return fname(self._name) end
function Object:GetClass() return { GetFName = function() return fname(self._classes[1]) end } end
function Object:IsA(class)
    for _, name in ipairs(self._classes) do if name == class._short then return true end end
    return false
end
function Object:GetComponentByClass(class) return self._components[class._short] or INVALID end
function Object:GetOuter() return self._outer or INVALID end
function Object:GetOwner() return self._owner or INVALID end
function Object:IsPlayerControlled() return self._human end

-- HealthComponent
function Object:SetMaxHealth(value) self.MaxHealth = value end
function Object:SetHealth(value) self.Health = math.min(value, self.MaxHealth) end
function Object:Heal(amount) self.Health = math.min(self.Health + amount, self.MaxHealth) end
function Object:FullHeal() self.Health = self.MaxHealth end
function Object:AddDamageModifier(_, modifier) self._modifiers[modifier] = true end
function Object:RemoveDamageModifier(modifier) self._modifiers[modifier] = nil end

-- GameplayResourcesComponent
function Object:GetResourceAmount(kind)
    if (self._broken or 0) > 0 then -- the next _broken reads fail
        self._broken = self._broken - 1
        error("read failed")
    end
    return self._amount[kind] or 0
end
function Object:GetMaxAmount(kind) return self._max[kind] or 0 end
function Object:AddResource(kind, amount)
    self._amount[kind] = math.min(self:GetResourceAmount(kind) + amount, self:GetMaxAmount(kind))
    if self._break_after_add then self._broken = 1 end
end
function Object:AddMaxAmountPowerup(kind, increase) self._max[kind] = self:GetMaxAmount(kind) + increase end

-- Spy
function Object:K2_GetActorLocation() return { X = self._location.X, Y = self._location.Y, Z = self._location.Z } end
function Object:K2_GetActorRotation() return { Pitch = 0, Yaw = 0, Roll = 0 } end
function Object:K2_TeleportTo(spot) self._location = spot return true end

-- Tools
function Object:GetToolCooldownComponent() return self._cooldown or INVALID end
function Object:CancelCooldownMulticast() self._cancelled = (self._cancelled or 0) + 1 end
function Object:ServerReload() self.Clip = self.MagazineSize end
Object.NetMulticast_FillUpMagazine = Object.ServerReload
function Object:UpdateStatsFromBalancingTable()
    if self._cooldown then self._cooldown.CooldownDuration = self._cooldown._base end
    if self.MagazineSize then self.MagazineSize = self._base_magazine end
end

-- DIPlayerState, DeceiveIncMatchGameState
function Object:Client_ReceivedXPEvent(event, amount) fake.popups[#fake.popups + 1] = { event = event, amount = amount } end
function Object:GetVaultTerminalUnlockedCount() return self._terminals end

-- PlayerController
function Object:ClientMessage(text, kind, lifetime)
    fake.messages[#fake.messages + 1] = { to = self._address, text = text, kind = kind, lifetime = lifetime }
end

local ENUMS = {
    DIXPEvent = { Kill = 2, EnterVault = 18, VaultComputer = 22, LimitedEvent1 = 39 },
    EGameplayResourcesType = {
        Ammo = 1, Health = 2, Intel = 3, Keycard_Green = 4, Keycard_Blue = 5, Keycard_Purple = 6, Keycard_Orange = 7,
        Charge_Turret = 11, Charge_Drone = 14, Charge_Active = 22, Charge_HealthConsumable = 23,
    },
}
fake.RESOURCES = ENUMS.EGameplayResourcesType

function StaticFindObject(path)
    local short = path:match("[.]([^.]+)$")
    local values = ENUMS[short]
    if values then
        return { ForEachName = function(_, fn)
            for name, value in pairs(values) do fn(fname(short .. "::" .. name), value) end
        end }
    end
    return {
        _short = short,
        ApplyDamage = function(_, actor, amount)
            local health = actor._components.HealthComponent
            health.Health = health.Health - amount
            health.bIsDead = health.Health <= 0
        end,
        GetGameState = function(_, instance)
            assert(instance and instance:IsValid(), "no game instance")
            return fake.game and fake.game._valid and fake.game or INVALID
        end,
    }
end

function StaticConstructObject(class) return object({ class._short }, class._short, { Multipliers = 1 }) end

function FindAllOf(name)
    local found = {}
    for _, o in ipairs(fake.objects) do
        if o._valid and o:IsA({ _short = name }) then found[#found + 1] = o end
    end
    return #found > 0 and found or nil
end

function FindFirstOf(name) return (FindAllOf(name) or { INVALID })[1] end

function FName(name) return name end
PropertyTypes = {}
function RegisterCustomProperty() end
function RegisterHook() end
function ExecuteInGameThread(fn) fn() end
function ExecuteWithDelay(_, fn) fn() end
function LoopAsync(ms, fn) fake.loops[#fake.loops + 1] = { ms = ms, fn = fn, due = fake.clock + ms } end
function print(text) fake.logs[#fake.logs + 1] = text end

local start = os.time()
os.time = function() return start + fake.clock // 1000 end

function fake.run(seconds)
    for _ = 1, seconds * 10 do
        fake.clock = fake.clock + 100
        for _, loop in ipairs(fake.loops) do
            if fake.clock >= loop.due then
                loop.due = loop.due + loop.ms
                loop.fn()
            end
        end
    end
end

-- Match setup -----------------------------------------------------------------------------------

local PlayerArray = { __index = { GetArrayNum = function(self) return #self end } }

function fake.new_map(map)
    if fake.game then fake.game._valid = false end
    for _, o in ipairs(fake.objects) do o._valid = false end
    fake.instance = fake.instance or object({ "GameInstance" }, "GameInstance")
    fake.instance._valid = true -- it lives as long as the process
    local world = object({ "World" }, map)
    local level = object({ "Level" }, "PersistentLevel", { _outer = world })
    fake.game = object({ "DeceiveIncMatchGameState", "DeceiveIncGameStateBase" }, "GameState",
        { _outer = level, _terminals = 0, PlayerArray = setmetatable({}, PlayerArray), ObjectiveCarrier = INVALID })
end

-- A spy for this player state; the old one, if any, is gone.
function fake.spawn(state, agent)
    if state.OwnedSpy then state.OwnedSpy._valid = false end
    next_spy = next_spy + 1
    local resources = object({ "GameplayResourcesComponent" }, "Resources", {
        _amount = {}, _max = { [fake.RESOURCES.Charge_Turret] = 1, [fake.RESOURCES.Charge_Active] = 1, [fake.RESOURCES.Intel] = 10 },
    })
    local spy = object({ "BPSpy_" .. agent .. "_C", "Spy", "Pawn" }, "BPSpy_" .. agent .. "_C_21474" .. (83000 + next_spy), {
        PlayerState = state, _human = not state.bIsABot, GameplayResourcesComponent = resources,
        _location = { X = next_spy * 1000, Y = 0, Z = 0 },
    })
    spy._components = {
        HealthComponent = object({ "HealthComponent" }, "Health", { Health = 110, MaxHealth = 110, bIsDead = false, _modifiers = {} }),
        ReviveSpyConditionComponent = object({ "ReviveSpyConditionComponent" }, "Revive", { CurrentReviveCount = 0 }),
        GameplayResourcesComponent = resources,
    }
    spy.HealthComponent = spy._components.HealthComponent
    local cooldown = object({ "CooldownComponent" }, "Cooldown", { CooldownDuration = 20, _base = 20 })
    object({ "BP_Gadget_C", "BaseSpyTool" }, "Gadget", { _owner = spy, _cooldown = cooldown })
    local behavior = { Damage = 40 }
    object({ "BP_Weapon_C", "ProjectileWeapon", "BaseSpyTool" }, "Weapon", {
        _owner = spy, MagazineSize = 10, _base_magazine = 10, Clip = 10,
        DamageBehaviors = { ForEach = function(_, fn) fn(1, { get = function() return behavior end }) end },
    })
    state.OwnedSpy = spy
    return spy
end

function fake.player(name, agent, bot, crc)
    local state = object({ "DIPlayerState" }, "DIPlayerState", {
        PlayerNamePrivate = fname(name), bIsABot = bot, bIsFactionEliminated = false, BanditIDCRC = crc or 0,
        _owner = object({ "PlayerController" }, "Controller"),
        XpData = { PlayerXpEventInfo = { { EventType = 2, TriggerAmount = 0 }, { EventType = 22, TriggerAmount = 0 } } },
    })
    fake.spawn(state, agent)
    table.insert(fake.game.PlayerArray, state)
    return state
end

function fake.hack(state)
    local entry = state.XpData.PlayerXpEventInfo[2]
    entry.TriggerAmount = entry.TriggerAmount + 1
    fake.game._terminals = fake.game._terminals + 1
end

-- The package moves to this player's spy, or nobody's.
function fake.carry(state) fake.game.ObjectiveCarrier = state and state.OwnedSpy or INVALID end

function fake.kill(state)
    local entry = state.XpData.PlayerXpEventInfo[1]
    entry.TriggerAmount = entry.TriggerAmount + 1
end

function fake.load(path)
    local env = setmetatable({}, { __index = _G })
    return assert(loadfile(path, "t", env))()
end

return fake

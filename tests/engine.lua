-- Stand-ins for the engine parts the mod uses, and the game's mod sandbox
-- (LuaModEnv, CommonLua/Classes/Mod.lua). Scene: Hard on Concordia, 6 survivors.
function MulDivRound(a, b, c) return (a * b * 2 + c) // (2 * c) end
function Min(a, b) return a < b and a or b end
function Max(a, b) return a > b and a or b end
function RGBA() return 0 end
function Untranslated(s) return { s, untranslated = true } end
function _InternalTranslate(t) return t end
now = 0
function RealTime() return now end
local Box = {}
Box.__index = Box
function Box:minx() return self[1] end
function Box:miny() return self[2] end
function Box:maxx() return self[3] end
function Box:maxy() return self[4] end
function box(a, b, c, d) return setmetatable({ a, b, c, d }, Box) end

const = { DayDuration = 960000, ResourceScale = 1000,
  Gameplay = { BuildingEventProgressLabels = { "Buildings", "Mechs", "Crawlers" } } }

local function mod(prop, mul, add) return { obj_class = "MoonProps", prop = prop, mul = mul or 1000, add = add } end
GameDifficulties = {
  Hard = { display_name = "Hard", effects = { { Effects = {
    mod("AttackCooldownMin", 900), mod("ProgressSurvivor", 1250),
    mod("ProgressBuildingsFactor", 1250), mod("ProgressResourcesFactor", 1250),
    { Label = "TerritorialNests" } } } } },
  VeryHard = { display_name = "Very Hard", effects = { { Effects = {
    mod("ProgressSurvivor", 1500), mod("ProgressYear", 1000, 50),
    mod("ProgressBuildingsFactor", 1750), mod("ProgressResourcesFactor", 1750) } } } },
}
Moons = {
  Concordia = { display_name = "Concordia", ProgressYear = 0, ProgressBuildingsFactor = 80, ProgressResourcesFactor = 40 },
  Jason = { display_name = "Jason", ProgressYear = 0, ProgressBuildingsFactor = 100, ProgressResourcesFactor = 50 },
  Chaos = { display_name = "Chaos", ProgressYear = 100, ProgressBuildingsFactor = 100, ProgressResourcesFactor = 100 },
}
-- Difficulty applies to base_<prop>, which is the class default, not the moon's value.
MoonInstance = setmetatable({ ProgressSurvivor = 25, ProgressYear = 0, ProgressBuildingsFactor = 125,
  ProgressResourcesFactor = 125, ProgressVariationMin = 100, ProgressVariationMax = 100,
  modifications = { ProgressSurvivor = {}, ProgressBuildingsFactor = {}, ProgressResourcesFactor = {} } },
  { __index = { base_ProgressSurvivor = 20, base_ProgressYear = 0,
    base_ProgressBuildingsFactor = 100, base_ProgressResourcesFactor = 100 } })
rules = {}
function IsGameRuleActive(id) return rules[id] end
GameState = {}
cooldowns = {}
Game = { game_difficulty = "Hard", moon = "Concordia", GetCooldown = function(self, id) return cooldowns[id] end }

EventProgress, EventProgressNoVar = 412, 412
EventProgressTime, EventProgressBonus = 0, 0
EventProgressSurvivors, EventProgressBuildings, EventProgressResources = 150, 170, 92

EquipSlots = { "Weapon", "Hat" }
Resources = { Gun = { progress = 60000 }, Wood = { progress = 200, group = "ConstructionMaterials" },
  Cake = { progress = 12000 }, MedKit = { progress = 10000 }, Cotton = { progress = 400 },
  Potato = { progress = 200 }, Coffee = { progress = 10000 }, Water = { progress = 0 } }
local groups = { Cake = "FoodProcessed", MedKit = "Medicine", Cotton = "FabricsAllPlusRaw", Potato = "FoodRaw" }
function IsResourceInGroup(res, group) return groups[res] == group end
local function survivor(item, dead)
  return { IsDead = function() return dead end,
    GetEquipment = function(self, slot) return slot == "Weapon" and item or nil end }
end
function IsVirtual(b) return b.virtual end
Players = { { labels = {
  Survivors = { survivor(Resources.Gun), survivor("Gun"), survivor(), survivor(Resources.Gun, true) },
  Buildings = { { class = "Turret_Laser", progress = 30000 }, { class = "Turret_MissileLauncher", progress = 20000 },
    { class = "Trap", progress = 2000 }, { class = "Trap", progress = 2000 }, { class = "ModdedThing", progress = 36000 },
    { class = "Turret_Laser", progress = 60000, virtual = true }, { class = "Bed" } },
}, displayed_amounts = { Wood = 100000, Cake = 10000, MedKit = 20000, Cotton = 50000, Potato = 40000,
  Coffee = 4000, Water = 9000000 } } }

-- windows
local Win = {}
Win.__index = Win
function Win:Open() self.window_state = "open" end
function Win:SetText(t) self.text = t end
function Win:SetVisible(v) self.visible = v end
function Win:SetMargins(m) self.Margins = m end
local function class(name)
  _G[name] = { new = function(cls, props, parent)
    local w = setmetatable(props or {}, Win)
    w.class, w.window_state = name, "new"
    if parent then parent[#parent + 1] = w end
    return w
  end }
end
for _, n in ipairs({ "XWindow", "XButton", "XToggleButton", "XImage", "XText" }) do class(n) end

function make_hud()
  local top = XWindow:new()
  local controls = XWindow:new({}, top)
  local strip = XWindow:new({}, controls)
  XWindow:new({}, strip)                 -- season
  strip_row = XWindow:new({}, strip)     -- research, temperature, indoors/outdoors
  XButton:new({}, strip_row)
  XText:new({}, strip_row)
  XWindow:new({ Margins = box(0, 3, 20, -2) }, strip_row)
  XToggleButton:new({}, controls)
  igi = { idTopLeft = top }
  return igi
end
igi = false
function GetInGameInterface() return igi end
handlers = {}
OnMsg = setmetatable({}, { __newindex = function(_, k, f) handlers[k] = f end })
printed = {}
function print(s) printed[#printed + 1] = s end

local blacklist = { io = true, os = true, load = true, _G = true, math = true, debug = true }
function MakeModEnv()
  local G, env = _G, {}
  env._G = env
  env.rawget = function(t, k)
    local v = rawget(t, k)
    if rawequal(t, env) and v == nil and not blacklist[k] then return rawget(G, k) end
    return v
  end
  return setmetatable(env, {
    __index = function(_, k)
      if blacklist[k] then return end
      local v = rawget(G, k)
      if v ~= nil then return v end
      error("Attempt to use an undefined global '" .. tostring(k) .. "'")
    end,
    __newindex = function(_, k) error("Attempt to create a new global '" .. tostring(k) .. "'") end,
  })
end

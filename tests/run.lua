-- Loads PanicProtocol against a tiny stand-in client and checks the decisions.
-- Run from the repo root: lua5.1 tests/run.lua

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
local state = {
	now = 100, combat = false, target = true, targetGUID = "Player-1", known = {},
	playerAuras = {}, targetAuras = {}, auraSecret = false,
}

-- A frame-ish object: remembers shown state and scripts, everything else is a no-op.
local function Obj()
	local o = { shown = false, scripts = {}, events = {}, playing = false }
	return setmetatable(o, { __index = function(t, k)
		local m = rawget(t, "_m")
		return function(self, ...)
			if k == "Show" then self.shown = true
			elseif k == "Hide" then self.shown = false
			elseif k == "IsShown" then return self.shown
			elseif k == "SetAlpha" then self.alphaSet = ...
			elseif k == "SetShown" then self.shown = (...) and true or false
			elseif k == "SetScript" then local s, fn = ...; self.scripts[s] = fn
			elseif k == "GetScript" then return self.scripts[(...)]
			elseif k == "RegisterEvent" then self.events[(...)] = true
			elseif k == "Play" then self.playing = true
			elseif k == "Stop" then self.playing = false
			elseif k == "IsPlaying" then return false
			elseif k == "GetFrameLevel" then return 1
			elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0
			elseif k == "GetChildren" then return
			elseif k:match("^Create") then return Obj()
			elseif k == "SetText" then self.text = ...
			elseif k == "SetAttribute" then local a, v = ...; local t = rawget(self, "attrs") or {}; rawset(self, "attrs", t); t[a] = v
			elseif k == "GetAttribute" then local t = rawget(self, "attrs"); return t and t[(...)]
			end
		end
	end })
end

local frames = {}
function CreateFrame(kind, name)
	local f = Obj()
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
UIParent = Obj()
UISpecialFrames = {}
SlashCmdList = {}
function print() end
function GetTime() return state.now end
function date() return "2026-12-07 00:00:00" end
function InCombatLockdown() return state.combat end
function UnitAffectingCombat() return state.combat end
function UnitExists(u) return u == "player" or (u == "target" and state.target) end
function UnitGUID(u) if u == "target" then return state.targetGUID end end
function UnitIsDead() return false end
function UnitName() return "Rat" end
function issecretvalue(v) return v == SECRET end
function issecrettable() return false end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
C_Texture = { GetAtlasInfo = function() return nil end }
C_AddOns = { GetAddOnMetadata = function() return "test" end }

local IDS = { ["Water Shield"] = 33736, ["Lightning Shield"] = 10432, ["Stormstrike"] = 17364, ["Earth Shock"] = 10414 }
C_Spell = {
	GetSpellInfo = function(name)
		if state.known[name] then return { spellID = IDS[name], iconID = 1000 + IDS[name], name = name } end
	end,
	GetSpellName = function(id) for n, i in pairs(IDS) do if i == id then return n end end end,
	GetSpellCooldown = function() return { startTime = SECRET, duration = SECRET, isEnabled = true } end,
}
C_Secrets = { ShouldSpellAuraBeSecret = function() return state.auraSecret and (state.combat or state.auraHidden) or false end }
local function aura(list, name)
	if state.auraSecret and (state.combat or state.auraHidden) then return nil end -- hidden in combat
	return list[name]
end
C_UnitAuras = {
	GetPlayerAuraBySpellID = function(id) for n, i in pairs(IDS) do if i == id then return aura(state.playerAuras, n) end end end,
	GetAuraDataBySpellName = function(unit, name)
		return aura(unit == "player" and state.playerAuras or state.targetAuras, name)
	end,
	GetAuraDataByAuraInstanceID = function(unit, iid)
		for _, a in pairs(unit == "player" and state.playerAuras or state.targetAuras) do
			if a.auraInstanceID == iid then return { auraInstanceID = SECRET } end
		end
	end,
}

-- Load the files the TOC lists, sharing one private table as WoW does.
local ns = {}
for line in io.lines("PanicProtocol.toc") do
	line = line:gsub("\r", "")
	if line ~= "" and not line:match("^#") then
		local chunk = assert(loadfile((line:gsub("\\", "/"))))
		chunk("PanicProtocol", ns)
	end
end

local function Fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

local failures = 0
local function Check(label, cond)
	if not cond then failures = failures + 1; print_real("FAIL " .. label) else print_real("ok   " .. label) end
end
print_real = io.write and function(s) io.write(s, "\n") end

-- Another class: PP_CLASS=PALADIN lua5.1 tests/run.lua runs tests/paladin.lua on this client.
if os.getenv("PP_CLASS") == "PALADIN" then
	TEST = { state = state, Fire = Fire, Check = Check, ns = ns, SECRET = SECRET, frames = frames,
		Done = function()
			print_real(failures == 0 and "all passed" or (failures .. " failed"))
			os.exit(failures == 0 and 0 or 1)
		end }
	dofile("tests/paladin.lua")
end

Fire("ADDON_LOADED", "PanicProtocol")
Fire("PLAYER_LOGIN")
local D = ns.Detect
local shield = _G.PanicProtocolShield
local storm = _G.PanicProtocolStorm

state.known = { ["Water Shield"] = true, ["Stormstrike"] = true, ["Earth Shock"] = true }
state.playerAuras["Water Shield"] = { name = "Water Shield", spellId = 33736, auraInstanceID = 55, applications = 3,
	expirationTime = 400 }
Check("out of combat, shield present", D.Shield().state == "present")
ns.Refresh()
Check("no popup while shielded", not shield.shown)

-- Combat with hidden auras: the known handle carries the answer.
state.combat = true; state.auraSecret = true
Fire("PLAYER_REGEN_DISABLED")
Check("combat, hidden auras -> present by timer", D.Shield().state == "present" and D.Shield().source == "timer")
state.playerAuras["Water Shield"] = nil
Fire("UNIT_AURA", "player", { removedAuraInstanceIDs = { 55 } })
Check("handle removed -> missing", D.Shield().state == "missing")
Check("popup shows in combat", shield.shown)

-- Recast in combat.
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 33736)
state.playerAuras["Water Shield"] = { auraInstanceID = 77 }
Fire("UNIT_AURA", "player", { addedAuras = { { auraInstanceID = 77, spellId = SECRET } } })
Check("recast learns new handle", D.memory.shieldIID == 77)
Check("recast -> present", D.Shield().state == "present")

-- Secret removed IDs: no false alarm, the cast estimate holds.
Fire("UNIT_AURA", "player", { removedAuraInstanceIDs = { SECRET } })
Check("secret removal list does not alarm", D.Shield().state == "present")

-- Timer runs out in combat.
state.now = 800
Check("past the real expiry -> missing by timer", D.Shield().state == "missing" and D.Shield().source == "timer")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1b", 33736)
Check("recast restarts the timer", D.Shield().state == "present")

-- Cooldown Manager bridge.
local item = Obj()
item.shown = true
item.cooldownID = 5
C_CooldownViewer = { GetCooldownViewerCooldownInfo = function(id) if id == 5 then return { spellID = 33736 } end end }
BuffIconCooldownViewer = Obj()
BuffIconCooldownViewer.GetChildren = function() return item end
state.combat = false
ns.CDM.cache.at = -100
ns.CDM.ShieldFlag()
state.combat = true
Check("cdm shown -> present", D.Shield().source == "cdm" and D.Shield().state == "present")
item.shown = false
Check("cdm hidden -> missing", D.Shield().state == "missing")
-- Two tracked shields: either one up counts.
local item2 = Obj()
item2.shown = true
item2.cooldownID = 6
local oldInfo = C_CooldownViewer.GetCooldownViewerCooldownInfo
C_CooldownViewer.GetCooldownViewerCooldownInfo = function(id)
	if id == 6 then return { spellID = 10432 } end
	return oldInfo(id)
end
BuffIconCooldownViewer.GetChildren = function() return item, item2 end
state.combat = false; ns.CDM.cache.at = -100; ns.CDM.ShieldFlag(); state.combat = true
Check("water hidden, lightning up -> present", D.Shield().state == "present" and D.Shield().key == "lightning")
item2.shown = false
Check("both hidden -> missing", D.Shield().state == "missing")
item.shown = true
do -- False "shield gone" alarms with the shield up (2026-12-22).
	Check("water up again -> present", D.Shield().state == "present" and D.Shield().key == "water")
	-- The viewer is rebuilt mid-fight: the old frame goes back unused, a new one shows the shield.
	local item3 = Obj()
	item.shown, item.cooldownID = false, nil
	BuffIconCooldownViewer.GetChildren = function() return item, item2 end
	Check("viewer mid-rebuild -> no alarm", D.Shield().state ~= "missing")
	item3.shown, item3.cooldownID = true, 5
	BuffIconCooldownViewer.GetChildren = function() return item, item2, item3 end
	Check("viewer rebuilt -> the new frame counts", D.Shield().state == "present" and D.Shield().source == "cdm")
	item3.shown = false
	Check("new frame hidden -> missing", D.Shield().state == "missing" and D.Shield().source == "cdm")
	-- The same shield in the icon viewer and the bar viewer: either one shown counts.
	item.shown, item.cooldownID = true, 5
	item3.shown, item3.cooldownID = false, 5
	state.combat = false; ns.CDM.cache.at = -100; ns.CDM.ShieldFlag(); state.combat = true
	Check("tracked twice, one shown -> present", D.Shield().state == "present")
	-- Only Lightning Shield tracked, Water Shield is the one up: its hidden icon says nothing.
	BuffIconCooldownViewer.GetChildren = function() return item2 end
	state.combat = false; ns.CDM.cache.at = -100; ns.CDM.ShieldFlag(); state.combat = true
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-w", 33736)
	Check("your shield not tracked -> no alarm from the other", D.Shield().state == "present")
	BuffIconCooldownViewer.GetChildren = function() return item, item2 end
	state.combat = false; ns.CDM.cache.at = -100; ns.CDM.ShieldFlag(); state.combat = true
end
-- The hide holds: an icon raised again out of combat (shield up, nothing asks the bridge) goes
-- back to 0 on the next tick, not only after /panic cdm twice.
state.combat = false
ns.CDM.ApplyHide()
rawset(item2, "alphaSet", 1) -- (raised by a path our SetAlpha hook can't see)
state.now = state.now + 1
ns.CDM.Tick()
Check("cdm hide re-applied on the ticker", rawget(item2, "alphaSet") == 0)
-- Blizzard's Essential cooldown bar hides too (a stray Riptide icon as Restoration).
local riptide = Obj()
EssentialCooldownViewer = Obj()
EssentialCooldownViewer.GetChildren = function() return riptide end
ns.CDM.ApplyHide()
Check("Essential cooldown icons hidden too", rawget(riptide, "alphaSet") == 0
	and rawget(EssentialCooldownViewer, "alphaSet") == 0)
EssentialCooldownViewer = nil
state.combat = true
BuffIconCooldownViewer = nil
ns.CDM.cache.frames = nil

do -- Buffs hidden outside your own fight (dungeons): not seeing the shield is no proof it is gone.
	local had = state.auraSecret
	state.auraSecret = true
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-h", 33736)
	state.combat, state.auraHidden = false, true
	Check("buffs hidden out of combat -> not missing", D.Shield().state == "present")
	state.combat = true
	Check("then a fight starts -> no alarm", D.Shield().state == "present")
	state.auraHidden, state.auraSecret = nil, had
end

-- No shield before the fight stays missing in combat.
state.combat = false; state.playerAuras = {}
ns.Detect.memory.shieldExpires = nil
Check("out of combat no shield -> missing", D.Shield().state == "missing")
state.combat = true
Check("then in combat still missing", D.Shield().state == "missing" and D.Shield().source == "before fight")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1c", 33736)
Check("cast in combat -> present", D.Shield().state == "present")

-- Stormstrike from casts.
Check("no stormstrike yet", D.Storm().state ~= "on")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 17364)
local t = D.Storm()
Check("stormstrike estimated on, 2 charges", t.state == "on" and t.source == "cast" and t.count == 2)
ns.Refresh()
Check("storm cue shows", storm.shown)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", 10414)
Check("earth shock uses a charge", D.Storm().count == 1)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", 10414)
Check("second shock ends it", D.Storm().state ~= "on")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-5", 17364)
state.now = state.now + 13
Check("expires after 12 s", D.Storm().state ~= "on")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-6", 17364)
state.targetGUID = "Player-2"
Fire("PLAYER_TARGET_CHANGED")
Check("new target clears estimate", D.Storm().state ~= "on")

-- Readable target aura in combat.
state.auraSecret = false
state.targetAuras["Stormstrike"] = { auraInstanceID = 9, applications = 2, expirationTime = 120, duration = 12 }
Check("readable debuff -> on from aura", D.Storm().source == "aura")

-- Game-drawn Stormstrike cue (aura container).
C_AddOns.IsAddOnLoaded = function() return true end
C_AddOns.LoadAddOn = function() end
local slotArgs
local realCreate = CreateFrame
CreateFrame = function(kind, name, parent, template)
	local f = realCreate(kind, name, parent, template)
	if kind == "AuraContainer" then
		f.AddAuraSlot = function(self, key, filter, opts)
			slotArgs = { key = key, filter = filter, opts = opts }
			opts.initializeFrame(Obj())
		end
	end
	return f
end
state.combat = false
Check("aura container builds", ns.StormAura.Build() and ns.StormAura.Active())
Check("slot watches target debuffs from you", slotArgs.filter == "HARMFUL|PLAYER"
	and slotArgs.opts.candidateFilters.includeSpellIDs[17364])
state.combat = true
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-9", 17364)
ns.Refresh()
Check("cast-based cue stays quiet when the game draws it", not storm.shown)
CreateFrame = realCreate

-- Weapon and totem reminders.
C_Spell.GetSpellInfo = (function(orig) return function(name)
	if name == "Windfury Weapon" then return { spellID = 8232, iconID = 136018, name = name } end
	return orig(name)
end end)(C_Spell.GetSpellInfo)
Enum = { WeaponSlot = { MainHand = 0, OffHand = 1 } }
local imbued, imbueLeft = true, 500000
C_Item = { GetWeaponEnchantInfo = function(slot)
	if slot == 0 and imbued then return { { hasEnchant = true, timeLeft = imbueLeft, enchantIconID = 136018 } } end
	return {}
end }
function GetWeaponEnchantInfo()
	return imbued, imbued and imbueLeft or nil, 0, imbued and 284 or nil, false, nil, nil, nil
end
function GetInventoryItemID() return nil end
local totemSecret = SECRET
function GetTotemInfo(slot)
	if slot == 1 then return totemSecret, SECRET, SECRET, SECRET end
	return true, "Earthbind Totem", 90, 45
end
state.combat = true
ns.Refresh()
local mh = _G.PanicProtocolReminder_main
Check("weapon imbued -> no popup", not mh.shown)
imbued = false
ns.Refresh()
Check("weapon imbue gone in combat -> popup", mh.shown)
Check("off hand without weapon -> no popup", not _G.PanicProtocolReminder_off.shown)
state.combat = false
ns.Refresh()
Check("weapon imbue gone out of combat -> popup (default)", mh.shown)
ns.db.weapon.outOfCombat = false
ns.Reminders.HideAll()
ns.Refresh()
Check("weapon popup out of combat turned off -> hidden", not mh.shown)
ns.db.weapon.outOfCombat = true
state.combat = true
ns.Refresh()
local fire = _G.PanicProtocolReminder_fire
Check("HUD up in combat -> loose totem popups step aside", not fire.shown and _G.PanicProtocolHUD.shown)
ns.db.hud.enabled = false
ns.Refresh()
Check("secret totem slot -> game-driven popup", fire.shown)
Check("readable totem present -> no popup", not _G.PanicProtocolReminder_earth.shown)
ns.db.hud.enabled = true

-- Matchup HUD.
state.known["Earthbind Totem"] = true
state.known["Poison Cleansing Totem"] = true
state.known["Flame Shock"] = true
IDS["Earthbind Totem"], IDS["Poison Cleansing Totem"], IDS["Flame Shock"] = 2484, 8166, 10447
C_Spell.GetSpellTexture = function(name) if state.known[name] then return 1 end end
local targetClass = "ROGUE"
function UnitClass() return "Rogue", targetClass end
function UnitIsPlayer() return true end
function UnitCanAttack() return true end
local p, key = ns.Matchup.Current()
Check("rogue target -> rogue profile", key == "ROGUE" and p.plan:find("melee"))
targetClass = SECRET
local _, key2 = ns.Matchup.Current()
Check("hidden class -> basic fight profile", key2 == "FIGHT")
do
	local wasPlayer = UnitIsPlayer
	function UnitIsPlayer() return false end
	targetClass = "WARRIOR"
	Check("melee monster -> melee monster plan", select(2, ns.Matchup.Current()) == "FIGHT")
	targetClass = "MAGE"
	local cp, ck = ns.Matchup.Current()
	Check("caster monster -> caster plan with Grounding", ck == "CASTER" and cp.totems[2] == "Grounding Totem")
	Check("monster fights drop the damage totem first", ns.Matchup.Profile("FIGHT").totems[1] == "Searing Totem")
	UnitIsPlayer = wasPlayer
end
targetClass = "ROGUE"
ns.versus = "MAGE"
local _, key3 = ns.Matchup.Current()
Check("pinned profile wins", key3 == "MAGE")
local M = ns.Matchup
Check("four totems per matchup", #M.Profile("ROGUE").totems == 4 and M.TotemAt("ROGUE", 1) == "Earthbind Totem")
M.Set("ROGUE", 1, "Tremor Totem")
M.Set("ROGUE", 4, false)
M.Set("ROGUE", "plan", "Mine")
local mine = M.Profile("ROGUE")
Check("custom picks: order, none, plan", mine.totems[1] == "Tremor Totem" and #mine.totems == 3
	and mine.plan == "Mine" and mine.offense[1] == "Flame Shock")
M.Reset("ROGUE")
Check("reset -> built-in picks", M.Profile("ROGUE").totems[1] == "Earthbind Totem"
	and M.Profile("ROGUE").plan ~= "Mine")
M.SetStep("MAGE", 1, "Frost Shock")
Check("your own order: saved, and it leads the shock row", M.StepAt("MAGE", 1) == "Frost Shock"
	and M.Profile("MAGE").priority[1] == "Frost Shock" and M.Profile("MAGE").offense[1] == "Frost Shock")
M.Reset("MAGE")
Check("reset -> built-in order", M.StepAt("MAGE", 1) == "totem1")
Check("stand-in when the pick is unknown", M.Pick("Windfury Totem", function(n)
	return n == "Grace of Air Totem"
end) == "Grace of Air Totem")
ns.versus = nil
ns.Refresh()
Check("clickable on: layout holds for the fight", _G.PanicProtocolHUD_totems1 == nil
	or not _G.PanicProtocolHUD_totems1.shown)
ns.db.hud.clickable = false
ns.Refresh()
local t1 = _G.PanicProtocolHUD_totems1
Check("rogue HUD shows a totem tile", t1 and t1.shown)
Check("earth tile is Earthbind", ns.Matchup.TotemElement("Earthbind Totem") == "earth")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-10", 2484)
Check("dropping Earthbind is remembered", ns.Matchup.dropped.earth == "Earthbind Totem")
GetTotemInfo = function() return SECRET, SECRET, SECRET, SECRET end
ns.Refresh()
Check("HUD survives secret totem slots", _G.PanicProtocolHUD.shown)
Check("cast Earthbind in combat -> earth slot filled", ns.Matchup.SlotFilled("earth") == true)
Check("water never cast -> empty", ns.Matchup.SlotFilled("water") == false)
state.now = state.now + 2
Fire("PLAYER_TOTEM_UPDATE", 2)
Check("slot update without a cast -> totem down", ns.Matchup.SlotFilled("earth") == false)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-11", 2484)
Fire("PLAYER_TOTEM_UPDATE", 2)
Check("slot update right after a cast -> still up", ns.Matchup.SlotFilled("earth") == true)
state.now = state.now + 46
Check("Earthbind runs out after 45 s", ns.Matchup.SlotFilled("earth") == false)
GetTotemInfo = function() return true, "", 0, 0 end
Check("Forever empty slot (have=true, no name) -> empty", ns.Matchup.SlotFilled("air") == false)
ns.db.hud.clickable = true
state.combat = false
ns.Refresh()
Check("out of combat: click button over a tile", _G.PanicProtocolHUD_totems1Click
	and _G.PanicProtocolHUD_totems1Click.shown)
_G.PanicProtocolShield.GetCenter = function() return 500, 400 end
_G.PanicProtocolShield.shown = true
ns.Display.SyncClicks(false)
Check("shield popup shown -> click button over it", _G.PanicProtocolClick_shield
	and _G.PanicProtocolClick_shield.shown)
_G.PanicProtocolShield.shown = false
ns.Display.SyncClicks(false)
Check("shield popup hidden out of combat -> no click button", not _G.PanicProtocolClick_shield.shown)
ns.Display.SyncClicks(true)
Check("fight starting -> shield click button armed", _G.PanicProtocolClick_shield.shown)
ns.db.shield.clickable = false
ns.Display.SyncClicks(true)
Check("shield click off -> no button", not _G.PanicProtocolClick_shield.shown)
ns.db.shield.clickable = true
state.combat = true
Check("keybind short form", ns.Keybinds.Short("SHIFT-BUTTON4") == "SM4")
state.combat = false
function UnitIsPlayer() return false end
ns.Refresh()
Check("out of combat, enemy monster targeted -> HUD stays up", not ns.HUD.parts.fadeOut.playing)
local wasCT = UnitCreatureType
function UnitCreatureType() return "Critter" end
ns.Refresh()
Check("a critter targeted -> HUD fades", ns.HUD.parts.fadeOut.playing)
UnitCreatureType = wasCT
state.combat = false
ns.Refresh()
GetTotemInfo = nil

-- Probe runs with secrets everywhere.
local lines = ns.Probe.Snapshot("test")
Check("probe snapshot has lines", #lines > 20)
Fire("PLAYER_REGEN_ENABLED")
Check("probe text builds", #ns.Probe.Text() > 100)
ns.ClassProbe.Take()
Check("class probe keeps a report per class", type(PanicProtocolDB.classProbe) == "table"
	and next(PanicProtocolDB.classProbe) ~= nil)
SlashCmdList.PANICPROTOCOL("test")
SlashCmdList.PANICPROTOCOL("unlock")
SlashCmdList.PANICPROTOCOL("lock")
SlashCmdList.PANICPROTOCOL("probe")
SlashCmdList.PANICPROTOCOL("options")
Check("settings window opens", _G.PanicProtocolSettings ~= nil)
-- The fight grid: spots hold, advice follows the group.
local function Has(n) return state.known[n] end
for _, n in ipairs({ "Tremor Totem", "Grounding Totem", "Windfury Totem", "Grace of Air Totem", "Searing Totem", "Healing Stream Totem" }) do
	state.known[n] = true
end
function UnitIsPlayer() return true end
ns.versus = nil
ns.db.hud.clickable = true
state.combat = false
targetClass, state.targetGUID = "ROGUE", "Player-R"
Fire("PLAYER_REGEN_ENABLED")
ns.Refresh()
local T = ns.HUD.tiles.totems
local function Shown(icon) return icon and icon.frame.shown and icon.options and icon.options[1] end
Check("out of combat: just your four", Shown(T[1]) == "Earthbind Totem" and Shown(T[4]) and not Shown(T[5]))
Fire("PLAYER_REGEN_DISABLED")
state.combat = true
ns.Refresh()
Check("fight starts: every totem gets a spot", Shown(T[1]) == "Earthbind Totem" and Shown(T[5]) ~= nil
	and T[1].rank == 1 and T[5].off == true)
Check("fight starts: every spot has its click button", _G.PanicProtocolHUD_totems1Click.shown
	and _G.PanicProtocolHUD_totems5Click and _G.PanicProtocolHUD_totems5Click.shown)
local tremor
for _, icon in ipairs(T) do
	if Shown(icon) == "Tremor Totem" then tremor = icon end
end
Check("Tremor has a spot but sits out against a rogue", tremor and tremor.off == true)
Check("spare totems pack small after your four", T[5].spot == 0.5 and T[4].spot == nil
	and T[6].x == T[5].x and T[6].y == -T[5].y)
Check("the dock starts right after Fire Nova", (select(4, ns.HUD.DockSpot(1, ns.Scale("hud"))))
	< 14 + 3 * (ns.db.hud.size + 7))
-- One glow in a fight: the next thing to press.
local realCD = C_Spell.GetSpellCooldown
C_Spell.GetSpellCooldown = function() return { startTime = SECRET, duration = SECRET, isActive = true } end
local function Next() ns.Refresh(); local n = ns.HUD.NextUp(); return n and n.name end
Check("rogue: Flame Shock first", Next() == "Flame Shock")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-20", 10447)
Check("burn is on them -> Stormstrike", Next() == "Stormstrike")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-21", 17364)
Check("everything on cooldown -> the top totem", Next() == "Earthbind Totem")
local glowing = 0
for _, row in ipairs({ "totems", "offense", "fire" }) do
	for _, icon in ipairs(ns.HUD.tiles[row]) do
		if icon.frame.shown and icon.glowFrame.shown then glowing = glowing + 1 end
	end
end
Check("exactly one tile glows in a fight", glowing == 1)
state.now = state.now + 6.5
Check("shocks back, burn still on -> Earth Shock", Next() == "Earth Shock")
state.now = state.now + 6
Check("burn ran out -> Flame Shock again", Next() == "Flame Shock")
-- Global cooldown sweep: starts on a cast, on tiles not on their own cooldown.
do
	local tile, swept = ns.HUD.tiles.totems[1], 0
	local real = tile.gcd.SetCooldown
	tile.gcd.SetCooldown = function(...) swept = swept + 1 return real and real(...) end
	state.now = state.now + 2
	Fire("UNIT_SPELLCAST_START", "player", "cast-g", 10466)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-g", 10466)
	Check("a cast sweeps the global cooldown once", swept == 1)
	local cd = C_Spell.GetSpellCooldown
	C_Spell.GetSpellCooldown = function() return { startTime = 0, duration = 0, isActive = false } end
	state.now = state.now + 2
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-proc", 10466)
	Check("a proc with no global cooldown sweeps nothing", swept == 1)
	C_Spell.GetSpellCooldown = cd
	ns.db.hud.gcd = false
	state.now = state.now + 2
	Fire("UNIT_SPELLCAST_START", "player", "cast-g2", 10466)
	Check("the sweep can be turned off", swept == 1)
	ns.db.hud.gcd = true
	tile.gcd.SetCooldown = real
end
-- The target starts a cast: Earth Shock (the interrupt) jumps the queue until it stops.
Fire("UNIT_SPELLCAST_CHANNEL_START", "target", "cast-x", SECRET)
Check("target casting -> Earth Shock to interrupt", Next() == "Earth Shock" and ns.HUD.NextUp().interrupt == true)
Fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", "cast-x", SECRET)
Check("cast over -> back to the order", Next() == "Flame Shock")
Fire("UNIT_SPELLCAST_START", "nameplate3", "cast-y", SECRET)
Check("someone else's cast is not a cue", Next() == "Flame Shock")
Fire("UNIT_SPELLCAST_START", "target", "cast-z", SECRET)
state.now = state.now + 4
Check("the cue gives up after a few seconds", Next() == "Flame Shock")
ns.db.hud.interrupt = false
Fire("UNIT_SPELLCAST_START", "target", "cast-z2", SECRET)
Check("interrupt cue can be turned off", Next() == "Flame Shock")
ns.db.hud.interrupt = true
Fire("UNIT_SPELLCAST_STOP", "target", "cast-z2", SECRET)
C_Spell.GetSpellCooldown = realCD
-- An enemy player's nameplate joins the roster without being targeted.
do
	local e, g, c = UnitExists, UnitGUID, UnitClass
	function UnitExists(u) return u == "nameplate2" or e(u) end
	function UnitGUID(u) if u == "nameplate2" then return "Player-P" end return g(u) end
	function UnitClass(u) if u == "nameplate2" then return "Priest", "PRIEST" end return c(u) end
	state.now = state.now + 1
	ns.Refresh()
	Check("a nameplate enemy joins the roster", M.RosterClasses().PRIEST == 1)
	UnitExists, UnitGUID, UnitClass = e, g, c
	M.roster["Player-P"] = nil
end
targetClass, state.targetGUID = "WARLOCK", "Player-W"
ns.Refresh()
Check("swap to a warlock mid-fight: nothing moves", Shown(T[1]) == "Earthbind Totem")
Check("Tremor lights up, Earthbind sits out", tremor.off == false and tremor.rank ~= nil and T[1].off == true)
local classes = M.RosterClasses()
Check("roster holds both enemies", classes.ROGUE == 1 and classes.WARLOCK == 1)
local a1 = M.Advice("ROGUE", Has)
Check("back on the rogue: Earthbind leads again", a1[1] == "Earthbind Totem" and #a1 == 4)
M.dropped.earth = "Tremor Totem"
local realFilled = M.SlotFilled
M.SlotFilled = function(e) return e == "earth" end
Check("a standing Tremor keeps the earth spot on a tie", (function()
	for _, n in ipairs(M.Advice("ROGUE", Has)) do
		if n == "Tremor Totem" then return true end
	end
end)())
M.SlotFilled = realFilled
state.now = state.now + 31
targetClass, state.targetGUID = "ROGUE", "Player-R"
ns.Refresh()
Check("an enemy not targeted for 30 s leaves the roster", M.RosterClasses().WARLOCK == nil)
state.combat = false
Fire("PLAYER_REGEN_ENABLED")
ns.Refresh()
local realStorm = ns.Detect.Storm
ns.Detect.Storm = function() return { state = "on" } end
ns.Refresh()
ns.Detect.Storm = realStorm
local es
for _, icon in ipairs(ns.HUD.tiles.offense) do
	if icon.spell == "Earth Shock" then es = icon end
end
Check("Earth Shock cue glows even with four totems missing", es and es.glowFrame.shown == true)
local tipShown
GameTooltip = { SetOwner = function() end, SetSpellByID = function() end, SetInventoryItem = function() end,
	SetText = function(_, t) tipShown = t end, Show = function() tipShown = tipShown or true end,
	Hide = function() tipShown = nil end, GetOwner = function() end }
ns.ShowTip({}, "Earth Shock")
Check("tooltip shows for an icon", tipShown ~= nil)
tipShown = nil
ns.db.tooltips = false
ns.ShowTip({}, "Earth Shock")
Check("tooltips off -> nothing", tipShown == nil)
ns.db.tooltips = true
Check("the row under the shocks is just Fire Nova", #M.FIRE_ROW == 1)
Check("fight over: back to your four", Shown(T[4]) and not Shown(T[5]))
-- The test stays up and clicks until Test again; the popups live in the HUD's dock.
Check("popups are docked in the HUD by default", ns.HUD.Docked() and (ns.HUD.DockSpot(1, 1)) == "CENTER")
Check("test goes up", ns.Display.Test() == true)
state.now = state.now + 600
ns.Refresh()
ns.Display.SyncClicks(false)
Check("test stays up", ns.Display.Testing() and _G.PanicProtocolHUD.shown)
Check("test: HUD tiles click", _G.PanicProtocolHUD_totems1Click.shown and _G.PanicProtocolHUD_offense1Click.shown)
Check("test: shield popup clicks", _G.PanicProtocolClick_shield.shown)
Check("test again closes it", ns.Display.Test() == false and not ns.Display.Testing())
ns.Display.Test()
Fire("PLAYER_REGEN_DISABLED")
Check("a fight ends the test", not ns.Display.Testing())
Fire("PLAYER_REGEN_ENABLED")
state.combat = false
SlashCmdList.PANICPROTOCOL("vs mage")
state.now = state.now + 60
ns.HUD.Refresh(false)
Check("/panic vs holds the preview", ns.HUD.Held())
SlashCmdList.PANICPROTOCOL("test")
Check("Test again closes a held preview", not ns.HUD.Held())
SlashCmdList.PANICPROTOCOL("vs mage")
SlashCmdList.PANICPROTOCOL("clear")
Check("/panic clear closes it and unpins", not ns.HUD.Held() and ns.versus == nil)
-- Time strips under the tiles.
Check("strip clock: seconds, then m:ss", ns.HUD.Clock(26.2) == "27" and ns.HUD.Clock(280) == "4:40")
do
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	ns.Refresh()
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-t1", 2484)
	ns.Refresh()
	ns.HUD.UpdateTimes()
	local tile
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.options and icon.options[1] == "Earthbind Totem" then tile = icon end
	end
	Check("a standing totem shows its time left", tile and tile.strip.shown and tile.timeShown == "45")
	local wasSpot = tile.spot
	tile.spot = 0.5 -- as a spare totem
	tile.timeShown = nil
	ns.HUD.UpdateTimes()
	Check("a spare totem that is down shows its time left too", tile.strip.shown and tile.timeShown == "45")
	tile.spot = wasSpot
	ns.db.hud.times = false
	ns.HUD.UpdateTimes()
	Check("time strips can be turned off", not tile.strip.shown)
	ns.db.hud.times = true
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.Refresh()
end
-- A pull: an attack cast at a monster brings the panel up before combat.
do
	local wasPlayer, wasHarm = UnitIsPlayer, C_Spell.IsSpellHarmful
	function UnitIsPlayer() return false end
	C_Spell.IsSpellHarmful = function(id) return id == 403 end
	state.combat = false
	state.now = state.now + 20
	ns.Refresh()
	Check("monster targeted, no cast -> no pull", not ns.HUD.Pulling())
	Fire("UNIT_SPELLCAST_START", "player", "cast-p0", 10466)
	Check("a heal does not count as a pull", not ns.HUD.Pulling())
	Fire("UNIT_SPELLCAST_START", "player", "cast-p1", 403)
	Check("attack cast at a monster -> panel up", ns.HUD.Pulling() and _G.PanicProtocolHUD.shown)
	Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-p1", 403)
	Check("cast broken -> pull over", not ns.HUD.Pulling())
	Fire("UNIT_SPELLCAST_START", "player", "cast-p2", 403)
	Fire("UNIT_SPELLCAST_STOP", "player", "cast-p2", 403)
	state.now = state.now + 2
	Check("cast done -> held while the spell flies", ns.HUD.Pulling())
	state.now = state.now + 2
	Check("no fight came of it -> pull over", not ns.HUD.Pulling())
	ns.Refresh()
	UnitIsPlayer, C_Spell.IsSpellHarmful = wasPlayer, wasHarm
end
-- Totem range: the buff ID is learned out of combat, then a container watches it.
do
	state.combat = false
	state.playerAuras["Grace of Air"] = { auraInstanceID = 31, spellId = 8836, applications = 0, duration = 0, expirationTime = 0 }
	ns.TotemRange.Learn()
	Check("totem buff learned by name", ns.db.totemBuffs["Grace of Air Totem"] == 8836)
	Check("a totem with no buff seen is not tracked", ns.db.totemBuffs["Earthbind Totem"] == nil)
	Check("learned buff gets its range dot", ns.TotemRange.Tracks("Grace of Air Totem"))
	Check("no party -> no party dots", not ns.TotemRange.HasDot("Grace of Air Totem", "party1"))
	local wasExists, wasClass = UnitExists, UnitClass
	UnitExists = function(u) return u == "party1" or wasExists(u) end
	UnitClass = function(u) if u == "party1" then return "Rogue", "ROGUE", 4 end return wasClass(u) end
	RAID_CLASS_COLORS = { ROGUE = { r = 1, g = 0.96, b = 0.41 } }
	Fire("GROUP_ROSTER_UPDATE")
	Check("party member -> their dot on the totem", ns.TotemRange.HasDot("Grace of Air Totem", "party1"))
	ns.db.hud.partyRange = false
	ns.TotemRange.Build()
	Check("party dots can be turned off", not ns.TotemRange.HasDot("Grace of Air Totem", "party1"))
	ns.db.hud.partyRange = true
	UnitExists, UnitClass, RAID_CLASS_COLORS = wasExists, wasClass, nil
	ns.TotemRange.Build()
	ns.db.hud.range = false
	Check("range dot can be turned off", not ns.TotemRange.Tracks("Grace of Air Totem"))
	ns.db.hud.range = true
	state.playerAuras["Grace of Air"] = nil
end
-- Totem range by distance: drop a totem, walk away.
do
	local px, py = 100, 100
	function UnitPosition() return py, px, 0, 0 end
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	ns.Refresh()
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-r1", 8166) -- Poison Cleansing Totem
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-r2", 2484) -- Earthbind Totem
	Check("standing on your totem -> in range", ns.TotemRange.Far("water", "Poison Cleansing Totem") == false)
	px = 130
	Check("30 yards off -> out of range", ns.TotemRange.Far("water", "Poison Cleansing Totem") == true)
	Check("a totem that works on enemies has no range mark", ns.TotemRange.Far("earth", "Earthbind Totem") == nil)
	Check("but you can be away from your Earthbind", ns.TotemRange.Away("earth", "Earthbind Totem") == true)
	ns.Refresh()
	Check("walked out in a fight -> range popup", _G.PanicProtocolRangeCue.shown == true
		and ns.Display.rangeTotem == "Poison Cleansing Totem")
	ns.db.rangeCue.enabled = false
	ns.Refresh()
	Check("range popup can be turned off", ns.Display.rangeTotem == nil)
	ns.db.rangeCue.enabled = true
	local wasName = C_Spell.GetSpellName
	C_Spell.GetSpellName = function(id) if id == 5394 then return "Totemic Call" end return wasName(id) end
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-tc", 5394)
	Check("Totemic Call pulls the totems to you -> in range", ns.TotemRange.Far("water", "Poison Cleansing Totem") == false)
	C_Spell.GetSpellName = wasName
	px = 160
	Check("walk off after Totemic Call -> out again", ns.TotemRange.Far("water", "Poison Cleansing Totem") == true)
	px = 100
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-r3", 8166) -- drop it again where it started
	ns.Refresh()
	Check("back in range -> popup gone", ns.Display.rangeTotem == nil)
	px = 130
	Check("distance wins over the buff dot", not ns.TotemRange.Tracks("Grace of Air Totem"))
	-- The game's buff dot lags the totem's pulse: it hides while distance answers.
	local goa = _G.PanicProtocolRange_GraceofAirTotem_player
	IDS["Grace of Air Totem"] = 8835
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-r4", 8835) -- Grace of Air Totem
	ns.HUD.UpdateTimes()
	Check("distance known -> game dot hidden", goa and rawget(goa, "alphaSet") == 0)
	ns.TotemRange.GameDot("Grace of Air Totem", true)
	Check("position hidden -> game dot back", goa and rawget(goa, "alphaSet") == 1)
	-- Yards to each totem, and Totemic Call's reach learned from a refused call (2026-12-21).
	px, py = 100, 0
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-y1", 8166) -- Poison Cleansing Totem at 100,0
	px = 114
	Check("yards: 14 from the totem", math.floor(ns.TotemRange.Distance("water", "Poison Cleansing Totem") + 0.5) == 14)
	local pct
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.options and icon.options[1] == "Poison Cleansing Totem" then pct = icon end
	end
	ns.db.callRange = nil
	if pct then
		ns.HUD.ShowYards(pct, "Poison Cleansing Totem")
		Check("yards under the strip: 14y, white before the reach is known", pct.yardsShown == "14y"
			and pct.yardsTint == "plain")
	end
	C_Spell.GetSpellName = function(id) if id == 5394 then return "Totemic Call" end return wasName(id) end
	px = 140 -- 40 yards off (the farthest totem decides)
	local far = ns.TotemRange.Farthest()
	Fire("UNIT_SPELLCAST_FAILED", "player", "cast-tcf", 5394)
	Fire("UI_ERROR_MESSAGE", 50, "Out of range.")
	Check("refused Totemic Call + range error: reach learned from the farthest totem",
		ns.db.callRange == math.floor(far) or print_real(tostring(ns.db.callRange) .. " " .. tostring(far)))
	local learned = ns.db.callRange
	Fire("UI_ERROR_MESSAGE", 50, "Out of range.") -- a shock out of range, no Totemic Call: nothing new
	Check("a range error alone teaches nothing", ns.db.callRange == learned)
	if pct and learned and learned > 20 then
		px = 100 + learned - 2 -- just inside the reach from the water totem
		ns.HUD.ShowYards(pct, "Poison Cleansing Totem")
		Check("near the reach: orange", pct.yardsTint == "near")
		px = 100 + learned + 3
		ns.HUD.ShowYards(pct, "Poison Cleansing Totem")
		Check("past the reach: red", pct.yardsTint == "past")
	end
	ns.TotemRange.LearnCallWorked(learned + 6)
	Check("a call that works from farther out raises the reach", ns.db.callRange == learned + 6)
	ns.db.hud.yards = false
	if pct then
		ns.HUD.ShowYards(pct, "Poison Cleansing Totem")
		Check("yards can be turned off", pct.yardsShown == nil)
	end
	ns.db.hud.yards = true
	C_Spell.GetSpellName = wasName
	ns.db.callRange = nil
	UnitPosition = nil
	Check("position hidden -> cannot tell", ns.TotemRange.Far("water", "Poison Cleansing Totem") == nil)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.Refresh()
end
-- Maelstrom Weapon: 5 stacks pops up Lightning Bolt (buff out of combat; in combat glow or cast time).
do
	local wasInfo, wasAura = C_Spell.GetSpellInfo, C_UnitAuras.GetPlayerAuraBySpellID
	local stacks, castTime, overlay = 0, 2000, false
	C_Spell.GetSpellInfo = function(name)
		if name == "Lightning Bolt" then return { spellID = 10392, iconID = 136048, name = name, castTime = castTime } end
		return wasInfo(name)
	end
	C_UnitAuras.GetPlayerAuraBySpellID = function(id)
		if id == 408505 then
			if state.combat then return nil end
			return stacks > 0 and { applications = stacks } or nil
		end
		return wasAura(id)
	end
	C_SpellActivationOverlay = { IsSpellOverlayed = function(id) return id == 10392 and overlay end }
	state.combat = false
	stacks = 5
	Check("5 stacks out of combat -> instant bolt", ns.Detect.Maelstrom() == true)
	stacks = 3
	Check("3 stacks -> not yet", ns.Detect.Maelstrom() == false)
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	ns.Refresh()
	Check("in combat, slow bolt -> no popup", not ns.Display.boltUp)
	overlay = true
	ns.Refresh()
	Check("game's proc glow on the bolt -> popup", ns.Display.boltUp)
	overlay = false
	castTime = 0
	ns.Refresh()
	Check("bolt cast time 0 -> popup", ns.Display.boltUp)
	ns.db.bolt.enabled = false
	ns.Refresh()
	Check("bolt popup can be turned off", not ns.Display.boltUp)
	ns.db.bolt.enabled = true
	castTime = 2000
	Fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 10392)
	ns.Refresh()
	Check("glow event on the bolt -> popup", ns.Display.boltUp)
	Fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 10392)
	ns.Refresh()
	Check("glow gone -> popup gone", not ns.Display.boltUp)
	-- Stack count from the cast time: plain cast learned out of combat with no stacks.
	state.combat = false
	stacks, castTime = 0, 2500
	Check("no stacks out of combat", ns.Detect.MaelstromStacks() == 0)
	state.combat = true
	castTime = 1000
	ns.Refresh()
	Check("cast 60% shorter -> 3 stacks, small grey bolt", ns.Detect.MaelstromStacks() == 3
		and ns.Display.boltStacks == 3 and not ns.Display.boltUp)
	castTime = 500
	ns.Refresh()
	Check("4 stacks", ns.Display.boltStacks == 4)
	castTime = 2000
	ns.Refresh()
	Check("1 stack -> hidden", ns.Display.boltStacks == nil)
	castTime = 0
	ns.Refresh()
	Check("instant -> 5, glowing", ns.Display.boltUp and ns.Display.boltStacks == 5)
	castTime = 2000
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.Refresh()
	C_Spell.GetSpellInfo, C_UnitAuras.GetPlayerAuraBySpellID, C_SpellActivationOverlay = wasInfo, wasAura, nil
end
-- Immune monsters: the HUD swaps Earth Shock for Frost Shock.
do
	local wasPlayer, wasName, wasGUID, wasTarget = UnitIsPlayer, UnitName, UnitGUID, state.target
	state.target = true
	UnitIsPlayer = function() return false end
	local name, guid = "Magma Elemental", "Creature-0-3110-0-8476-5855-0000AAAA"
	UnitName = function(u) if u == "target" then return name end return "Rat" end
	UnitGUID = function(u) if u == "target" then return guid end end
	local p = ns.Matchup.Current()
	local function Has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end
	Check("premade list: Magma Elemental (5855) -> Frost Shock instead of Earth Shock",
		Has(p.priority, "Frost Shock") and not Has(p.priority, "Earth Shock") and not Has(p.offense, "Earth Shock"))
	SlashCmdList.PANICPROTOCOL("immune clear")
	Check("/panic immune clear beats the premade list", Has(ns.Matchup.Current().priority, "Earth Shock"))
	ns.db.immune["npc:5855"] = nil
	name, guid = "Fire Elemental", "Creature-0-3110-0-8476-575-0000CCCC"
	p = ns.Matchup.Current()
	Check("Fire Elemental (575) -> no Flame Shock", not Has(p.offense, "Flame Shock") and Has(p.offense, "Earth Shock"))
	name, guid = "Cave Bear", "Creature-0-3110-0-8476-1130-0000BBBB"
	p = ns.Matchup.Current()
	Check("normal monster -> Earth Shock stays", Has(p.priority, "Earth Shock"))
	SlashCmdList.PANICPROTOCOL("immune nature")
	p = ns.Matchup.Current()
	Check("/panic immune nature -> swapped for that monster", Has(p.priority, "Frost Shock")
		and not Has(p.priority, "Earth Shock") and ns.db.immune["npc:1130"].nature)
	SlashCmdList.PANICPROTOCOL("immune clear")
	Check("/panic immune clear -> back", Has(ns.Matchup.Current().priority, "Earth Shock"))
	local wasAfter = C_Timer.After
	C_Timer.After = function(_, fn) fn() end
	Fire("UNIT_COMBAT", "target", "WOUND", "", 120, 16)
	Fire("UNIT_COMBAT", "target", "IMMUNE", "", 0, 16)
	Check("frost hit + Immune (the slow) -> not learned", not (ns.db.immune["npc:1130"] and ns.db.immune["npc:1130"].frost))
	Fire("UNIT_COMBAT", "target", "IMMUNE", "", 0, 4)
	p = ns.Matchup.Current()
	Check("game reports IMMUNE (fire) -> learned", ns.db.immune["npc:1130"] and ns.db.immune["npc:1130"].fire
		and not Has(p.offense, "Flame Shock"))
	Check("learning goes to the log", ns.db.log[#ns.db.log]:find("immune to fire") ~= nil)
	table.remove(ns.db.log)
	Fire("UNIT_COMBAT", "target", "WOUND", "", 80, 4)
	Check("fire damage lands later -> mark taken back", not ns.db.immune["npc:1130"].fire)
	table.remove(ns.db.log)
	ns.db.immune["npc:1130"] = nil
	C_Timer.After = wasAfter
	UnitIsPlayer, UnitName, UnitGUID, state.target = wasPlayer, wasName, wasGUID, wasTarget
end
-- What monsters do (MobData.lua): totems, shocks and plan follow it; fights teach more.
do
	local wasPlayer, wasName, wasGUID, wasTarget = UnitIsPlayer, UnitName, UnitGUID, state.target
	state.target = true
	UnitIsPlayer = function() return false end
	local name, guid = "Scarlet Abbot", "Creature-0-3110-0-8476-4303-0000AAAA"
	UnitName = function(u) if u == "target" then return name end return "Rat" end
	UnitGUID = function(u) if u == "target" then return guid end end
	local function Has(list, x) for _, v in ipairs(list or {}) do if v == x then return true end end return false end
	local p, key = ns.Matchup.Current()
	Check("healer monster (Scarlet Abbot) -> caster matchup", key == "CASTER")
	Check("healer: Earth Shock kept out of the order (saved for the heal)", not Has(p.priority, "Earth Shock"))
	Check("buffs itself -> Purge on the bar", Has(p.offense, "Purge"))
	Check("runs when low -> said in the plan", p.plan:find("Runs when low") ~= nil)
	state.known["Tremor Totem"], IDS["Tremor Totem"] = true, 8143
	name, guid = "Fear caster", "Creature-0-3110-0-8476-16451-0000AAAA"
	p, key = ns.Matchup.Current()
	Check("fear monster -> Tremor Totem first", p.totems[1] == "Tremor Totem")
	Check("fear monster -> drop it before anything else", p.priority[1] == "totem1")
	local advice = ns.Matchup.Advice(key, nil, p)
	Check("fear monster -> Tremor tops the advice", advice[1] == "Tremor Totem")
	local t = ns.Matchup.ReadTarget()
	ns.Matchup.Learn(t, "fear", false)
	p = ns.Matchup.Current()
	Check("your fights win over the list (no fear seen) -> no Tremor", p.totems[1] ~= "Tremor Totem")
	ns.Matchup.ForgetTraits(t)
	name, guid = "Boss", "Creature-0-3110-0-8476-16775-0000AAAA"
	p = ns.Matchup.Current()
	Check("can't be interrupted -> flagged", p.noInterrupt == true and p.plan:find("interrupted") ~= nil)
	-- Fire hitting you three times in a fight marks the monster as a fire caster.
	name, guid = "Cave Bear", "Creature-0-3110-0-8476-1130-0000BBBB"
	for _ = 1, 3 do
		Fire("UNIT_COMBAT", "player", "WOUND", "", 50, 4)
	end
	local traits = ns.Matchup.Traits(ns.Matchup.ReadTarget())
	Check("3 fire hits on you -> learned it casts fire", traits and traits.fire == true)
	Check("learning goes to the log", ns.db.log[#ns.db.log]:find("hits with fire") ~= nil)
	table.remove(ns.db.log)
	ns.db.traits["npc:1130"] = nil
	Fire("PLAYER_REGEN_ENABLED")
	-- Dungeons: what their monsters often do counts too.
	_G.GetInstanceInfo = function() return "Blackrock Depths", "party", 1, "", 5, 0, false, 230 end
	traits = ns.Matchup.Traits(ns.Matchup.ReadTarget())
	Check("in Blackrock Depths -> fire is common there", traits and Has(traits.area, "fire"))
	state.known["Fire Resistance Totem"], IDS["Fire Resistance Totem"] = true, 8184
	p = ns.Matchup.Current()
	Check("in Blackrock Depths -> Fire Resistance Totem in the four", Has(p.totems, "Fire Resistance Totem"))
	_G.GetInstanceInfo = nil
	ns.db.hud.mobData = false
	Check("monster data can be turned off", ns.Matchup.Traits(ns.Matchup.ReadTarget()) == nil)
	ns.db.hud.mobData = true
	state.known["Tremor Totem"], state.known["Fire Resistance Totem"] = nil, nil
	UnitIsPlayer, UnitName, UnitGUID, state.target = wasPlayer, wasName, wasGUID, wasTarget
end
-- Preview: a monster's threat icons in the header.
do
	ns.Display.Show("threats")
	local shown = 0
	for _, f in ipairs(ns.HUD.parts and ns.HUD.parts.threats or {}) do
		if f.shown then
			shown = shown + 1
		end
	end
	Check("threat preview: icons for what it does", shown == 3)
	ns.Display.Show("threats")
end
-- The game's stun alert: draggable while unlocked, put back where you left it.
do
	local loc = CreateFrame("Frame", "LossOfControlFrame")
	_G.LossOfControlFrame = loc
	ns.db.alert.point = { "TOP", "TOP", 0, -100 }
	ns.AlertMover.Apply()
	Check("stun alert moved to your spot", ns.AlertMover.moved == true)
	ns.Display.SetUnlocked(true)
	Check("unlocked: stun alert drag box shows", _G.PanicProtocolAlertMover and _G.PanicProtocolAlertMover.shown)
	ns.Display.SetUnlocked(false)
	Check("locked: drag box gone", not _G.PanicProtocolAlertMover.shown)
	ns.AlertMover.Reset()
	Check("reset: back to the game's spot", ns.db.alert.point == nil and not ns.AlertMover.moved)
end
-- Low health cue: the game's curves decide (health is secret in combat).
do
	local hp = 0.8
	local function Curve(color)
		local c = { points = {} }
		function c:SetType(t) self.step = t == "step" end
		function c:AddPoint(x, y) self.points[#self.points + 1] = { x, y } end
		function c:Evaluate(x)
			local best = self.points[1][2]
			for _, p in ipairs(self.points) do
				if p[1] <= x then best = p[2] end
			end
			if not color and not self.step and #self.points == 2 then
				return x * 100
			end
			return best
		end
		return c
	end
	C_CurveUtil = { CreateColorCurve = function() return Curve(true) end, CreateCurve = function() return Curve(false) end }
	Enum.LuaCurveType = { Step = "step", Linear = "linear" }
	_G.CreateColor = function(r, g, b, a)
		return { r = r, g = g, b = b, a = a, GetRGBA = function(self) return self.r, self.g, self.b, self.a end }
	end
	_G.UnitHealthPercent = function(_, _, curve) return curve:Evaluate(hp) end
	local wasCombat = state.combat
	state.combat = true -- health is secret: the curves decide
	ns.HealthCue.Apply()
	ns.HealthCue.Refresh()
	local frame = _G.PanicProtocolHealth
	local function IconAlpha() return ns.HealthCue.iconAlpha end
	Check("health cue built", frame ~= nil)
	Check("80% health -> icon invisible", IconAlpha() == 0)
	hp = 0.3
	ns.HealthCue.Refresh()
	Check("30% health -> icon shows", IconAlpha() == 1)
	hp = 0.6
	ns.HealthCue.Refresh()
	Check("healed back to 60% mid-fight -> gone", IconAlpha() == 0)
	-- Out of combat the plain numbers decide: gone after the fight unless asked for.
	state.combat = false
	_G.UnitHealth, _G.UnitHealthMax = function() return 30 end, function() return 100 end
	ns.HealthCue.Refresh()
	Check("after the fight at 30% -> gone (default)", IconAlpha() == 0)
	ns.db.health.outOfCombat = true
	ns.HealthCue.Refresh()
	Check("after the fight at 30%, out of combat on -> shows", IconAlpha() == 1)
	_G.UnitHealth = function() return 80 end
	ns.HealthCue.Refresh()
	Check("healed to 80% -> gone", IconAlpha() == 0)
	ns.db.health.outOfCombat = false
	_G.UnitHealth, _G.UnitHealthMax = nil, nil
	state.combat = wasCombat
	ns.Display.Show("health")
	Check("low health preview", ns.HealthCue.Previewing())
	ns.Display.Show("health")
	Check("preview closes", not ns.HealthCue.Previewing())
	ns.Display.SetUnlocked(true)
	Check("unlocked: health cue draggable", ns.HealthCue.Previewing())
	ns.Display.SetUnlocked(false)
	Check("locked: back to live", not ns.HealthCue.Previewing())
	_G.UnitHealthPercent, C_CurveUtil = nil, nil
end
-- Totemic Call sits at the HUD's bottom right when you know it.
do
	state.known["Totemic Call"] = true
	ns.HUD.Relayout()
	local found
	for _, icon in ipairs(ns.HUD.tiles.survival) do
		if icon.spell == "Totemic Call" and icon.frame.shown then
			found = icon
		end
	end
	Check("Totemic Call tile in the dock", found ~= nil)
	ns.db.hud.recall = false
	ns.HUD.Relayout()
	local still = false
	for _, icon in ipairs(ns.HUD.tiles.survival) do
		still = still or (icon.spell == "Totemic Call" and icon.frame.shown)
	end
	Check("Totemic Call tile can be turned off", not still)
	ns.db.hud.recall = true
	state.known["Totemic Call"] = nil
	ns.HUD.Relayout()
end
-- Early weapon reminder: out of combat, inside the chosen minutes.
do
	local mh2 = _G.PanicProtocolReminder_main
	local wasImbued = imbued
	ns.Reminders.HideAll()
	imbued, imbueLeft, state.combat = true, 400000, false
	ns.Refresh()
	Check("6:40 left, 5 minute lead -> quiet", not mh2.shown)
	imbueLeft = 200000
	ns.Refresh()
	Check("3:20 left -> early popup", mh2.shown)
	state.combat = true
	ns.Reminders.HideAll()
	ns.Refresh()
	Check("never early in a fight", not mh2.shown)
	state.combat = false
	ns.db.weapon.earlyMinutes = 10
	imbueLeft = 400000
	ns.Refresh()
	Check("10 minute lead catches 6:40", mh2.shown)
	ns.db.weapon.early = false
	ns.Reminders.HideAll()
	ns.Refresh()
	Check("early reminder off -> quiet", not mh2.shown)
	ns.db.weapon.early, ns.db.weapon.earlyMinutes, imbued, imbueLeft = true, 5, wasImbued, 500000
	ns.Reminders.HideAll()
	ns.Refresh()
end
Check("mouseover macro names its spell", ns.Keybinds.MacroSpell("#showtooltip\n/cast [@mouseover,harm,nodead][] Earth Shock(Rank 7)") == "Earth Shock")
Check("macro with no cast names nothing", ns.Keybinds.MacroSpell("/say hi") == nil)
-- Preview scenes: each one goes up and closes cleanly, without a fight.
do
	state.combat = false
	for _, s in ipairs(ns.Display.SCENES) do
		local up = ns.Display.Show(s.key)
		Check("preview " .. s.key .. " goes up", up == true and ns.Display.ShownScene() == s.key
			and _G.PanicProtocolHUD.shown)
	end
	ns.Display.Show("storm")
	Check("Stormstrike landed: Earth Shock is the one glow", ns.HUD.NextUp().name == "Earth Shock")
	local ss
	for _, icon in ipairs(ns.HUD.tiles.offense) do
		if icon.spell == "Stormstrike" then ss = icon end
	end
	Check("Stormstrike landed: Stormstrike cooling with its time", ss and ss.busy and ss.timeShown == "6")
	Check("Stormstrike cue shows in that preview", _G.PanicProtocolStorm.shown)
	ns.Display.Show("totems")
	local far
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.far then far = icon end
	end
	Check("Totems down: one tile shows you walked out", far ~= nil and far.timeShown ~= nil)
	ns.Display.Show("group")
	Check("Group fight: both enemies in the roster", M.RosterClasses().PRIEST == 1)
	Check("same button again closes it", ns.Display.Show("group") == false and not ns.Display.Testing())
	Check("closing takes the fake enemies back", M.roster["Preview-1"] == nil and M.roster["Preview-2"] == nil)
	Check("closing takes the fake totems back", M.preview == nil)
	SlashCmdList.PANICPROTOCOL("test storm")
	Check("/panic test storm", ns.Display.ShownScene() == "storm")
	SlashCmdList.PANICPROTOCOL("clear")
	Check("/panic clear closes a scene", not ns.Display.Testing())
end
-- Jumped right after a fight, nobody targeted: the full grid, since who it is comes later.
do
	local wasPlayer, wasTarget, wasClick = UnitIsPlayer, state.target, ns.db.hud.clickable
	UnitIsPlayer = function() return false end
	ns.db.hud.clickable = true
	ns.versus = nil
	state.combat, state.target = false, false
	Fire("PLAYER_REGEN_ENABLED")
	ns.Refresh()
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	ns.Refresh()
	local T = ns.HUD.tiles.totems
	Check("ambush with no target: every totem gets a spot", T[5] and T[5].frame.shown and T[5].options ~= nil)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	UnitIsPlayer, state.target, ns.db.hud.clickable = wasPlayer, wasTarget, wasClick
	ns.Refresh()
end
-- Spare totems in every fight, in a group of their own (asked 2026-12-11).
do
	local wasPlayer, wasClick = UnitIsPlayer, ns.db.hud.clickable
	UnitIsPlayer = function() return false end
	ns.db.hud.clickable = true
	ns.versus = nil
	state.combat, state.target = false, true
	Fire("PLAYER_REGEN_ENABLED")
	ns.Refresh()
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	ns.Refresh()
	local spare
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.spareIndex and icon.frame.shown then spare = icon end
	end
	Check("monster fight: spare totems laid out", spare ~= nil)
	Check("spare totems sit in their own group", ns.HUD.SpareGroup())
	-- A spare totem you put down greys the main totem of its element.
	local main
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if not icon.spot and icon.element == spare.element and icon.frame.shown then main = icon end
	end
	if main then
		local wasDropped = ns.Matchup.dropped[spare.element]
		ns.Matchup.dropped[spare.element] = spare.options[1]
		ns.Refresh()
		Check("a spare totem put down: the main totem of its element greys", main.outranked == true)
		ns.Matchup.dropped[spare.element] = main.options[1]
		ns.Refresh()
		Check("the main totem put down: it is not greyed as outranked", main.outranked == nil)
		ns.Matchup.dropped[spare.element] = wasDropped
		ns.Refresh()
	else
		Check("monster fight: a main totem shares the spare's element", false)
	end
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	SlashCmdList.PANICPROTOCOL("unlock")
	local shownSpare
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.spareIndex and icon.frame.shown then shownSpare = icon end
	end
	Check("unlocked: spare totems show, to place their group", shownSpare ~= nil)
	SlashCmdList.PANICPROTOCOL("lock")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	UnitIsPlayer, ns.db.hud.clickable = wasPlayer, wasClick
	ns.Refresh()
end
-- Racial: lights up against an enemy player when ready (asked 2026-12-11).
do
	state.combat = false
	state.known["Blood Fury"] = true
	local wasPlayer = UnitIsPlayer
	UnitIsPlayer = function() return true end
	ns.versus = nil
	state.target = true
	ns.HUD.Relayout()
	ns.Refresh()
	local racial
	for _, icon in ipairs(ns.HUD.tiles.survival) do
		if icon.racial and icon.frame.shown then racial = icon end
	end
	Check("racial tile laid out", racial ~= nil and racial.spell == "Blood Fury")
	Check("racial lights up against an enemy player", racial and racial.lit == true)
	UnitIsPlayer = function() return false end
	ns.Refresh()
	Check("racial stays quiet against a monster", racial and racial.lit == false)
	UnitIsPlayer = wasPlayer
	state.known["Blood Fury"] = nil
	ns.HUD.Relayout()
	ns.Refresh()
end
-- Out of range popup counts down to Totemic Call.
do
	state.combat = false
	ns.Display.Show("everything")
	Check("range popup shows the Totemic Call countdown", ns.Display.callShown == "12")
	ns.Display.Show("everything")
end
-- Maelstrom Weapon: a countdown from the last new stack.
do
	local was = ns.Detect.MaelstromStacks
	local n = 3
	ns.Detect.MaelstromStacks = function() return n end
	state.combat = true
	ns.Display.RefreshBolt(true)
	Check("Maelstrom countdown starts at 30", ns.Display.boltLeft == "30")
	state.now = state.now + 10
	ns.Display.RefreshBolt(true)
	Check("Maelstrom countdown runs down", ns.Display.boltLeft == "20")
	n = 4
	ns.Display.RefreshBolt(true)
	Check("a new stack starts it over", ns.Display.boltLeft == "30")
	n = 0
	ns.Display.RefreshBolt(true)
	Check("no stacks, no countdown", ns.Display.boltLeft == nil)
	ns.Detect.MaelstromStacks = was
	state.combat = false
end
-- Totem picker (replaces TotemTimers): element buttons, flyouts, pins, times; secure parts out of combat.
do
	local P = ns.TotemPicker
	state.combat = false
	IDS["Stoneclaw Totem"], IDS["Earthbind Totem"], IDS["Searing Totem"] = 6390, 2484, 3599
	state.known["Stoneclaw Totem"], state.known["Earthbind Totem"], state.known["Searing Totem"] = true, true, true
	P.Rebuild()
	local match = true
	for _, e in ipairs({ "earth", "fire", "water", "air" }) do
		match = match and (P.mains[e].shown == (#P.KnownTotems(e) > 0))
	end
	Check("picker: a button for each element you know a totem of", match and P.mains.earth.shown
		and P.mains.fire.shown)
	Check("picker: earth flyout lists the earth totems you know", #P.KnownTotems("earth") == 2)
	Check("picker: Stoneclaw and Earthbind pinned", P.pins[1].shown and P.State(P.pins[1]).totem == "Stoneclaw Totem"
		and P.pins[2].shown and P.State(P.pins[2]).totem == "Earthbind Totem")
	Check("picker: bar is up", _G.PanicProtocolPicker.shown)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-p1", 2484)
	P.Refresh()
	Check("picker: Earthbind pin shows its time", P.State(P.pins[2]).timeShown == "45")
	Check("picker: Stoneclaw pin shows no time (Earthbind stands)", P.State(P.pins[1]).timeShown == nil)
	Check("picker: earth button shows the time of what stands", P.State(P.mains.earth).timeShown == "45")
	state.combat = true
	ns.db.picker.pins[2] = false
	P.Rebuild()
	Check("picker: in a fight a rebuild waits", P.Pending() and P.pins[2].shown)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("picker: after the fight the pin is gone", not P.Pending() and not P.pins[2].shown)
	Check("picker: earth face follows the totem you dropped", P.State(P.mains.earth).totem == "Earthbind Totem")
	ns.db.picker.pins[2] = "Earthbind Totem"
	ns.db.picker.enabled = false
	P.Rebuild()
	Check("picker: off hides the bar", not _G.PanicProtocolPicker.shown)
	ns.db.picker.enabled = true
	P.Rebuild()
	-- The lock beside the bar keeps every flyout open (out of combat it shows them at once).
	Check("picker: the lock sits beside the bar, flyouts closed", P.lock.shown and not P.flyouts.earth.shown)
	ns.db.picker.keepOpen = true
	P.Rebuild()
	Check("picker: locked open: the earth flyout shows and stays", P.flyouts.earth.shown
		and P.flyouts.earth:GetAttribute("pinned") == true and P.lock:GetAttribute("open") == true)
	ns.db.picker.keepOpen = false
	P.Rebuild()
	Check("picker: unlocked: flyouts closed again", not P.flyouts.earth.shown
		and P.flyouts.earth:GetAttribute("pinned") == false)
	Check("picker: time text", P.TimeText(287) == "4:47" and P.TimeText(9.2) == "10" and P.TimeText(nil) == "")
end
-- Reset page: the settings a page shows go back to default (also those saved in another part of
-- the settings), what the addon learned and other pages stay, and Undo brings them back.
do
	local db = ns.db
	db.hud.bars, db.hud.size, db.health.threshold = false, 44, 30
	db.shield.dock, db.shield.outOfCombat = true, true
	db.totemDurations["Searing Totem"] = 55
	db.matchups.MAGE = { plan = "mine" }
	ns.Options.Open("hud")
	local win = ns.Options.window()
	local b = win.resetButton
	Check("reset: the HUD page has a Reset page button", b and b.shown ~= false and b.label.text == "Reset page")
	b.scripts.OnClick(b)
	Check("reset: the HUD page's settings are back", db.hud.bars == true)
	Check("reset: other pages stay", db.health.threshold == 30 and db.shield.outOfCombat == true)
	Check("reset: learned data and matchups stay", db.totemDurations["Searing Totem"] == 55
		and db.matchups.MAGE.plan == "mine")
	Check("reset: the button offers Undo", b.label.text == "Undo")
	b.scripts.OnClick(b)
	Check("reset: Undo brings them back", db.hud.bars == false)
	ns.Options.Open("health")
	b.scripts.OnClick(b)
	Check("reset: the health page resets its own part", db.health.threshold == 50 and db.hud.bars == false)
	ns.Options.Open("matchups")
	Check("reset: Matchups has no Reset page (it has Reset this class)", b.shown == false)
	ns.Options.Open("general")
	local locked = db.locked
	db.scale, db.gridSize = 1.5, 16
	b.scripts.OnClick(b)
	Check("reset: General", db.scale == 1 and db.gridSize == 8 and db.locked == locked)
	db.hud.bars, db.hud.size, db.shield.dock, db.shield.outOfCombat = true, 36, false, false
	db.totemDurations["Searing Totem"], db.matchups.MAGE = nil, nil
	ns.Options.ApplyAll()
	win:Close()
end
-- Four totems button: /castsequence of the HUD's four, in order.
do
	local P = ns.TotemPicker
	state.combat = false
	ns.HUD.advice = { "Searing Totem", "Stoneclaw Totem", "Earthbind Totem" }
	P.RefreshSequence()
	Check("four totems button: castsequence in the recommended order",
		P.seqMacro == "/castsequence reset=30/combat Searing Totem, Stoneclaw Totem, Earthbind Totem")
	local wasUp = ns.HUD.Up
	ns.HUD.Up = function() return false end
	P.RefreshSequence()
	Check("four totems button hides with the HUD", not _G.PanicProtocolTotemSequence.shown)
	ns.HUD.Up = function() return true end
	P.RefreshSequence()
	Check("four totems button is up with the HUD", _G.PanicProtocolTotemSequence.shown)
	ns.HUD.Up = wasUp
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-s1", 3599)
	Check("its face moves to the next totem", P.State(_G.PanicProtocolTotemSequence).totem == "Stoneclaw Totem")
	-- Searing pulls the mob: the fight starts mid-sequence and the face keeps its place.
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	Check("a fight starting mid-sequence keeps the face's place", P.State(_G.PanicProtocolTotemSequence).totem == "Stoneclaw Totem")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-s2", 6390)
	Check("and it moves on with the next drop", P.State(_G.PanicProtocolTotemSequence).totem == "Earthbind Totem")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-s3", 3599)
	Check("a drop out of order finds its place", P.State(_G.PanicProtocolTotemSequence).totem == "Stoneclaw Totem")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.HUD.advice = { "Searing Totem", "Stoneclaw Totem", "Earthbind Totem" } -- (the fight's own refresh moved it)
	P.RefreshSequence()
	Check("leaving the fight starts it over", P.State(_G.PanicProtocolTotemSequence).totem == "Searing Totem")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-s4", 3599)
	ns.HUD.advice = { "Stoneclaw Totem", "Searing Totem", "Earthbind Totem" }
	P.RefreshSequence()
	Check("mid-sequence the list holds when the advice moves", P.seqList[1] == "Searing Totem")
	state.now = state.now + 31
	P.RefreshSequence()
	Check("30 s without a press: it follows the advice again", P.seqList[1] == "Stoneclaw Totem")
	state.combat = true
	ns.HUD.advice = { "Earthbind Totem" }
	P.RefreshSequence()
	Check("in a fight the macro holds", P.seqList[1] == "Stoneclaw Totem")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.HUD.advice = { "Earthbind Totem" }
	P.RefreshSequence()
	Check("after the fight it follows the advice", P.seqList[1] == "Earthbind Totem" and P.seqList[2] == nil)
	ns.db.picker.sequence = false
	P.RefreshSequence()
	Check("four totems button off hides it", not _G.PanicProtocolTotemSequence.shown)
	local swept = false
	for _, icon in ipairs(ns.icons) do
		if icon.frame == _G.PanicProtocolTotemSequence then swept = icon.gcd ~= nil end
	end
	Check("four totems button gets the global cooldown sweep", swept)
	-- The picker keeps its tooltips while the HUD has them off.
	do
		local shown = 0
		local tip = _G.GameTooltip
		local wasShow = tip and tip.Show
		if tip then tip.Show = function() shown = shown + 1 end end
		ns.db.tooltips = false
		local enter = _G.PanicProtocolPickerPin1 and _G.PanicProtocolPickerPin1:GetScript("OnEnter")
		if enter then enter(_G.PanicProtocolPickerPin1) end
		Check("picker tooltips work with HUD tooltips off", enter == nil or shown > 0)
		ns.db.tooltips = true
		if tip then tip.Show = wasShow end
	end
	-- The global cooldown a totem triggers is learned where it reads and used in a fight.
	do
		local was = C_Spell.GetSpellCooldown
		state.now = state.now + 5
		C_Spell.GetSpellCooldown = function() return { startTime = state.now, duration = 1, isActive = true } end
		ns.SweepGCD(IDS["Searing Totem"])
		C_Spell.GetSpellCooldown = was
		Check("totem GCD learned out of combat", ns.db.gcdLengths and ns.db.gcdLengths["Searing Totem"] == 1)
		Check("one totem teaches every totem", ns.db.gcdLengths["(any totem)"] == 1)
	end
	-- The game's own totem bar is parked while PanicProtocol is on, and given back when turned off.
	local parent = { name = "UIParent" }
	local gameBar = { p = parent }
	function gameBar:SetParent(x) self.p = x end
	function gameBar:GetParent() return self.p end
	function gameBar:Show() self.shownAgain = true end
	_G.MultiCastActionBarFrame = gameBar
	ns.TotemPicker.ApplyGameBar()
	Check("game totem bar parked by default", gameBar.p ~= parent)
	ns.db.hideGameTotemBar = false
	ns.TotemPicker.ApplyGameBar()
	Check("game totem bar back when the option is off", gameBar.p == parent and gameBar.shownAgain)
	ns.db.hideGameTotemBar = true
	_G.MultiCastActionBarFrame = nil
	-- Both on-use trinkets get a tile; only the PvP one glows while you are held.
	do
		local wasID, wasItem = GetInventoryItemID, C_Item
		GetInventoryItemID = function(_, slot) return slot == 13 and 18853 or slot == 14 and 11122 or nil end
		C_Item = setmetatable({
			GetItemSpell = function() return "Use" end,
			GetItemNameByID = function(id) return id == 18853 and "Insignia of the Horde" or "Carrot on a Stick" end,
		}, { __index = wasItem or {} })
		ns.HUD.Preview(nil, "ROGUE")
		local slots = {}
		for _, icon in ipairs(ns.HUD.tiles.survival) do
			if icon.trinketSlot and icon.frame.shown then slots[#slots + 1] = icon end
		end
		Check("both trinkets show", #slots == 2 and slots[1].trinketSlot == 13 and slots[2].trinketSlot == 14)
		Check("only the PvP trinket answers a stun", slots[1] and slots[1].breaksCC == true and slots[2].breaksCC == false)
		ns.HUD.EndPreview()
		GetInventoryItemID, C_Item = wasID, wasItem
	end
	-- A totem with a cooldown of its own (Grounding) shows it on its tile.
	ns.HUD.Preview(nil, "MAGE", { cooling = { ["Grounding Totem"] = 12 } })
	local ground
	for _, icon in ipairs(ns.HUD.tiles.totems) do
		if icon.element and icon.options[1] == "Grounding Totem" and icon.frame.shown then ground = icon end
	end
	Check("Grounding cooling: tile grey with its time", ground and ground.busy and ground.timeShown == "12")
	ns.HUD.EndPreview()
	ns.db.picker.sequence = true
end
do
	-- EllesmereUI's unlock mode unlocks and relocks the pieces; a hand unlock stays.
	ns.db.locked = true
	ns.Options.EllesmereUnlock(true)
	Check("EllesmereUI unlock opens ours", ns.db.locked == false)
	ns.Options.EllesmereUnlock(false)
	Check("EllesmereUI close locks ours", ns.db.locked == true)
	ns.Display.SetUnlocked(true)
	ns.Options.EllesmereUnlock(true)
	ns.Options.EllesmereUnlock(false)
	Check("hand unlock stays after EllesmereUI closes", ns.db.locked == false)
	ns.Display.SetUnlocked(false)
end
do
	-- A fight starting while unlocked locks everything first, so the bars are clickable.
	ns.Display.SetUnlocked(true)
	Check("unlocked before the fight", ns.db.locked == false and ns.HUD.parts.group.scripts.OnDragStart ~= nil)
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	Check("fight start locks the pieces", ns.db.locked == true)
	Check("fight start: totem group no longer drags", ns.HUD.parts.group.scripts.OnDragStart == nil)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("still locked after the fight", ns.db.locked == true)
	-- Opened by EllesmereUI: the fight locks it, EllesmereUI closing later changes nothing.
	ns.Options.EllesmereUnlock(true)
	Fire("PLAYER_REGEN_DISABLED")
	Check("fight locks an EllesmereUI unlock too", ns.db.locked == true)
	ns.Options.EllesmereUnlock(false)
	Check("EllesmereUI closing after the fight leaves it locked", ns.db.locked == true)
end
do
	-- Spec: the spellbook picks the mode, a swap switches it, the setting pins it.
	Check("Stormstrike known: Enhancement", ns.Spec.Mode() == "enh" and ns.Spec.Setting() == "auto")
	local hadSS = state.known["Stormstrike"]
	IDS["Riptide"] = 61295
	state.known["Stormstrike"], state.known["Riptide"] = nil, true
	local wasCombat = state.combat
	state.combat = true
	Fire("SPELLS_CHANGED")
	Check("a swap seen in a fight waits", ns.Spec.Mode() == "enh")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("Riptide without Stormstrike: Restoration", ns.Spec.Resto())
	Check("healer mode: Water Shield is the shield", ns.Detect.ShieldKey() == "water")
	do
		local had, hadLS = ns.db.shieldBySpec, state.known["Lightning Shield"]
		state.known["Lightning Shield"] = true
		ns.db.shieldBySpec = nil
		Check("healer mode, nothing remembered: Water Shield", ns.Detect.ShieldKey() == "water")
		ns.Detect.RememberShield("lightning")
		Check("healer mode: the shield you had up last in this spec", ns.Detect.ShieldKey() == "lightning")
		ns.db.shieldBySpec = { enh = "water", resto = "lightning" }
		Check("each spec keeps its own shield", ns.Detect.ShieldKey() == "lightning")
		ns.db.shieldBySpec = { enh = "lightning" }
		Check("Enhancement's shield doesn't carry over to healer mode", ns.Detect.ShieldKey() == "water")
		ns.db.shieldBySpec, state.known["Lightning Shield"] = had, hadLS
	end
	-- Healer weapon popup: out of combat it shows and has a click button; in a fight it is quiet.
	do
		local mhH = _G.PanicProtocolReminder_main
		local wasImbued = imbued
		imbued = false
		ns.Reminders.HideAll()
		ns.Refresh()
		Check("healer: weapon popup out of combat", mhH.shown)
		mhH.GetCenter = function() return 450, 400 end
		ns.Display.SyncClicks(false)
		Check("healer: weapon popup is clickable", _G.PanicProtocolClick_main and _G.PanicProtocolClick_main.shown
			and _G.PanicProtocolClick_main:GetAttribute("spell") == "Windfury Weapon")
		ns.Display.SyncClicks(true)
		Check("healer: no weapon click spot armed for a fight", not _G.PanicProtocolClick_main.shown)
		state.combat = true
		ns.Reminders.HideAll()
		ns.Refresh()
		Check("healer: no weapon popup in a fight", not mhH.shown)
		state.combat = false
		imbued = wasImbued
		ns.Reminders.HideAll()
		ns.Refresh()
		ns.Display.SyncClicks(false)
	end
	-- The healer strip: the HUD is up in a fight with your party's totems and the healer row.
	for _, n in ipairs({ "Mana Spring Totem", "Tranquil Air Totem", "Windfury Totem", "Strength of Earth Totem",
		"Nature's Swiftness", "Mana Tide Totem", "Riptide" }) do
		IDS[n] = IDS[n] or (70000 + #n)
		state.known[n] = true
	end
	local wasClass = UnitClass
	local hadTarget = state.target
	state.target = false -- no enemy targeted: your party's totems
	UnitClass = function(u)
		if u == "party1" then return "Mage", "MAGE" end
		if u:find("^party") then return nil end
		return wasClass(u)
	end
	local _, healKey = ns.Matchup.Current()
	Check("no Warrior or Rogue in the party: caster group", healKey == "HEALCASTER" or print_real(tostring(healKey)))
	do
		local hadTA = state.known["Tranquil Air Totem"]
		state.known["Tranquil Air Totem"] = nil
		IDS["Grace of Air Totem"] = IDS["Grace of Air Totem"] or 70999
		state.known["Grace of Air Totem"] = true
		local cp = ns.Matchup.Current()
		local adv = ns.Matchup.Advice("HEALCASTER", nil, cp)
		Check("caster group without Tranquil Air: four totems, Grace of Air for air",
			table.concat(adv, ",") == "Mana Spring Totem,Strength of Earth Totem,Grace of Air Totem,Searing Totem"
			or print_real(table.concat(adv, ",")))
		-- Another Shaman in the party keeps Grace of Air up: left out, Windfury takes air.
		IDS["Windfury Totem"] = IDS["Windfury Totem"] or 10614
		local hadWF = state.known["Windfury Totem"]
		state.known["Windfury Totem"] = true
		ns.Matchup.SetCovered("Grace of Air Totem", true)
		local adv2 = ns.Matchup.Advice("HEALCASTER", nil, ns.Matchup.Current())
		Check("Grace of Air covered by the party: Windfury for air",
			table.concat(adv2, ","):find("Windfury Totem", 1, true) ~= nil
			and not table.concat(adv2, ","):find("Grace of Air", 1, true) or print_real(table.concat(adv2, ",")))
		Check("covered totem reads as covered", ns.Matchup.IsCovered("Grace of Air Totem") == true)
		ns.HUD.Refresh(false)
		local seqNames = table.concat(ns.TotemPicker.SequenceTotems(), ",")
		Check("covered totem left out of the four-totems rotation",
			not seqNames:find("Grace of Air", 1, true) or print_real(seqNames))
		local staleAdvice = ns.HUD.advice
		ns.HUD.advice = { "Grace of Air Totem", "Mana Spring Totem" }
		Check("stale advice: covered totem still left out",
			table.concat(ns.TotemPicker.SequenceTotems(), ",") == "Mana Spring Totem")
		ns.HUD.advice = staleAdvice
		ns.HUD.ToggleCovered("Grace of Air Totem")
		Check("toggle again: not covered", ns.Matchup.IsCovered("Grace of Air Totem") == false)
		ns.HUD.ToggleCovered("Grace of Air Totem")
		local wasIn = IsInGroup
		IsInGroup = function() return false end
		Check("left the group: the mark goes", ns.Matchup.CheckCovered() == true and next(ns.Matchup.covered) == nil)
		IsInGroup = wasIn
		state.known["Windfury Totem"] = hadWF
		state.known["Tranquil Air Totem"], state.known["Grace of Air Totem"] = hadTA, nil
	end
	UnitClass = function(u)
		if u == "party2" then return "Warrior", "WARRIOR" end
		if u:find("^party") then return nil end
		return wasClass(u)
	end
	local healProfile
	healProfile, healKey = ns.Matchup.Current()
	Check("a Warrior in the party: melee group", healKey == "HEALMELEE")
	local advice = ns.Matchup.Advice(healKey, nil, healProfile)
	Check("melee group totems: Windfury, Strength of Earth, Mana Spring, Searing",
		table.concat(advice, ",") == "Windfury Totem,Strength of Earth Totem,Mana Spring Totem,Searing Totem"
		or print_real(table.concat(advice, ",")))
	-- An enemy targeted: its matchup's totems first, then the party's for open elements.
	do
		state.target = true
		local wasPlayer, wasAttack, wasDead = UnitIsPlayer, UnitCanAttack, UnitIsDead
		UnitIsPlayer, UnitCanAttack, UnitIsDead = function() return true end, function() return true end,
			function() return false end
		local partyClass = UnitClass
		UnitClass = function(u)
			if u == "target" then return "Warlock", "WARLOCK" end
			return partyClass(u)
		end
		for _, n in ipairs({ "Tremor Totem", "Grounding Totem", "Healing Stream Totem" }) do
			IDS[n] = IDS[n] or (71000 + #n)
			state.known[n] = true
		end
		for guid in pairs(ns.Matchup.roster) do ns.Matchup.roster[guid] = nil end -- (earlier fights)
		local p, k = ns.Matchup.Current()
		local adv = ns.Matchup.Advice(k, nil, p)
		Check("healer on a Warlock: still the healer strip", k == "HEALMELEE" and p.heal == true)
		Check("healer on a Warlock: the Warlock answers, then your party's totems, fire too",
			table.concat(adv, ",") == "Tremor Totem,Grounding Totem,Mana Spring Totem,Searing Totem"
			or print_real(table.concat(adv, ",")))
		UnitClass = function(u)
			if u == "target" then return "Bear", "WARRIOR" end
			return partyClass(u)
		end
		UnitIsPlayer = function() return false end
		p, k = ns.Matchup.Current()
		adv = ns.Matchup.Advice(k, nil, p)
		Check("healer on a plain melee monster: your party's totems (Windfury kept, all four)",
			table.concat(adv, ",") == "Windfury Totem,Strength of Earth Totem,Mana Spring Totem,Searing Totem"
			or print_real(table.concat(adv, ",")))
		UnitClass, UnitIsPlayer, UnitCanAttack, UnitIsDead = partyClass, wasPlayer, wasAttack, wasDead
		for _, n in ipairs({ "Tremor Totem", "Grounding Totem", "Healing Stream Totem" }) do
			state.known[n] = nil
		end
		state.target = hadTarget
	end
	ns.HUD.Relayout() -- (the healer spells were learned above)
	ns.Display.Refresh() -- out of combat: the layout may change
	state.combat = true
	Check("healer mode: the strip is up in a fight", ns.HUD.Up() == true)
	ns.Display.Refresh()
	local row = {}
	for _, icon in ipairs(ns.HUD.tiles.offense) do
		if icon.frame.shown and icon.spell then row[#row + 1] = icon.spell end
	end
	Check("healer row: Riptide, Earth Shock, Nature's Swiftness, Mana Tide",
		table.concat(row, ",") == "Riptide,Earth Shock,Nature's Swiftness,Mana Tide Totem" or print_real(table.concat(row, ",")))
	local fire = 0
	for _, icon in ipairs(ns.HUD.tiles.fire) do
		if icon.frame.shown then fire = fire + 1 end
	end
	Check("healer strip: no fire row", fire == 0)
	local up = ns.HUD.NextUp()
	Check("healer strip: the one glow is a missing totem", type(up) == "table" and up.kind == "totem")
	-- A big pull (6+ enemies with nameplates): Nature's Swiftness lights up instead (no alert).
	do
		local wasExists, wasAttack, wasDead = UnitExists, UnitCanAttack, UnitIsDead
		UnitExists = function(u)
			local i = tonumber(tostring(u):match("^nameplate(%d+)$"))
			if i then return i <= 6 end
			return wasExists(u)
		end
		UnitCanAttack = function(_, u)
			if tostring(u):find("^nameplate") then return true end
			return wasAttack and wasAttack(_, u)
		end
		UnitIsDead = function(u)
			if tostring(u):find("^nameplate") then return false end
			return wasDead and wasDead(u)
		end
		state.now = state.now + 1
		ns.Refresh()
		local big = ns.HUD.NextUp()
		Check("big pull as healer: Nature's Swiftness is the one glow",
			type(big) == "table" and big.name == "Nature's Swiftness" or print_real(big and big.name))
		UnitExists = function(u)
			local i = tonumber(tostring(u):match("^nameplate(%d+)$"))
			if i then return i <= 3 end
			return wasExists(u)
		end
		state.now = state.now + 1
		ns.Refresh()
		local small = ns.HUD.NextUp()
		Check("small pull as healer: back to the missing totem", type(small) == "table" and small.kind == "totem")
		UnitExists, UnitCanAttack, UnitIsDead = wasExists, wasAttack, wasDead
		state.now = state.now + 1
	end
	-- Poison on a party member (Cave Creepers): Poison Cleansing goes first and is the one glow.
	do
		local wasExists, wasByIndex = UnitExists, C_UnitAuras.GetAuraDataByIndex
		UnitExists = function(u)
			if u == "party1" then return true end
			return wasExists(u)
		end
		C_UnitAuras.GetAuraDataByIndex = function(unit, i, filter)
			if unit == "party1" and i == 1 and filter == "HARMFUL" then
				return { name = "Creeper Venom", dispelName = "Poison" }
			end
			return nil
		end
		state.known["Poison Cleansing Totem"] = true
		local wasWater = ns.Matchup.dropped.water
		ns.Matchup.dropped.water = nil -- (dropped in an earlier check)
		ns.Matchup.ResetAilments()
		state.now = state.now + 1
		local hp = ns.Matchup.Current()
		Check("party poisoned: Poison Cleansing first in the healer totems",
			hp.totems[1] == "Poison Cleansing Totem" or print_real(table.concat(hp.totems, ",")))
		local water = 0
		for _, n in ipairs(hp.totems) do
			if n == "Mana Spring Totem" then water = water + 1 end
		end
		Check("party poisoned: it takes the water slot (no Mana Spring)", water == 0)
		ns.Refresh()
		local up = ns.HUD.NextUp()
		Check("party poisoned: Poison Cleansing is the one glow",
			type(up) == "table" and up.name == "Poison Cleansing Totem" or print_real(up and up.name))
		C_UnitAuras.GetAuraDataByIndex = function() return nil end
		state.now = state.now + 5
		Check("poison cleansed: still kept a few seconds", ns.Matchup.Ailments() ~= nil)
		state.now = state.now + 6
		ns.Refresh()
		Check("10 s later: back to the group totems", select(1, ns.Matchup.Current()).totems[1] ~= "Poison Cleansing Totem")
		UnitExists, C_UnitAuras.GetAuraDataByIndex = wasExists, wasByIndex
		ns.Matchup.dropped.water = wasWater
		ns.Matchup.ResetAilments()
		ns.Refresh()
	end
	-- Frost damage landing on the party (3 hits in 8 s): Frost Resistance Totem first and lit.
	do
		IDS["Frost Resistance Totem"] = IDS["Frost Resistance Totem"] or 10479
		state.known["Frost Resistance Totem"] = true
		local wasFire = ns.Matchup.dropped.fire
		ns.Matchup.dropped.fire = nil
		ns.Matchup.ResetAilments()
		Fire("UNIT_COMBAT", "party2", "WOUND", "", 300, 16)
		Fire("UNIT_COMBAT", "party2", "WOUND", "", 300, 16)
		Check("two frost hits: not yet", not (ns.Matchup.Ailments() or {}).frost)
		Fire("UNIT_COMBAT", "player", "WOUND", "", 300, 16)
		state.now = state.now + 1
		local hp = ns.Matchup.Current()
		Check("three frost hits on the group: Frost Resistance first",
			hp.totems[1] == "Frost Resistance Totem" or print_real(table.concat(hp.totems, ",")))
		ns.Refresh()
		local up = ns.HUD.NextUp()
		Check("frost on the group: Frost Resistance is the one glow",
			type(up) == "table" and up.name == "Frost Resistance Totem" or print_real(up and up.name))
		Fire("UNIT_COMBAT", "party2", "WOUND", "", 300, 32)
		Check("shadow damage: no totem for it", not (ns.Matchup.Ailments() or {}).shadow)
		state.now = state.now + 20
		Check("20 s with no more frost: still wanted", (ns.Matchup.Ailments() or {}).frost == true)
		state.now = state.now + 11
		Check("30 s with no more frost: gone", not (ns.Matchup.Ailments() or {}).frost)
		for i = #ns.db.log, 1, -1 do
			if ns.db.log[i]:find("Group hit by ", 1, true) then table.remove(ns.db.log, i) end
		end
		ns.Matchup.dropped.fire = wasFire
		ns.Matchup.ResetAilments()
		state.known["Frost Resistance Totem"] = nil
		ns.Refresh()
		for i = #ns.db.log, 1, -1 do
			if ns.db.log[i]:find("Learned: ", 1, true) then table.remove(ns.db.log, i) end
		end
	end
	-- Low mana cue: readable mana below the line shows it, above hides it; never as Enhancement.
	local wasPower, wasMax = UnitPower, UnitPowerMax
	UnitPower = function() return 200 end
	UnitPowerMax = function() return 1000 end
	ns.ManaCue.Refresh()
	Check("mana 20%: cue shows", ns.ManaCue.shown == true)
	Check("the line is 99% by default", ns.db.mana.threshold == 99)
	UnitPower = function() return 800 end
	ns.ManaCue.Refresh()
	Check("mana 80%: cue shows (below 99%)", ns.ManaCue.shown == true)
	UnitPower = function() return 1000 end
	ns.ManaCue.Refresh()
	Check("mana full: cue hidden", ns.ManaCue.shown == false)
	UnitPower = function() return 700 end
	ns.ManaCue.Refresh()
	Check("mana 70%: cue shows (line at 75%)", ns.ManaCue.shown == true)
	-- Mana per second next to it: measured while mana is readable.
	local manaNow = 700
	UnitPower = function() return manaNow end
	state.now = state.now + 5 -- (past the readings of the checks above)
	ns.ManaCue.Refresh()
	for _ = 1, 4 do
		state.now = state.now + 0.5
		manaNow = manaNow - 20
		ns.ManaCue.Refresh()
	end
	Check("mana dropping 40 a second: shows -40/s", ns.ManaCue.rateLabel == "-40/s"
		or print_real(tostring(ns.ManaCue.rateLabel)))
	ns.db.mana.rate = false
	ns.ManaCue.Refresh()
	Check("mana per second off: no rate", ns.ManaCue.rateLabel == nil)
	ns.db.mana.rate = true
	-- Mana hidden by the game: regen minus what your casts cost.
	local wasRegen, wasCost = GetPowerRegen, C_Spell.GetSpellPowerCost
	GetPowerRegen = function() return 10, 4 end
	C_Spell.GetSpellPowerCost = function(id) if id == 10395 then return { { type = 0, cost = 200 } } end end
	ns.ManaCue.Spent(10395)
	UnitPower = function() return SECRET end
	ns.ManaCue.Refresh()
	Check("mana hidden: regen while casting (4) minus 200 over 4 s = -46/s", ns.ManaCue.Rate() == 4 - 50
		or print_real(tostring(ns.ManaCue.Rate())))
	state.now = state.now + 11
	Check("11 s later, no casts: plain regen (+10/s)", ns.ManaCue.Rate() == 10 or print_real(tostring(ns.ManaCue.Rate())))
	GetPowerRegen, C_Spell.GetSpellPowerCost = wasRegen, wasCost
	UnitPower = function() return 700 end
	ns.ManaCue.Refresh()
	local wasCombatM = state.combat
	state.combat = false
	ns.ManaCue.Refresh()
	Check("mana 70% between fights, HUD down: cue shows", ns.ManaCue.shown == true)
	Check("mana 70% between fights: no drink glow (line at 35%)", ns.ManaCue.drinkGlow ~= true)
	UnitPower = function() return 300 end
	ns.ManaCue.Refresh()
	Check("mana 30% between fights: drink glow", ns.ManaCue.drinkGlow == true)
	local wasEating = ns.FoodCue.Eating
	ns.FoodCue.Eating = function() return { "Drink" } end
	ns.ManaCue.Refresh()
	Check("mana 30% while drinking: glow quiet, cue still up", ns.ManaCue.drinkGlow == false
		and ns.ManaCue.shown == true)
	ns.FoodCue.Eating = wasEating
	ns.db.mana.outOfCombat = false
	ns.ManaCue.Refresh()
	Check("between-fights showing off, mana 30%: still shows with the glow", ns.ManaCue.shown == true
		and ns.ManaCue.drinkGlow == true)
	UnitPower = function() return 700 end
	ns.ManaCue.Refresh()
	Check("between-fights showing off, mana 70%: hidden", ns.ManaCue.shown == false)
	ns.db.mana.outOfCombat = true
	UnitPower = function() return 300 end
	state.combat = true
	ns.ManaCue.Refresh()
	Check("mana 30% in a fight: cue shows, no drink glow", ns.ManaCue.shown == true and ns.ManaCue.drinkGlow == false)
	state.combat = false
	ns.db.mana.drinkAt = 0
	ns.ManaCue.Refresh()
	Check("drink reminder at 0%: no glow", ns.ManaCue.drinkGlow == false)
	ns.db.mana.drinkAt = 35
	state.combat = wasCombatM
	UnitPower, UnitPowerMax = wasPower, wasMax
	state.combat = false
	ns.Display.Refresh()
	-- Test and Unlock as Restoration show the healer pieces, not the Enhancement ones.
	ns.Display.Test()
	Check("Test as Restoration: the healer scene", ns.Display.ShownScene() == "healer")
	ns.Display.EndTest()
	ns.Display.SetUnlocked(true)
	Check("Unlock as Restoration: no bolt or Stormstrike cue",
		not _G.PanicProtocolBolt.shown and not _G.PanicProtocolStorm.shown)
	ns.Display.SetUnlocked(false)
	UnitClass = wasClass
	state.target = hadTarget
	for _, n in ipairs({ "Nature's Swiftness", "Mana Tide Totem", "Tranquil Air Totem", "Windfury Totem" }) do
		state.known[n] = nil
	end
	ns.Spec.Set("enh")
	Check("pinned Enhancement wins over the spellbook", ns.Spec.Mode() == "enh")
	ns.Spec.Set("resto")
	state.known["Stormstrike"], state.known["Riptide"] = hadSS, nil
	Fire("SPELLS_CHANGED")
	Check("pinned Restoration holds after swapping back", ns.Spec.Resto())
	ns.HUD.Relayout()
	ns.HUD.Refresh(false)
	local P = ns.HUD.parts
	Check("Restoration: no header (title, icon, plan hidden)",
		P.title and not P.title:IsShown() and not P.classIcon:IsShown() and not P.plan:IsShown())
	ns.Spec.Set("enh")
	ns.HUD.Relayout()
	ns.HUD.Refresh(false)
	Check("Enhancement: header back", P.title:IsShown() and P.classIcon:IsShown())
	ns.Spec.Set("resto")
	ns.Spec.Set("auto")
	Check("automatic again: Enhancement", ns.Spec.Mode() == "enh")
	state.known["Stormstrike"] = nil
	Fire("SPELLS_CHANGED")
	Check("neither tree's spell: the last mode stays", ns.Spec.Mode() == "enh")
	state.known["Stormstrike"] = hadSS
	state.combat = wasCombat
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) then table.remove(ns.db.log, i) end
	end
end
-- Gathering tracking popup: Find Herbs off asks for it, on (or Find Minerals on) is enough,
-- never in a fight or a dungeon.
do
	local track = { { name = "Find Herbs", texture = 133939, active = false, type = "spell", spellID = 2383 },
		{ name = "Find Minerals", texture = 136025, active = false, type = "spell", spellID = 2580 },
		{ name = "Track Humanoids", texture = 1, active = false, type = "spell", spellID = 5225 } }
	local wasMinimap, wasInstance = C_Minimap, IsInInstance
	C_Minimap = { GetNumTrackingTypes = function() return #track end,
		GetTrackingInfo = function(i) return track[i] end, SetTracking = function(i, on) track[i].active = on end }
	state.combat = false
	state.now = state.now + 10 -- past the grace after zoning
	ns.TrackingCue.Refresh()
	local want = ns.TrackingCue.want
	Check("tracking off: popup asks for Find Herbs", want and want.spellID == 2383 and _G.PanicProtocolTracking.shown)
	track[2].active = true
	ns.TrackingCue.Refresh()
	Check("Find Minerals on: no popup", ns.TrackingCue.want == nil)
	track[2].active = false
	ns.db.tracking.herbs = false
	ns.TrackingCue.Refresh()
	Check("herbs unwatched: asks for minerals", ns.TrackingCue.want and ns.TrackingCue.want.spellID == 2580)
	ns.db.tracking.herbs = true
	IsInInstance = function() return true, "party" end
	ns.TrackingCue.Refresh()
	Check("in a dungeon: no popup", ns.TrackingCue.want == nil)
	IsInInstance = wasInstance
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	ns.TrackingCue.Refresh()
	Check("in a fight: no popup", ns.TrackingCue.want == nil and not _G.PanicProtocolTracking.shown)
	state.combat = false
	-- The minimap list gives nothing (as it may on Forever): the spellbook and the buff decide.
	C_Minimap = { GetNumTrackingTypes = function() return 0 end }
	IsInInstance = function() return false end
	IDS["Find Herbs"] = 2383
	state.known["Find Herbs"] = true
	state.playerAuras = {}
	ns.TrackingCue.Refresh()
	Check("no minimap list, Find Herbs known and off: popup asks for it",
		ns.TrackingCue.want and ns.TrackingCue.want.spellID == 2383)
	state.playerAuras["Find Herbs"] = { name = "Find Herbs", spellId = 2383, auraInstanceID = 3 }
	ns.TrackingCue.Refresh()
	Check("no minimap list, Find Herbs buff on: no popup", ns.TrackingCue.want == nil)
	state.playerAuras["Find Herbs"], state.known["Find Herbs"] = nil, nil
	C_Minimap, IsInInstance = wasMinimap, wasInstance
	ns.TrackingCue.Refresh()
end

-- Herb range ring: on the minimap while Find Herbs is on, sized to the zoom.
do
	local herbs = { name = "Find Herbs", active = false, spellID = 2383 }
	local view, wasMinimap, wasMap = 200, C_Minimap, Minimap
	Minimap = setmetatable({ GetWidth = function() return 140 end }, { __index = Obj() })
	C_Minimap = { GetNumTrackingTypes = function() return 1 end, GetTrackingInfo = function() return herbs end,
		GetViewRadius = function() return view end }
	local R = ns.HerbRing
	Check("ring: off by default, 178 yards", ns.db.tracking.herbRing == false and ns.db.tracking.herbRange == 178)
	ns.db.tracking.herbRing = true
	Check("ring: half the way out at 100 of 200 yards", R.Radius(100, 200, 140) == 35)
	Check("ring: none when all of the minimap is in range", R.Radius(100, 66, 140) == nil)
	R.Refresh()
	Check("ring: hidden while Find Herbs is off", not (R.frame and R.frame.shown))
	herbs.active = true
	R.Refresh()
	Check("ring: shown while Find Herbs is on", R.frame and R.frame.shown and R.frame.line.shown)
	herbs.active, state.combat = SECRET, true
	R.Refresh()
	Check("ring: an unreadable tracking in a fight keeps it", R.frame.shown)
	state.combat = false
	herbs.active = true
	view = 66
	R.Refresh()
	Check("ring: line hidden when zoomed in", R.frame.shown and not R.frame.line.shown)
	view = SECRET
	R.Refresh()
	Check("ring: line hidden on an unreadable zoom", not R.frame.line.shown)
	ns.db.tracking.herbRing = false
	R.Refresh()
	Check("ring: hidden when turned off", not R.frame.shown)
	C_Minimap, Minimap = wasMinimap, wasMap
end

-- Battlegrounds as Enhancement: one set of totems, the target's class swaps one of them.
do
	local wasInstance, wasSpec, wasClass, wasPlayer = IsInInstance, ns.Spec.Resto, UnitClass, UnitIsPlayer
	local wasTarget, wasVersus, wasCombat = state.target, ns.versus, state.combat
	local class, kind, learned = nil, "pvp", {}
	IsInInstance = function() return kind ~= "none", kind end
	ns.Spec.Resto = function() return false end
	UnitClass = function() return class, class end
	UnitIsPlayer = function() return true end
	ns.versus, state.combat = nil, false
	for _, n in ipairs({ "Healing Stream Totem", "Mana Spring Totem", "Strength of Earth Totem", "Windfury Totem",
		"Searing Totem", "Grounding Totem", "Tremor Totem", "Earthbind Totem", "Poison Cleansing Totem" }) do
		learned[n] = state.known[n] or false
		IDS[n] = IDS[n] or (72000 + #n)
		state.known[n] = true
	end
	for i = 1, 5 do M.roster["Player-BG" .. i] = { class = "MAGE", seen = state.now } end
	local function Totems()
		local p, k = M.Current()
		return table.concat(M.Advice(k, nil, p), ","), k
	end
	local function Is(name, want, wantKey)
		local got, k = Totems()
		Check("battleground, " .. name, (got == want and k == wantKey) or print_real(got, k))
	end
	local SET = "Healing Stream Totem,Strength of Earth Totem,Windfury Totem,Searing Totem"
	state.target = false
	Is("no target: your set, Healing Stream for water", SET, "BATTLEGROUND")
	Check("battleground: the water totem is Healing Stream", M.TotemFor("water") == "Healing Stream Totem")
	state.target = true
	class = "PALADIN"
	Is("Paladin: your set", SET, "PALADIN")
	class = "ROGUE"
	Is("Rogue: Poison Cleansing for water", "Poison Cleansing Totem,Strength of Earth Totem,Windfury Totem,Searing Totem", "ROGUE")
	class = "MAGE"
	Is("Mage: Grounding for air", "Grounding Totem,Healing Stream Totem,Strength of Earth Totem,Searing Totem", "MAGE")
	class = "WARLOCK"
	Is("Warlock: Tremor for earth", "Tremor Totem,Healing Stream Totem,Windfury Totem,Searing Totem", "WARLOCK")
	state.known["Tremor Totem"] = nil
	Is("Tremor not learned: your set", SET, "WARLOCK")
	state.known["Tremor Totem"] = true
	ns.HUD.Relayout()
	ns.Display.Refresh()
	kind = "none"
	Check("open world: the Warlock matchup's own totems", M.Current().battleground == nil)
	kind = "pvp"
	ns.Spec.Resto = function() return true end
	Check("battleground as Restoration: still the healer strip", M.HEAL[select(2, M.Current())] == true)
	for i = 1, 5 do M.roster["Player-BG" .. i] = nil end
	for n, was in pairs(learned) do state.known[n] = was or nil end
	IsInInstance, ns.Spec.Resto, UnitClass, UnitIsPlayer = wasInstance, wasSpec, wasClass, wasPlayer
	state.target, ns.versus, state.combat = wasTarget, wasVersus, wasCombat
	ns.HUD.Relayout()
end

-- An enemy player targets you before the fight: their class's totems, in the button too.
do
	local wasInstance, wasSpec, wasClass, wasPlayer = IsInInstance, ns.Spec.Resto, UnitClass, UnitIsPlayer
	local wasExists, wasGUID, wasUnit = UnitExists, UnitGUID, UnitIsUnit
	local wasTarget, wasVersus, wasCombat, wasStanding = state.target, ns.versus, state.combat, M.dropped
	local learned, plate, onMe, targetPlayer, kind = {}, true, true, false, "none"
	IsInInstance = function() return kind ~= "none", kind end
	ns.Spec.Resto = function() return false end
	UnitExists = function(u) return u == "player" or (u == "target" and state.target) or (u == "nameplate7" and plate) end
	UnitGUID = function(u) return u == "nameplate7" and "Player-Coming" or u == "target" and "Creature-1" or nil end
	UnitClass = function(u)
		if u == "nameplate7" then return "Priest", "PRIEST" end
		return "Warrior", "WARRIOR"
	end
	UnitIsPlayer = function(u) return u == "nameplate7" or (u == "target" and targetPlayer) end
	UnitIsUnit = function(a, b) return a == "nameplate7target" and b == "player" and onMe end
	ns.versus, state.combat, M.dropped = nil, false, {}
	for _, n in ipairs({ "Healing Stream Totem", "Mana Spring Totem", "Strength of Earth Totem", "Windfury Totem",
		"Searing Totem", "Grounding Totem", "Tremor Totem", "Earthbind Totem", "Disease Cleansing Totem",
		"Grace of Air Totem" }) do
		learned[n] = state.known[n] or false
		IDS[n] = IDS[n] or (73000 + #n)
		state.known[n] = true
	end
	local function Look()
		state.now = state.now + 0.6
		ns.HUD.Refresh(state.combat)
		ns.TotemPicker.RefreshSequence()
		return ns.TotemPicker.seqMacro or ""
	end
	local PRIEST = "Tremor Totem, Grounding Totem, Disease Cleansing Totem, Searing Totem"
	state.now = state.now + 60
	Fire("PLAYER_REGEN_ENABLED")
	onMe, state.target = false, false
	Look()
	Check("an enemy Priest near you, not on you: the HUD stays down", M.Incoming() == nil and not ns.HUD.Up())
	onMe = true
	local macro = Look()
	Check("he targets you: the HUD is up on Priest", ns.HUD.Up() and select(2, M.Current()) == "PRIEST")
	Check("he targets you: Tremor first in the button", macro:find(PRIEST, 1, true) ~= nil or print_real(macro))
	state.target = true
	macro = Look()
	Check("a monster targeted: still the Priest's totems", macro:find(PRIEST, 1, true) ~= nil or print_real(macro))
	targetPlayer = true
	Look()
	Check("an enemy player you target yourself wins", select(2, M.Current()) == "WARRIOR")
	targetPlayer = false
	-- Half way through a monster's totems when he targets you: the button starts over with his.
	onMe = false
	state.now = state.now + 60
	macro = Look()
	Check("he looks away: the monster's totems after a while", macro:find("Searing Totem, ", 1, true) ~= nil
		and not macro:find("Tremor", 1, true) or print_real(macro))
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", IDS["Searing Totem"])
	onMe = true
	macro = Look()
	Check("targeted mid-sequence: the Priest's totems", macro:find("castsequence reset=30/combat Tremor Totem", 1, true) ~= nil
		or print_real(macro))
	-- The fight starts: his plate is gone, his class stays.
	state.target, state.combat, plate = false, true, false
	Fire("PLAYER_REGEN_DISABLED")
	state.now = state.now + 5
	Check("in the fight with no target: still Priest", select(2, M.Current()) == "PRIEST")
	kind = "pvp"
	local p = M.Current()
	Check("battleground: his answer in your battleground set", p.battleground and p.totems[1] == "Tremor Totem"
		and p.totems[2] == "Healing Stream Totem")
	kind = "none"
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("after the fight: forgotten", M.Incoming() == nil)
	plate, ns.db.hud.showOnTargeted = true, false
	Look()
	Check("turned off: nothing", M.Incoming() == nil and not ns.HUD.Up())
	ns.db.hud.showOnTargeted = true
	-- As Restoration: his answers first, then your party's.
	ns.Spec.Resto = function() return true end
	state.target = false
	Look()
	local heal, healKey = M.Current()
	Check("Restoration: Tremor first, the healer strip stays", M.HEAL[healKey] and heal.totems[1] == "Tremor Totem"
		and ns.HUD.Up() or print_real(healKey, heal.totems[1]))
	ns.Spec.Resto = function() return false end
	plate = false
	state.now = state.now + 60
	Look()
	for n, was in pairs(learned) do state.known[n] = was or nil end
	IsInInstance, ns.Spec.Resto, UnitClass, UnitIsPlayer = wasInstance, wasSpec, wasClass, wasPlayer
	UnitExists, UnitGUID, UnitIsUnit = wasExists, wasGUID, wasUnit
	state.target, ns.versus, state.combat, M.dropped = wasTarget, wasVersus, wasCombat, wasStanding
	for guid in pairs(M.roster) do M.roster[guid] = nil end
	ns.HUD.Relayout()
end

-- Fight alerts: break free only with a trinket that frees you, new enemy after the first second.
do
	local HUD, FA = ns.HUD, ns.FightAlerts
	local was = { HUD.Trinkets, HUD.BreaksCC, HUD.CrowdControlled, GetInventoryItemCooldown }
	local cc, breaks = false, false
	HUD.Trinkets = function() return { { slot = 13, id = 1, tex = 123, name = "Trinket" } } end
	HUD.BreaksCC = function() return breaks end
	HUD.CrowdControlled = function() return cc end
	GetInventoryItemCooldown = function() return 0, 0, 1 end
	local bf, ne = _G.PanicProtocolBreakFree, _G.PanicProtocolNewEnemy
	FA.SetUnlocked(false)
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	cc = true
	FA.Refresh()
	Check("stunned, trinket does not free you: no break free", not bf.shown)
	breaks = true
	FA.Refresh()
	Check("stunned, trinket frees you and is ready: break free shows", bf.shown == true)
	GetInventoryItemCooldown = function() return state.now, 120, 1 end
	FA.Refresh()
	Check("trinket on cooldown: no break free", not bf.shown)
	GetInventoryItemCooldown = function() return 0, 0, 1 end
	cc = false
	FA.Refresh()
	Check("not stunned: no break free", not bf.shown)
	state.combat = false
	cc = true
	FA.Refresh()
	Check("out of a fight: no break free", not bf.shown)
	state.combat = true
	cc = false
	local roster = ns.Matchup.roster
	for k in pairs(roster) do roster[k] = nil end
	roster["Player-1"] = { class = "WARRIOR" }
	FA.Refresh()
	Check("enemy up at the start of the fight: no new enemy alert", FA.Alert() == nil and not ne.shown)
	state.now = state.now + 2
	roster["Player-2"] = { class = "ROGUE" }
	FA.Refresh()
	Check("enemy joins later: new enemy alert", FA.Alert() == "ROGUE" and ne.shown == true)
	state.now = state.now + 5
	FA.Refresh()
	Check("new enemy alert goes after a few seconds", FA.Alert() == nil and not ne.shown)
	FA.Preview({ breakFree = true })
	Check("preview shows break free only", bf.shown == true and not ne.shown)
	FA.Preview(nil)
	FA.SetUnlocked(true)
	Check("unlocked: both show", bf.shown == true and ne.shown == true)
	FA.SetUnlocked(false)
	Check("locked again: both hidden", not bf.shown and not ne.shown)
	for k in pairs(roster) do roster[k] = nil end
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	HUD.Trinkets, HUD.BreaksCC, HUD.CrowdControlled, GetInventoryItemCooldown = was[1], was[2], was[3], was[4]
end

-- Healer food popup: Well Fed gone between fights shows it, the food you ate is learned.
do
	local FC = ns.FoodCue
	local food = _G.PanicProtocolFood
	food.GetCenter = function() return 548, 600 end
	local wasByIndex, wasCount = C_UnitAuras.GetAuraDataByIndex, C_Item and C_Item.GetItemCount
	local buffs = {}
	C_UnitAuras.GetAuraDataByIndex = function(_, i)
		if state.combat then return SECRET end
		return buffs[i]
	end
	C_Item = C_Item or {}
	C_Item.GetItemCount = function(id) return id == 13931 and 5 or 0 end
	local wasSpell = C_Item.GetItemSpell
	C_Item.GetItemSpell = function(id)
		if id == 8766 then return "Drink", 1137 end
		if id == 13931 then return "Food", 18233 end
	end
	ns.Spec.Set("resto")
	state.combat = false
	state.now = state.now + 10 -- past the grace after zoning
	local wasGroup = IsInGroup
	IsInGroup = function() return false end
	FC.Refresh()
	Check("alone: no food popup", FC.want == nil)
	IsInGroup = function() return true end
	FC.Refresh()
	Check("Resto, no Well Fed between fights: food popup", FC.want == true and food.shown == true)
	-- You eat: the item you used before Well Fed came on is your food.
	FC.Used(8766) -- a drink, after the food: not your food
	FC.Used(13931)
	FC.Used(8766)
	state.now = state.now + 20
	buffs[1] = { name = "Well Fed", spellId = 19705 }
	FC.Refresh()
	Check("Well Fed on: no popup", FC.want == nil)
	Check("the food you ate is learned", ns.db.food.item == 13931 and FC.Item() == 13931)
	buffs[1] = nil
	FC.Refresh()
	Check("Well Fed gone again: popup, set to eat that food", FC.want == true
		and _G.PanicProtocolFoodClick:GetAttribute("item") == "item:13931")
	-- Drinking water: the popup waits until the drink ends, the water is never cut short (2026-12-19).
	buffs[1] = { name = "Drink", spellId = 1137 }
	FC.Refresh()
	Check("drinking water: no food popup", FC.want == nil)
	buffs[1] = { name = "Food", spellId = 18233 } -- eating your food right now
	FC.Refresh()
	Check("eating: no food popup either", FC.want == nil)
	buffs[1] = { name = "Nutritious Drink", spellId = 1249924 } -- your tea's own buff, by its item
	local wasItemSpell = C_Item.GetItemSpell
	C_Item.GetItemSpell = function(id) if id == 13931 then return "Nutritious Drink", 1249924 end end
	FC.Refresh()
	Check("having your own food or tea: no popup", FC.want == nil)
	C_Item.GetItemSpell = wasItemSpell
	buffs[1] = nil
	FC.Refresh()
	Check("drink over: popup again", FC.want == true
		and _G.PanicProtocolFoodClick:GetAttribute("type") == "item")
	IDS["Divine Spirit"] = 14819
	state.playerAuras["Divine Spirit"] = { name = "Divine Spirit", spellId = 14819 }
	FC.Refresh()
	Check("Divine Spirit up: no food popup", FC.want == nil)
	state.playerAuras["Divine Spirit"] = nil
	FC.Refresh()
	-- Prayer of Spirit with an ID this list does not know: found by name.
	local wasName = C_Spell.GetSpellName
	C_Spell.GetSpellName = function(id)
		if id == 27681 then return "Prayer of Spirit" end
		return wasName and wasName(id)
	end
	buffs[1] = { name = "Prayer of Spirit", spellId = 999001 }
	FC.Refresh()
	Check("Prayer of Spirit (other rank) up: no food popup", FC.want == nil)
	buffs[1] = nil
	C_Spell.GetSpellName = wasName
	FC.Refresh()
	Check("it fades: popup again", FC.want == true)
	-- The game says no when you eat: quiet for 30 seconds.
	Check("another error: still there", FC.Bounced("Out of range.") == false and FC.want == true)
	Fire("UI_ERROR_MESSAGE", 50, "A more powerful spell is already active")
	Check("a more powerful spell is already active: popup goes quiet", FC.want == nil)
	state.now = state.now + 31
	FC.Refresh()
	Check("30 seconds later: popup again", FC.want == true)
	-- Right click dismisses it until you are fed again or 30 minutes pass.
	FC.Dismiss()
	Check("right click: food popup goes away", FC.want == nil)
	state.now = state.now + 60
	FC.Refresh()
	Check("a minute later: still quiet", FC.want == nil)
	state.now = state.now + 30 * 60
	FC.Refresh()
	Check("30 minutes later: popup again", FC.want == true)
	FC.Dismiss()
	buffs[1] = { name = "Well Fed", spellId = 19705 }
	FC.Refresh()
	buffs[1] = nil
	FC.Refresh()
	Check("fed again ends the dismissal: popup when it fades", FC.want == true)
	-- The last minute of Well Fed warns, between fights only (2026-12-28).
	local timer
	local iconCD = _G.PanicProtocolFoodCooldown
	local wasSet, wasClear = iconCD.SetCooldown, iconCD.Clear
	iconCD.SetCooldown = function(_, s, d) timer = s + d end
	iconCD.Clear = function() timer = nil end
	local function Fed(left)
		buffs[1] = { name = "Well Fed", spellId = 19705, expirationTime = state.now + left }
		FC.Refresh()
	end
	Fed(61)
	Check("Well Fed with 61 seconds left: no popup", FC.want == nil)
	state.now = state.now + 2
	FC.Refresh()
	Check("59 seconds left: popup with a countdown, click eats", FC.want == true
		and timer == buffs[1].expirationTime and _G.PanicProtocolFoodClick:GetAttribute("item") == "item:13931")
	state.combat = true
	FC.Refresh()
	Check("a minute left in a fight: no popup", FC.want == nil)
	state.combat = false
	FC.Refresh()
	Check("the fight ends with Well Fed running out: popup", FC.want == true)
	FC.Dismiss()
	FC.Refresh()
	Check("right click in the last minute: stays away", FC.want == nil)
	buffs[1] = nil
	FC.Refresh()
	Check("and stays away when Well Fed ends", FC.want == nil)
	Fed(900)
	Fed(30)
	Check("eaten since: the next last minute warns again", FC.want == true)
	ns.db.food.item = nil
	FC.Used(13931)
	Fed(900)
	Check("eating early: popup gone, food learned", FC.want == nil and ns.db.food.item == 13931)
	Fed(30)
	buffs[1] = nil
	FC.Refresh()
	Check("ran out: popup stays, countdown gone", FC.want == true and timer == nil)
	buffs[1] = { name = "Well Fed", spellId = 19705, expirationTime = 0 }
	FC.Refresh()
	Check("Well Fed without an end: no popup", FC.want == nil)
	buffs[1] = { name = "Well Fed", spellId = 19705, expirationTime = SECRET }
	FC.Refresh()
	Check("Well Fed with a hidden end: no popup", FC.want == nil)
	iconCD.SetCooldown, iconCD.Clear = wasSet, wasClear
	buffs[1] = nil
	FC.Refresh()
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Food popup: ", 1, true) then table.remove(ns.db.log, i) end
	end
	ns.db.food.item = 8766 -- a drink learned by an older build
	Check("a drink learned before is forgotten", FC.Item() == nil and ns.db.food.item == nil)
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	FC.Refresh()
	Check("in a fight: no food popup", FC.want == nil)
	state.combat = false
	ns.Spec.Set("enh")
	FC.Refresh()
	Check("as Enhancement: no food popup", FC.want == nil)
	IsInGroup = wasGroup
	ns.Spec.Set("auto")
	C_UnitAuras.GetAuraDataByIndex, C_Item.GetItemCount = wasByIndex, wasCount
	C_Item.GetItemSpell = wasSpell
	ns.db.food.item = nil
	FC.Refresh()
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) then table.remove(ns.db.log, i) end
	end
end

-- Healer totems follow the focus's target when you target no enemy (2026-12-19).
do
	local wasExists, wasAttack, wasGUID = UnitExists, UnitCanAttack, UnitGUID
	UnitExists = function(u) return u == "player" or u == "focus" or u == "focustarget" end
	UnitCanAttack = function(_, u) return u == "focustarget" end
	UnitGUID = function(u) if u == "focustarget" then return "Creature-0-0-0-0-8933-0" end end
	local own = ns.Matchup.ReadTarget()
	local wasGroup = IsInGroup
	IsInGroup = function() return false end
	Check("alone: the focus's target is not used", ns.Matchup.HealerEnemy(own) == nil)
	IsInGroup = function() return true end
	local foe = ns.Matchup.HealerEnemy(own)
	Check("no enemy targeted: the focus's target is the enemy", foe and foe.unit == "focustarget"
		and foe.guid == "Creature-0-0-0-0-8933-0")
	local wasSpec = ns.Spec.Setting()
	ns.Spec.Set("resto")
	state.combat = false
	Check("Resto: the HUD comes up when the focus targets an enemy", ns.HUD.Up() == true)
	ns.Spec.Set(wasSpec)
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) then table.remove(ns.db.log, i) end
	end
	ns.Matchup.LogHealerSource(foe, { totems = { "Mana Spring Totem" } })
	Check("the log says the focus's target is followed",
		ns.db.log[#ns.db.log]:find("Healer totems from your focus's target", 1, true) ~= nil
		or print_real(ns.db.log[#ns.db.log]))
	-- After a /reload the focus is gone: the party member last focused is followed by name.
	local wasName = UnitName
	UnitExists = function(u) return u == "player" or u == "focus" or u == "party2" or u == "party2target" end
	UnitName = function(u) if u == "focus" or u == "party2" then return "Tanky" end return "Rat" end
	UnitCanAttack = function(_, u) return u == "party2target" end
	ns.Matchup.RememberTank()
	Check("focus in the party is remembered", ns.db.hud.tankName == "Tanky")
	UnitExists = function(u) return u == "player" or u == "party2" or u == "party2target" end
	local f2 = ns.Matchup.HealerEnemy(own)
	Check("no focus after a reload: the remembered tank's target", f2 and f2.unit == "party2target")
	UnitName = wasName
	ns.db.hud.tankName = nil
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Healer totems: following", 1, true) then table.remove(ns.db.log, i) end
	end
	ns.db.hud.focusTarget = false
	Check("setting off: no enemy", ns.Matchup.HealerEnemy(own) == nil)
	ns.db.hud.focusTarget = true
	IsInGroup = wasGroup
	UnitExists, UnitCanAttack, UnitGUID = wasExists, wasAttack, wasGUID
end

-- Healer in Scholomance, monster unknown (its identity is hidden in a fight): the dungeon-wide
-- disease/nature lean must not replace the group's totems (2026-12-19).
do
	local wasDungeon, wasSpec = ns.Matchup.Dungeon, ns.Spec.Setting()
	ns.Matchup.Dungeon = function() return 289 end
	for _, n in ipairs({ "Disease Cleansing Totem", "Nature Resistance Totem", "Mana Spring Totem",
		"Windfury Totem", "Strength of Earth Totem", "Searing Totem" }) do
		IDS[n] = IDS[n] or (80000 + #n)
		state.known[n] = true
	end
	ns.Spec.Set("resto")
	local foe = { exists = true, hostile = true, unit = "focustarget" }
	local enemy, enemyKey = ns.Matchup.ForEnemy(foe, true)
	local heal = ns.Matchup.HealerTotems(ns.Matchup.Profile("HEALMELEE"), enemy, enemyKey)
	local list = table.concat(heal.totems, ",")
	Check("Scholomance lean: no Disease Cleansing or Nature Resistance for an unknown monster",
		not list:find("Disease Cleansing", 1, true) and not list:find("Nature Resistance", 1, true)
		or print_real(list))
	local fighter = ns.Matchup.ForEnemy(foe)
	Check("Enhancement still leans on the dungeon", table.concat(fighter.totems, ","):find("Cleansing", 1, true) ~= nil
		or print_real(table.concat(fighter.totems, ",")))
	ns.Spec.Set(wasSpec)
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) then table.remove(ns.db.log, i) end
	end
	ns.Matchup.Dungeon = wasDungeon
end

-- Healer in Blackmaw Hold (map 2974): Tremor before any fight, then what each boss needs.
do
	local wasDungeon, wasSpec, wasTarget = ns.Matchup.Dungeon, ns.Spec.Setting(), state.target
	local M, map = ns.Matchup, 2974
	M.Dungeon = function() return map end
	state.target = nil
	for _, n in ipairs({ "Tremor Totem", "Fire Resistance Totem", "Mana Spring Totem", "Windfury Totem",
		"Grace of Air Totem", "Strength of Earth Totem", "Searing Totem" }) do
		IDS[n] = IDS[n] or (81000 + #n)
		state.known[n] = true
	end
	ns.Spec.Set("resto")
	M.ResetAilments()
	local function Now()
		local p, key = M.Current()
		return table.concat(M.Advice(key, nil, p), ",")
	end
	local function Is(what, tremor, fire)
		local list = Now()
		Check("Blackmaw Hold, " .. what, (list:find("Tremor", 1, true) ~= nil) == tremor
			and (list:find("Strength of Earth", 1, true) ~= nil) == not tremor
			and (list:find("Fire Resistance", 1, true) ~= nil) == fire
			and (list:find("Mana Spring", 1, true) ~= nil) == not fire
			and select(2, list:gsub(",", "")) == 3 or print_real(list))
	end
	Is("trash: Tremor", true, false)
	for id, want in pairs({ [3315] = "T", [3316] = "T", [3322] = "", [3323] = "", [3327] = "", [3334] = "T", [3336] = "f" }) do
		Fire("ENCOUNTER_START", id, "Boss", 1, 5)
		Is("boss " .. id, want == "T", want == "f")
		Fire("ENCOUNTER_END", id, "Boss", 1, 5, 1)
	end
	Is("after a boss: Tremor again", true, false)
	Fire("ENCOUNTER_START", SECRET)
	Is("a hidden boss ID changes nothing", true, false)
	M.SetCovered("Tremor Totem", true)
	Is("Tremor kept up by someone else", false, false)
	M.ClearCovered()
	ns.db.hud.mobData = false
	Is("monster data off", false, false)
	ns.db.hud.mobData = true
	map = 289
	Is("another dungeon is left alone", false, false)
	-- The Shaper's Terrace: every boss's own four, one per element.
	map = 3001
	for _, n in ipairs({ "Frost Resistance Totem", "Nature Resistance Totem", "Poison Cleansing Totem" }) do
		IDS[n] = IDS[n] or (82000 + #n)
		state.known[n] = true
	end
	Is("Shaper's Terrace trash: Tremor", true, false)
	for id, want in pairs({
		[3498] = { "Tremor" }, [3499] = { "Fire Resistance", "Frost Resistance", "Strength of Earth" },
		[3500] = { "Nature Resistance", "Mana Spring" }, [3501] = { "Poison Cleansing", "Nature Resistance" },
		[3502] = { "Strength of Earth", "Mana Spring" }, [3503] = { "Fire Resistance", "Searing" },
		[3505] = { "Nature Resistance", "Mana Spring" }, [3507] = { "Strength of Earth", "Mana Spring" },
		[3597] = { "Frost Resistance", "Mana Spring" }, [3600] = { "Poison Cleansing", "Nature Resistance" },
	}) do
		Fire("ENCOUNTER_START", id)
		local list = Now()
		local good = select(2, list:gsub(",", "")) == 3 and (id == 3498 or not list:find("Tremor", 1, true))
		for _, name in ipairs(want) do
			good = good and list:find(name, 1, true) ~= nil
		end
		Check("Shaper's Terrace boss " .. id, good or print_real(list))
		Fire("ENCOUNTER_END", id)
	end
	Check("Withermaw is known to fear", ns.MOB_DATA[247195]:find("T") ~= nil)
	state.known["Tremor Totem"], state.known["Fire Resistance Totem"] = nil, nil
	ns.Spec.Set(wasSpec)
	M.Dungeon, state.target = wasDungeon, wasTarget
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) or ns.db.log[i]:find("Boss fight ", 1, true) then
			table.remove(ns.db.log, i)
		end
	end
end

-- Tank focus popup: as Resto in a group, your remembered tank in the party but not your focus.
do
	local wasExists, wasName, wasSpec = UnitExists, UnitName, ns.Spec.Setting()
	ns.db.hud.tankName = "Tanky"
	_G.PanicProtocolTank.GetCenter = function() return 500, 500 end
	UnitExists = function(u) return u == "player" or u == "party3" end
	UnitName = function(u) if u == "party3" then return "Tanky" end return "Me" end
	ns.Spec.Set("resto")
	state.combat = false
	ns.TankCue.Refresh()
	Check("focus gone: the tank popup shows, set to focus party3",
		_G.PanicProtocolTank.shown == true and _G.PanicProtocolTankClick:GetAttribute("unit") == "party3"
		and _G.PanicProtocolTankClick:GetAttribute("type1") == "focus")
	ns.TankCue.Dismiss()
	Check("right click: the tank popup goes away", not _G.PanicProtocolTank.shown)
	Fire("PLAYER_FOCUS_CHANGED")
	UnitExists = function(u) return u == "player" or u == "party3" or u == "focus" end
	UnitName = function(u) if u == "party3" or u == "focus" then return "Tanky" end return "Me" end
	ns.TankCue.Refresh()
	Check("tank is your focus: no popup", ns.TankCue.unit == nil)
	ns.Spec.Set(wasSpec)
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Spec: ", 1, true) then table.remove(ns.db.log, i) end
	end
	UnitExists, UnitName = wasExists, wasName
	ns.db.hud.tankName = nil
end

-- Ankh popup: shows between fights when Reincarnation uses an Ankh and you carry none.
do
	local wasCount, wasName, wasTI = C_Item.GetItemCount, C_Item.GetItemNameByID, _G.C_TooltipInfo
	local ankhs = 0
	local reagent = "Reagents: Ankh"
	C_Item.GetItemCount = function(id) return id == 17030 and ankhs or 0 end
	C_Item.GetItemNameByID = function(id) return id == 17030 and "Ankh" or nil end
	_G.C_TooltipInfo = { GetSpellByID = function() return { lines = { { leftText = "Reincarnation" },
		{ leftText = reagent } } } end }
	IDS["Reincarnation"] = 20608
	state.known["Reincarnation"] = true
	state.combat = false
	state.now = state.now + 10
	ns.AnkhCue.Refresh()
	Check("no Ankh: the popup shows", _G.PanicProtocolAnkh.shown == true)
	ns.AnkhCue.Dismiss()
	Check("right click: the Ankh popup goes away", not _G.PanicProtocolAnkh.shown)
	ankhs = 3
	ns.AnkhCue.Refresh()
	Check("Ankhs in the bags: no popup", ns.AnkhCue.Missing() == false)
	Check("an Ankh in the bags ends the dismissal", ns.AnkhCue.dismissed == nil)
	ankhs = 0
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	ns.AnkhCue.Refresh()
	Check("in a fight: no popup", not _G.PanicProtocolAnkh.shown)
	state.combat = false
	state.known["Reincarnation"] = nil
	Check("no Reincarnation: never asks", ns.AnkhCue.Missing() == false)
	state.known["Reincarnation"] = true
	C_Item.GetItemCount, C_Item.GetItemNameByID, _G.C_TooltipInfo = wasCount, wasName, wasTI
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("Ankh popup", 1, true) then table.remove(ns.db.log, i) end
	end
	state.known["Reincarnation"] = nil
end

-- Not a Shaman (a Rogue bank alt): the addon sleeps, no handler runs, /panic says why.
do
	local wasClass = UnitClass
	UnitClass = function() return "Rogue", "ROGUE" end
	local ran = false
	ns.On("PANIC_TEST_EVENT", function() ran = true end)
	Check("a Rogue: PanicProtocol sleeps", ns.CheckClass() == false and ns.Asleep() == true)
	Fire("PANIC_TEST_EVENT")
	Check("a Rogue: no event handler runs", ran == false)
	local said
	local wasPrint = print
	print = function(t) said = t end
	SlashCmdList.PANICPROTOCOL("")
	print = wasPrint
	Check("a Rogue: /panic says it is for Shamans", type(said) == "string" and said:find("Shamans") ~= nil)
	UnitClass = function() return "Shaman", "SHAMAN" end
	Check("a Shaman: awake again", ns.CheckClass() == true and ns.Asleep() == false)
	Fire("PANIC_TEST_EVENT")
	Check("a Shaman: handlers run", ran == true)
	UnitClass = wasClass
end

-- Magma on packs (Enhancement, 2026-12-20): 3+ enemies in the fight swap Searing for Magma.
do
	local M = ns.Matchup
	local fight = { totems = { "Searing Totem", "Strength of Earth Totem", "Mana Spring Totem", "Grace of Air Totem" } }
	local all = function() return true end
	local packed = M.WithPack(fight, 3, all)
	Check("pack of 3: Magma in Searing's place", packed.totems[1] == "Magma Totem" and packed.totems[2] == "Strength of Earth Totem")
	Check("two enemies: Searing stays", M.WithPack(fight, 2, all) == fight)
	Check("Magma not learned: Searing stays", M.WithPack(fight, 5, function(n) return n ~= "Magma Totem" end) == fight)
	local resist = { totems = { "Frost Resistance Totem", "Mana Spring Totem" } }
	Check("a fire answer keeps its slot", M.WithPack(resist, 5, all) == resist)
	local wasExists, wasAttack, wasDead, wasCombat = UnitExists, UnitCanAttack, UnitIsDead, UnitAffectingCombat
	UnitExists = function(u)
		local i = tonumber(tostring(u):match("^nameplate(%d+)$"))
		if i then return i <= 5 end
		return wasExists(u)
	end
	UnitCanAttack = function(_, u) return tostring(u):find("^nameplate") ~= nil or (wasAttack and wasAttack(_, u)) end
	UnitIsDead = function(u) if tostring(u):find("^nameplate") then return false end return wasDead and wasDead(u) end
	UnitAffectingCombat = function(u)
		local i = tonumber(tostring(u):match("^nameplate(%d+)$"))
		if i then return i <= 3 end
		return wasCombat and wasCombat(u)
	end
	state.now = state.now + 1
	Check("pack count: only enemies in the fight", M.PackCount() == 3 or print_real(M.PackCount()))
	UnitAffectingCombat = function(u)
		if tostring(u):find("^nameplate") then return SECRET end
		return wasCombat and wasCombat(u)
	end
	state.now = state.now + 1
	Check("pack count: a hidden combat flag still counts", M.PackCount() == 5 or print_real(M.PackCount()))
	UnitExists, UnitCanAttack, UnitIsDead, UnitAffectingCombat = wasExists, wasAttack, wasDead, wasCombat
	state.now = state.now + 1
end

-- A key for the four totems button (2026-12-20): the game's Key Bindings, shown on its face.
do
	local P = ns.TotemPicker
	local was = GetBindingKey
	GetBindingKey = function(cmd) if cmd == "CLICK PanicProtocolTotemSequence:LeftButton" then return "SHIFT-BUTTON4" end end
	Check("four totems key: read and shortened", P.SequenceKey() == "SM4" or print_real(P.SequenceKey()))
	Check("four totems key: named in Key Bindings", _G["BINDING_NAME_CLICK PanicProtocolTotemSequence:LeftButton"] ~= nil)
	GetBindingKey = function() return nil end
	Check("four totems key: none bound", P.SequenceKey() == nil)
	GetBindingKey = was
end

-- A healer in a fight with an enemy player and no enemy targeted keeps that player's totems
-- (2026-12-20: a Rogue jumped you; targeting your own totem put the group's totems back).
do
	local M = ns.Matchup
	local wasCombat = ns.InCombat
	ns.InCombat = function() return true end
	M.roster["Player-R"] = { class = "ROGUE", seen = state.now }
	Check("fight player: the Rogue", M.FightPlayer() == "ROGUE" or print_real(M.FightPlayer()))
	local heal = M.HealerTotems(M.Profile("HEALCASTER"), M.Profile("ROGUE"), "ROGUE", function() return true end)
	Check("fight player: Earthbind first", heal.totems[1] == "Earthbind Totem" or print_real(table.concat(heal.totems, ",")))
	ns.InCombat = function() return false end
	Check("fight player: none out of combat", M.FightPlayer() == nil)
	ns.InCombat = wasCombat
	M.roster["Player-R"] = nil
end

-- As Enhancement the low mana cue shows only in a fight with an enemy player, below 30%
-- (2026-12-23), and the probe keeps player fights apart from monster fights.
do
	local M = ns.Matchup
	local wasSpec, wasPower, wasMax, wasCombat = ns.Spec.Resto, UnitPower, UnitPowerMax, state.combat
	ns.Spec.Resto = function() return false end
	UnitPowerMax = function() return 1000 end
	UnitPower = function() return 250 end
	local hadTargetP = state.target
	state.target = nil
	for guid in pairs(M.roster) do M.roster[guid] = nil end
	state.combat = true
	ns.ManaCue.Refresh()
	Check("Enhancement, mana 25%, monsters only: no cue", ns.ManaCue.shown == false)
	M.roster["Player-W"] = { class = "WARRIOR", seen = state.now }
	ns.ManaCue.Refresh()
	Check("Enhancement, mana 25%, enemy player: cue shows", ns.ManaCue.shown == true)
	UnitPower = function() return 350 end
	ns.ManaCue.Refresh()
	Check("Enhancement, mana 35%, enemy player: hidden (line at 30%)", ns.ManaCue.shown == false)
	UnitPower = function() return 250 end
	ns.db.mana.pvp = false
	ns.ManaCue.Refresh()
	Check("Enhancement PvP warning off: hidden", ns.ManaCue.shown == false)
	ns.db.mana.pvp = true
	state.combat = false
	ns.ManaCue.Refresh()
	Check("Enhancement between fights: hidden", ns.ManaCue.shown == false)
	ns.ManaCue.SetUnlocked(true)
	Check("Enhancement unlocked: shown to drag", ns.ManaCue.shown == true)
	ns.ManaCue.SetUnlocked(false)

	state.target = hadTargetP
	-- A battleground: the class and GUID are hidden, the enemy player still counts.
	do
		local wasT, wasClassFn, wasGuidFn = state.target, UnitClass, UnitGUID
		local wasE, wasP, wasA = UnitExists, UnitIsPlayer, UnitCanAttack
		for guid in pairs(M.roster) do M.roster[guid] = nil end
		state.now = state.now + 60
		state.combat = true
		UnitClass = function() return SECRET, SECRET, SECRET end
		UnitGUID = function() return SECRET end
		UnitExists = function(u) return u == "player" or u == "nameplate1" end
		UnitIsPlayer = function() return true end
		UnitCanAttack = function() return true end
		Check("hidden class: no fight player by class", M.FightPlayer() == nil)
		Check("hidden class: an enemy player is in the fight", M.PlayerInFight() == true)
		ns.ManaCue.Refresh()
		Check("battleground, mana 25%: cue shows", ns.ManaCue.shown == true)
		UnitExists = function(u) return u == "player" end
		state.now = state.now + 11
		Check("11 s without an enemy player: over", M.PlayerInFight() == false)
		state.combat = false
		M.PlayerInFight()
		state.target, UnitClass, UnitGUID = wasT, wasClassFn, wasGuidFn
		UnitExists, UnitIsPlayer, UnitCanAttack = wasE, wasP, wasA
	end

	local wasTicker = C_Timer.NewTicker
	local ticks = {}
	C_Timer.NewTicker = function(_, fn) ticks[#ticks + 1] = fn return { Cancel = function() end } end
	local probe = ns.db.probe
	probe.reports, probe.playerReports = {}, {}
	local wasTarget = state.target
	local function Fight(player)
		state.target = nil
		ticks = {}
		for guid in pairs(M.roster) do M.roster[guid] = nil end
		state.combat = true
		Fire("PLAYER_REGEN_DISABLED")
		if player then M.roster["Player-W"] = { class = "WARRIOR", seen = state.now } end
		for _, fn in ipairs(ticks) do fn() end
		state.now = state.now + 2
		Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 17364)
		M.roster["Player-W"] = nil -- (they died: the fight still counts)
		state.combat = false
		Fire("PLAYER_REGEN_ENABLED")
	end
	Fight(true)
	local kept = #probe.playerReports
	Check("player fight: its reports are in the player list", kept >= 2 and #probe.reports == 0
		or print_real(kept, #probe.reports))
	local rec = ns.db.fights.players[#ns.db.fights.players] or ""
	Check("recorder: a Shaman's player fight, casts and upkeep, no error", rec:find("+2.0s cast ", 1, true) ~= nil
		and rec:find("shield: ", 1, true) ~= nil and rec:find("ERROR", 1, true) == nil or print_real(rec))
	Check("player fight: casts with their times",
		table.concat(probe.playerReports, "\n"):find("your casts in order: +2.0s ", 1, true) ~= nil)
	for _ = 1, 20 do Fight(false) end
	Check("20 monster fights later: the player fight is still there", #probe.playerReports == kept
		and #probe.reports == 12 or print_real(#probe.playerReports, #probe.reports))
	probe.reports, probe.playerReports = {}, {}
	state.target = wasTarget
	C_Timer.NewTicker = wasTicker
	ns.Spec.Resto, UnitPower, UnitPowerMax, state.combat = wasSpec, wasPower, wasMax, wasCombat
	ns.ManaCue.Refresh()
end

for i = #ns.db.log, 1, -1 do -- (the healer totem source line is information, not an error)
	if ns.db.log[i]:find("Healer totems from ", 1, true) or ns.db.log[i]:find("Pack of ", 1, true)
		or ns.db.log[i]:find("Targeted by an enemy ", 1, true) or ns.db.log[i]:find("New enemy alert: ", 1, true)
		or ns.db.log[i]:find("Shield popup: ", 1, true) then table.remove(ns.db.log, i) end
end
Check("log has no errors", #ns.db.log == 0 or (print_real(table.concat(ns.db.log, "\n")) and false))
print_real(failures == 0 and "all passed" or (failures .. " failed"))
os.exit(failures == 0 and 0 or 1)

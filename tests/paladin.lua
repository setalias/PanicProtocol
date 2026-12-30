-- PanicProtocol on a Paladin: the Shaman's pieces sleep, the Paladin's cues decide right.
-- Run through tests/run.lua: PP_CLASS=PALADIN lua5.1 tests/run.lua
local T = TEST
local state, Fire, Check, ns = T.state, T.Fire, T.Check, T.ns

local IDS = { ["Seal of Righteousness"] = 21084, ["Seal of the Crusader"] = 21082, ["Judgement"] = 20271,
	["Holy Strike"] = 679, ["Hammer of Justice"] = 853, ["Devotion Aura"] = 10290, ["Blessing of Might"] = 19740,
	["Lay on Hands"] = 633, ["Divine Protection"] = 498 }
local buffs = {} -- what the Paladin has up: a list of aura tables
local cooldowns = {} -- spell id -> { startTime, duration }
function UnitClass() return "Paladin", "PALADIN" end
function UnitIsDeadOrGhost() return false end
function UnitOnTaxi() return false end
function UnitIsDead() return false end
function UnitCanAttack() return true end
C_Spell.GetSpellInfo = function(name)
	if IDS[name] then return { spellID = IDS[name], iconID = 1000 + IDS[name], name = name } end
end
C_Spell.GetSpellName = function(id) for n, i in pairs(IDS) do if i == id then return n end end end
local function SpellID(spell) return IDS[spell] or spell end
C_Spell.GetSpellTexture = function(spell)
	local id = SpellID(spell)
	for _, i in pairs(IDS) do if i == id then return 1000 + id end end
end
-- In a fight the times are hidden and the game does not say which kind of cooldown it is,
-- so the tiles keep time from your casts.
C_Spell.GetSpellCooldown = function(spell)
	if state.combat then return { startTime = T.SECRET, duration = T.SECRET, isActive = true } end
	local cd = cooldowns[SpellID(spell)] or { startTime = 0, duration = 0 }
	return { startTime = cd.startTime, duration = cd.duration, isActive = cd.duration > 0 }
end
local PROCS = { [20424] = "Seal of Command" } -- a seal's extra hit: same name, no cost
C_Spell.GetSpellPowerCost = function(id)
	if PROCS[id] then return {} end
	return { { type = 0, cost = 20 } }
end
do
	local wasName = C_Spell.GetSpellName
	C_Spell.GetSpellName = function(id) return PROCS[id] or wasName(id) end
end
C_Secrets.ShouldAurasBeSecret = function() return state.combat end
C_UnitAuras.GetAuraDataByIndex = function(_, i)
	if state.combat then return { name = T.SECRET } end
	return buffs[i]
end
state.target = false

Fire("ADDON_LOADED", "PanicProtocol")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")
local P = ns.Paladin
local S = P.State()

Check("paladin: settings loaded", ns.db ~= nil and ns.db.paladin ~= nil)
Check("paladin: no Shaman pieces built", _G.PanicProtocolHUD == nil and _G.PanicProtocolShield == nil
	and _G.PanicProtocolTotemSequence == nil)
Check("paladin: its own pieces built", _G.PanicProtocolPaladin_seal ~= nil and _G.PanicProtocolPaladinStrip ~= nil
	and _G.PanicProtocolRescue ~= nil and _G.PanicProtocolHealth ~= nil)

for _, p in pairs(S.popups) do
	p.icon.frame.GetCenter = function() return 500, 400 end
end
for _, icon in pairs(S.strip.icons) do
	icon.frame.GetCenter = function() return 500, 200 end
end
_G.PanicProtocolRescue.GetCenter = function() return 600, 500 end
_G.PanicProtocolRescue.GetLeft = function() return 566 end
local function Shown(key) return S.popups[key].icon.frame.shown end
-- A refresh, then the fade-outs it started run to their end (the stand-in client has no clock).
local function Tick()
	P.Refresh()
	for _, p in pairs(S.popups) do
		if p.icon.out.playing then
			p.icon.out.playing = false
			p.icon.frame.shown = false
		end
	end
end
local function Attr(key, name) return S.popups[key].click:GetAttribute(name) end

-- Right after a loading screen everything is quiet.
Tick()
Check("grace after loading: nothing asks", not Shown("aura") and not Shown("blessing"))
state.now = state.now + 10

-- Between fights: no aura, no blessing -> both ask; a seal does not (no enemy targeted).
Tick()
Check("no aura -> aura popup", Shown("aura") and S.popups.aura.spell == "Devotion Aura")
Check("no blessing -> blessing popup", Shown("blessing") and S.popups.blessing.spell == "Blessing of Might")
Check("blessing click casts on yourself", Attr("blessing", "unit") == "player"
	and Attr("blessing", "spell") == "Blessing of Might" and S.popups.blessing.click.shown)
Check("no seal, no enemy -> no seal popup", not Shown("seal"))
Check("strikes hidden between fights with no enemy targeted", not S.strip.up)

-- An enemy targeted and no seal: the seal shows quietly for the pull.
state.target = true
Tick()
Check("enemy targeted, no seal -> seal popup glows", Shown("seal")
	and S.popups.seal.spell == "Seal of Righteousness" and S.popups.seal.icon.glowFrame.shown)
Check("enemy targeted -> strikes row up before the fight, with click buttons", S.strip.up
	and S.strip.clicks["Judgement"] ~= nil and S.strip.clicks["Judgement"].shown)
Check("seal tile first in the row, full colour with no seal up", S.strip.order[1] == "seal"
	and S.strip.icons.seal.spell == "Seal of Righteousness" and S.strip.icons.seal.frame.alphaSet == 1
	and not S.strip.icons.seal.strip.shown)
Check("seal tile click casts the seal you would cast", S.strip.clicks.seal ~= nil and S.strip.clicks.seal.shown
	and S.strip.clicks.seal:GetAttribute("spell") == "Seal of Righteousness")
ns.db.paladin.strip.onTarget = false
Tick()
Check("show on target off -> strikes wait for the fight", not S.strip.up)
ns.db.paladin.strip.onTarget = true
state.target = false
Tick()
Check("target dropped -> strikes row and its clicks go", not S.strip.up and not S.strip.clicks["Judgement"].shown)

-- The row is ordered by keys: 1 left, higher numbers right, 0 - = after 9, Shift ones after.
do
	local R = P.KeyRank
	Check("key order: 1 < 2 < 9 < 0 < - < = < S1 < S2", R("1") < R("2") and R("2") < R("9") and R("9") < R("0")
		and R("0") < R("-") and R("-") < R("=") and R("=") < R("S1") and R("S1") < R("S2"))
	Check("key order: other keys after the number row, no key last", R("=") < R("Q") and R("Q") < R("")
		and R("SM4") < R(nil))
	local wasFor = ns.Keybinds.For
	local keys = { ["Judgement"] = "3", ["Holy Strike"] = "1", ["Hammer of Justice"] = "S2", ["Seal of Righteousness"] = "2" }
	ns.Keybinds.For = function(name) return keys[name] or "" end
	local kept = ns.db.paladin.strip.order
	ns.db.paladin.strip.order = nil -- (no order of yours yet)
	P.KeybindsChanged()
	local order = table.concat(S.strip.order, ",")
	Check("first order follows the keys: " .. order, order:find("^Holy Strike,seal,Judgement,Hammer of Justice") ~= nil)
	state.now = state.now + 6
	Tick()
	local saved = ns.db.paladin.strip.order
	Check("and is kept as yours", type(saved) == "table" and saved[1] == "Holy Strike" and saved[2] == "seal")
	-- From then on the keys do not move it, nor does the seal that is up.
	keys["Holy Strike"], keys["Seal of Righteousness"] = "9", "8"
	P.KeybindsChanged()
	Check("fixed: new keys do not move the row", table.concat(S.strip.order, ","):find("^Holy Strike,seal,Judgement") ~= nil)
	-- Your own order from the menu.
	P.SetRowPlace("Judgement", 1)
	P.Apply()
	Check("menu: Judgement to place 1", S.strip.order[1] == "Judgement" and P.RowPlace("Judgement") == 1
		and P.RowPlace("Holy Strike") == 2 and P.RowPlace("seal") == 3)
	P.SetRowPlace("Holy Strike", "off")
	P.Apply()
	Check("menu: hidden tile leaves the row", P.RowPlace("Holy Strike") == "off" and S.strip.order[2] == "seal"
		and not table.concat(S.strip.order, ","):find("Holy Strike"))
	P.SetRowPlace("Holy Strike", 2)
	P.Apply()
	Check("menu: back at place 2", S.strip.order[2] == "Holy Strike" and P.RowPlace("seal") == 3)
	Check("order names every tile once", #P.RowOrder() == #P.ROW_IDS)
	-- Drag and drop in the settings works through these.
	P.MoveRowTile("seal", "Judgement", false)
	P.Apply()
	Check("drag: seal dropped before Judgement", S.strip.order[1] == "seal" and S.strip.order[2] == "Judgement")
	P.MoveRowTile("seal", "Hammer of Justice", true)
	P.Apply()
	local at = {}
	for i, key in ipairs(S.strip.order) do at[key] = i end
	Check("drag: seal dropped after Hammer of Justice", at.seal == at["Hammer of Justice"] + 1)
	P.SetRowPlace("Judgement", "off")
	local tiles = P.RowTiles()
	Check("settings row: your tiles, the hidden one dim at the end", #tiles >= 4 and tiles[#tiles].id == "Judgement"
		and tiles[#tiles].hidden == true and tiles[1].texture ~= nil)
	P.MoveRowTile("Judgement", nil, false)
	Check("right click on a hidden tile: back in the row", P.RowPlace("Judgement") ~= "off")
	ns.Keybinds.For = wasFor
	ns.db.paladin.strip.order = kept
	P.KeybindsChanged()
end

-- Buffs up: the popups go.
buffs = {
	{ name = "Devotion Aura", duration = 0, expirationTime = 0, isFromPlayerOrPlayerPet = true },
	{ name = "Blessing of Might", duration = 3600, expirationTime = state.now + 3000, isFromPlayerOrPlayerPet = true,
		sourceUnit = "player" },
}
Tick()
Check("aura on -> no aura popup", not Shown("aura"))
Check("your blessing on -> no blessing popup", not Shown("blessing"))
buffs[2].sourceUnit = "party1" -- (isFromPlayerOrPlayerPet stays true: any player's buff has it)
Tick()
Check("another Paladin's blessing does not count as yours", Shown("blessing"))
buffs[2].sourceUnit = "player"
Tick()

-- Blessing others does not change the one offered to you (reported 2026-12-28).
do
	IDS["Blessing of Wisdom"] = 19742
	local yours = buffs[2]
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Blessing of Wisdom"]) -- on a friend
	Tick()
	buffs[2] = nil -- yours ran out
	Tick()
	Check("Wisdom on a friend -> your own Might is offered", Shown("blessing")
		and S.popups.blessing.spell == "Blessing of Might" and Attr("blessing", "spell") == "Blessing of Might")
	buffs[2] = { name = "Blessing of Wisdom", duration = 3600, expirationTime = state.now + 3600,
		isFromPlayerOrPlayerPet = true, sourceUnit = "party1" }
	Tick()
	Check("another Paladin's Wisdom on you is not remembered", S.popups.blessing.spell == "Blessing of Might")
	buffs[2].name, buffs[2].sourceUnit = "Greater Blessing of Wisdom", "player"
	Tick()
	Check("your own Wisdom on you -> no popup", not Shown("blessing"))
	buffs[2] = nil
	Tick()
	Check("your own Wisdom ran out -> Wisdom is offered", Shown("blessing")
		and S.popups.blessing.spell == "Blessing of Wisdom")
	buffs[2] = yours
	Tick()
	IDS["Blessing of Wisdom"] = nil
end

-- You cast Seal of the Crusader: remembered as your seal.
buffs[3] = { name = "Seal of the Crusader", duration = 30, expirationTime = state.now + 30,
	isFromPlayerOrPlayerPet = true }
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"])
Check("last seal remembered", ns.db.paladin.seal.last == "Seal of the Crusader")
Check("seal counts as up for 30 s", P.Up("seal") ~= nil and P.Up("seal").name == "Seal of the Crusader")
state.target = true
Tick()
Check("seal tile sweep runs down the seal", S.strip.icons.seal.sweep ~= nil and S.strip.icons.seal.sweep ~= "test")
Check("seal tile shows your seal and its seconds, never glowing", S.strip.icons.seal.spell == "Seal of the Crusader"
	and S.strip.icons.seal.frame.alphaSet == 1 and S.strip.icons.seal.strip.shown
	and S.strip.icons.seal.timeShown ~= nil and not S.strip.icons.seal.glowFrame.shown)
ns.db.paladin.strip.seal = false
P.Apply()
Tick()
Check("seal tile option off -> not in the row", S.strip.order[1] ~= "seal")
ns.db.paladin.strip.seal = true
P.Apply()
state.target = false
Tick()

-- A fight: the seal shows with its time, the strikes row is up, Judgement glows.
Fire("PLAYER_REGEN_DISABLED")
state.combat = true
Check("fight start: seal click armed with your seal", S.popups.seal.click.shown
	and Attr("seal", "spell") == "Seal of the Crusader")
Tick()
Check("seal up in a fight -> gone", not Shown("seal"))
ns.db.paladin.seal.timer = true
Tick()
Check("time left option: seal up -> its timer, no glow", Shown("seal") and S.popups.seal.timer ~= nil
	and not S.popups.seal.icon.glowFrame.shown)
ns.db.paladin.seal.timer = false
Tick()
Check("option off again -> gone", not Shown("seal"))
Check("aura and blessing on -> no popups in a fight", not Shown("aura") and not Shown("blessing"))
Check("their click buttons are set for the fight anyway", Attr("aura", "spell") == "Devotion Aura"
	and S.popups.aura.click.shown and Attr("blessing", "unit") == "player" and S.popups.blessing.click.shown)
-- You die and are raised mid-fight: both are gone, both show, without a glow.
Fire("PLAYER_DEAD")
Tick()
Check("missing in a fight -> aura and blessing popups, no glow", Shown("aura") and Shown("blessing")
	and not S.popups.aura.icon.glowFrame.shown)
ns.db.paladin.aura.inFight = false
Tick()
Check("in a fight option off -> that popup stays away", not Shown("aura") and Shown("blessing"))
ns.db.paladin.aura.inFight = true
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Devotion Aura"])
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Blessing of Might"])
Tick()
Check("cast in the fight -> both gone again", not Shown("aura") and not Shown("blessing"))
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"]) -- (the death took the seal)
Check("strikes row up in a fight", S.strip.up and S.strip.icons["Judgement"].frame.shown
	and S.strip.icons["Hammer of Justice"].frame.shown)
Check("strikes: click buttons armed for the fight", S.strip.clicks["Judgement"] ~= nil
	and S.strip.clicks["Judgement"]:GetAttribute("spell") == "Judgement" and S.strip.clicks["Judgement"].shown)
Check("Judgement is next", S.strip.next == "Judgement")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Judgement"])
Check("Judgement cast -> cooling down, Holy Strike next", not P.Ready("Judgement") and S.strip.next == "Holy Strike")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Holy Strike"])
Check("both cooling -> nothing glows", S.strip.next == nil)
state.now = state.now + 11
Tick()
Check("10 s later Judgement is ready again", P.Ready("Judgement") and S.strip.next == "Judgement")

-- The last 5 seconds of the seal: its icon is back with a countdown, no glow yet.
state.now = P.Up("seal").expires - 4.5
Tick()
Check("seal ends in under 5 s -> icon with a countdown, no glow", Shown("seal")
	and S.popups.seal.icon.count.text == 5 and not S.popups.seal.icon.glowFrame.shown
	and P.sealMissing == false)
ns.db.paladin.seal.warn = 0
Tick()
Check("countdown off -> gone until the seal drops", not Shown("seal"))
ns.db.paladin.seal.warn = 5

-- The seal runs out mid-fight: the popup glows, and the strikes glow steps aside.
state.now = state.now + 25
Tick()
Check("seal gone -> the countdown number is gone too", (S.popups.seal.icon.count.text or "") == "")
Check("seal ran out -> seal popup glows", Shown("seal") and S.popups.seal.icon.glowFrame.shown
	and P.sealMissing == true)
Check("one glow at a time: no strike glows while the seal is missing", S.strip.next == nil)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"])
Check("seal cast -> glow gone", not S.popups.seal.icon.glowFrame.shown and S.strip.next ~= nil)

-- Rescue: health is secret in a fight, so the icons are there (painted by the game) when ready.
Tick()
Check("rescue: Lay on Hands and Divine Protection offered while ready", #S.rescue.shown == 2)
Check("rescue: click buttons in place for the fight, cast on yourself",
	S.rescue.clicks["Lay on Hands"] ~= nil and S.rescue.clicks["Lay on Hands"].shown
	and S.rescue.clicks["Lay on Hands"]:GetAttribute("spell") == "Lay on Hands"
	and S.rescue.clicks["Lay on Hands"]:GetAttribute("unit") == "player"
	and S.rescue.clicks["Divine Protection"].shown and not S.rescue.base["Lay on Hands"].shown)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Lay on Hands"])
Check("rescue: Lay on Hands used -> only Divine Protection", #S.rescue.shown == 1
	and S.rescue.shown[1] == "Divine Protection")
_G.UnitHealth, _G.UnitHealthMax = function() return 80 end, function() return 100 end
Tick()
Check("rescue: health readable and high -> invisible", S.rescue.art["Divine Protection"].shown == true)
_G.UnitHealth, _G.UnitHealthMax = nil, nil

-- The fight ends: strikes go, cooldown truth is read from the game.
state.combat = false
cooldowns[IDS["Hammer of Justice"]] = { startTime = state.now - 5, duration = 45 }
Fire("PLAYER_REGEN_ENABLED")
Check("fight over: strikes hidden", not S.strip.up)
Check("cooldown length learned between fights", not P.Ready("Hammer of Justice")
	and ns.db.cooldowns["Hammer of Justice"] == 45)
Check("fight over: rescue hidden", #S.rescue.shown == 0)
Check("fight over: rescue clicks gone", not S.rescue.clicks["Lay on Hands"].shown)

-- Food: no Well Fed between fights -> the popup, alone too, with the best food in your bags
-- for your level and stats (nothing learned yet).
do
	local FC = ns.FoodCue
	_G.PanicProtocolFood.GetCenter = function() return 548, 600 end
	local bag = { 4540, 5472, 12210, 13931, 1179 } -- bread, a Stamina food, a Strength food, one too high, a drink
	local food = {
		[4540] = { level = 1, text = "Use: Restores 61 health over 18 sec." },
		[5472] = { level = 1, text = "Use: Restores health. You will become well fed and gain 2 Stamina and Spirit." },
		[12210] = { level = 10, text = "Use: Restores health. You will become Well Fed and gain 4 Strength." },
		[13931] = { level = 45, text = "Use: Restores health. You will become well fed and gain 10 Strength." },
		[1179] = { level = 5, text = "Use: Restores mana. Well Fed." },
	}
	_G.UnitLevel = function() return 10 end
	_G.IsInGroup = function() return false end
	_G.IsResting = function() return false end
	_G.C_Container = _G.C_Container or {}
	C_Item = C_Item or {}
	C_Container.GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end
	C_Container.GetContainerItemID = function(_, slot) return bag[slot] end
	_G.C_TooltipInfo = { GetBagItem = function(_, slot)
		return { lines = { { leftText = "Item" }, { leftText = food[bag[slot]].text } } }
	end }
	C_Item.GetItemInfo = function(id) return "Item", nil, 1, 1, food[id].level end
	C_Item.GetItemSpell = function(id)
		if id == 1179 then return "Drink", 430 end
		return "Food", 433
	end
	C_Item.GetItemCount = function(id)
		for _, have in ipairs(bag) do if have == id then return 3 end end
		return 0
	end
	FC.Forget()
	FC.Refresh()
	Check("food: no Well Fed, alone, between fights -> popup", FC.want == true)
	Check("food: picks the Strength food your level may eat", FC.Item() == 12210
		and _G.PanicProtocolFoodClick:GetAttribute("item") == "item:12210")
	bag = { 4540, 5472 }
	Fire("BAG_UPDATE_DELAYED")
	Check("food: none with Strength left -> the Stamina one", FC.Item() == 5472)
	FC.Used(4540)
	buffs[#buffs + 1] = { name = "Well Fed" }
	FC.Refresh()
	Check("food: Well Fed on -> no popup", FC.want == nil)
	Check("food: what you ate is kept for the Paladin only", ns.db.paladin.food.item == 4540 and ns.db.food.item == nil)
	-- A reagent is never your food: not learned, and one learned by an older version is dropped.
	local wasSpell, wasCount = C_Item.GetItemSpell, C_Item.GetItemCount
	C_Item.GetItemSpell = function(id)
		if id == 5635 then return nil end
		return wasSpell(id)
	end
	C_Item.GetItemCount = function(id) return id == 5635 and 3 or wasCount(id) end
	Check("food: a reagent is not food, bread is", not FC.IsFood(5635) and FC.IsFood(4540))
	ns.db.paladin.food.item = 5635
	FC.Forget()
	Check("food: a reagent remembered as your food is dropped for real food", FC.Item() == 5472
		and ns.db.paladin.food.item == nil)
	C_Item.GetItemSpell, C_Item.GetItemCount = wasSpell, wasCount
	Fire("PLAYER_REGEN_DISABLED")
	Check("food: never in a fight", not _G.PanicProtocolFoodClick.shown)
	Fire("PLAYER_REGEN_ENABLED")
end

-- Racial and trinket tiles join the row; the break-free and new-enemy alerts run here too.
do
	local HUD, FA = ns.HUD, ns.FightAlerts
	IDS["Will of the Forsaken"] = 7744
	HUD.Trinkets = function() return { { slot = 13, id = 18853, tex = 133452, name = "Insignia of the Horde" } } end
	HUD.BreaksCC = function() return true end
	local held = false
	HUD.CrowdControlled = function() return held end
	_G.GetInventoryItemCooldown = function() return 0, 0, 1 end
	P.Apply()
	for _, icon in pairs(S.strip.icons) do
		icon.frame.GetCenter = function() return 500, 200 end
	end
	local function InRow(key)
		for _, k in ipairs(S.strip.order) do if k == key then return true end end
		return false
	end
	Check("row: your racial and your trinket are tiles too", InRow("Will of the Forsaken") and InRow("trinket13"))
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	Tick()
	Check("trinket tile: click uses the slot", S.strip.clicks["trinket13"]:GetAttribute("type") == "item"
		and S.strip.clicks["trinket13"]:GetAttribute("item") == "13")
	Check("not held: the trinket does not glow", S.strip.next ~= "trinket13")
	held = true
	Tick()
	Check("stunned with a trinket that frees you: it is the one glow", S.strip.next == "trinket13"
		and S.strip.icons["trinket13"].glowFrame.shown and not S.strip.icons["Judgement"].glowFrame.shown)
	FA.Refresh()
	Check("break-free alert shows on a Paladin", _G.PanicProtocolBreakFree ~= nil and _G.PanicProtocolBreakFree.shown)
	held = false
	state.now = state.now + 2
	ns.Matchup.roster["Player-1-ROGUE"] = { class = "ROGUE", seen = state.now }
	FA.Refresh()
	Check("new-enemy alert shows on a Paladin", FA.Alert() == "ROGUE")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	state.now = state.now + 10
	ns.Matchup.roster["Player-1-ROGUE"] = { class = "ROGUE", seen = state.now }
	FA.Watch()
	Check("the same enemy right after the fight is not told twice", FA.Alert() == nil)
	ns.Matchup.roster["Player-2-HUNTER"] = { class = "HUNTER", seen = state.now }
	FA.Watch()
	Check("between fights: an enemy player on you sets off the alert", FA.Alert() == "HUNTER")
	state.now = state.now + 10
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	ns.Matchup.roster["Player-3-MAGE"] = { class = "MAGE", seen = state.now }
	FA.Watch()
	Check("the one who starts the fight is told too (no class HUD here)", FA.Alert() == "MAGE")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	ns.db.paladin.strip.trinket = false
	P.Apply()
	Check("trinket option off: no tile", not InRow("trinket13"))
	ns.db.paladin.strip.trinket = true
	P.Apply()
end

-- Tooltips: the Paladin has its own switch, on by default, whatever the Shaman chose.
ns.db.tooltips = false
Check("tooltips on for the Paladin with the Shaman's switch off", ns.TipsOn() == true
	and S.strip.icons["Judgement"].tip ~= nil and S.strip.icons["Judgement"].tip() == "Judgement")
ns.db.paladin.tooltips = false
Check("the Paladin's own switch turns them off", ns.TipsOn() == false)
ns.db.paladin.tooltips, ns.db.tooltips = true, true

-- Every seal counts: one this file does not list, and a seal picked in the settings.
do
	IDS["Seal of Command"], IDS["Seal of Testing"] = 20375, 99001
	ns.db.paladin.twist.enabled = false -- (seal swapping has its own tests below)
	state.combat = true -- (in a fight your casts are all there is to go by)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 20375)
	Check("Seal of Command cast -> it is your seal", P.Up("seal").name == "Seal of Command"
		and ns.db.paladin.seal.last == "Seal of Command")
	local ends = P.Up("seal").expires
	state.now = state.now + 12
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 20424)
	Check("Seal of Command's extra hit does not restart the seal's timer", P.Up("seal").expires == ends)
	for i = #ns.db.log, 1, -1 do
		if ns.db.log[i]:find("is a proc", 1, true) then table.remove(ns.db.log, i) end
	end
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 99001)
	Check("a seal nobody listed counts as a seal too", P.Up("seal").name == "Seal of Testing"
		and P.Want("seal") == "Seal of Testing")
	local found = {}
	for _, name in ipairs(P.Seals()) do found[name] = true end
	Check("settings list every seal you know", found["Seal of Command"] and found["Seal of Testing"]
		and found["Seal of Righteousness"] and not found["Seal of Light"])
	ns.db.paladin.seal.which = "Seal of Command"
	Check("a picked seal wins over the last cast", P.Want("seal") == "Seal of Command")
	ns.db.paladin.seal.which = "auto"
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"])
	state.combat = false
	Tick()
end

-- A pack of 3 or more: Consecration is the one to press, when you know it and it is ready.
do
	local wasPack = ns.Matchup.PackCount
	local pack = 3
	ns.Matchup.PackCount = function() return pack end
	Check("pack of 3 without Consecration known: the usual order", P.NextPress() ~= "Consecration")
	IDS["Consecration"] = 26573
	Check("pack of 3: Consecration first", P.NextPress() == "Consecration")
	pack = 2
	Check("two enemies: not Consecration", P.NextPress() ~= "Consecration")
	pack = 4
	ns.db.paladin.strip.pack = false
	Check("option off: not Consecration", P.NextPress() ~= "Consecration")
	ns.db.paladin.strip.pack = true
	IDS["Consecration"] = nil
	ns.Matchup.PackCount = wasPack
end

-- A tile you cannot cast is grey and dim: no mana, or Judgement with no seal up.
do
	local noMana = {}
	C_Spell.IsSpellUsable = function(spell) return not noMana[spell], noMana[spell] or false end
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"])
	state.now = state.now + 20 -- (every strike is off cooldown)
	Tick()
	local j = S.strip.icons["Judgement"]
	Check("seal up and mana: Judgement is bright", not P.Unusable("Judgement") and not j.off)
	noMana["Judgement"] = true
	Tick()
	Check("out of mana: Judgement blue, not faded, and not the one to press", P.Unusable("Judgement")
		and j.frame.alphaSet == 1 and j.off == "mana" and S.strip.next ~= "Judgement")
	noMana["Judgement"] = nil
	state.now = state.now + 31 -- the seal ran out
	Tick()
	Check("no seal up: Judgement faded to a quarter", P.Unusable("Judgement") and j.frame.alphaSet == 0.25
		and j.off == "other")
	Fire("SPELL_UPDATE_COOLDOWN")
	Check("no seal up: still faded after a cooldown redraw", j.frame.alphaSet == 0.25)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", IDS["Seal of the Crusader"])
	Tick()
	Check("seal back: Judgement bright again", j.frame.alphaSet == 1 and j.off == nil)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
end

-- The sleeping bag's buff: a warning 5 minutes before it ends and once it is gone (2026-12-29).
do
	local SC = ns.SleepCue
	local frame, button = _G.PanicProtocolSleep, _G.PanicProtocolSleepClick
	frame.GetCenter = function() return 596, 600 end
	local wasCount, wasBuffs, wasLevel, wasResting = C_Item.GetItemCount, buffs, _G.UnitLevel, _G.IsResting
	local bags, level, resting = 1, 34, false
	C_Item.GetItemCount = function(id) return id == 211527 and bags or 0 end
	_G.UnitLevel = function() return level end
	_G.IsResting = function() return resting end
	state.combat = false
	state.now = state.now + 10
	local function Rested(left)
		buffs = { { name = "Well-Rested", spellId = 429959, expirationTime = state.now + left } }
		SC.Refresh()
	end
	Rested(7200)
	Check("sleeping bag: buff fresh -> no popup", SC.want == nil and not button.shown)
	Rested(301)
	Check("sleeping bag: just over 5 minutes left -> no popup", SC.want == nil)
	Rested(299)
	Check("sleeping bag: under 5 minutes -> popup, click uses the bag", SC.want == "ending" and frame.shown
		and button.shown and button:GetAttribute("item") == "item:211527")
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	SC.Refresh()
	Check("sleeping bag: never in a fight", SC.want == nil and not button.shown)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("sleeping bag: back after the fight", SC.want == "ending")
	SC.Dismiss()
	Check("sleeping bag: right click sends the countdown away", SC.want == nil)
	buffs = {}
	SC.Refresh()
	Check("sleeping bag: gone -> warns again", SC.want == "gone" and button.shown)
	SC.Dismiss()
	state.now = state.now + 3600
	SC.Refresh()
	Check("sleeping bag: gone and dismissed -> stays away", SC.want == nil)
	Rested(7200)
	buffs = {}
	SC.Refresh()
	Check("sleeping bag: renewed since -> warns again", SC.want == "gone")
	buffs = { { name = "Resting", spellId = 1331671, expirationTime = 0 } }
	SC.Refresh()
	Check("sleeping bag: lying on it -> quiet", SC.want == nil)
	buffs = {}
	resting = true
	SC.Refresh()
	Check("sleeping bag: quiet in an inn", SC.want == nil)
	ns.db.sleep.resting = true
	SC.Refresh()
	Check("sleeping bag: in an inn when asked", SC.want == "gone")
	ns.db.sleep.resting, resting = false, false
	bags = 0
	SC.Refresh()
	Check("sleeping bag: none in the bags -> quiet", SC.want == nil)
	bags, level = 1, 60
	SC.Refresh()
	Check("sleeping bag: level 60 -> quiet", SC.want == nil)
	level = 34
	buffs = { { name = T.SECRET, spellId = T.SECRET } }
	SC.Refresh()
	Check("sleeping bag: hidden buffs -> no false alarm", SC.want == nil)
	ns.db.sleep.enabled = false
	buffs = {}
	SC.Refresh()
	Check("sleeping bag: off -> quiet", SC.want == nil)
	ns.db.sleep.enabled = true
	Check("sleeping bag: preview, and back", SC.Preview(true) == true and frame.shown and SC.Preview(nil) == false)
	C_Item.GetItemCount, buffs, _G.UnitLevel, _G.IsResting = wasCount, wasBuffs, wasLevel, wasResting
	SC.Refresh()
end

-- Dying takes everything: the popups ask again once alive.
buffs = {}
Fire("PLAYER_DEAD")
Tick()
Check("after a death the aura popup asks again", Shown("aura"))

-- The low mana cue is the Shaman's, awake here too.
Check("mana cue built on a Paladin", _G.PanicProtocolMana ~= nil)

-- Turned off: nothing.
ns.db.paladin.aura.enabled = false
Tick()
Check("aura cue off -> no popup", not Shown("aura"))
ns.db.paladin.aura.enabled = true
ns.db.enabled = false
Tick()
Check("addon off -> nothing", not Shown("aura") and not Shown("blessing"))
ns.db.enabled = true

-- Preview and unlock.
Check("test shows everything", P.Test() == true and Shown("seal") and Shown("aura") and Shown("blessing")
	and S.strip.icons["Judgement"].frame.shown and #S.rescue.shown == 2 and ns.HealthCue.Previewing())
Check("test again closes it", P.Test() == false and not ns.HealthCue.Previewing())
P.SetUnlocked(true)
Check("unlock: every piece up, no click buttons", ns.db.locked == false and Shown("seal")
	and not S.popups.seal.click.shown and ns.HealthCue.Previewing())
Fire("PLAYER_REGEN_DISABLED")
Check("a fight locks the pieces", ns.db.locked == true and P.State().mode == "live")
Fire("PLAYER_REGEN_ENABLED")

-- Commands and the settings window.
SlashCmdList.PANICPROTOCOL("test")
SlashCmdList.PANICPROTOCOL("test")
SlashCmdList.PANICPROTOCOL("unlock")
SlashCmdList.PANICPROTOCOL("lock")
SlashCmdList.PANICPROTOCOL("reset")
SlashCmdList.PANICPROTOCOL("vs rogue") -- a Shaman command: only the help answers
SlashCmdList.PANICPROTOCOL("options")
Check("paladin settings window opens", _G.PanicProtocolSettings ~= nil)
for _, key in ipairs({ "general", "commands", "seal", "upkeep", "strikes", "health", "mana", "food", "sleep", "alerts" }) do
	ns.Options.Open(key)
end
local pages = ns.Options.pages
Check("paladin pages, no Shaman pages", pages.seal and pages.strikes and pages.upkeep and pages.health
	and not pages.hud and not pages.picker)
ns.Options.Open("hud") -- a Shaman page saved as the last one shown: no error
ns.Options.ApplyAll()

-- The fight recorder.
do
	local F = ns.db.fights
	local function Clean() F.players, F.others = {}, {} end
	Clean()
	state.target = true
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-8", 679)
	state.now = state.now + 1
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	state.now = state.now + 2
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-9", 20271)
	Fire("UNIT_COMBAT", "player", "WOUND", "CRITICAL", T.SECRET, 1)
	state.now = state.now + 2
	Fire("LOSS_OF_CONTROL_ADDED", "player", 1)
	Fire("PLAYER_DEAD")
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	local text = F.players[1] or F.others[1] or ""
	Check("recorder: one fight kept", #F.players + #F.others == 1)
	Check("recorder: the opener, a cast, a crit, control and death in order",
		text:find("-1.0s cast Holy Strike.*+2.0s cast Judgement.*+2.0s on you: WOUND CRITICAL school 1"
			.. ".*+4.0s YOU LOST CONTROL.*+4.0s YOU DIED.*+4.0s fight over") ~= nil or print(text))
	Check("recorder: the Paladin's upkeep and glow, no error", text:find("seal: ", 1, true) ~= nil
		and text:find("glows: ", 1, true) ~= nil and text:find("ERROR", 1, true) == nil or print(text))
	-- A long fight keeps its end; the lists stay short.
	for _ = 1, 30 do
		state.combat = true
		Fire("PLAYER_REGEN_DISABLED")
		for _ = 1, 600 do Fire("UNIT_COMBAT", "player", "WOUND", "", T.SECRET, 1) end
		state.now = state.now + 60
		Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-9", 20271)
		state.combat = false
		Fire("PLAYER_REGEN_ENABLED")
	end
	local size = 0
	for _, list in ipairs({ F.players, F.others }) do
		for _, t in ipairs(list) do size = size + #t end
	end
	text = F.players[#F.players] or F.others[#F.others]
	Check("recorder: lists and texts are capped", #F.players <= 10 and #F.others <= 4 and size < 120000 and #text < 8400)
	Check("recorder: a long fight keeps its end", text:find("earlier lines left out", 1, true) ~= nil
		and text:find("cast Judgement", 1, true) ~= nil)
	SlashCmdList.PANICPROTOCOL("fights off")
	Clean()
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	state.now = state.now + 9
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("recorder off: nothing kept", #F.players + #F.others == 0)
	SlashCmdList.PANICPROTOCOL("fights on")
	SlashCmdList.PANICPROTOCOL("fights")
	SlashCmdList.PANICPROTOCOL("fights clear")
	Check("recorder back on", F.enabled == true)
	state.target = false
end

-- The 2026-12-29 round: stop cue, creature kinds, Purify, mana for Consecration, the judged
-- effect, the solo aura.
do
	ns.db.locked = true
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	local kind = "Beast"
	local wasCount = ns.Matchup.PackCount
	ns.Matchup.PackCount = function() return 0 end
	UnitCreatureType = function() return kind end
	local was = { exists = UnitExists, usable = C_Spell.IsSpellUsable, power = UnitPower, max = UnitPowerMax }
	UnitExists = function() return true end
	C_Spell.IsSpellUsable = function() return true, false end
	IDS["Repentance"], IDS["Exorcism"], IDS["Turn Undead"] = 20066, 879, 2878
	IDS["Blessing of Freedom"], IDS["Purify"], IDS["Blessing of Protection"] = 1044, 1152, 1022
	IDS["Seal of Command"], IDS["Consecration"], IDS["Retribution Aura"] = 20375, 26573, 7294
	state.target = true
	state.combat = true
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-s1", 20375)
	Check("kinds: Exorcism does not fit a beast", P.TargetFits("Exorcism") == false and P.Unusable("Exorcism"))
	Check("kinds: Repentance does not fit a beast", P.WhyNot("Repentance") == "target")
	Tick()
	Check("wrong target: the tile is nearly gone", S.strip.icons["Exorcism"] == nil
		or S.strip.icons["Exorcism"].frame.alphaSet == 0.15)
	Check("kinds: Judgement fits anything", P.TargetFits("Judgement") == nil)
	Check("no cast going on: nothing to stop", P.StopPress() == nil)
	Fire("UNIT_SPELLCAST_START", "target")
	Check("target casts: Hammer of Justice", P.StopPress() == "Hammer of Justice")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-h1", 853)
	Check("after the hammer: the cast is stopped", P.StopPress() == nil)
	Fire("UNIT_SPELLCAST_START", "target")
	Check("hammer cooling, a beast: no Repentance", P.StopPress() == nil)
	kind = "Humanoid"
	Check("hammer cooling, a humanoid: Repentance", P.StopPress() == "Repentance")
	ns.db.paladin.strip.stop = false
	Check("stop cue off", P.StopPress() == nil)
	ns.db.paladin.strip.stop = true
	Fire("UNIT_SPELLCAST_STOP", "target")
	Check("the cast ended: nothing to stop", P.StopPress() == nil)
	state.now = state.now + 61
	kind = "Undead"
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-j1", 20271)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-hs1", 679)
	Check("undead, Judgement and Holy Strike cooling: Exorcism glows", P.NextPress() == "Exorcism")
	Check("Seal of Command leaves no judged effect", P.State().judged == nil)
	kind = "Démon"
	Check("kinds: the French demon counts", P.TargetFits("Exorcism") == true)
	kind = T.SECRET
	Check("kind hidden: Exorcism neither dim nor glowing", P.Unusable("Exorcism") == false
		and P.NextPress() ~= "Exorcism")
	-- The judged effect: from a Judgement with Seal of the Crusader, gone on a new target.
	state.now = state.now + 20
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-s2", 21082)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-j2", 20271)
	local j = P.State().judged
	Check("judged: Seal of the Crusader for 10 s", j and j.name == "Seal of the Crusader" and j.duration == 10)
	Tick()
	local tile = S.strip.icons.judged
	Check("judged: its tile shows", tile ~= nil and tile.frame.alphaSet == 1)
	state.now = state.now + 11
	Tick()
	Check("judged: gone when it ran out", tile.frame.alphaSet == 0)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-j3", 20271)
	Fire("PLAYER_TARGET_CHANGED")
	Check("judged: forgotten on a new target", P.State().judged == nil)
	-- The row has the new tiles, and Freedom's click is for you.
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Fire("SPELLS_CHANGED")
	for _, icon in pairs(S.strip.icons) do
		icon.frame.GetCenter = function() return 500, 200 end
	end
	Tick()
	Check("row: Repentance, Turn Undead and Blessing of Freedom", S.strip.icons["Repentance"] ~= nil
		and S.strip.icons["Turn Undead"] ~= nil and S.strip.icons["Blessing of Freedom"] ~= nil)
	local fb = S.strip.clicks["Blessing of Freedom"]
	Check("Blessing of Freedom click casts on you", fb ~= nil and fb:GetAttribute("unit") == "player")
	-- Mana for Consecration: plenty, then too little for the seal and a Judgement after it.
	local wasPack, wasCost = wasCount, C_Spell.GetSpellPowerCost
	ns.Matchup.PackCount = function() return 3 end
	C_Spell.GetSpellPowerCost = function(id)
		return { { type = 0, cost = id == 26573 and 235 or 50 } }
	end
	local mp = 1000
	UnitPower = function() return mp end
	UnitPowerMax = function() return 1000 end
	state.now = state.now + 30
	Tick()
	Check("mana: read between fights", P.State().mana.est == 1000)
	Check("pack and plenty of mana: Consecration", P.NextPress() == "Consecration")
	mp = 300
	Tick()
	Check("pack but 300 mana: Consecration stays quiet", P.LeavesEmpty("Consecration") == true
		and P.NextPress() ~= "Consecration")
	mp = 1000
	Tick()
	UnitPower = function() return T.SECRET end
	state.combat = true
	Fire("PLAYER_REGEN_DISABLED")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-c1", 26573)
	Check("mana in a fight: the cast's cost comes off", P.State().mana.est == 765)
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	UnitPower, UnitPowerMax = was.power, was.max
	ns.Matchup.PackCount, C_Spell.GetSpellPowerCost = wasPack, wasCost
	-- Purify: up while a poison is on you, gone without one.
	local pur = S.popups.purify
	Check("purify: its popup exists", pur ~= nil and _G.PanicProtocolPaladin_purifyClick ~= nil)
	local keep = buffs
	buffs = { { name = "Devotion Aura", duration = 0, expirationTime = 0 },
		{ name = "Blessing of Might", duration = 600, expirationTime = state.now + 500, sourceUnit = "player" } }
	Tick()
	Check("purify: hidden with nothing on you", not pur.icon:IsShown())
	buffs[3] = { name = "Deadly Poison", dispelName = "Poison", duration = 12, expirationTime = state.now + 12 }
	Tick()
	Check("purify: up with a poison on you", pur.icon:IsShown() and pur.spell == "Purify"
		and pur.click:GetAttribute("unit") == "player")
	buffs[3] = nil
	Tick()
	Check("purify: gone when it is", pur.spell == nil)
	-- The solo aura: alone with Devotion on, Retribution is offered; choosing one alone ends it.
	local aura = S.popups.aura
	ns.db.paladin.aura.soloPick = nil
	Tick()
	Check("solo aura: Retribution offered", P.SoloAura() == "Retribution Aura" and aura.spell == "Retribution Aura")
	IsInGroup = function() return true end
	Tick()
	Check("solo aura: not in a group", P.SoloAura() == nil and aura.spell == nil)
	IsInGroup = function() return false end
	ns.db.paladin.aura.soloPick = "Devotion Aura"
	Tick()
	Check("solo aura: the one you chose alone is fine", P.SoloAura() == nil)
	ns.db.paladin.aura.soloPick = nil
	ns.db.paladin.aura.solo = false
	Check("solo aura: option off", P.SoloAura() == nil)
	ns.db.paladin.aura.solo = true
	buffs = keep
	for _, n in ipairs({ "Repentance", "Exorcism", "Turn Undead", "Blessing of Freedom", "Purify",
		"Blessing of Protection", "Seal of Command", "Consecration", "Retribution Aura" }) do
		IDS[n] = nil
	end
	UnitExists, C_Spell.IsSpellUsable = was.exists, was.usable
	UnitCreatureType = nil
	state.target = false
	Fire("SPELLS_CHANGED")
	Tick()
end

-- Seal swapping: the priority seal, the game-drawn echo slots, the swap glow, the clicks.
do
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("swap: off without Seal of Command", P.Twisting() == false)
	local slots = {}
	local wasCreate = CreateFrame
	CreateFrame = function(kind, name, parent, template)
		local f = wasCreate(kind, name, parent, template)
		if kind == "AuraContainer" then
			f.SetUnit = function(self, unit) self.unit = unit end
			f.AddAuraSlot = function(self, key, filter, opts)
				slots[#slots + 1] = { key = key, filter = filter, ids = opts.candidateFilters.includeSpellIDs, unit = self.unit }
				local button = wasCreate("Frame")
				local made = button.CreateTexture
				button.CreateTexture = function(...)
					slots[#slots].textures = (slots[#slots].textures or 0) + 1
					return made(...)
				end
				button.SetApplicationBar = function(_, bar, o) slots[#slots].bar, slots[#slots].range = bar, o end
				opts.initializeFrame(button)
			end
		end
		return f
	end
	C_AddOns.IsAddOnLoaded = function() return true end
	IDS["Seal of Command"] = 20375
	ns.db.paladin.twist.enabled = true
	ns.db.paladin.seal.last = "Seal of Righteousness"
	Fire("SPELLS_CHANGED")
	Tick()
	Check("swap: on with both seals", P.Twisting() == true)
	Check("swap: the reminder offers Seal of Command, not the last one cast", P.Want("seal") == "Seal of Command")
	Check("swap: two game-drawn slots on your buffs", #slots == 3 and slots[1].ids[1311703] and slots[3].ids[1311704]
		and slots[1].filter == "HELPFUL|PLAYER" and slots[1].unit == "player")
	Check("swap: the icon and its glow are bars the game fills at the third real stack", slots[1].bar ~= nil
		and slots[1].range.minApplications == 2 and slots[1].range.maxApplications == 3
		and slots[2].key == "echoGlow" and slots[2].ids[1311703] and slots[2].range.maxApplications == 3
		and slots[3].bar == nil)
	Check("swap: no glow of its own on the swap out's button (it showed before the icon)",
		slots[1].textures == 2 and slots[3].textures == 3)
	local tw = P.State().twist
	_G.PanicProtocolPaladinTwist.GetCenter = function() return 700, 500 end
	state.target = true
	Fire("PLAYER_REGEN_DISABLED")
	state.combat = true
	local c1 = _G.PanicProtocolPaladinTwistClick
	Check("swap: its click armed for the fight, left out and right back", c1 ~= nil and c1.shown
		and c1:GetAttribute("spell1") == "Seal of Righteousness" and c1:GetAttribute("spell2") == "Seal of Command")
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-t1", 20375)
	Fire("PLAYER_SWING")
	Fire("PLAYER_SWING")
	Tick()
	Check("swap: the game decides when the icon shows, ours only stays out of the way",
		tw.holders[1].alphaSet == 0.5 and tw.holders[1].glowGame.alphaSet == 1)
	Fire("PLAYER_SWING")
	Tick()
	Check("swap: three echoes of Command: swap to Righteousness glows", P.SwapNow(1) == true
		and tw.holders[1].alphaSet == 0.5 and tw.holders[1].glowGame.alphaSet == 1 and not tw.holders[1].ring.shown)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-t2", 21084)
	Tick()
	Check("swap: swapped, the glow goes and the button stays", P.SwapNow(1) == false
		and tw.holders[1].glowGame.alphaSet == 0 and tw.holders[1].alphaSet == 0.5)
	Fire("PLAYER_SWING")
	Tick()
	Check("swap: stacks spent, Righteousness up: the way back to Command shows", P.SwapNow(2) == true
		and tw.holders[2].alphaSet == 0.5)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-t3", 20375)
	Tick()
	Check("swap: back on Command, its symbol goes at once", tw.holders[2].alphaSet == 0)
	Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-t4", 21084)
	Tick()
	state.now = state.now + 16
	Check("swap: echoes run out after 15 s", P.SwapNow(2) == false)
	ns.db.paladin.twist.enabled = false
	Check("swap: option off", P.Twisting() == false and P.Want("seal") == "Seal of Righteousness")
	ns.db.paladin.twist.enabled = true
	state.combat = false
	Fire("PLAYER_REGEN_ENABLED")
	Check("swap: clicks gone after the fight", not c1.shown)
	IDS["Seal of Command"] = nil
	CreateFrame = wasCreate
	state.target = false
	Fire("SPELLS_CHANGED")
	Tick()
end

for i = #ns.db.log, 1, -1 do -- (an alert line is information, not an error)
	if ns.db.log[i]:find("New enemy alert: ", 1, true) then table.remove(ns.db.log, i) end
end
Check("log has no errors", #ns.db.log == 0 or (print(table.concat(ns.db.log, "\n")) and false))
T.Done()

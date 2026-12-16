-- More "fix this now" popups, in fixed spots around the shield popup (they never rearrange):
--   weapon buff   main hand / off hand imbue gone (readable in combat on Forever)
--   totems        one per element (fire, earth, water, air) while that slot is empty in combat;
--                 the game hides totem data in combat, so the popup's visibility is handed the
--                 game's own secret yes/no (SetAlphaFromBoolean) and we never read it.
-- They show in combat; the weapon popup also out of combat unless turned off.

local _, ns = ...

local Reminders = {}
ns.Reminders = Reminders

local IMBUES = { "Windfury Weapon", "Flametongue Weapon", "Frostbrand Weapon", "Rockbiter Weapon" }
local IMBUE_ICON = {
	["Windfury Weapon"] = "Interface\\Icons\\Spell_Nature_Cyclone",
	["Flametongue Weapon"] = "Interface\\Icons\\Spell_Fire_FlameTounge",
	["Frostbrand Weapon"] = "Interface\\Icons\\Spell_Frost_FrostBrand",
	["Rockbiter Weapon"] = "Interface\\Icons\\Spell_Nature_RockBiter",
}

-- Totem slots in the game's order, with an icon for an element you have not used yet.
local TOTEMS = {
	{ key = "fire", slot = 1, icon = "Interface\\Icons\\Spell_Fire_SearingTotem" },
	{ key = "earth", slot = 2, icon = "Interface\\Icons\\Spell_Nature_StoneSkinTotem" },
	{ key = "water", slot = 3, icon = "Interface\\Icons\\INV_Spear_04" },
	{ key = "air", slot = 4, icon = "Interface\\Icons\\Spell_Nature_Windfury" },
}

-- Spots relative to the shield popup's center (x, y), at scale 1.
local SPOTS = {
	main = { -54, 0 },
	off = { -101, 0 },
	fire = { -72, -70 },
	earth = { -24, -70 },
	water = { 24, -70 },
	air = { 72, -70 },
}
local SMALL = 39 -- 75% of the old 52, to sit with the 42 shield (sandy)

local icons = {}

-- The names of the totem reminder keys, for commands.
Reminders.TOTEM_KEYS = { fire = true, earth = true, water = true, air = true }
local memory = { imbue = nil, totemIcon = {} }
Reminders.memory = memory

-- -------------------------------------------------------------------- building

-- One popup icon at its fixed spot next to the shield popup.
local function Make(key)
	local icon = ns.NewIcon("PanicProtocolReminder_" .. key, SMALL)
	local anchor = _G.PanicProtocolShield
	local spot = SPOTS[key]
	icon.frame:ClearAllPoints()
	if anchor then
		icon.frame:SetPoint("CENTER", anchor, "CENTER", spot[1], spot[2])
	else
		icon.frame:SetPoint("CENTER", UIParent, "CENTER", spot[1], 190 + spot[2])
	end
	icons[key] = icon
	icon:SetTip(function()
		if key == "main" or key == "off" then
			return Reminders.ImbueName()
		end
		return ns.Matchup.TotemFor(key)
	end)
	return icon
end

-- Builds every reminder icon once (after the shield popup exists).
function Reminders.Build()
	if icons.main then
		return
	end
	for key in pairs(SPOTS) do
		Make(key)
	end
	Reminders.SetScale(ns.Scale("reminders"))
end

local DOCK_SLOT = { main = 2, off = 3 } -- upkeep slots in the HUD, counted from the right

-- Same scale as the other cues. Spots scale with it because they hang off the shield popup.
-- While the popups live inside the HUD, the weapon popups take its upkeep slots instead.
function Reminders.SetScale(scale)
	local docked = ns.HUD and ns.HUD.Docked()
	local anchor = _G.PanicProtocolShield
	for key, icon in pairs(icons) do
		local f = icon.frame
		local spot = SPOTS[key]
		f:ClearAllPoints()
		if docked and DOCK_SLOT[key] then
			local s = ns.HUD.DockScale(SMALL)
			f:SetScale(s)
			f:SetPoint(ns.HUD.DockSpot(ns.HUD.DockSlot(key), s))
		else
			f:SetScale(scale)
			if anchor and not docked then
				f:SetPoint("CENTER", anchor, "CENTER", spot[1], spot[2])
			else
				f:SetPoint("CENTER", UIParent, "CENTER", spot[1], 190 + spot[2])
			end
		end
	end
end

-- -------------------------------------------------------------------- weapon

-- The temporary imbue on a hand (1 main, 2 off): a table with timeLeft (seconds), or false when
-- there is none, or nil when it cannot be read. The old GetWeaponEnchantInfo comes first: it
-- reports the shaman imbue itself, in milliseconds, readable in combat (probe 2026-12-08). The
-- newer C_Item list also holds other entries (its first entry said "no enchant" while an imbue
-- was up, and another entry read as 9 minutes), so it is only a fallback.
local function Imbue(hand)
	if type(GetWeaponEnchantInfo) == "function" then
		local ok, mh, mhLeft, _, _, oh, ohLeft = pcall(GetWeaponEnchantInfo)
		if ok then
			local has, left = mh, mhLeft
			if hand == 2 then
				has, left = oh, ohLeft
			end
			if not ns.IsSecret(has) then
				if has then
					left = ns.Num(left)
					return { timeLeft = left and left / 1000 or 1 }
				end
				return false
			end
		end
	end
	local I = C_Item
	if type(I) == "table" and type(I.GetWeaponEnchantInfo) == "function" and Enum and Enum.WeaponSlot then
		local slot = hand == 1 and Enum.WeaponSlot.MainHand or Enum.WeaponSlot.OffHand
		local ok, list = pcall(I.GetWeaponEnchantInfo, slot)
		if ok and type(list) == "table" then
			local okLoop, result = pcall(function()
				for _, info in ipairs(list) do
					local has = info.hasEnchant
					if ns.IsSecret(has) then
						return nil
					end
					if has then
						return { timeLeft = 1 } -- present; its time is not trusted
					end
				end
				return false
			end)
			if okLoop then
				return result
			end
		end
	end
	return nil
end

-- True when the off hand holds a weapon (so it can take an imbue).
local function OffHandWeapon()
	local id = type(GetInventoryItemID) == "function" and GetInventoryItemID("player", 17)
	if not id or ns.IsSecret(id) then
		return false
	end
	local I = C_Item
	if type(I) == "table" and type(I.GetItemInfoInstant) == "function" then
		local ok, _, _, _, _, _, classID = pcall(I.GetItemInfoInstant, id)
		return ok and classID == 2
	end
	return false
end

-- True when you know at least one weapon imbue.
local function KnowsImbue()
	for _, name in ipairs(IMBUES) do
		local ok, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(name))
		if ok and type(info) == "table" then
			return true
		end
	end
	return false
end

-- The icon to show: the imbue you cast last, else
-- the first one you know.
local function ImbueIcon()
	local name = memory.imbue
	if not name then
		for _, n in ipairs(IMBUES) do
			local ok, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(n))
			if ok and type(info) == "table" then
				name = n
				break
			end
		end
	end
	local ok, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(name or ""))
	if ok and type(info) == "table" and info.iconID and not ns.IsSecret(info.iconID) then
		return info.iconID
	end
	return IMBUE_ICON[name or "Windfury Weapon"]
end

-- The popup icon for a key (main, off, fire, ...), or nil before Build.
function Reminders.Icon(key)
	return icons[key]
end

-- The imbue a click on a hand's popup casts: the last one you cast, else the first you know.
function Reminders.ImbueName()
	if memory.imbue then
		return memory.imbue
	end
	for _, n in ipairs(IMBUES) do
		local ok, info = ns.Try(C_Spell and C_Spell.GetSpellInfo, ns.Loc(n))
		if ok and type(info) == "table" then
			return n
		end
	end
	return nil
end

-- True when a hand's popup can show at all (popup on, imbue known, a weapon in that hand).
-- Healers get it too, out of combat only (see InFights).
function Reminders.HandUsable(hand)
	return ns.db.weapon.enabled and KnowsImbue() and (hand == 1 or OffHandWeapon()) and true or false
end

-- True when the weapon popup may show (and be clicked) in a fight. Not as a healer: Forever
-- has no healing imbue, so a missing one is never worth a mid-fight nag (sandy 2026-12-16).
-- The popup used to show out of combat as a healer with no click button over it.
function Reminders.InFights()
	return not ns.Spec.Resto()
end

-- Shows or hides one hand's popup.
local function RefreshHand(hand, key, combat)
	local icon = icons[key]
	local db = ns.db.weapon
	local wanted = db.enabled and (combat and Reminders.InFights() or not combat and db.outOfCombat)
		and Reminders.HandUsable(hand)
	local early -- minutes left, when the popup is up ahead of time
	if wanted then
		local imbue = Imbue(hand)
		if imbue then
			-- Running out soon: remind ahead of time, but never mid-fight (not a priority there).
			local lead = db.early ~= false and (tonumber(db.earlyMinutes) or 5) * 60
			if lead and not combat and imbue.timeLeft > 1 and imbue.timeLeft <= lead then
				early = math.ceil(imbue.timeLeft / 60)
			else
				wanted = false
			end
		elseif imbue == nil then
			wanted = false -- unreadable: show nothing rather than guess
		end
	end
	if wanted then
		icon:SetIcon(ImbueIcon())
		icon:SetLabel(nil)
		icon:SetCount(early and (early .. "m") or nil)
		icon:Glow(not early and ns.UpkeepGlow())
		icon:Appear()
	elseif icon:IsShown() then
		icon:Vanish()
	end
end

-- -------------------------------------------------------------------- totems

-- Remembers each slot's totem icon while it is readable (out of combat), for the popup's art.
local function LearnTotems()
	if type(GetTotemInfo) ~= "function" then
		return
	end
	for _, t in ipairs(TOTEMS) do
		local ok, have, _, _, _, icon = pcall(GetTotemInfo, t.slot)
		if ok and not ns.IsSecret(have) and have == true and not ns.IsSecret(icon) and icon and icon ~= 0
			and icon ~= "" then
			memory.totemIcon[t.key] = icon
		end
	end
end

-- Shows a slot's popup only while the game says the slot is empty.
local function RefreshTotem(t, combat)
	local icon = icons[t.key]
	local db = ns.db.totems
	local hudHasIt = ns.HUD and ns.HUD.OwnsTotems()
	if hudHasIt or not (db.enabled and db[t.key] and combat) or type(GetTotemInfo) ~= "function" then
		icon:EndFlagMode()
		if icon:IsShown() then
			icon:Vanish()
		end
		return
	end
	local have = ns.Matchup.SlotFilled(t.key) -- haveTotem from the game is true even for empty slots
	if have == nil then
		icon:EndFlagMode()
		return
	end
	icon:SetIcon(memory.totemIcon[t.key] or t.icon)
	icon:SetLabel(nil)
	if ns.IsSecret(have) then
		icon:ShowUnless(have) -- the game decides: hidden while a totem stands
	else
		icon:EndFlagMode()
		if have then
			if icon:IsShown() then
				icon:Vanish()
			end
		else
			icon:Glow(true)
			icon:Appear()
		end
	end
end

-- -------------------------------------------------------------------- refresh

-- Updates every reminder. combat: whether the player is in combat.
function Reminders.Refresh(combat)
	if not icons.main then
		return
	end
	if not combat then
		LearnTotems()
	end
	RefreshHand(1, "main", combat)
	RefreshHand(2, "off", combat)
	for _, t in ipairs(TOTEMS) do
		RefreshTotem(t, combat)
	end
end

-- Shows every reminder as a preview (test and unlock), with its key as the label when asked.
-- Shows reminder popups as a preview (test and unlock), with its key as the label when asked.
-- only (optional): which to show ({ main, off, early = minutes }); all when nil. totems: also the
-- totem popups (they step aside while the HUD has its own totem row).
function Reminders.Preview(labels, only, totems)
	Reminders.Build()
	local hudHasTotems = ns.db.hud and ns.db.hud.enabled
	for key, icon in pairs(icons) do
		icon:EndFlagMode()
		icon:SetCount(nil)
		local docked = ns.HUD and ns.HUD.Docked()
		local isTotem = Reminders.TOTEM_KEYS[key]
		if (isTotem and (hudHasTotems or (only and not totems))) or (only and not isTotem and not only[key]) then
			icon:HideNow() -- the HUD's totem row shows these
		elseif docked and key == "off" and not Reminders.HandUsable(2) then
			icon:HideNow() -- no off hand weapon: that HUD slot belongs to the trinket
		else
			local early = only and only.early and (key == "main" or key == "off") and only.early or nil
			if key == "main" or key == "off" then
				icon:SetIcon(ImbueIcon())
			else
				for _, t in ipairs(TOTEMS) do
					if t.key == key then
						icon:SetIcon(memory.totemIcon[key] or t.icon)
					end
				end
			end
			icon:SetLabel(labels and not docked and key or nil) -- (no room for words in the HUD)
			icon:SetCount(early and (early .. "m") or nil)
			icon:Glow(not early)
			icon:Appear()
		end
	end
end

-- Hides every reminder at once.
function Reminders.HideAll()
	for _, icon in pairs(icons) do
		icon:EndFlagMode()
		icon:HideNow()
	end
end


ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or spellID == nil or ns.IsSecret(spellID) then
		return
	end
	local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, spellID)
	name = ok and type(name) == "string" and not ns.IsSecret(name) and ns.Eng(name) or nil
	if name and IMBUE_ICON[name] then
		memory.imbue = name
	end
end)

ns.On("PLAYER_TOTEM_UPDATE", function()
	if ns.Refresh then
		ns.Refresh()
	end
end)

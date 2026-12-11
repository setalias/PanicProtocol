-- The Shaman spells PanicProtocol cares about, found by name in the player's spellbook so every
-- rank works. Icons fall back to the classic icon files when the spell is not known yet.

local _, ns = ...

local Spells = {}
ns.Spells = Spells

-- key -> { name, fallback icon, how long the buff or debuff lasts in seconds, charges }
Spells.LIST = {
	water = { name = "Water Shield", icon = "Interface\\Icons\\Ability_Shaman_WaterShield", duration = 600 },
	lightning = { name = "Lightning Shield", icon = "Interface\\Icons\\Spell_Nature_LightningShield", duration = 600 },
	stormstrike = {
		name = "Stormstrike",
		icon = "Interface\\Icons\\Ability_Shaman_Stormstrike",
		duration = 12,
		charges = 2,
	},
	earthShock = { name = "Earth Shock", icon = "Interface\\Icons\\Spell_Nature_EarthShock" },
	flameShock = { name = "Flame Shock", icon = "Interface\\Icons\\Spell_Fire_FlameShock" },
	frostShock = { name = "Frost Shock", icon = "Interface\\Icons\\Spell_Frost_FrostShock" },
	lightningBolt = { name = "Lightning Bolt", icon = "Interface\\Icons\\Spell_Nature_Lightning" },
	chainLightning = { name = "Chain Lightning", icon = "Interface\\Icons\\Spell_Nature_ChainLightning" },
	earthShield = { name = "Earth Shield", icon = "Interface\\Icons\\Spell_Nature_SkinofEarth" },
}

-- Spells whose Nature damage uses up a Stormstrike charge (casts we can see).
Spells.NATURE = { earthShock = true, lightningBolt = true, chainLightning = true }

-- Spell info for a name from the spellbook: a table with spellID, iconID, name, or nil.
local function Info(name)
	local S = C_Spell
	if type(S) == "table" and type(S.GetSpellInfo) == "function" then
		local ok, info = pcall(S.GetSpellInfo, ns.Loc(name))
		if ok and type(info) == "table" then
			return info
		end
	end
	return nil
end

Spells.Info = Info

-- Spell ID the player knows for key (highest rank), or nil.
function Spells.ID(key)
	local entry = Spells.LIST[key]
	local info = entry and Info(entry.name)
	return info and ns.Num(info.spellID) or nil
end

-- True when the player knows the spell for key.
function Spells.Known(key)
	return Spells.ID(key) ~= nil
end

-- The icon for key: the game's own texture when known, else the classic icon file.
function Spells.Icon(key)
	local entry = Spells.LIST[key]
	if not entry then
		return 134400 -- question mark
	end
	local info = Info(entry.name)
	local icon = info and info.iconID
	if icon ~= nil and not ns.IsSecret(icon) then
		return icon
	end
	return entry.icon
end

-- The localized-as-typed name for key.
function Spells.Name(key)
	local entry = Spells.LIST[key]
	return entry and ns.Loc(entry.name) or key
end

-- The key whose spell matches a cast spell ID or name (both readable), or nil.
-- Rank IDs differ, so names decide when the ID is not the known top rank.
function Spells.KeyForCast(spellID)
	if spellID == nil or ns.IsSecret(spellID) then
		return nil
	end
	for key in pairs(Spells.LIST) do
		if Spells.ID(key) == spellID then
			return key
		end
	end
	local S = C_Spell
	if type(S) == "table" and type(S.GetSpellName) == "function" then
		local ok, name = pcall(S.GetSpellName, spellID)
		if ok and type(name) == "string" and not ns.IsSecret(name) then
			name = ns.Eng(name)
			for key, entry in pairs(Spells.LIST) do
				if entry.name == name then
					return key
				end
			end
		end
	end
	return nil
end

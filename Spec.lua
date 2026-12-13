-- Which Shaman you are right now: Enhancement (the fight HUD) or Restoration (healer mode).
-- Forever has no call that names your talent tree (GetSpecialization, GetActiveTalentGroup and
-- GetTalentTabInfo are all missing), so the answer comes from the spellbook: each tree's deep
-- talent spell is only there while you are in that tree. The setting can also pin a mode.

local _, ns = ...

local Spec = {}
ns.Spec = Spec

-- Spellbook spells that mark a tree. Unverified on Forever beyond Stormstrike; the log line
-- written on every change says which were found, so a wrong pick shows up there.
Spec.SIGNS = {
	enh = { "Stormstrike" },
	resto = { "Mana Tide Totem", "Mana Tide", "Riptide", "Earth Shield" },
}
Spec.MODES = { "enh", "resto" }

local current -- the mode in use, settled by Spec.Check
local found = { enh = {}, resto = {} } -- the marker spells seen at the last check
local listeners = {}
local pending = false -- a change seen in a fight waits for its end

-- True when the spellbook has this (English) spell name.
local function Knows(name)
	return ns.Spells.Info(name) ~= nil
end

-- What the spellbook says: "enh", "resto", or nil when it shows neither tree's spell.
-- Both at once (a hybrid build) reads as Enhancement: pin Restoration in the settings then.
function Spec.Detect()
	for mode, names in pairs(Spec.SIGNS) do
		local list = {}
		for _, name in ipairs(names) do
			if Knows(name) then
				list[#list + 1] = name
			end
		end
		found[mode] = list
	end
	if #found.enh > 0 then
		return "enh"
	end
	if #found.resto > 0 then
		return "resto"
	end
	return nil
end

-- The setting: "auto", "enh" or "resto".
function Spec.Setting()
	local v = ns.db and ns.db.spec
	return (v == "enh" or v == "resto") and v or "auto"
end

-- The mode in use: "enh" or "resto".
function Spec.Mode()
	return current or "enh"
end
ns.Mode = Spec.Mode

-- True in healer mode.
function Spec.Resto()
	return current == "resto"
end

-- The marker spells the last check found for a mode (for /panic spec and the settings page).
function Spec.Found(mode)
	return found[mode] or {}
end

-- Runs fn(mode) after every mode change.
function Spec.OnChange(fn)
	listeners[#listeners + 1] = fn
end

-- Works out the mode again and tells every piece when it changed. In a fight the change waits:
-- the click buttons cannot be rebuilt there.
function Spec.Check()
	if not ns.db then
		return
	end
	local seen = Spec.Detect()
	local setting = Spec.Setting()
	-- With neither tree's spell in the book (low level, Elemental) the last known mode stays.
	local mode = setting ~= "auto" and setting or seen or ns.db.specSeen or "enh"
	if setting == "auto" and seen then
		ns.db.specSeen = seen
	end
	if mode == current then
		return
	end
	if current ~= nil and ns.InCombat() then
		pending = true
		return
	end
	local first = current == nil
	current = mode
	if first then
		return -- login: every piece builds for this mode on its own
	end
	ns.Log("Spec: " .. mode .. " (" .. setting .. "; found enh: " .. table.concat(found.enh, ", ")
		.. "; resto: " .. table.concat(found.resto, ", ") .. ")")
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn, mode)
		if not ok then
			ns.Log("Error on spec change: " .. tostring(err))
		end
	end
end

-- Pins a mode ("enh", "resto") or follows your talents ("auto").
function Spec.Set(setting)
	ns.db.spec = (setting == "enh" or setting == "resto") and setting or "auto"
	Spec.Check()
end

ns.OnReady(Spec.Check)
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE",
	"CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
	ns.On(event, Spec.Check)
end
ns.On("PLAYER_REGEN_ENABLED", function()
	if pending then
		pending = false
		Spec.Check()
	end
end)

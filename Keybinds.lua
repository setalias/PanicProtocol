-- Keybind overlay: finds which key casts a spell, so every HUD icon shows its button.
-- Read out of combat (on login, bar or binding changes) and kept for the fight.
-- First choice is the hotkey text your action bar addon already shows on the button that holds
-- the spell (works with EllesmereUI, Blizzard, Bartender, Dominos...). Binding commands are the
-- fallback. Macros and items count too.

local _, ns = ...

local Keybinds = {}
ns.Keybinds = Keybinds

local byName = {} -- spell name -> short key text
local dirty = true

-- Binding commands for an action slot, best first.
local function Commands(slot)
	local list = {}
	local function Bar(first, command)
		if slot >= first and slot < first + 12 then
			list[#list + 1] = command .. (slot - first + 1)
		end
	end
	Bar(1, "ACTIONBUTTON")
	Bar(61, "MULTIACTIONBAR1BUTTON")
	Bar(49, "MULTIACTIONBAR2BUTTON")
	Bar(25, "MULTIACTIONBAR3BUTTON")
	Bar(37, "MULTIACTIONBAR4BUTTON")
	Bar(145, "MULTIACTIONBAR5BUTTON")
	Bar(157, "MULTIACTIONBAR6BUTTON")
	Bar(169, "MULTIACTIONBAR7BUTTON")
	list[#list + 1] = "CLICK BT4Button" .. slot .. ":Keybind"
	list[#list + 1] = "CLICK BT4Button" .. slot .. ":LeftButton"
	list[#list + 1] = "CLICK DominosActionButton" .. slot .. ":HOTKEY"
	return list
end

local SHORT = {
	{ "SHIFT%-", "S" }, { "CTRL%-", "C" }, { "ALT%-", "A" }, { "META%-", "M" },
	{ "MOUSEWHEELUP", "WU" }, { "MOUSEWHEELDOWN", "WD" }, { "BUTTON", "M" },
	{ "NUMPADPLUS", "N+" }, { "NUMPADMINUS", "N-" }, { "NUMPAD", "N" },
	{ "SPACE", "Sp" }, { "BACKSPACE", "Bs" }, { "CAPSLOCK", "Cap" },
}

-- "SHIFT-BUTTON4" -> "SM4". Short enough for a corner of an icon.
function Keybinds.Short(key)
	if type(key) ~= "string" then
		return nil
	end
	for _, pair in ipairs(SHORT) do
		key = key:gsub(pair[1], pair[2])
	end
	return key
end

-- The spell named on a macro's first /cast or /use line, conditions like [@mouseover,harm]
-- and rank text stripped, or nil.
function Keybinds.MacroSpell(body)
	if type(body) ~= "string" or ns.IsSecret(body) then
		return nil
	end
	for line in body:gmatch("[^\r\n]+") do
		local rest = line:match("^%s*/cast%s+(.+)") or line:match("^%s*/use%s+(.+)")
			or line:match("^%s*#showtooltip%s+(.+)")
		if rest then
			rest = rest:gsub("%b[]", ""):match("^([^;]+)") or ""
			rest = rest:gsub("%(.-%)", ""):gsub("^[%s!]+", ""):gsub("%s+$", "")
			if rest ~= "" then
				return ns.Eng(rest)
			end
		end
	end
	return nil
end

-- Reads the body of the macro in an action slot (by macro number, else by the slot's label).
local function MacroCast(slot, id)
	if type(GetMacroBody) ~= "function" then
		return nil
	end
	local ok, body = pcall(GetMacroBody, id)
	if not (ok and type(body) == "string") and type(GetActionText) == "function" then
		local okT, label = pcall(GetActionText, slot)
		if okT and type(label) == "string" and not ns.IsSecret(label) then
			ok, body = pcall(GetMacroBody, label)
		end
	end
	return ok and Keybinds.MacroSpell(body) or nil
end

-- Spell (or item) name an action slot casts (spells, items and macros), or nil.
local function SlotSpell(slot)
	if type(GetActionInfo) ~= "function" then
		return nil
	end
	local ok, kind, id, sub = pcall(GetActionInfo, slot)
	if not ok or ns.IsSecret(kind) or ns.IsSecret(id) then
		return nil
	end
	local spellID
	if kind == "spell" then
		spellID = id
	elseif kind == "item" and C_Item and type(C_Item.GetItemNameByID) == "function" then
		local okI, itemName = pcall(C_Item.GetItemNameByID, id)
		return okI and type(itemName) == "string" and not ns.IsSecret(itemName) and itemName or nil
	elseif kind == "macro" then
		-- Newer clients hand back the spell itself for a macro slot (sub "spell"); older ones the
		-- macro's number. Failing both, read the macro's first /cast line (mouseover macros).
		if not ns.IsSecret(sub) and sub == "spell" then
			spellID = id
		elseif type(GetMacroSpell) == "function" then
			local okM, sid = pcall(GetMacroSpell, id)
			spellID = okM and not ns.IsSecret(sid) and sid or nil
		end
		if type(spellID) ~= "number" then
			local name = MacroCast(slot, id)
			if name then
				return name
			end
		end
	end
	if type(spellID) == "number" and C_Spell and type(C_Spell.GetSpellName) == "function" then
		local okN, name = pcall(C_Spell.GetSpellName, spellID)
		if okN and type(name) == "string" and not ns.IsSecret(name) then
			return ns.Eng(name)
		end
	end
	return nil
end

-- Key bound to an action slot, short form, or nil.
local function SlotKey(slot)
	if type(GetBindingKey) ~= "function" then
		return nil
	end
	for _, command in ipairs(Commands(slot)) do
		local ok, key = pcall(GetBindingKey, command)
		if ok and type(key) == "string" and key ~= "" then
			return Keybinds.Short(key)
		end
	end
	return nil
end

-- Hotkey text shown on every action button, by the action slot it holds (shown buttons win).
local function ButtonHotkeys()
	local bySlot = {}
	if type(EnumerateFrames) ~= "function" then
		return bySlot
	end
	local range = _G.RANGE_INDICATOR
	local f = EnumerateFrames()
	while f do
		local hk = rawget(f, "HotKey")
		if hk and type(hk) == "table" and hk.GetText then
			local slot = rawget(f, "action")
			if type(slot) ~= "number" and f.GetAttribute then
				local ok, a = pcall(f.GetAttribute, f, "action")
				slot = ok and tonumber(a) or nil
			end
			local okT, text = pcall(hk.GetText, hk)
			if type(slot) == "number" and okT and type(text) == "string" and text ~= "" and text ~= range
				and not ns.IsSecret(text) then
				local okS, shown = pcall(f.IsVisible, f)
				if not bySlot[slot] or (okS and shown) then
					bySlot[slot] = text
				end
			end
		end
		f = EnumerateFrames(f)
	end
	return bySlot
end

-- Rebuilds the spell -> key table (out of combat only; in combat the old table stays).
function Keybinds.Scan()
	if ns.InCombat() then
		dirty = true
		return
	end
	dirty = false
	local found = {}
	local shown = ButtonHotkeys()
	for slot = 1, 180 do
		local name = SlotSpell(slot)
		if name and not found[name] then
			local key = shown[slot] or SlotKey(slot)
			if key then
				found[name] = key
			end
		end
	end
	byName = found
	if ns.IsPaladin() then
		if ns.Paladin and ns.Paladin.KeybindsChanged then
			ns.Paladin.KeybindsChanged()
		end
	elseif ns.HUD and ns.HUD.KeybindsChanged then
		ns.HUD.KeybindsChanged()
	end
end

-- Short key text for a spell name, or nil when it is not on a bound button.
function Keybinds.For(name)
	if not (ns.db and ns.db.hud and ns.db.hud.keybinds) then
		return nil
	end
	return byName[name]
end

-- Rescan soon (bars change in bursts).
local pending = false
local function Soon()
	if pending then
		return
	end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		Keybinds.Scan()
	end)
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED", "SPELLS_CHANGED",
	"UPDATE_MACROS" }) do
	ns.OnAwake(event, Soon)
end
ns.OnAwake("PLAYER_REGEN_ENABLED", function()
	if dirty then
		Soon()
	end
end)

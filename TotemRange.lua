-- Totem range: are you standing inside your totem's aura? Two ways: by distance from where you
-- dropped it (open world), else by the totem's buff, drawn by the game (below).
--
-- A totem with an aura puts a buff on you while you are in range (Strength of Earth, Grace of
-- Air, Mana Spring...). Forever hides buffs from addons in combat, so the game draws the answer
-- itself: a Blizzard aura container on you with one slot per totem buff, each showing a green
-- dot while that buff is up. The HUD draws a red dot in the same place under a standing totem;
-- the green dot covers it while you are in range. The addon never reads the buff in combat.
--
-- The buff's spell ID is learned out of combat, where buffs are readable, the first time you
-- stand in each totem. Totems with no buff (Earthbind, Searing, Tremor...) get no dot.
--
-- Slot buttons are off-limits after they are dressed, so a newly learned buff builds its own
-- small container, out of combat only.

local _, ns = ...

local Range = {}
ns.TotemRange = Range

local DOT = 7
local GREEN = "Interface\\COMMON\\Indicator-Green"
Range.RED = "Interface\\COMMON\\Indicator-Red"
Range.DOT = DOT

local holders = {} -- totem name -> frame the game-drawn dot hangs on (moved onto the tile's strip)
local built = {} -- totem name -> buff ID its container watches
local waiting = false -- a build is owed once combat ends

-- Loads Blizzard's aura container addon when needed. True when it is ready.
local function Available()
	local A = C_AddOns
	if type(A) ~= "table" then
		return false
	end
	if not A.IsAddOnLoaded("Blizzard_AuraContainer") then
		pcall(A.LoadAddOn, "Blizzard_AuraContainer")
	end
	return A.IsAddOnLoaded("Blizzard_AuraContainer") == true
end

-- ---------------------------------------------------------------- by distance
-- Where the open world lets addons read your position (not in dungeons or battlegrounds), the
-- answer is plain: remember where you stood when you dropped the totem, and measure how far you
-- have walked from it. That covers every totem, needs no learning and gives a real yes/no, so
-- the HUD can grey the tile. The buff dots below are the fallback where position is hidden.

-- Totems whose range is about the enemy, not you: no range mark.
local ENEMY_TOTEM = {
	["Earthbind Totem"] = true, ["Searing Totem"] = true, ["Magma Totem"] = true, ["Fire Nova Totem"] = true,
	["Stoneclaw Totem"] = true, ["Sentry Totem"] = true,
}
-- Yards, when the totem's own tooltip does not say (classic values, unverified on Forever).
local DEFAULT_RADIUS = 20
local RADIUS = { ["Tremor Totem"] = 30 }
local SLACK = 2 -- a totem lands a step away from your feet

local spot = {} -- element -> { x, y, name } where you stood when you dropped it
local byMap = false -- position was readable the last time we asked

-- Your position in yards, or nil where the game hides it.
function Range.Here()
	if type(UnitPosition) ~= "function" then
		byMap = false
		return nil
	end
	local ok, y, x = pcall(UnitPosition, "player")
	if ok and type(x) == "number" and type(y) == "number" and not ns.IsSecret(x) and not ns.IsSecret(y) then
		byMap = true
		return x, y
	end
	byMap = false
	return nil
end

-- How far a totem reaches: read once from its tooltip ("within 20 yards"), else the default.
local function Radius(name)
	local saved = ns.db.totemRadius and ns.db.totemRadius[name]
	if saved then
		return saved
	end
	if C_Spell and type(C_Spell.GetSpellDescription) == "function" then
		local ok, text = pcall(C_Spell.GetSpellDescription, ns.Loc(name))
		if ok and type(text) == "string" and not ns.IsSecret(text) then
			local yards = tonumber(text:match("within (%d+) y") or text:match("(%d+) yards") or text:match("(%d+) yd"))
			if yards and yards >= 5 and yards <= 100 then
				ns.db.totemRadius = ns.db.totemRadius or {}
				ns.db.totemRadius[name] = yards
				return yards
			end
		end
	end
	return RADIUS[name] or DEFAULT_RADIUS
end
Range.Radius = Radius

-- Have you walked out of the totem you dropped for this element? true or false, or nil when it
-- cannot be told (position hidden, not your totem, or a totem that works on enemies).
function Range.Far(element, name)
	local preview = ns.Matchup and ns.Matchup.preview
	if preview then
		local e = preview[element]
		return e and e.name == name and e.far == true or nil
	end
	local s = spot[element]
	if not s or s.name ~= name or ENEMY_TOTEM[name] or ns.db.hud.range == false then
		return nil
	end
	local x, y = Range.Here()
	if not x then
		return nil
	end
	local dx, dy = x - s.x, y - s.y
	local reach = Radius(name) + SLACK
	return dx * dx + dy * dy > reach * reach
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or not ns.Matchup then
		return
	end
	local element, name = ns.Matchup.TotemElement(spellID)
	if element then
		local x, y = Range.Here()
		spot[element] = x and { x = x, y = y, name = name } or nil
	end
end)

-- ---------------------------------------------------------------- by buff (fallback)

-- True when the buff dot is the range mark for this totem: its buff is known, a container
-- watches it, and your position cannot be read (else distance does the job).
function Range.Tracks(name)
	return name ~= nil and built[name] ~= nil and ns.db.hud.range ~= false and not byMap
end

-- Dresses a slot button: a dark square that hides the red dot under it, and the green dot.
local function Dress(holder)
	return function(button)
		button:ClearAllPoints()
		button:SetAllPoints(holder)
		pcall(button.SetMouseClickEnabled, button, false)
		pcall(button.EnableMouseMotion, button, false)
		local cover = button:CreateTexture(nil, "BACKGROUND")
		cover:SetAllPoints(button)
		cover:SetColorTexture(0.04, 0.03, 0.08, 1)
		local dot = button:CreateTexture(nil, "ARTWORK")
		dot:SetAllPoints(button)
		dot:SetTexture(GREEN)
	end
end

-- Builds the container for every learned totem buff that has none yet. Out of combat only.
function Range.Build()
	if not ns.db or ns.InCombat() then
		waiting = true
		return
	end
	waiting = false
	local todo = {}
	for name, id in pairs(ns.db.totemBuffs or {}) do
		if built[name] ~= id then
			todo[name] = id
		end
	end
	if next(todo) == nil or not Available() then
		return
	end
	for name, id in pairs(todo) do
		local holder = holders[name]
		if holder then
			holder:Hide() -- an older container (other buff ID) stays hidden with its old holder
		end
		holder = CreateFrame("Frame", "PanicProtocolRange_" .. name:gsub("%W", ""), UIParent)
		holder:SetSize(DOT, DOT)
		holder:Hide()
		local ok, c = pcall(CreateFrame, "AuraContainer", nil, holder, "CustomAuraContainerTemplate")
		if ok and type(c) == "table" and type(c.AddAuraSlot) == "function" then
			c:SetPoint("TOPLEFT", holder, "TOPLEFT")
			c:SetUnit("player")
			local slotOk, err = pcall(c.AddAuraSlot, c, "range", "HELPFUL", {
				candidateFilters = { includeSpellIDs = { [id] = true } },
				initializeFrame = Dress(holder),
			})
			if slotOk then
				holders[name] = holder
				built[name] = id
			else
				ns.Log("Totem range slot failed for " .. name .. ": " .. tostring(err))
			end
		else
			ns.Log("Totem range: aura container not created: " .. tostring(c))
			return
		end
	end
	if ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end

-- Hangs each totem's dot on the strip of the tile that shows that totem (HUD calls this after
-- it lays the tiles out). Tiles hold their totem for a whole fight, so this never runs mid-fight
-- with clickable tiles.
function Range.Place(tiles)
	for _, holder in pairs(holders) do
		holder:Hide()
	end
	Range.Here()
	if not ns.db or ns.db.hud.range == false or ns.db.hud.times == false or byMap then
		return
	end
	for _, icon in ipairs(tiles or {}) do
		local name = icon.element and icon.options and icon.options[1]
		local holder = name and built[name] and holders[name]
		if holder and icon.strip and icon.frame:IsShown() then
			holder:SetParent(icon.strip)
			holder:ClearAllPoints()
			holder:SetPoint("LEFT", icon.strip, "LEFT", 1, 0)
			holder:SetFrameLevel(icon.strip:GetFrameLevel() + 2)
			holder:Show()
		end
	end
end

-- The buff names a totem might use: "Strength of Earth Totem" gives "Strength of Earth".
local function BuffNames(totem)
	local base = totem:gsub(" Totem$", "")
	return { base, totem, base .. " Effect", totem .. " Effect" }
end

-- Out of combat buffs are readable: note the buff ID of every totem you stand in.
function Range.Learn()
	if not ns.db or ns.InCombat() or not ns.Matchup then
		return
	end
	local U = C_UnitAuras
	if type(U) ~= "table" or type(U.GetAuraDataBySpellName) ~= "function" then
		return
	end
	ns.db.totemBuffs = ns.db.totemBuffs or {}
	local new = false
	for _, group in ipairs(ns.Matchup.AllTotems()) do
		for _, totem in ipairs(group[2]) do
			for _, buff in ipairs(BuffNames(totem)) do
				local ok, aura = pcall(U.GetAuraDataBySpellName, "player", buff, "HELPFUL")
				local id = ok and type(aura) == "table" and ns.Num(aura.spellId)
				if id then
					if ns.db.totemBuffs[totem] ~= id then
						ns.db.totemBuffs[totem] = id
						new = true
					end
					break
				end
			end
		end
	end
	if new then
		Range.Build()
	end
end

local lastLearn = 0
ns.On("UNIT_AURA", function(_, unit)
	if unit == "player" and not ns.InCombat() and ns.Now() - lastLearn > 1 then
		lastLearn = ns.Now()
		Range.Learn()
	end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	Range.Learn()
	if waiting then
		Range.Build()
	end
end)
ns.On("PLAYER_LOGIN", function()
	if C_Timer then
		C_Timer.After(2, Range.Build)
	end
end)

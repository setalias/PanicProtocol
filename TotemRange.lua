-- Totem range: are you standing inside your totem's aura? Two ways: by distance from where you
-- dropped it (open world), else by the totem's buff, drawn by the game (below).
--
-- A totem with an aura puts a buff on you while you are in range (Strength of Earth, Grace of
-- Air, Mana Spring...). Forever hides buffs from addons in combat, so the game draws the answer
-- itself: Blizzard aura containers, one per totem buff and per seat (you and party1-4), each
-- showing a dot while that buff is up: yours green on the tile's strip (covering a red dot where
-- position is hidden), the party's in their class color above the tile. The addon never reads
-- the buff in combat.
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
local WHITE = "Interface\\AddOns\\PanicProtocol\\media\\dot.tga"
Range.RED = "Interface\\COMMON\\Indicator-Red"
Range.DOT = DOT

local holders = {} -- "totem|unit" -> frame the game-drawn dot hangs on (moved onto the tile)
local built = {} -- "totem|unit" -> "buffID:color" its container was built for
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

-- Have you walked out of a totem that works on enemies (Earthbind)? Same yes/no/nil as Far, but
-- for those totems: an enemy chasing you is outside it too (2026-12-16, Hamstrung by a
-- Warrior: Earthbind lights up again once you are past its reach).
function Range.Away(element, name)
	local preview = ns.Matchup and ns.Matchup.preview
	if preview then
		local e = preview[element]
		return e and e.name == name and e.far == true or nil
	end
	local s = spot[element]
	if not s or s.name ~= name then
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

-- ------------------------------------------------------- yards, and Totemic Call's reach
-- How far you are from each totem you dropped, in yards (asked 2026-12-21: "how far I am from my
-- totem and when I'll be too far to call them"). Open world only, like the rest of the distance
-- work: where the game hides your position this is nil and the strips show no yards.
--
-- How far Totemic Call reaches on Forever is not written anywhere we could find, so it is
-- learned: when the game refuses Totemic Call with a range error, the distance to your farthest
-- totem at that moment becomes the limit (saved, account wide). A later call that works from
-- farther out raises it again. UNVERIFIED in game: that a refused call fires UNIT_SPELLCAST_FAILED
-- next to the range error; if it does not, nothing is learned and the yards stay white.

-- Yards from you to the totem you dropped for this element, or nil.
function Range.Distance(element, name)
	local preview = ns.Matchup and ns.Matchup.preview
	if preview then
		local e = preview[element]
		return e and e.name == name and e.yards or nil
	end
	local s = spot[element]
	if not s or s.name ~= name or s.x == nil then
		return nil
	end
	local x, y = Range.Here()
	if not x then
		return nil
	end
	local dx, dy = x - s.x, y - s.y
	return math.sqrt(dx * dx + dy * dy)
end

-- Yards to your farthest totem, or nil.
local function Farthest()
	local x, y = Range.Here()
	if not x then
		return nil
	end
	local far
	for _, s in pairs(spot) do
		if s.x then
			local dx, dy = x - s.x, y - s.y
			local d = math.sqrt(dx * dx + dy * dy)
			far = math.max(far or 0, d)
		end
	end
	return far
end
Range.Farthest = Farthest

-- The learned Totemic Call reach in yards, or nil before the game has refused one.
function Range.CallLimit()
	local v = ns.db and ns.db.callRange
	return type(v) == "number" and v or nil
end

-- A refused Totemic Call at this distance: the reach is at most that (rounded down).
function Range.LearnCallRefused(dist)
	if type(dist) ~= "number" or dist <= 0 then
		return
	end
	local v = math.floor(dist)
	local old = Range.CallLimit()
	if not old or v < old then
		ns.db.callRange = v
	end
end

-- A Totemic Call that worked at this distance: the reach is at least that.
function Range.LearnCallWorked(dist)
	local old = Range.CallLimit()
	if type(dist) == "number" and old and dist >= old then
		ns.db.callRange = math.ceil(dist)
	end
end

-- The game's range errors (its own localized text where it has it, English as a fallback).
local RANGE_ERRORS = { "SPELL_FAILED_OUT_OF_RANGE", "ERR_OUT_OF_RANGE", "ERR_SPELL_OUT_OF_RANGE",
	"SPELL_FAILED_TOO_FAR" }
function Range.IsRangeError(message)
	if type(message) ~= "string" or ns.IsSecret(message) then
		return false
	end
	for _, key in ipairs(RANGE_ERRORS) do
		local text = _G[key]
		if type(text) == "string" and text == message then
			return true
		end
	end
	local low = message:lower()
	return low:find("out of range", 1, true) ~= nil or low:find("too far", 1, true) ~= nil
end

-- A refused Totemic Call and a range error, close together, teach the reach.
local refusedAt, rangeErrAt = -100, -100
local PAIR = 1 -- seconds
local function TryLearn()
	if math.abs(refusedAt - rangeErrAt) <= PAIR then
		refusedAt, rangeErrAt = -100, -100
		Range.LearnCallRefused(Farthest())
	end
end

-- Is this spell Totemic Call? On Forever it pulls your standing totems to you (2026-12-11),
-- so every totem's spot becomes where you stand.
local function IsTotemicCall(spellID)
	local S = C_Spell
	if type(S) ~= "table" or type(S.GetSpellName) ~= "function" then
		return false
	end
	local ok, name = pcall(S.GetSpellName, spellID)
	return ok and not ns.IsSecret(name) and name == ns.Loc("Totemic Call") or false
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or not ns.Matchup then
		return
	end
	if IsTotemicCall(spellID) then
		Range.LearnCallWorked(Farthest())
		local x, y = Range.Here()
		for _, s in pairs(spot) do
			s.x, s.y = x, y
		end
		if not x then
			for element in pairs(spot) do
				spot[element] = nil
			end
		end
		if ns.Refresh then
			ns.Refresh()
		end
		return
	end
	local element, name = ns.Matchup.TotemElement(spellID)
	if element then
		local x, y = Range.Here()
		spot[element] = x and { x = x, y = y, name = name } or nil
	end
end)

ns.On("UNIT_SPELLCAST_FAILED", function(_, unit, _, spellID)
	if unit == "player" and not ns.IsSecret(spellID) and IsTotemicCall(spellID) then
		refusedAt = ns.Now()
		TryLearn()
	end
end)

ns.On("UI_ERROR_MESSAGE", function(_, _, message)
	if Range.IsRangeError(message) then
		rangeErrAt = ns.Now()
		TryLearn()
	end
end)

-- ---------------------------------------------------------------- by buff (fallback)

-- True when the red dot is the range mark for this totem: its buff is known, a container
-- watches it, and your position cannot be read (else distance greys the tile instead).
function Range.Tracks(name)
	return name ~= nil and built[name .. "|player"] ~= nil and ns.db.hud.range ~= false and not byMap
end

-- True when the game draws your green dot for this totem (its buff is watched).
function Range.Watched(name)
	return name ~= nil and built[name .. "|player"] ~= nil
end

-- Who gets a dot: you (green, on the tile's strip) and each party member (their class color,
-- in a row above the tile, lit while they stand in your totem).
local UNITS = { "player", "party1", "party2", "party3", "party4" }

-- The dot color for a unit: green for you, class color for the party, nil for an empty seat.
local function DotColor(unit)
	if unit == "player" then
		return { 0.1, 0.85, 0.1 }
	end
	if not UnitExists(unit) then
		return nil
	end
	local _, class = UnitClass(unit)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	return c and { c.r, c.g, c.b } or { 0.8, 0.8, 0.8 }
end

-- Dresses a slot button: your dot gets a dark square that hides the red dot under it; party
-- dots are a plain round dot in the member's color.
local function Dress(holder, color, cover)
	return function(button)
		button:ClearAllPoints()
		button:SetAllPoints(holder)
		pcall(button.SetMouseClickEnabled, button, false)
		pcall(button.EnableMouseMotion, button, false)
		if cover then
			local back = button:CreateTexture(nil, "BACKGROUND")
			back:SetAllPoints(button)
			back:SetColorTexture(0.04, 0.03, 0.08, 1)
		end
		local dot = button:CreateTexture(nil, "ARTWORK")
		dot:SetAllPoints(button)
		if cover then
			dot:SetTexture(GREEN) -- your own dot: the game's green light, as before
		else
			dot:SetTexture(WHITE)
			dot:SetVertexColor(color[1], color[2], color[3])
		end
	end
end

-- Builds a container for every learned totem buff and every seat (you, party1-4) that has none
-- yet, or whose seat changed class. Out of combat only.
function Range.Build()
	if not ns.db or ns.InCombat() then
		waiting = true
		return
	end
	waiting = false
	if not Available() then
		return
	end
	local changed = false
	for name, id in pairs(ns.db.totemBuffs or {}) do
		for _, unit in ipairs(UNITS) do
			local key = name .. "|" .. unit
			local color = (unit == "player" or ns.db.hud.partyRange ~= false) and DotColor(unit)
			local want = color and (id .. ":" .. color[1] .. color[2] .. color[3]) or nil
			if built[key] ~= want then
				changed = true
				if holders[key] then
					holders[key]:Hide() -- the old container stays hidden with its old holder
					holders[key] = nil
				end
				built[key] = nil
				if want then
					local holder = CreateFrame("Frame", "PanicProtocolRange_" .. name:gsub("%W", "") .. "_" .. unit, UIParent)
					holder:SetSize(DOT, DOT)
					holder:Hide()
					local ok, c = pcall(CreateFrame, "AuraContainer", nil, holder, "CustomAuraContainerTemplate")
					if not (ok and type(c) == "table" and type(c.AddAuraSlot) == "function") then
						ns.Log("Totem range: aura container not created: " .. tostring(c))
						return
					end
					c:SetPoint("TOPLEFT", holder, "TOPLEFT")
					c:SetUnit(unit)
					local slotOk, err = pcall(c.AddAuraSlot, c, "range", "HELPFUL", {
						candidateFilters = { includeSpellIDs = { [id] = true } },
						initializeFrame = Dress(holder, color, unit == "player"),
					})
					if slotOk then
						holders[key] = holder
						built[key] = want
					else
						ns.Log("Totem range slot failed for " .. name .. ": " .. tostring(err))
					end
				end
			end
		end
	end
	if changed and ns.HUD and ns.HUD.Relayout then
		ns.HUD.Relayout()
	end
end

-- Hangs each totem's dots on the tile that shows that totem (HUD calls this after it lays the
-- tiles out): yours at the strip's left, the party's in a row above the tile. Tiles hold their
-- totem for a whole fight, so this never runs mid-fight with clickable tiles.
function Range.Place(tiles)
	for _, holder in pairs(holders) do
		holder:Hide()
	end
	Range.Here()
	if not ns.db or ns.db.hud.range == false then
		return
	end
	for _, icon in ipairs(tiles or {}) do
		local name = icon.element and icon.options and icon.options[1]
		if name and icon.frame:IsShown() then
			local mine = holders[name .. "|player"]
			if mine and icon.strip and ns.db.hud.times ~= false then
				mine:SetParent(icon.strip)
				mine:ClearAllPoints()
				mine:SetPoint("LEFT", icon.strip, "LEFT", 1, 0)
				mine:SetFrameLevel(icon.strip:GetFrameLevel() + 2)
				mine:Show()
			end
			local seat = 0
			for i = 2, #UNITS do
				local holder = holders[name .. "|" .. UNITS[i]]
				if holder then
					seat = seat + 1
					holder:SetParent(icon.frame)
					holder:ClearAllPoints()
					holder:SetPoint("BOTTOMLEFT", icon.frame, "TOPLEFT", 2 + (seat - 1) * (DOT + 2), 2)
					holder:SetFrameLevel(icon.frame:GetFrameLevel() + 5)
					holder:Show()
				end
			end
		end
	end
end

-- Shows (true) or hides (false) the game's own green dot for this totem on you. Hidden while
-- your distance gives the answer, since the buff behind it only updates on the totem's pulse.
-- Alpha only: the container is the game's, and alpha is always ours to set, even in a fight.
function Range.GameDot(name, show)
	local holder = name and holders[name .. "|player"]
	if holder then
		holder:SetAlpha(show and 1 or 0)
	end
end

-- True when a game-drawn dot watches this totem's buff on this unit (tests and the probe).
function Range.HasDot(name, unit)
	return holders[name .. "|" .. unit] ~= nil
end

ns.On("GROUP_ROSTER_UPDATE", function()
	Range.Build()
end)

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

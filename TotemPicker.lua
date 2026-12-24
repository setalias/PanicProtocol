-- PanicProtocol: totem picker (2026-12-11, replaces TotemTimers). A small bar of its own:
-- one button per element that casts the totem shown on it, with a flyout of that element's other
-- totems (hover, or right click), then pinned totems that cast in one press (Stoneclaw and
-- Earthbind by default). Under each button: time left on the totem standing in that element.
--
-- Secure rules (TotemTimers broke them and the game blamed it for every cooldown error):
-- * The buttons are the game's secure action buttons. Opening a flyout and picking from it run as
--   secure snippets, so they work in a fight. Building, moving, resizing and re-picking from addon
--   code happen out of combat only (pending until the fight ends).
-- * No cooldown numbers are read, compared or handed to the game's cooldown code. The sweep comes
--   from a duration object; times come from your own casts (Matchup.placed).
-- * Blizzard's own totem bar and action slots are never touched.
local _, ns = ...
local L = ns.L

local Picker = {}
ns.TotemPicker = Picker

local FONT = "Fonts\\FRIZQT__.TTF"
local ORDER = { "earth", "fire", "water", "air" }
local COLOR = {
	earth = { 0.72, 0.5, 0.24 }, fire = { 0.95, 0.33, 0.16 }, water = { 0.3, 0.6, 1 }, air = { 0.82, 0.9, 1 },
}
local DEFAULT_SPOT = { "CENTER", "CENTER", 0, -230 }
local MAX_PINS = 3

local bar, mover, driver, lock
local mains = {} -- element -> element button
local flyouts = {} -- element -> flyout frame
local flyButtons = {} -- totem name -> flyout button
local pins = {} -- index -> pin button
local pending = false
local unlocked = false
Picker.mains, Picker.flyouts, Picker.pins = mains, flyouts, pins -- (tests look inside)

-- What we keep per button (never on the frame itself).
local state = setmetatable({}, { __mode = "k" })
local function St(b)
	local s = state[b]
	if not s then
		s = {}
		state[b] = s
	end
	return s
end
Picker.State = St

-- True while addons may not touch secure frames.
local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function DB()
	return ns.db.picker
end

-- A spell's icon by our English name.
local function Art(name)
	local ok, tex = ns.Try(C_Spell and C_Spell.GetSpellTexture, ns.Loc(name))
	if ok and (type(tex) == "number" or type(tex) == "string") and not ns.IsSecret(tex) then
		return tex
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- The totems you know for an element, in the order the game lists them by name.
local function KnownTotems(element)
	local out = {}
	for _, group in ipairs(ns.Matchup.AllTotems()) do
		if group[1] == element then
			for _, name in ipairs(group[2]) do
				if ns.Matchup.Known(name) then
					out[#out + 1] = name
				end
			end
		end
	end
	return out
end
Picker.KnownTotems = KnownTotems

-- What an element button shows and casts: the totem you dropped last there (out of combat this
-- follows your casts), else your last pick, else the first one you know.
function Picker.Face(element, known)
	known = known or KnownTotems(element)
	local is = {}
	for _, name in ipairs(known) do
		is[name] = true
	end
	local db = DB()
	local dropped = ns.Matchup.dropped[element]
	if db.remember ~= false and dropped and is[dropped] then
		return dropped
	end
	local saved = db.face and db.face[element]
	if saved and is[saved] then
		return saved
	end
	return known[1]
end

-- "4:47", "45", or "" for nothing standing.
local function TimeText(left)
	if type(left) ~= "number" or left <= 0 then
		return ""
	end
	if left >= 60 then
		return ("%d:%02d"):format(math.floor(left / 60), math.floor(left % 60))
	end
	return tostring(math.ceil(left))
end
Picker.TimeText = TimeText

-- The art, sweep, element line and time strip on one button (plain Lua on plain regions).
local function Dress(b, size, element)
	b:SetSize(size, size)
	if not St(b).icon then
		St(b).icon = b:CreateTexture(nil, "ARTWORK")
		St(b).icon:SetAllPoints()
		local crop = ns.ICON_CROP or 4 / 64
		St(b).icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.9, 0.7, 0.12)
		local cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
		cd:SetAllPoints(St(b).icon)
		cd:SetDrawEdge(false)
		cd:SetSwipeColor(0, 0, 0, 0.55)
		cd:SetHideCountdownNumbers(true)
		St(b).cooldown = cd
		St(b).line = b:CreateTexture(nil, "OVERLAY")
		St(b).line:SetHeight(2)
		St(b).line:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -1)
		St(b).line:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -1)
		St(b).time = b:CreateFontString(nil, "OVERLAY")
		St(b).time:SetShadowColor(0, 0, 0, 1)
		St(b).time:SetShadowOffset(1, -1)
		St(b).standing = b:CreateTexture(nil, "OVERLAY") -- the totem up in this element, when not the face
		local crop2 = ns.ICON_CROP or 4 / 64
		St(b).standing:SetTexCoord(crop2, 1 - crop2, crop2, 1 - crop2)
		St(b).standing:Hide()
	end
	St(b).time:SetFont(FONT, math.max(9, math.floor(size * 0.34)), "OUTLINE")
	St(b).time:ClearAllPoints()
	St(b).time:SetPoint("TOP", b, "BOTTOM", 0, -4)
	local s = math.max(8, math.floor(size * 0.36))
	St(b).standing:SetSize(s, s)
	St(b).standing:ClearAllPoints()
	St(b).standing:SetPoint("RIGHT", St(b).time, "LEFT", -2, 0)
	local c = COLOR[element]
	if c then
		St(b).line:SetColorTexture(c[1], c[2], c[3], 0.85)
		St(b).line:Show()
	else
		St(b).line:Hide()
	end
end

-- Tooltip for a button, from the spell it casts right now.
local function Tip(b)
	b:SetScript("OnEnter", function(self)
		local spell = self:GetAttribute("spell")
		-- The picker has its own tooltip switch, apart from the HUD's (2026-12-12).
		ns.ShowTip(self, spell and ns.Eng(spell) or St(self).totem, nil, ns.db.picker.tooltips ~= false)
	end)
	b:SetScript("OnLeave", ns.HideTip)
end

-- Wraps a script with a secure snippet (no-op where the client lacks it, such as tests).
local function Wrap(frame, script, header, body)
	if type(_G.SecureHandlerWrapScript) == "function" then
		local ok, err = pcall(_G.SecureHandlerWrapScript, frame, script, header, body)
		if not ok then
			ns.Log("Totem picker: " .. tostring(err))
		end
	end
end

-- Opening on hover: hide the other flyouts, show this one, close it a moment after the mouse
-- leaves both it and its button.
local ENTER = [[
	if not owner:GetAttribute("hover") or owner:GetAttribute("pinned") then return end
	for i = 1, 3 do
		local o = owner:GetFrameRef("other" .. i)
		if o and not o:GetAttribute("pinned") then o:Hide() end
	end
	owner:Show()
	owner:RegisterAutoHide(owner:GetAttribute("delay") or 0.4)
	owner:AddToAutoHide(self)
]]
-- Right click toggles the flyout and casts nothing.
local CLICK = [[
	if button == "RightButton" then
		if not down and not owner:GetAttribute("pinned") then
			if owner:IsShown() then
				owner:Hide()
			else
				for i = 1, 3 do
					local o = owner:GetFrameRef("other" .. i)
					if o and not o:GetAttribute("pinned") then o:Hide() end
				end
				owner:Show()
				owner:RegisterAutoHide(owner:GetAttribute("delay") or 0.4)
				owner:AddToAutoHide(self)
			end
		end
		return false
	end
]]
-- A pick: the element button now shows and casts it; the flyout closes. Only on the release,
-- so a cast that waits for the release still happens.
local PICK = [[
	if button == "RightButton" then return end
	if not down then
		owner:GetFrameRef("main"):SetAttribute("spell", self:GetAttribute("spell"))
		if not owner:GetAttribute("pinned") then owner:Hide() end
	end
]]
-- The lock beside the bar (asked 2026-12-17: "lock open so I can quickly access things",
-- "click something on the screen near them, attached to that bar"): every flyout stays open, or
-- closes again. A secure snippet, so it works in a fight too.
local LOCK = [[
	local open = not self:GetAttribute("open")
	self:SetAttribute("open", open)
	for i = 1, 4 do
		local f = self:GetFrameRef("fly" .. i)
		if f then
			f:SetAttribute("pinned", open)
			if open and f:GetFrameRef("main"):IsShown() then
				f:UnregisterAutoHide()
				f:Show()
			else
				f:Hide()
			end
		end
	end
]]
local LOCK_ART = {
	[true] = "Interface\\Buttons\\LockButton-Locked-Up",
	[false] = "Interface\\Buttons\\LockButton-Unlocked-Up",
}

-- The element button and its flyout, made once.
local function Main(element)
	if mains[element] then
		return mains[element], flyouts[element]
	end
	local fly = CreateFrame("Frame", "PanicProtocolPicker" .. element .. "Flyout", bar, "SecureHandlerBaseTemplate")
	fly:SetFrameStrata("MEDIUM")
	fly:Hide()
	local b = CreateFrame("Button", "PanicProtocolPicker" .. element, bar, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetAttribute("type", "spell")
	St(b).element = element
	Dress(b, 30, element)
	Tip(b)
	b:SetScript("OnAttributeChanged", function(self, key, value)
		if key == "spell" and type(value) == "string" then
			local name = ns.Eng(value)
			St(self).totem = name
			St(self).icon:SetTexture(Art(name))
			DB().face = DB().face or {}
			DB().face[element] = name
		end
	end)
	fly:SetFrameRef("main", b)
	Wrap(b, "OnEnter", fly, ENTER)
	Wrap(b, "OnClick", fly, CLICK)
	mains[element], flyouts[element] = b, fly
	return b, fly
end

-- A flyout button for one totem, made once.
local function FlyButton(name, element)
	local b = flyButtons[name]
	if b then
		return b
	end
	local fly = flyouts[element]
	b = CreateFrame("Button", nil, fly, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetAttribute("type", "spell")
	St(b).totem = name
	Dress(b, 26)
	Tip(b)
	Wrap(b, "OnClick", fly, PICK)
	-- Right click (asked 2026-12-17): "my party keeps this one up", dimmed and left out of the
	-- picks until the group changes; again to take it back. Casts nothing, works in a fight.
	b:SetAttribute("type2", "panicskip")
	b:HookScript("PostClick", function(_, button, down)
		if button == "RightButton" and not down and ns.HUD and ns.HUD.ToggleCovered then
			ns.HUD.ToggleCovered(name)
			Picker.Refresh()
		end
	end)
	flyButtons[name] = b
	return b
end

-- A pinned totem button, made once per slot.
local function Pin(i)
	if pins[i] then
		return pins[i]
	end
	local b = CreateFrame("Button", "PanicProtocolPickerPin" .. i, bar, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetAttribute("type", "spell")
	Dress(b, 30)
	Tip(b)
	pins[i] = b
	return b
end

-- Where a flyout opens from its button, and how its buttons step.
local DIRECTION = {
	up = { "BOTTOM", "TOP", 0, 1 },
	down = { "TOP", "BOTTOM", 0, -1 },
	left = { "RIGHT", "LEFT", -1, 0 },
	right = { "LEFT", "RIGHT", 1, 0 },
}

-- Builds the bar once.
local function Build()
	if bar or not ns.db then
		return
	end
	bar = CreateFrame("Frame", "PanicProtocolPicker", UIParent)
	bar:SetSize(10, 10)
	bar:SetFrameStrata("MEDIUM")
	bar:SetClampedToScreen(true)
	bar:SetMovable(true)
	mover = CreateFrame("Frame", "PanicProtocolPickerMover", bar)
	mover:SetAllPoints()
	mover:SetFrameLevel(bar:GetFrameLevel() + 40)
	local bg = mover:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 0.82, 0, 0.12)
	mover.label = mover:CreateFontString(nil, "OVERLAY")
	mover.label:SetFont(FONT, 10, "OUTLINE")
	mover.label:SetPoint("BOTTOM", mover, "TOP", 0, 4)
	mover.label:SetTextColor(1, 0.82, 0)
	mover.label:SetText(L["totem picker"])
	mover:EnableMouse(true)
	mover:RegisterForDrag("LeftButton")
	mover:SetScript("OnDragStart", function()
		if not Locked() then
			bar:StartMoving()
		end
	end)
	mover:SetScript("OnDragStop", function()
		bar:StopMovingOrSizing()
		if not Locked() then
			ns.Snap(bar)
			ns.Kit.SavePoint(DB(), bar, "point")
		end
	end)
	mover:Hide()
	-- The lock: left of the element buttons.
	lock = CreateFrame("Button", "PanicProtocolPickerLock", bar, "SecureHandlerClickTemplate")
	lock:SetSize(16, 16)
	lock:RegisterForClicks("AnyUp")
	lock.icon = lock:CreateTexture(nil, "ARTWORK")
	lock.icon:SetAllPoints()
	local hl = lock:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.15)
	lock:SetAttribute("_onclick", LOCK)
	lock:SetScript("OnAttributeChanged", function(self, key, value)
		if key == "open" then
			DB().keepOpen = value and true or false
			self.icon:SetTexture(LOCK_ART[value and true or false])
		end
	end)
	lock:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.db and ns.db.picker.tooltips ~= false) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText(DB().keepOpen and L["Flyouts stay open"] or L["Flyouts close"])
		tip:AddLine(L["Click: keep every totem flyout open, or let them close again."], 1, 1, 1, true)
		tip:Show()
	end)
	lock:SetScript("OnLeave", ns.HideTip)
	Picker.lock = lock
	driver = CreateFrame("Frame")
	local since = 0
	driver:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.2 then
			since = 0
			Picker.Refresh()
		end
	end)
end

-- Puts the bar at its saved spot and size. Out of combat only.
function Picker.Place()
	if not bar or Locked() then
		return
	end
	if not ns.Kit.RestorePoint(DB(), bar, "point") then
		bar:ClearAllPoints()
		bar:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	bar:SetScale(ns.Scale and ns.Scale("picker") or 1)
end

-- The pinned totems you know, in order.
function Picker.Pins()
	local out = {}
	for _, name in ipairs(DB().pins or {}) do
		if name and ns.Matchup.Known(name) and #out < MAX_PINS then
			out[#out + 1] = name
		end
	end
	return out
end

-- Lays everything out from the settings and the totems you know. Out of combat only; in a fight
-- it waits for the fight to end.
function Picker.Rebuild()
	if not ns.db then
		return
	end
	Build()
	if Locked() then
		pending = true
		return
	end
	pending = false
	local db = DB()
	local size = db.size or 30
	local fsize = db.flySize or 26
	local gap = db.spacing or 4
	local dir = DIRECTION[db.direction or "up"] or DIRECTION.up
	local x = 0
	local others = {}
	for _, element in ipairs(ORDER) do
		local known = (db.elements ~= false) and KnownTotems(element) or {}
		local b, fly = Main(element)
		fly:Hide()
		if #known > 0 then
			Dress(b, size, element)
			b:ClearAllPoints()
			b:SetPoint("LEFT", bar, "LEFT", x, 0)
			x = x + size + gap
			local face = Picker.Face(element, known)
			b:SetAttribute("spell", ns.Loc(face))
			St(b).totem = face -- (OnAttributeChanged does the same in game)
			St(b).icon:SetTexture(Art(face))
			b:Show()
			-- Flyout: every totem of the element you know, stepping away from the button.
			local n = 0
			for _, name in ipairs(known) do
				local fb = FlyButton(name, element)
				Dress(fb, fsize, element)
				fb:SetAttribute("spell", ns.Loc(name))
				St(fb).icon:SetTexture(Art(name))
				fb:ClearAllPoints()
				local step = n * (fsize + 3)
				fb:SetPoint(dir[1], fly, dir[1], dir[3] * step, dir[4] * step)
				fb:Show()
				n = n + 1
			end
			local long = n * (fsize + 3) - 3
			if dir[3] ~= 0 then
				fly:SetSize(math.max(1, long), fsize)
			else
				fly:SetSize(fsize, math.max(1, long))
			end
			fly:ClearAllPoints()
			fly:SetPoint(dir[1], b, dir[2], dir[3] * 3, dir[4] * 3)
			fly:SetAttribute("hover", db.openOn ~= "click")
			fly:SetAttribute("delay", db.delay or 0.4)
			others[#others + 1] = element
		else
			b:Hide()
		end
	end
	-- Hide totems you no longer know (and stale flyout buttons).
	for name, fb in pairs(flyButtons) do
		if not ns.Matchup.Known(name) then
			fb:Hide()
		end
	end
	-- Kept open from the lock: shown now (out of combat), and the lock knows every flyout.
	local open = db.keepOpen == true
	for i, element in ipairs(ORDER) do
		local fly = flyouts[element]
		fly:SetAttribute("pinned", open)
		if open and mains[element]:IsShown() then
			fly:Show()
		end
		lock:SetFrameRef("fly" .. i, fly)
	end
	lock:SetAttribute("open", open)
	lock.icon:SetTexture(LOCK_ART[open])
	local ls = math.max(16, math.floor(size * 0.65)) -- big enough to hit in a panic
	lock:SetSize(ls, ls)
	lock:ClearAllPoints()
	lock:SetPoint("RIGHT", bar, "LEFT", -4, 0)
	if #others > 0 then
		lock:Show()
	else
		lock:Hide()
	end
	-- Each flyout knows the others, to close them when it opens.
	for _, element in ipairs(ORDER) do
		local i = 0
		for _, other in ipairs(ORDER) do
			if other ~= element then
				i = i + 1
				flyouts[element]:SetFrameRef("other" .. i, flyouts[other])
			end
		end
	end
	local list = Picker.Pins()
	if #others > 0 and #list > 0 then
		x = x + math.max(0, 10 - gap)
	end
	for i = 1, MAX_PINS do
		local name = list[i]
		local b = Pin(i)
		if name then
			local element = ns.Matchup.TOTEM_ELEMENT[name]
			Dress(b, size, element)
			St(b).totem, St(b).element = name, element
			b:SetAttribute("spell", ns.Loc(name))
			St(b).icon:SetTexture(Art(name))
			b:ClearAllPoints()
			b:SetPoint("LEFT", bar, "LEFT", x, 0)
			x = x + size + gap
			b:Show()
		else
			b:Hide()
		end
	end
	local width = math.max(size, x - gap)
	bar:SetSize(width, size)
	Picker.Place()
	local on = ns.db.enabled and db.enabled ~= false and (#others > 0 or #list > 0)
	if on or unlocked then
		bar:Show()
	else
		bar:Hide()
	end
	Picker.ApplyFade()
	Picker.Refresh()
end

-- Bar fades between fights (setting; 100% = no fade). SetAlpha is allowed on any frame.
function Picker.ApplyFade()
	if not bar then
		return
	end
	local idle = (DB().idleAlpha or 100) / 100
	bar:SetAlpha((ns.InCombat() or unlocked) and 1 or idle)
end

-- Time strip, sweep and greying for one button (plain regions only, fine in a fight).
local function RefreshButton(b, name, element)
	local db = DB()
	if not name then
		return
	end
	-- Greyed and swept while it is on its own cooldown (not the global one).
	local ready = ns.HUD and ns.HUD.Ready and ns.HUD.Ready(name)
	local busy = ready == false and ns.Matchup.Known(name)
	local skipped = ns.Matchup.IsCovered(name)
	St(b).icon:SetDesaturated((busy or skipped) and true or false)
	St(b).icon:SetAlpha(skipped and 0.35 or 1)
	St(b).busy = busy
	St(b).skipped = skipped or nil
	if busy and db.sweep ~= false then
		local ok, dur = ns.Try(C_Spell and C_Spell.GetSpellCooldownDuration, ns.Loc(name))
		local set = ok and dur ~= nil and type(St(b).cooldown.SetCooldownFromDurationObject) == "function"
			and pcall(St(b).cooldown.SetCooldownFromDurationObject, St(b).cooldown, dur)
		if not set then
			St(b).cooldown:Clear()
		end
	else
		St(b).cooldown:Clear()
	end
	-- Time left on what stands in this element (your own clock, from your casts).
	local up = element and ns.Matchup.dropped[element]
	local left = up and ns.Matchup.TimeLeft(element, up)
	local text = db.times ~= false and TimeText(left) or ""
	St(b).time:SetText(text)
	St(b).timeShown = text ~= "" and text or nil
	local far = left and db.range ~= false and ns.TotemRange and ns.TotemRange.Far(element, up) == true
	if far then
		St(b).time:SetTextColor(1, 0.35, 0.3)
	else
		St(b).time:SetTextColor(1, 0.92, 0.7)
	end
	St(b).far = far or nil
	if left and up ~= name and text ~= "" then
		St(b).standing:SetTexture(Art(up))
		St(b).standing:Show()
	else
		St(b).standing:Hide()
	end
end

-- Redraws the strips and sweeps. Five times a second while the bar is up.
function Picker.Refresh()
	if not (bar and bar:IsShown()) then
		return
	end
	for _, element in ipairs(ORDER) do
		local b = mains[element]
		if b and b:IsShown() then
			RefreshButton(b, St(b).totem, element)
		end
		local fly = flyouts[element]
		if fly and fly:IsShown() then
			for name, fb in pairs(flyButtons) do
				if fb:IsShown() and ns.Matchup.TOTEM_ELEMENT[name] == element then
					RefreshButton(fb, name, nil)
				end
			end
		end
	end
	for _, b in ipairs(pins) do
		if b:IsShown() then
			-- A pin shows time only while that very totem stands.
			RefreshButton(b, St(b).totem, St(b).element)
			if St(b).element and ns.Matchup.dropped[St(b).element] ~= St(b).totem then
				St(b).time:SetText("")
				St(b).timeShown = nil
				St(b).standing:Hide()
			end
		end
	end
end

-- Unlocked (true): a drag field over the bar, labeled "totem picker".
function Picker.SetUnlocked(on)
	unlocked = on and true or false
	Build()
	if not bar or Locked() then
		pending = true
		return
	end
	if unlocked then
		mover:Show()
	else
		mover:Hide()
	end
	Picker.Rebuild()
	if Picker.RefreshSequence then
		Picker.RefreshSequence()
	end
end

-- Back to the default spot.
function Picker.Reset()
	if not ns.db then
		return
	end
	DB().point = nil
	DB().seqPoint = nil
	Picker.Place()
	if Picker.RefreshSequence then
		Picker.RefreshSequence()
	end
end

-- True while a rebuild waits for the fight to end (tests).
function Picker.Pending()
	return pending
end

ns.OnReady(function()
	Picker.Rebuild()
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED" }) do
	ns.On(event, function()
		Picker.Rebuild()
	end)
end
ns.On("PLAYER_REGEN_ENABLED", function()
	-- The face follows the totem you dropped last (out of combat only), and anything that
	-- waited for the fight to end happens now.
	Picker.Rebuild()
end)
ns.On("PLAYER_REGEN_DISABLED", function()
	Picker.ApplyFade()
end)

-- -------------------------------------------------------------------- the four totems button
-- One button (2026-12-12): /castsequence of the four totems the HUD recommends, in its
-- order, so pressing it again and again drops all four. A secure macro button: its macro can only
-- change out of combat, so in a fight it keeps the four it had when the fight started. The
-- sequence starts over when you leave combat (reset=combat).

local seq, seqMover
local seqList = {} -- the totems in the macro now (English names)
local seqStep = 1 -- which one the next press drops (from your own casts)
local seqLast = 0 -- when you last dropped one of them
local seqDragging = false
local seqComing -- the class that had you targeted when the list was made
local SEQ_RESET = 30 -- seconds without a press before the sequence starts over (macro reset=30)
Picker.seqList = seqList

local function SDB()
	return ns.db.picker
end

-- A key for the button in the game's Key Bindings window, under PanicProtocol (asked
-- 2026-12-20: "I want to be able to keybind the hud castsequence key"). Bindings.xml holds the
-- binding; it clicks the button, so it works while the button is hidden too.
Picker.SEQ_BINDING = "CLICK PanicProtocolTotemSequence:LeftButton"
_G.BINDING_HEADER_PANICPROTOCOL = "PanicProtocol" -- luacheck: ignore 122
_G["BINDING_NAME_" .. Picker.SEQ_BINDING] = L["Four totems button"] -- luacheck: ignore 122

-- The key bound to the button, short ("SM4"), or nil.
function Picker.SequenceKey()
	if type(GetBindingKey) ~= "function" then
		return nil
	end
	local ok, key = pcall(GetBindingKey, Picker.SEQ_BINDING)
	return ok and ns.Keybinds and ns.Keybinds.Short(key) or nil
end

-- The four totems the HUD recommends right now, known ones only.
function Picker.SequenceTotems()
	local out = {}
	for _, name in ipairs((ns.HUD and ns.HUD.advice) or {}) do
		if ns.Matchup.TOTEM_ELEMENT[name] and ns.Matchup.Known(name) and not ns.Matchup.IsCovered(name)
			and #out < 4 then
			out[#out + 1] = name
		end
	end
	return out
end

-- The macro text for a list of totems.
function Picker.SequenceMacro(list)
	local names = {}
	for i, name in ipairs(list) do
		names[i] = ns.Loc(name)
	end
	return "/castsequence reset=" .. SEQ_RESET .. "/combat " .. table.concat(names, ", ")
end

-- The four totems button's tooltip: the list, the next one in gold. Redrawn as you drop
-- totems while the mouse stays on it (2026-12-12: the gold line didn't move).
local function SeqTip(self)
	local tip = _G.GameTooltip
	if not (tip and SDB().tooltips ~= false) then
		return
	end
	tip:SetOwner(self, "ANCHOR_RIGHT")
	tip:AddLine(L["Four totems"])
	for i, name in ipairs(seqList) do
		local c = i == seqStep and "|cffffd100" or "|cffcccccc"
		tip:AddLine(c .. i .. ". " .. ns.Loc(name) .. "|r")
	end
	tip:Show()
end

local function BuildSeq()
	if seq or not ns.db then
		return
	end
	seq = CreateFrame("Button", "PanicProtocolTotemSequence", UIParent, "SecureActionButtonTemplate")
	seq:RegisterForClicks("AnyUp", "AnyDown")
	seq:SetAttribute("type", "macro")
	seq:SetFrameStrata("MEDIUM")
	seq:SetClampedToScreen(true)
	seq:SetMovable(true)
	Dress(seq, SDB().seqSize or 36)
	St(seq).time:Hide()
	local count = seq:CreateFontString(nil, "OVERLAY")
	count:SetFont(FONT, 11, "OUTLINE")
	count:SetPoint("BOTTOMRIGHT", seq, "BOTTOMRIGHT", -1, 2)
	count:SetTextColor(1, 0.86, 0.35)
	St(seq).count = count
	local hotkey = seq:CreateFontString(nil, "OVERLAY")
	hotkey:SetFont(FONT, 10, "OUTLINE")
	hotkey:SetPoint("TOPLEFT", seq, "TOPLEFT", 2, -2)
	hotkey:SetTextColor(0.85, 0.85, 0.85)
	St(seq).hotkey = hotkey
	-- The global cooldown sweep, like the HUD tiles (2026-12-12): ns.SweepGCD starts it.
	local gcd = CreateFrame("Cooldown", nil, seq, "CooldownFrameTemplate")
	gcd:SetAllPoints(St(seq).icon)
	-- As plain to see as an action button's (the faint one didn't show).
	gcd:SetDrawEdge(true)
	gcd:SetDrawBling(false)
	gcd:SetSwipeColor(0, 0, 0, 0.63) -- 10% lighter (2026-12-12)
	gcd:SetHideCountdownNumbers(true)
	gcd:SetFrameLevel(seq:GetFrameLevel() + 5)
	St(seq).gcd = gcd
	ns.icons = ns.icons or {}
	ns.icons[#ns.icons + 1] = { frame = seq, gcd = gcd } -- a plain table, swept with the icons
	seq:SetScript("OnEnter", SeqTip)
	seq:SetScript("OnLeave", ns.HideTip)
	seqMover = CreateFrame("Frame", "PanicProtocolTotemSequenceMover", seq)
	seqMover:SetAllPoints()
	seqMover:SetFrameLevel(seq:GetFrameLevel() + 40)
	local bg = seqMover:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 0.82, 0, 0.12)
	local label = seqMover:CreateFontString(nil, "OVERLAY")
	label:SetFont(FONT, 10, "OUTLINE")
	label:SetPoint("BOTTOM", seqMover, "TOP", 0, 4)
	label:SetTextColor(1, 0.82, 0)
	label:SetText(L["four totems"])
	seqMover:EnableMouse(true)
	seqMover:RegisterForDrag("LeftButton")
	seqMover:SetScript("OnDragStart", function()
		if not Locked() then
			seqDragging = true
			seq:StartMoving()
		end
	end)
	seqMover:SetScript("OnDragStop", function()
		seqDragging = false
		seq:StopMovingOrSizing()
		if not Locked() then
			ns.Snap(seq)
			ns.Kit.SavePoint(SDB(), seq, "seqPoint")
		end
	end)
	seqMover:Hide()
end

-- Shows the next totem the button drops.
local function SeqFace()
	if not seq then
		return
	end
	local name = seqList[seqStep] or seqList[1]
	St(seq).icon:SetTexture(name and Art(name) or "Interface\\Icons\\Spell_Totem_WardOfDraining")
	St(seq).count:SetText(#seqList > 0 and (seqStep .. "/" .. #seqList) or "")
	St(seq).hotkey:SetText(Picker.SequenceKey() or "")
	St(seq).totem = name
	local tip = _G.GameTooltip
	if tip and tip.GetOwner and tip:GetOwner() == seq and tip:IsShown() then
		SeqTip(seq)
	end
end

-- Sets the button's spot, size, macro and visibility from the settings and the HUD's advice.
-- Out of combat only (it waits otherwise).
-- fighting: a fight is starting (the last moment to show it for the fight).
function Picker.RefreshSequence(fighting)
	if not ns.db then
		return
	end
	BuildSeq()
	if Locked() then
		pending = true
		return
	end
	local db = SDB()
	if not seqDragging then -- (re-placing it mid-drag threw it back every half second)
		Dress(seq, db.seqSize or 36)
		St(seq).time:Hide()
		if not ns.Kit.RestorePoint(db, seq, "seqPoint") then
			seq:ClearAllPoints()
			seq:SetPoint("CENTER", UIParent, "CENTER", -150, -60)
		end
		seq:SetScale(ns.Scale and ns.Scale("picker") or 1)
	end
	if seqStep > 1 and ns.Now() - seqLast > SEQ_RESET then
		seqStep = 1 -- the game started it over too
	end
	-- Mid-sequence the list holds: the totems you just dropped change the advice, and a new
	-- macro would start the game's sequence over (2026-12-12: the 4th never dropped).
	-- Unless an enemy player has just targeted you: then their totems matter more than the rest
	-- of the old ones, and the button starts over with them (2026-12-23).
	local coming = ns.Matchup.Incoming()
	local list = (seqStep > 1 and not (coming and not seqComing)) and seqList or Picker.SequenceTotems()
	seqComing = coming
	local changed = #list ~= #seqList
	for i = 1, math.max(#list, #seqList) do
		changed = changed or list[i] ~= seqList[i]
		seqList[i] = list[i]
	end
	if changed then
		seqStep = 1
		seq:SetAttribute("macrotext", #list > 0 and Picker.SequenceMacro(list) or nil)
	end
	Picker.seqMacro = #list > 0 and Picker.SequenceMacro(list) or nil -- (tests read it)
	-- Up with the rest of the HUD (2026-12-12): in a fight, or when it is up for your target.
	local hudUp = fighting or (ns.HUD and ns.HUD.Up and ns.HUD.Up())
	local on = ns.db.enabled and db.sequence ~= false and ((#list > 0 and hudUp) or unlocked)
	if on then
		seq:Show()
	else
		seq:Hide()
	end
	if unlocked then
		seqMover:Show()
	else
		seqMover:Hide()
	end
	SeqFace()
end

-- Your casts move the button's face along the sequence (the game keeps its own place).
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
	if unit ~= "player" or ns.IsSecret(spellID) or #seqList == 0 then
		return
	end
	local _, name = ns.Matchup.TotemElement(spellID)
	if not name then
		return
	end
	-- The step after the totem you dropped: the expected one, else wherever it sits in the list,
	-- so the face finds its place again if it ever loses it.
	local at = name == seqList[seqStep] and seqStep or nil
	if not at then
		for i, n in ipairs(seqList) do
			if n == name then
				at = i
				break
			end
		end
	end
	if at then
		seqStep = at % #seqList + 1
		seqLast = ns.Now()
		SeqFace()
	end
end)
-- reset=combat starts the sequence over when you LEAVE combat. A fight that starts mid-sequence
-- (your first totem pulled) keeps its place (2026-12-12: the face sat on Searing Totem).
ns.On("PLAYER_REGEN_DISABLED", function()
	Picker.RefreshSequence(true)
	SeqFace()
end)
ns.On("UPDATE_BINDINGS", function()
	SeqFace()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	seqStep = 1
	Picker.RefreshSequence()
	SeqFace()
end)
-- The advice follows your target: keep the macro in step between fights.
local seqSince = 0
local seqDriver = CreateFrame("Frame")
seqDriver:SetScript("OnUpdate", function(_, dt)
	seqSince = seqSince + (dt or 0)
	if seqSince >= 0.5 then
		seqSince = 0
		if ns.db and not ns.Asleep() and not Locked() then
			Picker.RefreshSequence()
		end
	end
end)

-- The game's own totem bar (Call of the Elements, MultiCastActionBarFrame): hidden while ours is
-- up (2026-12-12, default on). Parked on a hidden frame out of combat only (a protected
-- frame can't be moved in a fight); turning it back on gives it back to its old parent.
local parking, gameBarParent, gameBarPending
function Picker.ApplyGameBar()
	local gameBar = _G.MultiCastActionBarFrame
	if not (ns.db and gameBar and gameBar.SetParent) then
		return
	end
	if ns.InCombat() then
		gameBarPending = true
		return
	end
	gameBarPending = false
	local hide = ns.db.enabled and ns.db.hideGameTotemBar ~= false
	if hide then
		if not parking then
			parking = CreateFrame("Frame")
			parking:Hide()
		end
		if gameBar:GetParent() ~= parking then
			gameBarParent = gameBar:GetParent()
			gameBar:SetParent(parking)
		end
	elseif parking and gameBar:GetParent() == parking then
		gameBar:SetParent(gameBarParent or UIParent)
		gameBar:Show()
	end
end
ns.On("PLAYER_ENTERING_WORLD", Picker.ApplyGameBar)
ns.On("PLAYER_REGEN_ENABLED", function()
	if gameBarPending then
		Picker.ApplyGameBar()
	end
end)

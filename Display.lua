-- The two on-screen cues:
--   Shield popup     your Water/Lightning Shield icon, glowing, when the shield is gone in combat
--   Stormstrike cue  the Stormstrike icon with charges and time left while it is on your target,
--                    with "Shock now" under it, so the next button is Earth Shock, not Stormstrike
-- Both sit in fixed spots (drag them with /panic unlock) and never rearrange.

local _, ns = ...
local Spells = ns.Spells
local Detect = ns.Detect
local Kit = ns.Kit

local Display = {}
ns.Display = Display

local DEFAULT_SPOTS = {
	shield = { "CENTER", "CENTER", 0, 190 },
	storm = { "CENTER", "CENTER", 0, -170 },
}

local shieldIcon, stormIcon
local mode = "live" -- live, test (preview for a few seconds), unlocked (drag)
local testUntil = 0

-- Puts an icon at its saved spot, or the default.
local function Place(icon, key)
	local f = icon.frame
	local db = ns.db[key]
	if key == "shield" and ns.HUD and ns.HUD.Docked() then
		-- Inside the HUD: the first upkeep slot, drawn as big as a HUD tile.
		local scale = ns.HUD.DockScale(db.size)
		f:ClearAllPoints()
		f:SetScale(scale)
		f:SetPoint(ns.HUD.DockSpot(1, scale))
		return
	end
	if not Kit.RestorePoint(db, f, "point") then
		if key == "storm" and ns.HUD and ns.HUD.StormSpot(ns.Scale("storm")) then
			f:ClearAllPoints()
			f:SetPoint(ns.HUD.StormSpot(ns.Scale("storm")))
			f:SetScale(ns.Scale("storm"))
			return
		end
		local p = DEFAULT_SPOTS[key]
		f:ClearAllPoints()
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	end
	f:SetScale(ns.Scale(key))
end

-- Builds both icons once.
local function Build()
	if shieldIcon then
		return
	end
	if ns.HUD then
		ns.HUD.Build()
	end
	shieldIcon = ns.NewIcon("PanicProtocolShield", ns.db.shield.size)
	stormIcon = ns.NewIcon("PanicProtocolStorm", ns.db.storm.size)
	stormIcon.noGCD = true -- a timer on your target, not a button
	Place(shieldIcon, "shield")
	Place(stormIcon, "storm")
	shieldIcon:SetTip(function()
		local key = Detect.ShieldKey()
		return key and Spells.LIST[key].name
	end)
	stormIcon:SetTip(function()
		return Spells.LIST.earthShock.name -- the cue says: shock now
	end)
end

-- Shows the shield popup for a state from Detect.Shield().
local function ShowShield(s, preview)
	shieldIcon:SetIcon(Spells.Icon(s.key or "water"))
	shieldIcon:SetCount(nil)
	shieldIcon:ClearTimer()
	shieldIcon:SetLabel(preview and not ns.HUD.Docked() and "Shield popup" or nil)
	shieldIcon:SetEstimated(false)
	shieldIcon:Glow(ns.UpkeepGlow())
	shieldIcon:Appear()
end

-- Shows the Stormstrike cue for a state from Detect.Storm().
local function ShowStorm(t, preview)
	stormIcon:SetIcon(Spells.Icon("stormstrike"))
	stormIcon:SetCount(t.count)
	if not (t.duration and stormIcon:SetDuration(t.duration)) then
		stormIcon:SetTimer(t.start, t.length)
	end
	-- "Shock now" only while Earth Shock is actually ready (shocks share a cooldown).
	local ready = preview or not (ns.HUD and ns.HUD.Ready) or ns.HUD.Ready("Earth Shock")
	stormIcon:SetLabel(preview and "Stormstrike cue" or (ready and ns.db.storm.label or nil))
	stormIcon:SetEstimated(t.source == "cast")
	stormIcon:Glow(true)
	stormIcon:Appear()
end

-- Re-checks both cues and shows or hides them. Called on events and a short ticker.
function Display.Refresh()
	if not ns.db or not shieldIcon then
		return
	end
	if mode == "unlocked" then
		return
	end
	if mode == "test" then
		if ns.Now() < testUntil then
			return
		end
		mode = "live"
		shieldIcon:HideNow()
		stormIcon:HideNow()
		ns.Reminders.HideAll()
		Display.Suppress(false)
	end
	if not ns.db.enabled then
		shieldIcon:Vanish()
		stormIcon:Vanish()
		ns.Reminders.HideAll()
		ns.HUD.Refresh(false)
		return
	end

	local combat = ns.InCombat()
	local s = Detect.Shield()
	local wantShield = ns.db.shield.enabled and s.state == "missing" and (combat or ns.db.shield.outOfCombat)
	if ns.db.shield.enabled and s.state == "flag" and combat then
		shieldIcon:SetIcon(Spells.Icon(s.key or "water"))
		shieldIcon:SetLabel(nil)
		shieldIcon:ShowUnless(s.flag)
		if not ns.UpkeepGlow() then
			shieldIcon:Glow(false)
		end
		Display.RefreshStorm()
		if ns.Reminders then
			ns.Reminders.Refresh(combat)
		end
		ns.HUD.Refresh(combat)
		return
	end
	shieldIcon:EndFlagMode()
	if wantShield then
		ShowShield(s)
	elseif shieldIcon:IsShown() then
		shieldIcon:Vanish()
	end

	Display.RefreshStorm()
	ns.HUD.Refresh(combat)
	if ns.Reminders then
		ns.Reminders.Refresh(combat)
	end
end

-- Shows or hides the Stormstrike cue.
function Display.RefreshStorm()
	if ns.StormAura and ns.StormAura.Active() then
		if stormIcon:IsShown() then
			stormIcon:HideNow()
		end
		return
	end
	local t = Detect.Storm()
	if ns.db.storm.enabled and t.state == "on" then
		ShowStorm(t)
	elseif stormIcon:IsShown() then
		stormIcon:Vanish()
	end
end
ns.Refresh = Display.Refresh

-- True while the test (or a held matchup preview) is up.
function Display.Testing()
	return mode == "test" or ns.HUD.Held()
end

-- Closes the test and any held matchup preview; back to live.
function Display.EndTest()
	if mode == "test" then
		testUntil = 0
	end
	ns.HUD.EndPreview()
	Display.Refresh()
end

-- Shows the HUD and every cue as they look in a fight. It stays up, and clicks work, until
-- Test again, /panic clear, or a fight starts. Returns true when it went up, false when it closed.
function Display.Test()
	Build()
	if Display.Testing() then
		Display.EndTest()
		return false
	end
	mode = "test"
	testUntil = ns.Now() + 1e9
	Display.Suppress(true)
	ns.Reminders.Preview(true)
	ns.HUD.Preview(nil)
	ShowShield({ key = Detect.ShieldKey() or "water" }, true)
	ShowStorm({ count = 2, start = ns.Now(), length = Spells.LIST.stormstrike.duration, source = "aura" }, true)
	return true
end

-- Unlocks (true) both cues so they can be dragged, or locks them back (false).
function Display.SetUnlocked(unlocked)
	Build()
	ns.db.locked = not unlocked
	Display.Suppress(unlocked)
	if unlocked then
		mode = "unlocked"
		ShowShield({ key = Detect.ShieldKey() or "water" }, true)
		ShowStorm({ count = 2, source = "aura" }, true)
		ns.Reminders.Preview(false)
		ns.HUD.SetUnlocked(true)
		shieldIcon:SetLabel(ns.HUD.Docked() and "Shield" or "Drag me (shield)")
		stormIcon:SetLabel("Drag me (Stormstrike)")
	else
		mode = "live"
		shieldIcon:HideNow()
		stormIcon:HideNow()
		ns.Reminders.HideAll()
		ns.HUD.SetUnlocked(false)
	end
	shieldIcon:SetMovable(unlocked and not ns.HUD.Docked(), function(f)
		Kit.SavePoint(ns.db.shield, f, "point")
	end)
	stormIcon:SetMovable(unlocked, function(f)
		Kit.SavePoint(ns.db.storm, f, "point")
		if ns.StormAura then
			ns.StormAura.Place()
		end
	end)
	Display.Refresh()
end

-- Puts both cues back in their default spots at normal scale.
function Display.ResetSpots()
	ns.db.shield.point = nil
	ns.db.storm.point = nil
	ns.db.scale = 1
	ns.HUD.ResetSpot()
	if shieldIcon then
		Place(shieldIcon, "shield")
		Place(stormIcon, "storm")
	end
	if ns.StormAura then
		ns.StormAura.Place()
	end
end

-- Hides (true) the game-drawn Stormstrike cue while previewing or moving the cues.
function Display.Suppress(suppressed)
	if ns.StormAura then
		ns.StormAura.SetSuppressed(suppressed)
	end
end

-- Applies a new scale to both cues.
function Display.SetScale(scale)
	ns.db.scale = scale
	Display.ApplyScales()
end

-- Applies every piece's scale (after the overall size or one piece's size changed).
-- Puts the shield and weapon popups in their HUD slots (or back out). The HUD calls this
-- whenever its rows move.
function Display.Dock()
	if shieldIcon then
		Place(shieldIcon, "shield")
		Place(stormIcon, "storm") -- its default spot hangs off the offense row
		ns.Reminders.SetScale(ns.Scale("reminders"))
		if ns.StormAura and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
			ns.StormAura.Place()
		end
	end
end

function Display.ApplyScales()
	if shieldIcon then
		Place(shieldIcon, "shield")
		Place(stormIcon, "storm")
		ns.Reminders.SetScale(ns.Scale("reminders"))
	end
	ns.HUD.Place()
	if ns.StormAura then
		ns.StormAura.Place()
	end
end

-- -------------------------------------------------------------------- click to cast

-- Secure buttons over the shield and weapon popups. Addons may not show, hide or move them in
-- combat, so out of combat a button is up only while its popup shows, and when a fight starts
-- every popup that could appear gets its button, so a shield lost mid-fight is still one click.
local popClicks = {} -- key -> secure button
local popSig = {} -- key -> what the button was last set to

-- True while addons may not touch secure frames.
local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- The secure button for a popup key, made on first use.
local function PopClick(key, icon)
	local b = popClicks[key]
	if b then
		return b
	end
	b = CreateFrame("Button", "PanicProtocolClick_" .. key, UIParent, "SecureActionButtonTemplate")
	b:RegisterForClicks("AnyUp", "AnyDown")
	b:SetFrameStrata("HIGH")
	b:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	b:SetScript("OnEnter", function(self)
		if icon.tip then
			ns.ShowTip(self, icon.tip())
		end
	end)
	b:SetScript("OnLeave", ns.HideTip)
	b:Hide()
	popClicks[key] = b
	return b
end

-- Attributes for a popup's button (a list of name, value), or nil when it can cast nothing.
local function PopAction(key)
	if key == "shield" then
		local list = {}
		if Spells.Known("water") then
			list[#list + 1] = { "type1", "spell" }
			list[#list + 1] = { "spell1", ns.Loc(Spells.LIST.water.name) }
		end
		if Spells.Known("lightning") then
			list[#list + 1] = { "type2", "spell" }
			list[#list + 1] = { "spell2", ns.Loc(Spells.LIST.lightning.name) }
		end
		return #list > 0 and list or nil
	end
	local name
	if key == "main" or key == "off" then
		name = ns.Reminders.ImbueName()
	else
		name = ns.Matchup.TotemFor(key)
	end
	return name and { { "type", "spell" }, { "spell", ns.Loc(name) } } or nil
end

-- True when a popup may have a click button now. fighting: a fight is starting.
local function PopWanted(key, icon, fighting)
	if mode == "unlocked" or not ns.db.enabled or not icon then
		return false -- (the test keeps its clicks, so you can try them)
	end
	if key == "shield" then
		if not (ns.db.shield.enabled and ns.db.shield.clickable) then
			return false
		end
	elseif key == "main" or key == "off" then
		if not (ns.db.weapon.clickable and ns.Reminders.HandUsable(key == "main" and 1 or 2)) then
			return false
		end
	else
		local t = ns.db.totems
		if not (t.enabled and t[key] and t.clickable) or (ns.db.hud and ns.db.hud.enabled) then
			return false -- the HUD has its own clickable totem row
		end
	end
	return fighting or icon.frame:IsShown()
end

-- Puts every popup's click button up or down to match. fighting: arm all for the fight.
-- Does nothing in combat (the buttons hold from the fight's start).
function Display.SyncClicks(fighting)
	if Locked() or not shieldIcon then
		return
	end
	local list = { shield = shieldIcon }
	for _, key in ipairs({ "main", "off", "fire", "earth", "water", "air" }) do
		list[key] = ns.Reminders.Icon(key)
	end
	local uiScale = UIParent:GetEffectiveScale() or 1
	for key, icon in pairs(list) do
		local attrs = PopWanted(key, icon, fighting) and PopAction(key)
		local f = icon and icon.frame
		local x, y
		if f then
			x, y = f:GetCenter()
		end
		if attrs and x and y then
			local b = PopClick(key, icon)
			local k = (f:GetEffectiveScale() or 1) / uiScale
			local parts = { x * k, y * k, (f:GetWidth() or 0) * k }
			for _, a in ipairs(attrs) do
				parts[#parts + 1] = a[1] .. "=" .. a[2]
			end
			local sig = table.concat(parts, " ")
			if popSig[key] ~= sig then
				popSig[key] = sig
				b:ClearAllPoints()
				b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
				b:SetSize(parts[3], parts[3])
				for _, name in ipairs({ "type", "spell", "type1", "spell1", "type2", "spell2" }) do
					b:SetAttribute(name, nil)
				end
				for _, a in ipairs(attrs) do
					b:SetAttribute(a[1], a[2])
				end
			end
			b:Show()
		elseif popClicks[key] then
			popClicks[key]:Hide()
		end
	end
end

ns.On("PLAYER_LOGIN", function()
	if not ns.db then
		return
	end
	Build()
	ns.Reminders.Build()
	-- A light ticker: the shield and Stormstrike estimates age even when no event fires.
	local elapsed = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed >= 0.15 then
			elapsed = 0
			local ok, err = pcall(Display.Refresh)
			if ok then
				ok, err = pcall(Display.SyncClicks, false)
			end
			if not ok then
				ns.Log("Error in refresh: " .. tostring(err))
			end
		end
	end)
end)

local REFRESH_EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED" }
for _, event in ipairs(REFRESH_EVENTS) do
	ns.On(event, function()
		if event == "PLAYER_REGEN_DISABLED" and mode == "test" then
			testUntil = 0 -- a fight ends the test: the live cues take over
		end
		Display.Refresh()
		Display.SyncClicks(event == "PLAYER_REGEN_DISABLED")
	end)
end

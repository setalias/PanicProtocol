-- PanicProtocol: two fight alerts from the Warrior fights of 2026-12-16:
--
--   Break free   while you are stunned, feared or otherwise held, a big icon of the trinket that
--                frees you (Insignia, Medallion or one whose tooltip says loss of control), only
--                while it is ready. Nothing at all when you have no such trinket: the
--                Transformative Cocoon stuns yourself and Luffa only clears a bleed.
--   New enemy    an enemy player who joins a fight you are already in (their nameplate shows up)
--                pops up as their class icon with "+1" for a few seconds, with a sound if you
--                want one. For getting "smashed from behind" while busy with a Warrior.
--
-- Neither is clickable: the HUD's trinket tile is the click. Both move with Unlock (drag
-- "break free" / "new enemy"). The loss of control count and trinket cooldowns are readable in
-- fights (probe); a nameplate's class, player flag and GUID too.
local _, ns = ...
local L = ns.L

local FightAlerts = {}
ns.FightAlerts = FightAlerts

local FONT = "Fonts\\FRIZQT__.TTF"
local SPOTS = {
	breakFree = { "CENTER", "CENTER", 0, 60 }, -- under the shield popup, over your character
	newEnemy = { "CENTER", "CENTER", 0, 250 }, -- above the shield, bolt and storm cues
}
local FALLBACK = {
	breakFree = "Interface\\Icons\\INV_Jewelry_TrinketPVP_02",
	newEnemy = "Interface\\Icons\\Ability_Rogue_Ambush",
}
local LABEL = { breakFree = L["break free"], newEnemy = L["new enemy"] }
local SHOW_FOR = 4 -- seconds the new enemy alert stays up

local frames = {}
local mode = "live" -- live, test (preview), unlocked
local preview = {} -- key -> true while a preview shows it
local alert = { until_ = 0, class = nil } -- the new enemy alert up now
local seen = {} -- GUIDs of enemy players already in this fight
local fightStart = 0

local CLASS_SPOT = {
	WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.49609375, 0, 0.25 },
	ROGUE = { 0.49609375, 0.7421875, 0, 0.25 }, DRUID = { 0.7421875, 0.98828125, 0, 0.25 },
	HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 },
	PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 }, WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 },
	PALADIN = { 0, 0.25, 0.5, 0.75 },
}

-- The class icon for a class file (the atlas when the client has it, else the old sheet).
local function SetClassIcon(tex, class)
	if class and pcall(tex.SetAtlas, tex, "classicon-" .. class:lower()) and tex:GetAtlas() then
		tex:SetTexCoord(0, 1, 0, 1)
		return
	end
	-- (Our own copy of the sheet's layout: the game's table is not there on every client, and
	-- without it every class showed the fallback, the Rogue's Ambush. Reported 2026-12-30.)
	local c = class and ((_G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class]) or CLASS_SPOT[class])
	if c then
		tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
		tex:SetTexCoord(c[1] + 0.012, c[2] - 0.012, c[3] + 0.012, c[4] - 0.012)
	else
		tex:SetTexture(FALLBACK.newEnemy)
		local crop = ns.ICON_CROP or 4 / 64
		tex:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
	end
end

-- One alert frame, made once.
local function Make(key)
	local db = ns.db[key]
	local size = db.size or 48
	local f = CreateFrame("Frame", key == "breakFree" and "PanicProtocolBreakFree" or "PanicProtocolNewEnemy", UIParent)
	f:SetSize(size, size)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	local crop = ns.ICON_CROP or 4 / 64
	f.icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
	f.text = f:CreateFontString(nil, "OVERLAY")
	f.text:SetFont(FONT, math.max(11, math.floor(size * 0.3)), "OUTLINE")
	f.text:SetPoint("TOP", f, "BOTTOM", 0, -2)
	f.text:SetTextColor(1, 0.85, 0.2)
	f.label = f:CreateFontString(nil, "OVERLAY")
	f.label:SetFont(FONT, 10, "OUTLINE")
	f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.label:SetTextColor(1, 0.82, 0)
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.Snap(self)
		ns.Kit.SavePoint(ns.db[key], self, "point")
	end)
	f:Hide()
	frames[key] = f
	return f
end

-- Builds both frames once, plus the ticker that keeps them current.
function FightAlerts.Build()
	if frames.breakFree or not ns.db then
		return
	end
	Make("breakFree")
	Make("newEnemy")
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.1 then
			since = 0
			FightAlerts.Refresh()
		end
	end)
	FightAlerts.Place()
end

-- Puts both at their saved spots and sizes.
function FightAlerts.Place()
	for key, f in pairs(frames) do
		local db = ns.db[key]
		local size = db.size or 48
		f:SetSize(size, size)
		f.text:SetFont(FONT, math.max(11, math.floor(size * 0.3)), "OUTLINE")
		if not ns.Kit.RestorePoint(db, f, "point") then
			local s = SPOTS[key]
			f:ClearAllPoints()
			f:SetPoint(s[1], UIParent, s[2], s[3], s[4])
		end
		f:SetScale(ns.Scale(key))
	end
end
FightAlerts.Apply = FightAlerts.Place

-- The ready trinket that frees you: { slot, tex } or nil.
local function ReadyBreaker()
	local HUD = ns.HUD
	if not (HUD and HUD.Trinkets and HUD.BreaksCC) then
		return nil
	end
	for _, t in ipairs(HUD.Trinkets()) do
		if HUD.BreaksCC(t.name, t.id) then
			local ok, start, duration = pcall(GetInventoryItemCooldown, "player", t.slot)
			local ready = ok and not ns.IsSecret(start) and not ns.IsSecret(duration)
				and (start == 0 or (duration or 0) <= 1.5) -- (a global cooldown is not a cooldown)
			if ready then
				return t
			end
		end
	end
	return nil
end
FightAlerts.ReadyBreaker = ReadyBreaker

local function Show(f, on)
	if on then
		f:SetAlpha(1)
		f:Show()
	else
		f:Hide()
	end
end

-- On a Shaman the HUD tells the roster who you are fighting. Elsewhere this does: your target
-- (readable in a fight) and, through Matchup.Note, the enemy nameplates.
local fedAt = 0
local function Feed(combat)
	if not (ns.Matchup and ns.Matchup.Note) then
		return
	end
	local now = ns.Now()
	if not combat and now - fedAt < 0.5 then
		return
	end
	fedAt = now
	local function Read(fn, ...)
		local ok, v = pcall(fn, ...)
		return ok and not ns.IsSecret(v) and v or nil
	end
	local target
	if Read(UnitExists, "target") then
		local ok, _, class = pcall(UnitClass, "target")
		target = { exists = true, player = Read(UnitIsPlayer, "target") and true or false,
			hostile = Read(UnitCanAttack, "player", "target") and true or false,
			class = ok and type(class) == "string" and not ns.IsSecret(class) and class or nil,
			guid = Read(UnitGUID, "target") }
	end
	ns.Matchup.Note(target, combat and true or false)
end

-- Decides what shows. Ten times a second.
function FightAlerts.Refresh()
	if not frames.breakFree then
		return
	end
	local bf, ne = frames.breakFree, frames.newEnemy
	if mode ~= "live" then
		local all = mode == "unlocked"
		local t = ReadyBreaker()
		bf.icon:SetTexture(t and t.tex or FALLBACK.breakFree)
		bf.text:SetText(L["Trinket!"])
		Show(bf, all or preview.breakFree)
		SetClassIcon(ne.icon, "ROGUE")
		ne.text:SetText("+1")
		Show(ne, all or preview.newEnemy)
		return
	end
	local on = ns.db.enabled and ns.InCombat()
	if ns.IsPaladin() and ns.db.enabled then
		Feed(on)
	end
	-- A Paladin has no class HUD to say who is on them, so there the alert also runs before a
	-- fight (an enemy player targets you) and for the one who starts it.
	local wide = ns.IsPaladin() and ns.db.enabled and true or false
	if on or wide then
		FightAlerts.Watch()
	end
	-- Break free: held, and a trinket that frees you is ready.
	local t = on and ns.db.breakFree.enabled ~= false and ns.HUD and ns.HUD.CrowdControlled
		and ns.HUD.CrowdControlled() and ReadyBreaker()
	if t then
		bf.icon:SetTexture(t.tex or FALLBACK.breakFree)
		bf.text:SetText(L["Trinket!"])
	end
	Show(bf, t and true or false)
	-- New enemy: up for a few seconds after one joins.
	local up = (on or wide) and ns.db.newEnemy.enabled ~= false and ns.Now() < alert.until_
	if up then
		SetClassIcon(ne.icon, alert.class)
		ne.text:SetText("+1")
	end
	Show(ne, up and true or false)
end

-- Looks at the fight's enemy players: one we have not seen since the fight began sets off the
local AGAIN_AFTER = 30 -- seconds unseen before the same enemy counts as new again (Paladin)
-- alert. Those up in the first second of the fight are the fight itself, not newcomers.
function FightAlerts.Watch()
	local wide = ns.IsPaladin()
	if not (ns.Matchup and ns.Matchup.roster) or not (wide or ns.InCombat()) then
		return
	end
	local now = ns.Now()
	local early = not wide and now - fightStart < 1
	for guid, e in pairs(ns.Matchup.roster) do
		-- New: not seen this fight; on a Paladin, not seen for a while (nothing is forgotten
		-- at the fight's edges there, so the one who was on you before it is not told twice).
		local last = seen[guid]
		local fresh = not last or (wide and now - last > AGAIN_AFTER)
		seen[guid] = now
		if fresh then
			if not early and ns.db.newEnemy.enabled ~= false then
				alert.until_, alert.class = now + SHOW_FOR, e.class
				ns.Log("New enemy alert: " .. tostring(e.class))
				local play = _G.C_Sound and _G.C_Sound.PlaySound or _G.PlaySound
				if ns.db.newEnemy.sound and type(play) == "function" then
					pcall(play, 8959) -- the raid warning sound
				end
			end
		end
	end
end

-- Unlocked (true): both show with a label so you can drag them.
function FightAlerts.SetUnlocked(unlocked)
	FightAlerts.Build()
	if not frames.breakFree then
		return
	end
	mode = unlocked and "unlocked" or "live"
	for key, f in pairs(frames) do
		f:EnableMouse(unlocked)
		if unlocked then
			f:RegisterForDrag("LeftButton")
		end
		f.label:SetText(unlocked and LABEL[key] or "")
	end
	FightAlerts.Refresh()
end

-- A preview: which = { breakFree = true, newEnemy = true } or nil to end it.
function FightAlerts.Preview(which)
	FightAlerts.Build()
	if not frames.breakFree then
		return
	end
	if which then
		mode = "test"
		preview = which
	elseif mode == "test" then
		mode, preview = "live", {}
	end
	FightAlerts.Refresh()
end

-- Back to the default spots.
function FightAlerts.Reset()
	ns.db.breakFree.point = nil
	ns.db.newEnemy.point = nil
	FightAlerts.Place()
end

-- The alert up now (tests).
function FightAlerts.Alert()
	return ns.Now() < alert.until_ and alert.class or nil
end

local function Forget()
	for guid in pairs(seen) do
		seen[guid] = nil
	end
end

ns.OnAwake("PLAYER_REGEN_DISABLED", function()
	fightStart = ns.Now()
	if ns.IsPaladin() then
		return -- (its alert runs across the fight's edges)
	end
	Forget()
	alert.until_ = 0
end)
ns.OnAwake("PLAYER_REGEN_ENABLED", function()
	if ns.IsPaladin() then
		return
	end
	Forget()
	alert.until_ = 0
end)

ns.OnAwakeReady(function()
	FightAlerts.Build()
end)

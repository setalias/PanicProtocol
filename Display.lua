-- The on-screen cues (plus the totem range popup, right of the shield popup, in a fight):
--   Shield popup     your Water/Lightning Shield icon, glowing, when the shield is gone in combat
--   Stormstrike cue  the Stormstrike icon with charges and time left while it is on your target,
--                    with "Shock now" under it, so the next button is Earth Shock, not Stormstrike
-- Both sit in fixed spots (drag them with /panic unlock) and never rearrange.

local _, ns = ...
local L = ns.L
local Spells = ns.Spells
local Detect = ns.Detect
local Kit = ns.Kit
local FONT = "Fonts\\FRIZQT__.TTF"

local Display = {}
ns.Display = Display

local DEFAULT_SPOTS = {
	shield = { "CENTER", "CENTER", 0, 150 }, -- above your character, where your eyes are
	-- One place to look, above your character (2026-12-09): Stormstrike cue, shield popup,
	-- totem range popup, left to right.
	storm = { "CENTER", "CENTER", -48, 150 },
	rangeCue = { "CENTER", "CENTER", 48, 150 },
	bolt = { "CENTER", "CENTER", 0, 198 }, -- right above the shield popup
}

local shieldIcon, stormIcon, rangeIcon, boltIcon
local mode = "live" -- live, test (preview for a few seconds), unlocked (drag)
local testUntil = 0

-- Puts an icon at its saved spot, or the default.
local function Place(icon, key)
	local f = icon.frame
	local db = ns.db[key]
	if key == "shield" and ns.HUD and ns.HUD.ShieldDocked() then
		-- Inside the HUD: the first upkeep slot, drawn as big as a HUD tile.
		local scale = ns.HUD.DockScale(db.size)
		f:ClearAllPoints()
		f:SetScale(scale)
		f:SetPoint(ns.HUD.DockSpot(1, scale))
		return
	end
	if not Kit.RestorePoint(db, f, "point") then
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
	rangeIcon = ns.NewIcon("PanicProtocolRangeCue", ns.db.rangeCue.size)
	rangeIcon.noGCD = true
	Place(shieldIcon, "shield")
	Place(stormIcon, "storm")
	Place(rangeIcon, "rangeCue")
	boltIcon = ns.NewIcon("PanicProtocolBolt", ns.db.bolt.size)
	Place(boltIcon, "bolt")
	boltIcon:SetTip(function()
		return Spells.LIST.lightningBolt.name
	end)
	rangeIcon:SetTip(function()
		return rangeIcon.totem
	end)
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
	shieldIcon:SetLabel(preview and not ns.HUD.ShieldDocked() and L["Shield popup"] or nil)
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
	stormIcon:SetLabel(preview and L["Stormstrike cue"] or (ready and L[ns.db.storm.label] or nil))
	stormIcon:SetEstimated(t.source == "cast")
	stormIcon:Glow(true)
	stormIcon:Appear()
end

-- Shows the range popup for a totem you walked out of.
local function ShowRange(name, preview)
	if rangeIcon.totem ~= name then
		rangeIcon.totem = name
		local ok, tex = pcall(C_Spell.GetSpellTexture, ns.Loc(name))
		rangeIcon:SetIcon(ok and not ns.IsSecret(tex) and tex or 136098)
	end
	rangeIcon:SetLabel(preview and L["Totem range"] or L["Out of range"])
	-- Seconds until Totemic Call (pulls your totems to you) is ready, on the icon (2026-12-11).
	local left = ns.HUD.CooldownLeft and ns.HUD.CooldownLeft("Totemic Call")
	if preview then
		left = 12
	end
	Display.callShown = left and ns.HUD.Clock(left) or nil -- (tests read it)
	rangeIcon:SetCount(Display.callShown)
	rangeIcon:SetEstimated(false)
	rangeIcon:Glow(preview or ns.UpkeepGlow())
	rangeIcon:Appear()
end

local RANGE_ORDER = { "air", "water", "earth", "fire" } -- buffs you feel first

-- The totem of yours you are standing out of right now, or nil. Only in a fight, and only where
-- your position is readable (TotemRange.Far answers nil elsewhere).
local function FarTotem()
	local Matchup, Range = ns.Matchup, ns.TotemRange
	if not (Matchup and Range and Matchup.dropped) or ns.db.hud.range == false then
		return nil
	end
	for _, element in ipairs(RANGE_ORDER) do
		local name = Matchup.dropped[element]
		if name and Matchup.TimeLeft(element, name) and Range.Far(element, name) == true then
			return name
		end
	end
	return nil
end

-- The Lightning Bolt popup charges up with your Maelstrom Weapon stacks (2026-12-11,
-- Fable's design): hidden at 0-2; 3 and 4 small, dim and grey with the count under it; 5 full
-- size, full color, glowing, "Bolt now (key)", with a small pop as it arrives. Size, alpha and
-- color ease together; the icon grows upward from its bottom edge so it never nudges the shield
-- popup below. Sizes are in the popup's own pixels (db.bolt.size is the full size).
local CHARGE = {
	[3] = { size = 28 / 42, alpha = 0.45, grey = 0.7 },
	[4] = { size = 35 / 42, alpha = 0.75, grey = 0.3 },
	[5] = { size = 1, alpha = 1, grey = 0 },
}
local EASE = 0.25
local charge = { now = nil, from = nil, to = nil, t = 1, shown = 0 }

-- Draws the bolt art at a share of its full size (k), alpha and grey.
local function DrawBolt(k, alpha, grey)
	local full = ns.db.bolt.size
	local px = full * k
	local icon = boltIcon.icon
	icon:SetSize(px, px)
	icon:SetAlpha(alpha)
	if icon.SetDesaturation then
		icon:SetDesaturation(grey)
	else
		icon:SetDesaturated(grey > 0.5)
	end
	boltIcon.shadow:SetSize(px * 1.9, px * 1.9)
	boltIcon.shadow:SetAlpha(alpha)
end

-- One-time setup: the art anchored at the bottom (grows upward), and the stack number under it.
local function SetupBolt()
	if boltIcon.stackText then
		return
	end
	local icon = boltIcon.icon
	icon:ClearAllPoints()
	icon:SetPoint("BOTTOM", boltIcon.frame, "BOTTOM", 0, 0)
	boltIcon.shadow:ClearAllPoints()
	boltIcon.shadow:SetPoint("CENTER", icon, "CENTER", 0, -2)
	local n = boltIcon.frame:CreateFontString(nil, "OVERLAY")
	n:SetFont(FONT, 12, "OUTLINE") -- a font before any SetText (the count at 5 is "")
	n:SetPoint("TOP", boltIcon.frame, "BOTTOM", 0, -2)
	n:SetTextColor(1, 1, 1)
	n:SetShadowColor(0, 0, 0, 0.9)
	n:SetShadowOffset(1, -1)
	boltIcon.stackText = n
	-- The ease: size, alpha and grey move together over EASE seconds; 5 overshoots a touch.
	local driver = CreateFrame("Frame", nil, boltIcon.frame)
	driver:SetScript("OnUpdate", function(_, dt)
		if charge.t >= 1 or not charge.to then
			return
		end
		charge.t = math.min(1, charge.t + dt / EASE)
		local e = 1 - (1 - charge.t) * (1 - charge.t) -- ease out
		local a, b = charge.from, charge.to
		local k = a.size + (b.size - a.size) * e
		if charge.pop then
			k = k + math.sin(charge.t * math.pi) * (4 / 42) -- up to 46 px, back to 42
		end
		DrawBolt(k, a.alpha + (b.alpha - a.alpha) * e, a.grey + (b.grey - a.grey) * e)
	end)
end

-- Shows the bolt popup at a stack count (3, 4 or 5).
local function ShowBolt(stacks, preview)
	SetupBolt()
	stacks = math.max(3, math.min(5, stacks or 5))
	boltIcon:SetIcon(Spells.Icon("lightningBolt"))
	boltIcon:SetEstimated(false)
	local fresh = not boltIcon:IsShown() or boltIcon.out:IsPlaying()
	if charge.now ~= stacks or fresh then
		local to = CHARGE[stacks]
		local from = (not fresh and charge.now and CHARGE[charge.now]) or to
		charge.from, charge.to, charge.t = from, to, (from == to and stacks ~= 5) and 1 or 0
		charge.pop = stacks == 5 and charge.now ~= 5
		if fresh and stacks == 5 then
			charge.from = { size = 1, alpha = 1, grey = 0 }
		end
		charge.now = stacks
		if charge.t >= 1 then
			DrawBolt(to.size, to.alpha, to.grey)
		end
	end
	local size = ns.db.bolt.size
	if stacks == 5 then
		boltIcon.stackText:SetText("")
		local key = ns.Keybinds and ns.Keybinds.For and ns.Keybinds.For(Spells.LIST.lightningBolt.name)
		boltIcon:SetLabel(preview and L["Maelstrom 5"] or (key and L["Bolt now (%s)"]:format(key) or L["Bolt now"]))
		boltIcon:Glow(true)
	else
		boltIcon:SetLabel(nil)
		boltIcon.stackText:SetFont(FONT, math.floor(size * (stacks == 3 and 12 or 13) / 42), "OUTLINE")
		boltIcon.stackText:SetAlpha(stacks == 3 and 0.7 or 0.85)
		boltIcon.stackText:SetText(stacks)
		boltIcon:Glow(false) -- glow means "press now": only at 5
	end
	boltIcon:Appear()
end

-- Maelstrom Weapon runs out 30 s after its last new stack (probe: duration 30). In a fight the
-- buff is hidden, so the time is kept from when the stack count last went up: a hit at 5 stacks
-- that refreshes the buff can't be seen, so at 5 the time may run out early (2026-12-11).
local MAELSTROM_TIME = 30
local maelstrom = { stacks = 0, at = 0 }

-- Seconds until Maelstrom Weapon runs out (stacks: the count right now), or nil.
local function MaelstromLeft(stacks)
	local now = ns.Now()
	if not stacks or stacks <= 0 then
		maelstrom.stacks, maelstrom.at = 0, 0
		return nil
	end
	if not ns.InCombat() and C_UnitAuras and type(C_UnitAuras.GetPlayerAuraBySpellID) == "function" then
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, 408505)
		local ends = ok and type(aura) == "table" and ns.Num(aura.expirationTime)
		if ends and ends > 0 then
			maelstrom.stacks, maelstrom.at = stacks, ends - MAELSTROM_TIME
			return ends - now
		end
	end
	if stacks > maelstrom.stacks or maelstrom.at == 0 then
		maelstrom.at = now
	end
	maelstrom.stacks = stacks
	local left = maelstrom.at + MAELSTROM_TIME - now
	return left > 0 and left or nil
end

-- Shows or hides the Lightning Bolt popup.
function Display.RefreshBolt(combat)
	local immune = ns.Matchup and ns.Matchup.Immune(ns.Matchup.ReadTarget())
	local stacks = ns.db.bolt.enabled ~= false and not ns.Spec.Resto() and (combat or ns.HUD.Pulling and ns.HUD.Pulling())
		and not (immune and immune.nature) and Detect.MaelstromStacks() or nil
	local on = type(stacks) == "number" and stacks >= 3
	Display.boltUp = on and stacks >= 5 or false -- (tests read it)
	Display.boltStacks = on and stacks or nil
	local left = MaelstromLeft(type(stacks) == "number" and stacks or 0)
	Display.boltLeft = on and left and ns.HUD.Clock(left) or nil -- (tests read it)
	if on then
		ShowBolt(stacks)
		boltIcon:SetCount(Display.boltLeft)
	elseif boltIcon:IsShown() then
		charge.now = nil
		boltIcon:Vanish()
	end
end

-- Shows or hides the totem range popup.
function Display.RefreshRange(combat)
	-- In a fight, or whenever the HUD is up for an enemy you target (2026-12-11).
	local up = combat or (ns.HUD.Up and ns.HUD.Up())
	local name = up and ns.db.rangeCue.enabled ~= false and FarTotem() or nil
	Display.rangeTotem = name -- the totem the popup is up for (tests read it)
	if name then
		ShowRange(name)
	elseif rangeIcon:IsShown() then
		rangeIcon:Vanish()
	end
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
		rangeIcon:HideNow()
		boltIcon:HideNow()
		ns.Reminders.HideAll()
		Display.Suppress(false)
	end
	if not ns.db.enabled then
		shieldIcon:Vanish()
		stormIcon:Vanish()
		rangeIcon:Vanish()
		boltIcon:Vanish()
		ns.Reminders.HideAll()
		ns.HUD.Refresh(false)
		return
	end

	local combat = ns.InCombat()
	Display.RefreshRange(combat)
	Display.RefreshBolt(combat)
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
		if not shieldIcon:IsShown() then
			ns.Log("Shield popup: " .. tostring(s.key) .. " missing, told by " .. tostring(s.source))
		end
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
	if ns.db.storm.enabled and t.state == "on" and not ns.Spec.Resto() then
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
	if ns.HealthCue then
		ns.HealthCue.Preview(nil)
	end
	if ns.FightAlerts then
		ns.FightAlerts.Preview(nil)
	end
	if ns.ManaCue then
		ns.ManaCue.Preview(nil)
	end
	if ns.TrackingCue then
		ns.TrackingCue.Preview(nil)
	end
	if ns.FoodCue then
		ns.FoodCue.Preview(nil)
	end
	if ns.TankCue then
		ns.TankCue.Preview(nil)
	end
	if ns.AnkhCue then
		ns.AnkhCue.Preview(nil)
	end
	ns.HUD.EndPreview()
	Display.Refresh()
end

-- Fight situations you can preview from the settings without a fight (2026-12-09). Each
-- stays up, clickable, until you pick another, press Test again, type /panic clear, or a fight
-- starts. Fields: see HUD.Preview, plus shield/weapon (popups shown), early (minutes on the
-- weapon popup), storm (the Stormstrike cue on).
Display.SCENES = {
	{ key = "everything", label = L["Everything"], note = L["Every piece at once."],
		scene = { key = "ROGUE", grid = true }, shield = true, weapon = true, storm = true, range = true, bolt = true,
		health = 0.32, mana = 0.22 },
	{ key = "player", label = L["Player fight"], note = L["A Rogue: the full fight grid, Flame Shock first."],
		scene = { key = "ROGUE", grid = true, glow = { kind = "spell", name = "Flame Shock" } } },
	{ key = "group", label = L["Group fight"], note = L["A Rogue and a Priest: totems for both."],
		scene = { key = "ROGUE", roster = { "ROGUE", "PRIEST" }, grid = true,
			glow = { kind = "spell", name = "Stormstrike" } } },
	{ key = "monster", label = L["Melee monster"], note = L["Your four monster totems, the first one to drop."],
		scene = { key = "FIGHT", name = "Dustbelcher Mauler", glow = { kind = "totem" } } },
	{ key = "caster", label = L["Caster monster"], note = L["Grounding in the mix."],
		scene = { key = "CASTER", name = "Dustbelcher Mystic", glow = { kind = "totem" } } },
	{ key = "health", label = L["Low health"], note = L["Below 25% the number turns red."],
		scene = { key = "WARRIOR", grid = true, glow = {} }, health = 0.18 },
	{ key = "mana", label = L["Low mana"], note = L["Enhancement in a fight with an enemy player."],
		scene = { key = "WARRIOR", grid = true, glow = {} }, mana = 0.22 },
	{ key = "threats", label = L["Monster threats"], note = L["A healer that fears and runs: Tremor first, icons say why."],  -- luacheck: no max line length
		scene = { key = "CASTER", name = "Scarlet Abbot", traits = { fear = true, heals = true, runner = true },
			glow = { kind = "totem" } } },
	{ key = "storm", label = L["Stormstrike landed"], note = L["Stormstrike cooling down, Earth Shock next."],
		scene = { key = "FIGHT", name = "Glassweb Spider", glow = { kind = "spell", name = "Earth Shock" },
			cooling = { Stormstrike = 6 } }, storm = true },
	{ key = "maelstrom", label = L["Maelstrom 5"], note = L["Five Maelstrom Weapon stacks: instant Lightning Bolt."],
		scene = { key = "FIGHT", name = "Glassweb Spider", glow = {} }, bolt = 5 },
	{ key = "building", label = L["Maelstrom 3 and 4"], note = L["Building up: small and grey at 3, bigger at 4, no glow yet."],  -- luacheck: no max line length
		scene = { key = "FIGHT", name = "Glassweb Spider", glow = { kind = "spell", name = "Stormstrike" } }, bolt = 4 },
	{ key = "cooldown", label = L["Everything cooling"], note = L["Shocks and Stormstrike down: a totem next."],
		scene = { key = "FIGHT", name = "Glassweb Spider", glow = { kind = "totem" },
			cooling = { Stormstrike = 5, ["Earth Shock"] = 3, ["Flame Shock"] = 3, ["Frost Shock"] = 3 } },
		storm = true },
	{ key = "casting", label = L["Target casting"], note = L["A Mage mid-cast: Earth Shock to interrupt."],
		scene = { key = "MAGE", grid = true, glow = { kind = "spell", name = "Earth Shock", interrupt = true } } },
	{ key = "totems", label = L["Totems down"], note = L["Times under them, one you walked out of."],
		scene = { key = "FIGHT", name = "Dustbelcher Mauler", standing = { 38, 252, 65 }, far = 2,
			glow = { kind = "spell", name = "Stormstrike" } }, range = true },
	{ key = "upkeep", label = L["Buffs missing"], note = L["Shield gone, weapon buff running out, no Ankh."],
		scene = { key = "FIGHT", name = "Dustbelcher Mauler", glow = {} }, shield = true, weapon = true, early = 4,
		ankh = true },
	{ key = "healer", label = L["Healer"], note = L["Restoration: your group's totems, Nature's Swiftness, Mana Tide, low mana."],  -- luacheck: no max line length
		scene = { key = "HEALMELEE", glow = { kind = "totem" }, cooling = { ["Nature's Swiftness"] = 95 } },
		shield = true, mana = 0.22, health = 0.32, food = true, tank = true },
	{ key = "held", label = L["Stunned"], note = L["A Warrior has you stunned: a trinket that frees you lights up."],
		scene = { key = "WARRIOR", grid = true, cc = true, glow = {} }, breakFree = true },
	{ key = "newenemy", label = L["New enemy"], note = L["A Rogue joins the fight you are in."],
		scene = { key = "WARRIOR", roster = { "WARRIOR", "ROGUE" }, grid = true, glow = {} }, newEnemy = true },
}

-- The scene with this key, or nil.
function Display.Scene(key)
	for _, s in ipairs(Display.SCENES) do
		if s.key == key then
			return s
		end
	end
	return nil
end

local shownScene = nil -- key of the scene up now

-- Shows a preview scene (default: everything). Picking the scene that is up closes it.
-- Returns true when a scene went up, false when it closed.
function Display.Show(key)
	Build()
	-- No pick: every piece of the mode you are in (the healer strip as Restoration).
	local s = Display.Scene(key or (ns.Spec.Resto() and "healer" or "everything")) or Display.SCENES[1]
	if Display.Testing() then
		local same = shownScene == s.key
		Display.EndTest()
		if same then
			return false
		end
	end
	shownScene = s.key
	mode = "test"
	testUntil = ns.Now() + 1e9
	Display.Suppress(true)
	ns.Reminders.Preview(true, s.weapon and { main = true, off = true, early = s.early } or {},
		s.key == "everything")
	ns.HUD.Preview(nil, nil, s.scene)
	if s.shield then
		ShowShield({ key = Detect.ShieldKey() or "water" }, true)
	else
		shieldIcon:HideNow()
	end
	if s.storm then
		ShowStorm({ count = 2, start = ns.Now(), length = Spells.LIST.stormstrike.duration, source = "aura" }, true)
	else
		stormIcon:HideNow()
	end
	if s.range then
		ShowRange("Strength of Earth Totem", true)
	else
		rangeIcon:HideNow()
	end
	if s.bolt then
		ShowBolt(s.bolt == true and 5 or s.bolt, true)
		boltIcon:SetCount("18")
	else
		boltIcon:HideNow()
	end
	if ns.HealthCue then
		ns.HealthCue.Preview(s.health)
	end
	if ns.ManaCue then
		ns.ManaCue.Preview(s.mana)
	end
	if ns.FoodCue then
		ns.FoodCue.Preview(s.food and true or nil)
	end
	if ns.TankCue then
		ns.TankCue.Preview(s.tank and true or nil)
	end
	if ns.AnkhCue then
		ns.AnkhCue.Preview(s.ankh and true or nil)
	end
	if ns.FightAlerts then
		ns.FightAlerts.Preview((s.breakFree or s.newEnemy) and { breakFree = s.breakFree, newEnemy = s.newEnemy } or nil)
	end
	return true
end

-- The key of the scene up now, or nil.
function Display.ShownScene()
	return Display.Testing() and shownScene or nil
end

-- Shows the HUD and every cue as they look in a fight (Test): the healer scene as Restoration.
-- Same toggling as Display.Show.
function Display.Test()
	return Display.Show()
end

-- Unlocks (true) both cues so they can be dragged, or locks them back (false).
function Display.SetUnlocked(unlocked)
	Build()
	ns.db.locked = not unlocked
	Display.Suppress(unlocked)
	if unlocked then
		mode = "unlocked"
		ShowShield({ key = Detect.ShieldKey() or "water" }, true)
		-- Only the pieces of the mode you are in: a healer has no Stormstrike, bolt or weapon cue.
		local healer = ns.Spec.Resto()
		ShowRange("Strength of Earth Totem", true)
		rangeIcon:SetLabel("range")
		if healer then
			stormIcon:HideNow()
			boltIcon:HideNow()
			ns.Reminders.Preview(false, {})
		else
			ShowStorm({ count = 2, source = "aura" }, true)
			ShowBolt(5, true)
			boltIcon:SetCount("18")
			boltIcon:SetLabel("bolt")
			ns.Reminders.Preview(false)
		end
		ns.HUD.SetUnlocked(true)
		shieldIcon:SetLabel("shield")
		if not ns.Spec.Resto() then
			stormIcon:SetLabel("storm")
		end
	else
		mode = "live"
		shieldIcon:HideNow()
		stormIcon:HideNow()
		rangeIcon:HideNow()
		boltIcon:HideNow()
		ns.Reminders.HideAll()
		ns.HUD.SetUnlocked(false)
	end
	shieldIcon:SetMovable(unlocked and not ns.HUD.ShieldDocked(), function(f)
		Kit.SavePoint(ns.db.shield, f, "point")
	end)
	boltIcon:SetMovable(unlocked, function(f)
		Kit.SavePoint(ns.db.bolt, f, "point")
	end)
	rangeIcon:SetMovable(unlocked, function(f)
		Kit.SavePoint(ns.db.rangeCue, f, "point")
	end)
	stormIcon:SetMovable(unlocked, function(f)
		Kit.SavePoint(ns.db.storm, f, "point")
		if ns.StormAura then
			ns.StormAura.Place()
		end
	end)
	if ns.AlertMover then
		ns.AlertMover.SetUnlocked(unlocked)
	end
	if ns.HealthCue then
		ns.HealthCue.SetUnlocked(unlocked)
	end
	if ns.ManaCue then
		ns.ManaCue.SetUnlocked(unlocked)
	end
	if ns.FightAlerts then
		ns.FightAlerts.SetUnlocked(unlocked)
	end
	if ns.TrackingCue then
		ns.TrackingCue.SetUnlocked(unlocked)
	end
	if ns.FoodCue then
		ns.FoodCue.SetUnlocked(unlocked)
	end
	if ns.TankCue then
		ns.TankCue.SetUnlocked(unlocked)
	end
	if ns.AnkhCue then
		ns.AnkhCue.SetUnlocked(unlocked)
	end
	if ns.TotemPicker then
		ns.TotemPicker.SetUnlocked(unlocked)
	end
	if ns.Options and ns.Options.SyncLock then
		ns.Options.SyncLock()
	end
	Display.Refresh()
end

-- Puts both cues back in their default spots at normal scale.
function Display.ResetSpots()
	ns.db.shield.point = nil
	ns.db.storm.point = nil
	ns.db.rangeCue.point = nil
	ns.db.bolt.point = nil
	ns.db.scale = 1
	if ns.AlertMover then
		ns.AlertMover.Reset()
	end
	if ns.HealthCue then
		ns.HealthCue.Reset()
	end
	if ns.ManaCue then
		ns.ManaCue.Reset()
	end
	if ns.FightAlerts then
		ns.FightAlerts.Reset()
	end
	if ns.TrackingCue then
		ns.TrackingCue.Reset()
	end
	if ns.FoodCue then
		ns.FoodCue.Reset()
	end
	if ns.TankCue then
		ns.TankCue.Reset()
	end
	if ns.AnkhCue then
		ns.AnkhCue.Reset()
	end
	if ns.TotemPicker then
		ns.TotemPicker.Reset()
	end
	ns.HUD.ResetSpot()
	if shieldIcon then
		Place(shieldIcon, "shield")
		Place(stormIcon, "storm")
		Place(rangeIcon, "rangeCue")
		Place(boltIcon, "bolt")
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
		Place(stormIcon, "storm")
		Place(rangeIcon, "rangeCue")
		Place(boltIcon, "bolt")
		ns.Reminders.SetScale(ns.Scale("reminders"))
		if ns.StormAura and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
			ns.StormAura.Place()
		end
	end
end

function Display.ApplyScales()
	if ns.HealthCue then
		ns.HealthCue.Place()
	end
	if ns.ManaCue then
		ns.ManaCue.Place()
	end
	if ns.FightAlerts then
		ns.FightAlerts.Place()
	end
	if ns.TrackingCue then
		ns.TrackingCue.Place()
	end
	if ns.FoodCue then
		ns.FoodCue.Place()
	end
	if ns.TankCue then
		ns.TankCue.Place()
	end
	if ns.AnkhCue then
		ns.AnkhCue.Place()
	end
	if ns.TotemPicker then
		ns.TotemPicker.Place()
	end
	if shieldIcon then
		Place(shieldIcon, "shield")
		Place(stormIcon, "storm")
		Place(rangeIcon, "rangeCue")
		Place(boltIcon, "bolt")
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
		-- The shield you had up last (the one the popup shows), on any click (2026-12-11).
		local shield = Detect.ShieldKey()
		local entry = shield and Spells.LIST[shield]
		return entry and { { "type", "spell" }, { "spell", ns.Loc(entry.name) } } or nil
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
		if fighting and not ns.Reminders.InFights() then
			return false -- (a healer's popup goes away in a fight: no click spot left behind)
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
			if ok and ns.CDM then
				ok, err = pcall(ns.CDM.Tick)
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

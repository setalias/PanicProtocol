-- Options: PanicProtocol's own settings window (built with the shared kit, Libs/ForeverKit, like
-- Bags Nasty and PackYerBags), plus the minimap button, the AddOn Compartment entry and a small
-- page under Options > AddOns. All of them open the same window. /panic options too.

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")

local Options = {}
ns.Options = Options

local C = Kit.COLORS
-- The addon's painted icon from the kit, the same on the minimap, in the compartment and in the
-- other addons' menus.
local ICON = Kit.BadgeIcon("PanicProtocol") or "Interface\\Icons\\Spell_Nature_LightningShield"
local MEDIA = "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\"

-- Who owns the cues on this character: the Paladin's pieces, else the Shaman's display. Both
-- answer SetUnlocked, Test, Show, Refresh, ResetSpots, SetScale and ApplyScales.
local function Stage()
	return ns.IsPaladin() and ns.Paladin or ns.Display
end

-- Re-checks the cues after a setting changed.
local function Apply()
	if Stage() then
		Stage().Refresh()
	end
end

-- Saved table for a page.
local function DB(key)
	return function()
		return key and ns.db[key] or ns.db
	end
end

-- ----------------------------------------------------------------- pages

-- 1.234 -> 1.23
local function Round(v)
	return math.floor(v * 100 + 0.5) / 100
end

-- 1.25 -> "125%"
local function Percent(v)
	return ("%d%%"):format(math.floor(v * 100 + 0.5))
end

-- A size slider for one piece. where() returns its table and key (key defaults to "scale").
-- Changes show right away, nothing to reload.
local function SizeSlider(page, label, note, where)
	page:Slider(label, note, 0.5, 2.5, 0.05, function()
		local t, key = where()
		return t[key or "scale"] or 1
	end, function(v)
		local t, key = where()
		t[key or "scale"] = Round(v)
		ns.Display.ApplyScales()
	end, Percent)
end

-- The Unlock buttons (General and Totem positions pages): they read Lock while unlocked.
local lockButtons = {}
local function LockLabel()
	return ns.db and ns.db.locked == false and L["Lock"] or L["Unlock"]
end
function Options.SyncLock()
	for _, b in ipairs(lockButtons) do
		b.label:SetText(LockLabel())
	end
end
local function ToggleLock()
	Stage().SetUnlocked(ns.db.locked ~= false)
	Options.SyncLock()
	Options.Refresh()
end
local function KeepLock(row)
	local b = row and row.buttons and row.buttons[1]
	if b and b.label then
		lockButtons[#lockButtons + 1] = b
		b.label:SetText(LockLabel())
	end
end

-- A mode's name ("enh" -> Enhancement).
local function ModeLabel(mode)
	return mode == "resto" and L["Restoration"] or L["Enhancement"]
end
Options.ModeLabel = ModeLabel

-- The Dragging section (General page, every class).
local function AddDragging(page)
	page:Section(L["Dragging"])
	local euiNote = L["These pieces unlock and lock along with EllesmereUI's unlock mode."]
	page:Check(L["Unlock with EllesmereUI"], euiNote, function()
		return ns.db.euiUnlock ~= false
	end, function(v)
		ns.db.euiUnlock = v and true or false
	end)
	page:Check(L["Snap to grid"], L["Pieces you drag line up on an invisible grid."], function()
		return ns.db.snap ~= false
	end, function(v)
		ns.db.snap = v and true or false
	end)
	page:Slider(L["Grid size"], nil, 2, 32, 1, function()
		return ns.db.gridSize or 8
	end, function(v)
		ns.db.gridSize = math.floor(v + 0.5)
	end, function(v)
		return tostring(math.floor(v + 0.5))
	end)
end

-- The Tooltips and Minimap sections (General page, every class).
local function AddTooltipsAndMinimap(page)
	page:Section(L["Tooltips"])
	page:Check(L["Tooltips on icons"], L["The game's spell tooltip when you hover a HUD icon or popup."], function()
		return ns.TipsOn()
	end, function(v)
		if ns.IsPaladin() then
			ns.db.paladin.tooltips = v and true or false
		else
			ns.db.tooltips = v and true or false
		end
	end)
	page:Section(L["Minimap"])
	page:Check(L["Minimap button"], L["Left click opens this window."], function()
		return not ns.db.minimapHide
	end, function(v)
		ns.db.minimapHide = not v
		if Options.minimap then
			Options.minimap:Update()
		end
	end)
end

local function BuildGeneral(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spots"], 100, function()
			ns.Display.ResetSpots()
		end },
		{ L["Log"], 60, function()
			ns.Commands.Log()
		end },
	}))
	page:Section("PanicProtocol")
	page:Toggle("enabled", L["Turned on"], L["Everything PanicProtocol shows. Off hides it all."], Apply)
	page:Section(L["Spec"])
	page:Dropdown(L["Mode"], L["Automatic follows your talents and switches when you swap. Or pin one."], function()
		return {
			{ "auto", L["Automatic (now: %s)"]:format(ModeLabel(ns.Spec.Mode())) },
			{ "enh", ModeLabel("enh") }, { "resto", ModeLabel("resto") },
		}
	end, function()
		return ns.Spec.Setting()
	end, function(v)
		ns.Spec.Set(v)
		page:Refresh()
	end)
	page:Text(L["Restoration: the HUD becomes a healer strip with totems for the enemy you target (your group's when none), Nature's Swiftness and Mana Tide, plus a low mana cue and the shield reminder. Stormstrike and Lightning Bolt cues stay away, and the weapon buff popup shows only out of combat."], 11)  -- luacheck: no max line length
	page:Section(L["Sizes"])
	page:Slider(L["Everything"], L["Scales the HUD and every cue together."], 0.5, 2.5, 0.05, function()
		return ns.db.scale or 1
	end, function(v)
		ns.Display.SetScale(Round(v))
	end, Percent)
	SizeSlider(page, L["Matchup HUD"], nil, function()
		return ns.db.hud
	end)
	SizeSlider(page, L["Shield popup"], nil, function()
		return ns.db.shield
	end)
	SizeSlider(page, L["Stormstrike cue"], nil, function()
		return ns.db.storm
	end)
	SizeSlider(page, L["Weapon and totem popups"], nil, function()
		return ns.db, "reminderScale"
	end)
	page:Buttons({
		{ L["Reset sizes"], 110, function()
			ns.db.scale, ns.db.hud.scale, ns.db.shield.scale, ns.db.storm.scale, ns.db.reminderScale = 1, 1, 1, 1, 1
			ns.Display.ApplyScales()
			Options.Refresh()
		end },
	})
	AddDragging(page)
	page:Section(L["Game's stun alert"])
	page:Check(L["Move it"], L["Puts it where you dragged it (Unlock, then drag \"stun alert\"). Off: the game's own spot."],  -- luacheck: no max line length
		function()
			return ns.db.alert.move ~= false
		end, function(v)
			ns.db.alert.move = v and true or false
			ns.AlertMover.Apply()
		end)
	page:Slider(L["Size"], nil, 0.5, 1.5, 0.05, function()
		return ns.db.alert.scale or 1
	end, function(v)
		ns.db.alert.scale = Round(v)
		ns.AlertMover.Apply()
		if ns.db.locked == false then
			ns.AlertMover.SetUnlocked(true)
		end
	end, Percent)
	page:Check(L["Hide it"], L["Your trinket lights up in the HUD while you are held anyway."], function()
		return ns.db.alert.hide == true
	end, function(v)
		ns.db.alert.hide = v and true or false
		ns.AlertMover.Apply()
	end)
	AddTooltipsAndMinimap(page)
end

-- A class file as a name ("ROGUE" -> "Rogue"; FIGHT reads as monsters).
local function ClassLabel(key)
	if key == "FIGHT" then
		return L["Melee monsters (PvE)"]
	elseif key == "CASTER" then
		return L["Caster monsters (PvE)"]
	elseif key == "BATTLEGROUND" then
		return L["Battlegrounds"]
	elseif key == "HEALMELEE" then
		return L["Healing: melee group"]
	elseif key == "HEALCASTER" then
		return L["Healing: caster group"]
	end
	local names = _G.LOCALIZED_CLASS_NAMES_MALE
	return type(names) == "table" and names[key] or (key:sub(1, 1) .. key:sub(2):lower())
end

local function BuildHUD(page)
	page:Section(L["When it shows"])
	page:Toggle("enabled", L["Show the HUD"], L["The panel below your character that changes with who you fight."], Apply)
	page:Toggle("showOnTarget", L["Show when targeting an enemy"],
		L["Out of combat too, so you can drop the right totems before the fight."], Apply)
	page:Toggle("showOnPull", L["Show when you start an attack"],
		L["Out of combat, the HUD comes up as soon as you start casting an attack spell at an enemy."])
	page:Toggle("showOnTargeted", L["Show when an enemy player targets you"],
		L["Before the fight, with the totems for their class. It sees enemies whose nameplate is up."], Apply)
	page:Dropdown(L["Matchup"], L["Auto follows your target's class. A pick lasts until your next /reload."], function()
		local list = { { "auto", L["Auto (target's class)"] } }
		for _, class in ipairs(ns.Matchup.CLASSES) do
			list[#list + 1] = { class, ClassLabel(class) } -- the game's own class names
		end
		return list
	end, function()
		return ns.versus or "auto"
	end, function(v)
		ns.versus = v ~= "auto" and v or nil
		ns.HUD.Relayout()
		if v ~= "auto" then
			ns.HUD.Preview(nil, v)
		end
		Apply()
	end)
	SizeSlider(page, L["Size"], L["Also on the General page."], function()
		return ns.db.hud
	end)
	page:Section(L["On the icons"])
	page:Toggle("clickable", L["Clickable buttons"],
		L["Click a HUD icon to cast it. In a fight every totem and shock keeps one spot (the game locks clickable buttons in combat); what is lit and ranked follows who you are fighting."],  -- luacheck: no max line length
		function()
			ns.HUD.ApplyClicks()
		end)
	page:Toggle("keybinds", L["Keybinds on icons"], L["Shows the key from your action bars in each icon's corner."],
		function()
			ns.Keybinds.Scan()
			ns.HUD.Relayout()
		end)
	page:Toggle("times", L["Time under the icons"],
		L["A small strip with the seconds left: a totem's time standing, a spell's cooldown."], function()
			ns.HUD.Relayout()
		end)
	page:Toggle("gcd", L["Global cooldown sweep"],
		L["A faint quick sweep on the tiles after each cast, so you can see when the next press will land."])
	page:Section(L["Your totems"])
	page:Toggle("range", L["Totem range warning"],
		L["When you walk out of a totem you dropped, its tile greys and its time turns red. A green dot on its strip means its buff is on you."], function()  -- luacheck: no max line length
			ns.HUD.Relayout()
		end)
	page:Toggle("yards", L["Yards to your totems"],
		L["Under each standing totem: how far you are from it. Orange when you near Totemic Call's reach, red past it. The reach is learned the first time the game says you are too far. Open world only: dungeons and battlegrounds hide your position."], function()  -- luacheck: no max line length
			ns.HUD.UpdateTimes()
		end)
	page:Check(L["Out of range popup"], L["In a fight, the totem you walked out of pops up right of the shield popup."],
		function()
			return ns.db.rangeCue.enabled ~= false
		end, function(v)
			ns.db.rangeCue.enabled = v
			Apply()
		end)
	page:Toggle("partyRange", L["Party range dots"],
		L["A dot in each party member's class color above a totem while they stand in it."], function()
			ns.TotemRange.Build()
			ns.HUD.Relayout()
		end)
	page:Toggle("recall", ns.Loc("Totemic Call"), L["Its cooldown at the HUD's bottom right."], function()
		ns.HUD.Relayout()
	end)
	page:Toggle("hideOff", L["Hide tiles until needed"],
		L["Tiles the fight doesn't ask for are invisible but stay in place and clickable. Off: shown faded."], function()
		ns.HUD.Relayout()
	end)
	page:Toggle("racial", L["Racial"],
		L["Lights up when you target an enemy player and it is ready. Click to use it."], function()
		ns.HUD.Relayout()
	end)
	page:Section(L["Your target"])
	page:Toggle("interrupt", L["Interrupt cue"],
		L["Earth Shock glows ahead of everything else while your target is casting or channeling. Grounding Totem takes over when Earth Shock is cooling down or the monster can't be interrupted."])  -- luacheck: no max line length
	page:Toggle("mobData", L["Know what monsters do"],
		L["Fears, poisons, heals, runs, can't be interrupted: from classic data and what your fights show. Totems and shocks follow it, and dungeons lean toward what their monsters often do."], function()  -- luacheck: no max line length
			ns.HUD.Relayout()
		end)
	page:Toggle("focusTarget", L["Follow your focus's target"],
		L["As Restoration in a group, when you have no enemy targeted, the totems answer the enemy your focus (your tank, say) is targeting."], function()  -- luacheck: no max line length
			ns.HUD.Refresh(ns.InCombat())
		end)
	page:Toggle("threats", L["Threat icons"],
		L["Out of combat, small icons at the HUD's top right say what the targeted monster does. Hover for more."])
	page:Section(L["Bars and extra slots"])
	page:Toggle("bars", L["Health and mana bars"], L["Yours and your target's, under the class name."], function()
		ns.HUD.Relayout()
	end)
	page:Toggle("dock", L["Shield and weapon buff inside the HUD"],
		L["They appear in fixed slots at the right of the bottom row. Off: separate popups you can drag."], function()
			ns.Display.ApplyScales()
			ns.HUD.Relayout()
		end)
	page:Toggle("trinket", L["Trinket slot"], L["Your on-use trinket. It glows while you are stunned or feared."],
		function()
			ns.HUD.Relayout()
		end)
end

local ELEMENT_NAMES = { earth = "Earth", fire = "Fire", water = "Water", air = "Air" }

-- A totem's name for the pickers: the game's name, without " Totem" on English clients.
local function TotemLabel(name)
	local shown = ns.Loc(name)
	return shown == name and (name:gsub(" Totem$", "")) or shown
end

-- A spell's icon as text markup, or "" when unknown.
local function IconMarkup(name)
	local ok, tex = ns.Try(C_Spell and C_Spell.GetSpellTexture, ns.Loc(name))
	if ok and tex and not ns.IsSecret(tex) then
		return "|T" .. tex .. ":16:16:0:0:64:64:4:60:4:60|t "
	end
	return ""
end

local editing = "ROGUE" -- the class the Matchups page shows

local function BuildMatchups(page)
	page:Section(L["Matchups"])
	page:Text(L["Your four totems for each fight, most important first. The HUD shows them left to right and glows the ones that are not down yet."], 11)  -- luacheck: no max line length
	page:Dropdown(L["Class"], nil, function()
		local list = {}
		for _, class in ipairs(ns.Matchup.CLASSES) do
			list[#list + 1] = { class, ClassLabel(class) }
		end
		list[#list + 1] = { "FIGHT", ClassLabel("FIGHT") }
		list[#list + 1] = { "CASTER", ClassLabel("CASTER") }
		list[#list + 1] = { "BATTLEGROUND", ClassLabel("BATTLEGROUND") }
		list[#list + 1] = { "HEALMELEE", ClassLabel("HEALMELEE") }
		list[#list + 1] = { "HEALCASTER", ClassLabel("HEALCASTER") }
		return list
	end, function()
		return editing
	end, function(v)
		editing = v
		page:Refresh()
	end)
	local ORDINAL = { L["1st"], L["2nd"], L["3rd"], L["4th"] }
	for i = 1, 4 do
		page:Dropdown(ORDINAL[i], i == 1 and L["Most important."] or nil, function()
			local list = { { "none", L["None"] } }
			for _, group in ipairs(ns.Matchup.AllTotems()) do
				local element = group[1]
				for _, name in ipairs(group[2]) do
					list[#list + 1] = { name, IconMarkup(name) .. TotemLabel(name) .. "  |cff888888"
						.. L[ELEMENT_NAMES[element]] .. "|r" }
				end
			end
			return list
		end, function()
			return ns.Matchup.TotemAt(editing, i) or "none"
		end, function(v)
			ns.Matchup.Set(editing, i, v ~= "none" and v or false)
		end)
	end
	page:Section(L["What to press first"])
	page:Text(L["In a fight the HUD glows one thing: the first of these that is ready. After them, your missing totems. A shock you leave out is yours to time, like Earth Shock for interrupts."], 11)  -- luacheck: no max line length
	for i = 1, ns.Matchup.PRIORITY_SLOTS do
		page:Dropdown(ORDINAL[i] or (i .. "th"), nil, function()
			local list = { { "none", L["None"] } }
			for _, step in ipairs(ns.Matchup.STEPS) do
				local value, label = step[1], step[2]
				list[#list + 1] = { value, (value:find("^totem") and "" or IconMarkup(value)) .. (value:find("^totem") and label or ns.Loc(label)) }  -- luacheck: no max line length
			end
			return list
		end, function()
			return ns.Matchup.StepAt(editing, i) or "none"
		end, function(v)
			ns.Matchup.SetStep(editing, i, v ~= "none" and v or false)
		end)
	end
	page:Section(L["Plan"])
	page:Edit(L["Plan"], L["The short line under the class name."], function()
		return ns.Matchup.PlanOf(editing)
	end, function(text)
		ns.Matchup.Set(editing, "plan", text)
	end)
	page:Buttons({
		{ L["Show on HUD"], 110, function()
			ns.HUD.Preview(nil, editing)
		end },
		{ L["Reset this class"], 130, function()
			ns.Matchup.Reset(editing)
			page:Refresh()
		end },
	})
end

local function BuildCues(page)
	page:Section(L["Shield"])
	-- Says plainly whether the in-fight read is set up (it needs one step in the game's own UI).
	local status = page:Text("", 11)
	status.refresh = function()
		local tracked = ns.CDM.Tracked()
		local missing = {}
		for _, key in ipairs({ "lightning", "water" }) do
			if ns.Spells.Known(key) and not tracked[key] then
				missing[#missing + 1] = ns.Loc(ns.Spells.LIST[key].name)
			end
		end
		if #missing == 0 then
			status.fs:SetText(L["|cff66cc66In-fight tracking is set up.|r"])
		else
			status.fs:SetText(L["|cffffcc33One setup step is missing.|r Type /cdm, open Tracked Buffs and add %s. Without it the popup can only guess from your own casts during a fight."]:format(table.concat(missing, L[" and "])))  -- luacheck: no max line length
		end
	end
	status.refresh()
	page:Toggle("enabled", L["Shield popup"], L["Your Water or Lightning Shield glows when it drops in combat."], Apply)
	page:Toggle("outOfCombat", L["Also out of combat"], nil, Apply)
	page:Toggle("dock", L["Keep it in the HUD"],
		L["Off: it pops up above your character, where you are looking. Drag it with /panic unlock."], function()
			ns.HUD.Relayout()
			Apply()
		end)
	page:Toggle("clickable", L["Click to cast"], L["Either click casts the shield you had up last."], Apply)
	SizeSlider(page, L["Size"], nil, function()
		return ns.db.shield
	end)
	page:Dropdown(L["Which shield"], L["Auto uses the last one you cast."], function()
		return { { "auto", L["Auto"] }, { "lightning", ns.Loc("Lightning Shield") }, { "water", ns.Loc("Water Shield") } }
	end, function()
		return ns.db.shield.which
	end, function(v)
		ns.db.shield.which = v
		Apply()
	end)
	page:Toggle("hideCDM", L["Hide Blizzard's Cooldown Manager icons"],
		L["The shield is read through Blizzard's Cooldown Manager (Tracked Buffs). This hides all its icons, buffs and cooldowns: PanicProtocol shows what matters."],  -- luacheck: no max line length
		function()
			ns.CDM.ApplyHide()
		end)
end

-- Totem positioning (2026-12-11: its own page): the group of totems to drop.
-- While you change the totems' spot, size, angle or spacing, the HUD comes up for a few seconds
-- with all of them showing, spares too (asked 2026-12-19: "I need to be able to see the totems").
local PEEK_SECONDS = 15
local function Peek()
	if ns.InCombat() or ns.Display.Testing() or ns.db.locked == false then
		return -- a fight, a preview you picked, or Unlock already shows them
	end
	ns.HUD.Preview(PEEK_SECONDS, nil, { grid = true })
end

local function BuildTotemGroup(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.db.totemGroup.point = nil
			ns.HUD.PlaceGroup()
			ns.HUD.ApplyClicks()
			Peek()
		end },
	}))
	page:Check(L["Own group"], L["The totems to drop sit in a group of their own. Off: back in the HUD."],
		function()
			return ns.db.totemGroup.enabled ~= false
		end, function(v)
			ns.db.totemGroup.enabled = v
			ns.HUD.Relayout()
			Peek()
		end)
	page:Slider(L["Angle"], L["0 is left to right, 90 bottom to top, -90 top to bottom."], -180, 180, 5, function()
		return ns.db.totemGroup.angle or 0
	end, function(v)
		ns.db.totemGroup.angle = math.floor(v + 0.5)
		ns.HUD.Relayout()
		Peek()
	end, function(v)
		return math.floor(v + 0.5) .. "\194\176"
	end)
	page:Slider(L["Spacing"], L["Room between the totems along the line."], 0, 80, 1, function()
		return ns.db.totemGroup.spacing or 28
	end, function(v)
		ns.db.totemGroup.spacing = math.floor(v + 0.5)
		ns.HUD.Relayout()
		Peek()
	end, function(v)
		return tostring(math.floor(v + 0.5))
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.totemGroup.scale or 1
	end, function(v)
		ns.db.totemGroup.scale = Round(v)
		ns.HUD.PlaceGroup()
		ns.HUD.ApplyClicks()
		Peek()
	end, Percent)
	-- Spare totems (2026-12-11): every totem you know, small, in a group of their own.
	local S = function()
		return ns.db.spareGroup
	end
	page:Section(L["Spare totems"], L["in a fight"])
	page:Text(L["The game won't let addons add click spots once a fight is on, so a fight can lay out all your totems from the start. When you switch to an enemy that needs others, they light up here and you can click them."], 11)  -- luacheck: no max line length
	page:Check(L["Spare totems in every fight"], L["Off: only when an enemy player is in the fight or one jumped you."], function()  -- luacheck: no max line length
		return S().everyFight ~= false
	end, function(v)
		S().everyFight = v and true or false
		ns.HUD.Relayout()
		Peek()
	end)
	page:Check(L["Own group"], L["Off: they pack small beside your four totems."], function()
		return S().enabled ~= false
	end, function(v)
		S().enabled = v and true or false
		ns.HUD.Relayout()
		Peek()
	end)
	page:Buttons({
		{ L["Reset spot"], 100, function()
			S().point = nil
			ns.HUD.PlaceSpares()
			ns.HUD.ApplyClicks()
			Peek()
		end },
	})
	page:Slider(L["Angle"], L["0 is left to right, 90 bottom to top, -90 top to bottom."], -180, 180, 5, function()
		return S().angle or 0
	end, function(v)
		S().angle = math.floor(v + 0.5)
		ns.HUD.Relayout()
		Peek()
	end, function(v)
		return math.floor(v + 0.5) .. "\194\176"
	end)
	page:Slider(L["Spacing"], nil, 0, 40, 1, function()
		return S().spacing or 4
	end, function(v)
		S().spacing = math.floor(v + 0.5)
		ns.HUD.Relayout()
		Peek()
	end, function(v)
		return tostring(math.floor(v + 0.5))
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return S().scale or 1
	end, function(v)
		S().scale = Round(v)
		ns.HUD.PlaceSpares()
		ns.HUD.ApplyClicks()
		Peek()
	end, Percent)
end

-- Totem picker (2026-12-11, replaces TotemTimers): its own bar of element flyouts and pins.
local function BuildPicker(page)
	local function Rebuild()
		ns.TotemPicker.Rebuild()
	end
	local P = function()
		return ns.db.picker
	end
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.TotemPicker.Reset()
		end },
	}))
	page:Section(L["Totem picker"])
	page:Text(L["Changes made in a fight wait until it ends."], 11)
	page:Check(L["Show it"], L["Any totem in a click or two, with the time left under it."], function()
		return P().enabled ~= false
	end, function(v)
		P().enabled = v and true or false
		Rebuild()
	end)
	page:Check(L["Element buttons"], L["One button per element: it casts the totem on it, hover for the others. Off: only the pinned totems."],  -- luacheck: no max line length
		function()
			return P().elements ~= false
		end, function(v)
			P().elements = v and true or false
			Rebuild()
		end)
	page:Section(L["Pinned totems"])
	local ORDINAL = { L["1st"], L["2nd"], L["3rd"] }
	for i = 1, 3 do
		page:Dropdown(ORDINAL[i], i == 1 and L["One press, no flyout."] or nil, function()
			local list = { { "none", L["None"] } }
			for _, group in ipairs(ns.Matchup.AllTotems()) do
				for _, name in ipairs(group[2]) do
					list[#list + 1] = { name, IconMarkup(name) .. TotemLabel(name) .. "  |cff888888"
						.. L[ELEMENT_NAMES[group[1]]] .. "|r" }
				end
			end
			return list
		end, function()
			return P().pins[i] or "none"
		end, function(v)
			local pins = P().pins
			for j = #pins + 1, i - 1 do
				pins[j] = false
			end
			pins[i] = v ~= "none" and v or false
			Rebuild()
		end)
	end
	page:Check(L["Hide the game's totem bar"], L["The bar with Call of the Elements. Comes back when you turn this off."],
		function()
			return ns.db.hideGameTotemBar ~= false
		end, function(v)
			ns.db.hideGameTotemBar = v and true or false
			ns.TotemPicker.ApplyGameBar()
		end)
	page:Check(L["Tooltips on the picker"], L["Separate from the tooltip setting for the HUD."], function()
		return P().tooltips ~= false
	end, function(v)
		P().tooltips = v and true or false
	end)
	page:Section(L["Four totems button"])
	page:Check(L["Show it"], L["One button: each press drops the next of the HUD's four totems, in its order. In a fight it keeps the four it had when the fight started."],  -- luacheck: no max line length
		function()
			return P().sequence ~= false
		end, function(v)
			P().sequence = v and true or false
			ns.TotemPicker.RefreshSequence()
		end)
	page:Slider(L["Button size"], nil, 20, 64, 1, function()
		return P().seqSize or 36
	end, function(v)
		P().seqSize = math.floor(v + 0.5)
		ns.TotemPicker.RefreshSequence()
	end, function(v)
		return tostring(math.floor(v + 0.5))
	end)
	page:Text(L["Bind it to a key in the game's Key Bindings, under PanicProtocol."], 11)
	page:Section(L["Flyouts"])
	page:Dropdown(L["Open with"], nil, function()
		return { { "hover", L["Hover"] }, { "click", L["Right click"] } }
	end, function()
		return P().openOn or "hover"
	end, function(v)
		P().openOn = v
		Rebuild()
	end)
	page:Dropdown(L["Direction"], nil, function()
		return { { "up", L["Up"] }, { "down", L["Down"] }, { "left", L["Left"] }, { "right", L["Right"] } }
	end, function()
		return P().direction or "up"
	end, function(v)
		P().direction = v
		Rebuild()
	end)
	page:Slider(L["Close after"], L["How long a flyout stays once the mouse leaves it."], 0.2, 1, 0.1, function()
		return P().delay or 0.4
	end, function(v)
		P().delay = Round(v)
		Rebuild()
	end, function(v)
		return ("%.1f s"):format(v)
	end)
	page:Section(L["Look"])
	local function Px(v)
		return tostring(math.floor(v + 0.5))
	end
	page:Slider(L["Button size"], nil, 20, 48, 1, function()
		return P().size or 30
	end, function(v)
		P().size = math.floor(v + 0.5)
		Rebuild()
	end, Px)
	page:Slider(L["Flyout size"], nil, 18, 40, 1, function()
		return P().flySize or 26
	end, function(v)
		P().flySize = math.floor(v + 0.5)
		Rebuild()
	end, Px)
	page:Slider(L["Spacing"], nil, 0, 12, 1, function()
		return P().spacing or 4
	end, function(v)
		P().spacing = math.floor(v + 0.5)
		Rebuild()
	end, Px)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return P().scale or 1
	end, function(v)
		P().scale = Round(v)
		ns.TotemPicker.Place()
	end, Percent)
	page:Slider(L["Between fights"], L["How visible the bar is out of combat."], 0, 100, 5, function()
		return P().idleAlpha or 100
	end, function(v)
		P().idleAlpha = math.floor(v + 0.5)
		ns.TotemPicker.ApplyFade()
	end, function(v)
		return math.floor(v + 0.5) .. "%"
	end)
	for _, t in ipairs({
		{ "times", L["Time under the buttons"], L["Time left on the totem standing in that element."] },
		{ "sweep", L["Cooldown sweep"], nil },
		{ "range", L["Range warning"], L["The time turns red when you walked out of that totem."] },
		{ "remember", L["Follow your last totem"], L["Between fights each button shows the totem you dropped last in its element."] },  -- luacheck: no max line length
	}) do
		page:Check(t[2], t[3], function()
			return P()[t[1]] ~= false
		end, function(v)
			P()[t[1]] = v and true or false
			Rebuild()
		end)
	end
end

local function BuildHealth(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.HealthCue.Reset()
		end },
		{ L["Preview"], 100, function()
			Stage().Show("health")
		end },
	}))
	page:Section(L["Low health"])
	page:Check(L["Show it"], L["A health symbol with your health percent: gold, red below 25%. No flashing."], function()  -- luacheck: no max line length
			return ns.db.health.enabled ~= false
		end, function(v)
			ns.db.health.enabled = v and true or false
			ns.HealthCue.Refresh()
		end)
	page:Check(L["Also between fights"], L["Off: only in a fight. Either way it goes away once you are back above the line."],  -- luacheck: no max line length
		function()
			return ns.db.health.outOfCombat == true
		end, function(v)
			ns.db.health.outOfCombat = v and true or false
			ns.HealthCue.Refresh()
		end)
	page:Slider(L["Show below"], nil, 10, 90, 5, function()
		return ns.db.health.threshold or 50
	end, function(v)
		ns.db.health.threshold = math.floor(v + 0.5)
		ns.HealthCue.Apply()
	end, function(v)
		return math.floor(v + 0.5) .. "%"
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.health.scale or 1
	end, function(v)
		ns.db.health.scale = Round(v)
		ns.HealthCue.Place()
	end, Percent)
end

local function BuildMana(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.ManaCue.Reset()
		end },
		{ L["Preview"], 100, function()
			if ns.IsPaladin() then
				ns.Paladin.Test()
			else
				ns.Display.Show(ns.Spec.Resto() and "healer" or "mana")
			end
		end },
	}))
	local paladin = ns.IsPaladin()
	page:Section(L["Low mana"])
	if not paladin then
		page:Text(L["As Restoration always, as Enhancement in a fight with an enemy player."], 11)
	end
	local note = paladin and L["An icon with your mana percent. No flashing."]
		or L["Mana Tide Totem with your mana percent. No flashing."]
	page:Check(L["Show it"], note, function()
		return ns.db.mana.enabled ~= false
	end, function(v)
		ns.db.mana.enabled = v and true or false
		ns.ManaCue.Refresh()
	end)
	page:Check(L["Also between fights"], L["Off: only in a fight. Either way it goes away once you are back above the line."],  -- luacheck: no max line length
		function()
			return ns.db.mana.outOfCombat == true
		end, function(v)
			ns.db.mana.outOfCombat = v and true or false
			ns.ManaCue.Refresh()
		end)
	page:Check(L["Mana per second"], L["To the right of it: how fast your mana goes up (green) or down (red). In fights it is worked out from your regen and the spells you cast."],  -- luacheck: no max line length
		function()
			return ns.db.mana.rate ~= false
		end, function(v)
			ns.db.mana.rate = v and true or false
			ns.ManaCue.Refresh()
		end)
	page:Slider(L["Show below"], nil, 10, 99, 1, function()
		return ns.db.mana.threshold or 99
	end, function(v)
		ns.db.mana.threshold = math.floor(v + 0.5)
		ns.ManaCue.Apply()
	end, function(v)
		return math.floor(v + 0.5) .. "%"
	end)
	if not paladin then
		page:Check(L["Enhancement in PvP"], L["In a fight with an enemy player, warns you while you can still pay for a heal."], function()  -- luacheck: no max line length
			return ns.db.mana.pvp ~= false
		end, function(v)
			ns.db.mana.pvp = v and true or false
			ns.ManaCue.Refresh()
		end)
		page:Slider(L["Enhancement in PvP: show below"], nil, 10, 99, 1, function()
			return ns.db.mana.pvpThreshold or 30
		end, function(v)
			ns.db.mana.pvpThreshold = math.floor(v + 0.5)
			ns.ManaCue.Apply()
		end, function(v)
			return math.floor(v + 0.5) .. "%"
		end)
	end
	page:Slider(L["Drink reminder below"], L["Between fights, a soft gold glow behind it when your mana is under this. It goes quiet while you eat or drink. 0% turns it off."],  -- luacheck: no max line length
		0, 99, 1, function()
		return ns.db.mana.drinkAt or 35
	end, function(v)
		ns.db.mana.drinkAt = math.floor(v + 0.5)
		ns.ManaCue.Refresh()
	end, function(v)
		return math.floor(v + 0.5) .. "%"
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.mana.scale or 1
	end, function(v)
		ns.db.mana.scale = Round(v)
		ns.ManaCue.Place()
	end, Percent)
end

local alertsPreview = false -- (Paladin: the Preview button's own on and off)
local function BuildFightAlerts(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.FightAlerts.Reset()
		end },
		{ L["Preview"], 100, function()
			if ns.IsPaladin() then
				alertsPreview = not alertsPreview
				ns.FightAlerts.Preview(alertsPreview and { breakFree = true, newEnemy = true } or nil)
			else
				ns.Display.Show("held")
			end
		end },
	}))
	page:Section(L["Break free"])
	page:Check(L["Show it"], L["Stunned or feared and a trinket that frees you is ready: its icon, big. Nothing for trinkets that don't free you."],  -- luacheck: no max line length
		function()
			return ns.db.breakFree.enabled ~= false
		end, function(v)
			ns.db.breakFree.enabled = v and true or false
			ns.FightAlerts.Refresh()
		end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.breakFree.scale or 1
	end, function(v)
		ns.db.breakFree.scale = Round(v)
		ns.FightAlerts.Place()
	end, Percent)
	page:Section(L["New enemy"])
	page:Check(L["Show it"], L["An enemy player joins the fight you are in: their class icon and +1 for a few seconds."],  -- luacheck: no max line length
		function()
			return ns.db.newEnemy.enabled ~= false
		end, function(v)
			ns.db.newEnemy.enabled = v and true or false
			ns.FightAlerts.Refresh()
		end)
	page:Check(L["With a sound"], nil, function()
		return ns.db.newEnemy.sound == true
	end, function(v)
		ns.db.newEnemy.sound = v and true or false
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.newEnemy.scale or 1
	end, function(v)
		ns.db.newEnemy.scale = Round(v)
		ns.FightAlerts.Place()
	end, Percent)
end

local function BuildTracking(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.TrackingCue.Reset()
		end },
		{ L["Preview"], 100, function()
			ns.TrackingCue.Preview(not ns.TrackingCue.Preview())
		end },
	}))
	page:Section(L["Gathering"])
	page:Text(L["Only between fights. Click the popup to turn tracking on."], 11)
	page:Check(L["Show it"], L["Your tracking's icon pops up when it is off on the minimap."], function()
		return ns.db.tracking.enabled ~= false
	end, function(v)
		ns.db.tracking.enabled = v and true or false
		ns.TrackingCue.Refresh()
	end)
	page:Check(ns.Loc("Find Herbs"), nil, function()
		return ns.db.tracking.herbs ~= false
	end, function(v)
		ns.db.tracking.herbs = v and true or false
		ns.TrackingCue.Refresh()
	end)
	page:Check(ns.Loc("Find Minerals"), L["With both, either one on is enough: the game runs one at a time."], function()
		return ns.db.tracking.minerals ~= false
	end, function(v)
		ns.db.tracking.minerals = v and true or false
		ns.TrackingCue.Refresh()
	end)
	page:Check(L["In dungeons and raids too"], nil, function()
		return ns.db.tracking.instances == true
	end, function(v)
		ns.db.tracking.instances = v and true or false
		ns.TrackingCue.Refresh()
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.tracking.scale or 1
	end, function(v)
		ns.db.tracking.scale = Round(v)
		ns.TrackingCue.Place()
	end, Percent)
	page:Section(L["Minimap"])
	page:Check(L["Show herb range"],
		L["A circle on the minimap while Find Herbs is on. Herbs inside it show up."], function()
		return ns.db.tracking.herbRing == true
	end, function(v)
		ns.db.tracking.herbRing = v and true or false
		ns.HerbRing.Refresh()
	end)
	page:Slider(L["Range"], L["About 178 yards. Change it if herbs show up sooner or later."], 50, 230, 1, function()
		return ns.db.tracking.herbRange or 178
	end, function(v)
		ns.db.tracking.herbRange = math.floor(v + 0.5)
		ns.HerbRing.Refresh()
	end, function(v)
		return L["%d yd"]:format(math.floor(v + 0.5))
	end, function()
		return ns.db.tracking.herbRing == true
	end)
end

-- Tank focus popup (2026-12-19).
local function BuildTank(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.TankCue.Reset()
		end },
		{ L["Preview"], 100, function()
			ns.TankCue.Preview(not ns.TankCue.Preview())
		end },
	}))
	page:Section(L["Tank focus"])
	page:Text(L["Restoration in a group, between fights."], 11)
	page:Check(L["Show it"], L["Your tank's class icon pops up when your focus is gone (after a reload). Click it to focus your tank again."], function()  -- luacheck: no max line length
		return ns.db.tank.enabled ~= false
	end, function(v)
		ns.db.tank.enabled = v and true or false
		ns.TankCue.Refresh()
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.tank.scale or 1
	end, function(v)
		ns.db.tank.scale = Round(v)
		ns.TankCue.Place()
	end, Percent)
end

-- Ankh popup (2026-12-17).
local function BuildAnkh(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.AnkhCue.Reset()
		end },
		{ L["Preview"], 100, function()
			ns.AnkhCue.Preview(not ns.AnkhCue.Preview())
		end },
	}))
	page:Section(L["Ankh"])
	page:Text(L["Only between fights, either spec."], 11)
	page:Check(L["Show it"], L["The Ankh pops up when you carry none for Reincarnation."], function()
		return ns.db.ankh.enabled ~= false
	end, function(v)
		ns.db.ankh.enabled = v and true or false
		ns.AnkhCue.Refresh()
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.ankh.scale or 1
	end, function(v)
		ns.db.ankh.scale = Round(v)
		ns.AnkhCue.Place()
	end, Percent)
end

-- Healer food buff popup (asked 2026-12-16).
local function BuildFood(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.FoodCue.Reset()
		end },
		{ L["Preview"], 100, function()
			ns.FoodCue.Preview(not ns.FoodCue.Preview())
		end },
	}))
	page:Section(L["Food buff"])
	if ns.IsPaladin() then
		page:Text(L["Between fights. Click the popup to eat. Until you have eaten one, it picks the best food in your bags for your level."], 11) -- luacheck: no max line length
	else
		page:Text(L["Restoration, between fights. Click the popup to eat the food you ate last."], 11)
	end
	page:Check(L["Show it"], L["Your food's icon pops up when Well Fed is gone or has 1 minute left."], function()
		return ns.db.food.enabled ~= false
	end, function(v)
		ns.db.food.enabled = v and true or false
		ns.FoodCue.Refresh()
	end)
	page:Check(L["Only in a group"], L["Off: also when you play alone."], function()
		return ns.FoodCue.Mine().groupOnly ~= false
	end, function(v)
		ns.FoodCue.Mine().groupOnly = v and true or false
		ns.FoodCue.Refresh()
	end)
	page:Check(L["In cities and inns too"], nil, function()
		return ns.db.food.resting == true
	end, function(v)
		ns.db.food.resting = v and true or false
		ns.FoodCue.Refresh()
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.food.scale or 1
	end, function(v)
		ns.db.food.scale = Round(v)
		ns.FoodCue.Place()
	end, Percent)
end

-- The Paladin's sleeping bag popup (asked 2026-12-29).
local function BuildSleep(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			ns.SleepCue.Reset()
		end },
		{ L["Preview"], 100, function()
			ns.SleepCue.Preview(not ns.SleepCue.Preview())
		end },
	}))
	page:Section(L["Sleeping bag"])
	page:Text(L["Between fights, while you carry the bag and still level. Click the popup to use the bag."], 11)
	page:Check(L["Show it"], L["Pops up when the sleeping bag's buff has 5 minutes left, and when it is gone."], function()
		return ns.db.sleep.enabled ~= false
	end, function(v)
		ns.db.sleep.enabled = v and true or false
		ns.SleepCue.Refresh()
	end)
	page:Check(L["In cities and inns too"], nil, function()
		return ns.db.sleep.resting == true
	end, function(v)
		ns.db.sleep.resting = v and true or false
		ns.SleepCue.Refresh()
	end)
	page:Slider(L["Size"], nil, 0.5, 2.5, 0.05, function()
		return ns.db.sleep.scale or 1
	end, function(v)
		ns.db.sleep.scale = Round(v)
		ns.SleepCue.Place()
	end, Percent)
end

local function BuildStorm(page)
	page:Section(L["Stormstrike"])
	page:Toggle("enabled", L["Stormstrike cue"], L["Shows while Stormstrike is on your target, so you shock next."],
		function()
			ns.StormAura.Build()
			Apply()
		end)
	page:Toggle("estimate", L["Guess from your casts"], L["Used only when the game can't draw the cue itself."], Apply)
	SizeSlider(page, L["Size"], nil, function()
		return ns.db.storm
	end)
	page:Edit(L["Words under it"], nil, function()
		return ns.db.storm.label or ""
	end, function(text)
		ns.db.storm.label = text
		ns.StormAura.Build()
	end)
	page:Section("Maelstrom Weapon")
	page:Check(L["Lightning Bolt at 5 stacks"], L["Lightning Bolt pops up above the shield popup while it is instant."],
		function()
			return ns.db.bolt.enabled ~= false
		end, function(v)
			ns.db.bolt.enabled = v
			Apply()
		end)
	SizeSlider(page, L["Size"], nil, function()
		return ns.db.bolt
	end)
end

local function BuildReminders(page)
	page:Section(L["Weapon"])
	page:Toggle("enabled", L["Weapon buff popup"], L["When your Windfury, Flametongue, Frostbrand or Rockbiter is gone."],
		Apply)
	page:Toggle("outOfCombat", L["Also out of combat"], nil, Apply)
	page:Toggle("clickable", L["Click to cast"], L["Casts the imbue you used last."], Apply)
	page:Section(L["Before it runs out"])
	page:Toggle("early", L["Remind me early"],
		L["Out of combat, the popup also shows when the buff is about to run out, with the minutes left."], Apply)
	page:Slider(L["Minutes ahead"], nil, 1, 30, 1, function()
		return tonumber(ns.db.weapon.earlyMinutes) or 5
	end, function(v)
		ns.db.weapon.earlyMinutes = math.max(1, math.min(30, math.floor(v + 0.5)))
		Apply()
	end, function(v)
		return L["%d min"]:format(math.floor(v + 0.5))
	end)
end

local function BuildTotems(page)
	page:Section(L["Totem popups"])
	page:Toggle("enabled", L["Empty totem slot popups"],
		L["One per element in combat. They step aside while the HUD shows its own totem row."], Apply)
	page:ToggleRow(L["Elements"], nil, { { "earth", L["Earth"] }, { "water", L["Water"] }, { "air", L["Air"] },
		{ "fire", L["Fire"] } })
	page:Toggle("clickable", L["Click to cast"], L["Drops that element's totem from your Matchups picks."], Apply)
end

-- Fight situations to look at without a fight. Click again (or Test, or /panic clear) to close.
local function BuildPreview(page)
	page:Section(L["See it without a fight"])
	page:Text(L["Each button puts the HUD and cues up as they look in that situation. They stay up and clickable until you pick another, click the same one again, or a fight starts."], 11)  -- luacheck: no max line length
	local list = ns.Display.SCENES
	for i = 1, #list, 2 do
		local row = {}
		for j = i, math.min(i + 1, #list) do
			local s = list[j]
			row[#row + 1] = { s.label, 170, function()
				ns.Display.Show(s.key)
			end }
		end
		page:Buttons(row)
	end
	page:Section(L["What each one shows"])
	local rows = {}
	for _, s in ipairs(list) do
		rows[#rows + 1] = { s.label, s.note }
	end
	page:Table(rows)
end

local function BuildCommands(page)
	page:Table({
		{ "/panic options", L["This window"] },
		{ "/panic test", L["Shows the HUD and every cue, again to close"] },
		{ "/panic test storm", L["One situation (see the Preview page for the list)"] },
		{ "/panic unlock", L["Drag everything, /panic lock when done"] },
		{ "/panic vs rogue", L["Show and pin a matchup until Test or /panic clear"] },
		{ "/panic clear", L["Close the preview, follow your target again"] },
		false,
		{ "/panic hud", L["HUD on or off"] },
		{ "/panic spec auto|enh|resto", L["Enhancement or Restoration mode"] },
		{ "/panic keys", L["Keybinds on icons on or off"] },
		{ "/panic scale 1.2", L["Size of everything"] },
		{ "/panic reset", L["Default spots"] },
		false,
		{ "/panic log", L["The addon log"] },
	})
end

-- The menu: the addon itself, the HUD and its totems, then the cues that pop up on their own.
local PAGES = {
	{ group = "PanicProtocol" },
	{ key = "general", icon = MEDIA .. "page-options",
		label = L["General"], subtitle = L["On, size, spots."], build = BuildGeneral },
	{ key = "preview", icon = MEDIA .. "page-preview",
		label = L["Preview"], subtitle = L["Fight situations, without a fight."], build = BuildPreview },
	{ key = "commands", icon = MEDIA .. "page-commands",
		label = L["Commands"], subtitle = L["Type these in chat."], build = BuildCommands },
	{ group = L["HUD and totems"] },
	{ key = "hud", icon = MEDIA .. "page-hud",
		label = L["Matchup HUD"], subtitle = L["The panel that changes with who you fight."], build = BuildHUD,
		db = DB("hud") },
	{ key = "matchups", icon = MEDIA .. "page-swords",
		label = L["Matchups"], subtitle = L["Your totems for each class, in order."], build = BuildMatchups },  -- luacheck: no max line length
	{ key = "totemgroup", icon = MEDIA .. "page-totemgroup",
		label = L["Totem positions"], subtitle = L["Where the totems to drop sit: spot, angle, spacing."],  -- luacheck: no max line length
		build = BuildTotemGroup },
	{ key = "picker", icon = MEDIA .. "page-picker",
		label = L["Totem picker"], subtitle = L["Any totem in a click or two, with its time."],
		build = BuildPicker },
	{ group = L["Cues"] },
	{ key = "shield", icon = MEDIA .. "page-shield",
		label = L["Shield"], subtitle = L["Water or Lightning Shield missing in combat."], build = BuildCues,
		db = DB("shield") },
	{ key = "health", icon = MEDIA .. "page-health",
		label = L["Low health"], subtitle = L["Your health percent, where you are looking, when it drops."],
		build = BuildHealth },
	{ key = "mana", icon = MEDIA .. "page-mana",
		label = L["Low mana"], subtitle = L["Your mana percent when it runs low."],
		build = BuildMana },
	{ key = "alerts", icon = MEDIA .. "page-alerts",
		label = L["Fight alerts"], subtitle = L["Break free with your trinket, a new enemy joining."],
		build = BuildFightAlerts },
	{ key = "food", icon = MEDIA .. "page-food",
		label = L["Food buff"], subtitle = L["Healer mode: Well Fed gone? One click eats."],
		build = BuildFood },
	{ key = "tracking", icon = MEDIA .. "page-tracking",
		label = L["Gathering"], subtitle = L["Find Herbs off? One click turns it back on."],
		build = BuildTracking },
	{ key = "tank", icon = MEDIA .. "page-target",
		label = L["Tank focus"], subtitle = L["Focus gone after a reload? One click focuses your tank."],
		build = BuildTank },
	{ key = "ankh", icon = MEDIA .. "page-ankh",
		label = L["Ankh"], subtitle = L["Out of Ankhs? A reminder before the next pull."],
		build = BuildAnkh },
	{ key = "storm", icon = MEDIA .. "page-bolt",
		label = L["Stormstrike"], subtitle = L["The cue that says shock now."], build = BuildStorm,
		db = DB("storm") },
	{ key = "weapon", icon = MEDIA .. "page-weapon",
		label = L["Weapon buff"], subtitle = L["Imbue gone."], build = BuildReminders,
		db = DB("weapon") },
	{ key = "totems", icon = MEDIA .. "page-totems",
		label = L["Totem popups"], subtitle = L["Empty totem slots in combat."], build = BuildTotems,
		db = DB("totems") },
}

-- ----------------------------------------------------------------- the Paladin's pages

-- On a Paladin (2026-12-24) the window has these pages instead of the Shaman's.
local function PaladinApply()
	ns.Paladin.Apply()
end

local function BuildPaladinGeneral(page)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spots"], 100, function()
			ns.Paladin.ResetSpots()
		end },
		{ L["Log"], 60, function()
			ns.Commands.Log()
		end },
	}))
	page:Section("PanicProtocol")
	page:Toggle("enabled", L["Turned on"], L["Everything PanicProtocol shows. Off hides it all."], Apply)
	page:Section(L["Sizes"])
	page:Slider(L["Everything"], L["Scales every cue together."], 0.5, 2.5, 0.05, function()
		return ns.db.scale or 1
	end, function(v)
		ns.Paladin.SetScale(Round(v))
	end, Percent)
	AddDragging(page)
	AddTooltipsAndMinimap(page)
end

-- Unlock, Reset spot and Preview buttons for the pieces in keys (db.paladin).
local function PaladinButtons(page, keys)
	KeepLock(page:Buttons({
		{ L["Unlock"], 100, ToggleLock },
		{ L["Reset spot"], 100, function()
			for _, key in ipairs(keys) do
				ns.db.paladin[key].point = nil
			end
			ns.Paladin.Place()
		end },
		{ L["Preview"], 100, function()
			ns.Paladin.Test()
		end },
	}))
end

-- "Show it" and "Size" for one piece.
local function PaladinPiece(page, key, note)
	page:Check(L["Show it"], note, function()
		return ns.db.paladin[key].enabled ~= false
	end, function(v)
		ns.db.paladin[key].enabled = v and true or false
		PaladinApply()
	end)
	SizeSlider(page, L["Size"], nil, function()
		return ns.db.paladin[key]
	end)
end

local function BuildSeal(page)
	PaladinButtons(page, { "seal", "twist" })
	page:Section(L["Seal"])
	PaladinPiece(page, "seal", L["Gone while your seal is up. In a fight or with an enemy targeted and no seal up, the seal you used last pops up and glows."])  -- luacheck: no max line length
	page:Dropdown(L["Which seal"], L["Auto uses the last one you cast."], function()
		local list = { { "auto", L["Auto"] } }
		for _, name in ipairs(ns.Paladin.Seals()) do
			list[#list + 1] = { name, ns.Loc(name) }
		end
		return list
	end, function()
		return ns.db.paladin.seal.which or "auto"
	end, function(v)
		ns.db.paladin.seal.which = v
		PaladinApply()
	end)
	page:Check(L["Countdown before it ends"], L["The icon comes back for the last 5 seconds of your seal, counting down."],
		function()
			return ns.db.paladin.seal.warn ~= 0
		end, function(v)
			ns.db.paladin.seal.warn = v and 5 or 0
			PaladinApply()
		end)
	page:Check(L["Time left"], L["Also keep the icon up in a fight while your seal is on, with the time left on it."],
		function()
			return ns.db.paladin.seal.timer ~= false
		end, function(v)
			ns.db.paladin.seal.timer = v and true or false
			PaladinApply()
		end)
	page:Section(L["Seal swapping"])
	PaladinPiece(page, "twist", L["With Unsealed Wrath: the seal to swap to shows beside your seal at 3 echo stacks, glowing. Once the stacks are spent it turns into your main seal. Left click swaps out, right click swaps back. The missing-seal reminder then always offers Seal of Command."])  -- luacheck: no max line length
end

local function BuildPurify(page)
	page:Section(L["Purify"])
	PaladinPiece(page, "purify", L["Pops up while a poison or a disease is on you. Click cleanses you. In a fight only where the game shows it."])  -- luacheck: no max line length
end

local function BuildUpkeep(page)
	PaladinButtons(page, { "aura", "blessing", "purify" })
	page:Section(L["Aura"])
	PaladinPiece(page, "aura", L["Between fights with no aura on, the aura you used last pops up. Click turns it on."])
	page:Check(L["Also in a fight"], L["Shows mid-fight too when it is gone, for example after a death."], function()
		return ns.db.paladin.aura.inFight ~= false
	end, function(v)
		ns.db.paladin.aura.inFight = v and true or false
		PaladinApply()
	end)
	page:Check(L["When you are alone"], L["Alone with another aura on, the one you last chose alone pops up (Retribution Aura until you choose)."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.aura.solo ~= false
		end, function(v)
			ns.db.paladin.aura.solo = v and true or false
			PaladinApply()
		end)
	page:Section(L["Blessing"])
	PaladinPiece(page, "blessing", L["Between fights with no blessing of yours on you, the one you last had on yourself pops up. Click blesses you."])  -- luacheck: no max line length
	page:Check(L["Also in a fight"], L["Shows mid-fight too when it is gone, for example after a death."], function()
		return ns.db.paladin.blessing.inFight ~= false
	end, function(v)
		ns.db.paladin.blessing.inFight = v and true or false
		PaladinApply()
	end)
	BuildPurify(page)
end

-- The row's order, set by hand (asked 2026-12-29: "can't we do this visually? drag and drop to
-- set order?"): the tiles as they stand in the row; drag one to its place, right click hides
-- or shows it. Hidden ones sit dim at the end.
local ORDER_TILE, ORDER_GAP = 28, 3
local function OrderControl(parent)
	local P = ns.Paladin
	local c = CreateFrame("Frame", nil, parent)
	c:SetSize(ORDER_TILE, ORDER_TILE)
	c.buttons, c.tiles = {}, {}
	local marker = c:CreateTexture(nil, "OVERLAY")
	marker:SetColorTexture(1, 0.82, 0, 0.9)
	marker:SetSize(2, ORDER_TILE + 4)
	marker:Hide()
	local step = ORDER_TILE + ORDER_GAP
	-- The gap the mouse is over, 1 (before the first tile) to the count of shown tiles + 1.
	local function Gap()
		local x = _G.GetCursorPosition()
		local left, scale = c:GetLeft(), c:GetEffectiveScale()
		if not (x and left and scale and scale > 0) then
			return nil
		end
		local shown = 0
		for _, tile in ipairs(c.tiles) do
			if not tile.hidden then
				shown = shown + 1
			end
		end
		return math.max(1, math.min(shown + 1, math.floor((x / scale - left) / step + 0.5) + 1)), shown
	end
	local function Drop(id)
		local gap = Gap()
		if not gap then
			return
		end
		local others = {}
		for _, tile in ipairs(c.tiles) do
			if not tile.hidden and tile.id ~= id then
				others[#others + 1] = tile.id
			end
		end
		-- (the gap counts the dragged tile too when it sits left of it)
		local from
		for n, tile in ipairs(c.tiles) do
			if tile.id == id and not tile.hidden then
				from = n
			end
		end
		local at = (from and gap > from) and gap - 1 or gap
		if others[at] then
			P.MoveRowTile(id, others[at], false)
		elseif #others > 0 then
			P.MoveRowTile(id, others[#others], true)
		end
	end
	function c.Refresh()
		c.tiles = P.RowTiles()
		for n, tile in ipairs(c.tiles) do
			local b = c.buttons[n]
			if not b then
				b = CreateFrame("Button", nil, c)
				b:SetSize(ORDER_TILE, ORDER_TILE)
				b.tex = b:CreateTexture(nil, "ARTWORK")
				b.tex:SetAllPoints()
				b.tex:SetTexCoord(4 / 64, 60 / 64, 4 / 64, 60 / 64)
				b:RegisterForDrag("LeftButton")
				b:RegisterForClicks("RightButtonUp")
				b:SetScript("OnDragStart", function(self)
					c.dragging = self.tile.id
					self:SetAlpha(0.35)
					c:SetScript("OnUpdate", function()
						local gap = Gap()
						if gap then
							marker:ClearAllPoints()
							marker:SetPoint("CENTER", c, "LEFT", (gap - 1) * step - ORDER_GAP / 2, 0)
							marker:Show()
						end
					end)
				end)
				b:SetScript("OnDragStop", function()
					c:SetScript("OnUpdate", nil)
					marker:Hide()
					if c.dragging then
						Drop(c.dragging)
						c.dragging = nil
						PaladinApply()
					end
					c.Refresh()
				end)
				b:SetScript("OnClick", function(self)
					if self.tile.hidden then
						P.MoveRowTile(self.tile.id, nil, false) -- (back in, at the end)
					else
						P.SetRowPlace(self.tile.id, "off")
					end
					PaladinApply()
					c.Refresh()
				end)
				b:SetScript("OnEnter", function(self)
					local tip = _G.GameTooltip
					if tip then
						tip:SetOwner(self, "ANCHOR_TOP")
						tip:SetText(self.tile.item and self.tile.name or ns.Loc(self.tile.name))
						tip:Show()
					end
				end)
				b:SetScript("OnLeave", function()
					if _G.GameTooltip then
						_G.GameTooltip:Hide()
					end
				end)
				c.buttons[n] = b
			end
			b.tile = tile
			b.tex:SetTexture(tile.texture)
			b.tex:SetDesaturated(tile.hidden)
			b:SetAlpha(tile.hidden and 0.35 or 1)
			b:ClearAllPoints()
			b:SetPoint("LEFT", c, "LEFT", (n - 1) * step, 0)
			b:Show()
		end
		for n = #c.tiles + 1, #c.buttons do
			c.buttons[n]:Hide()
		end
		c:SetWidth(math.max(ORDER_TILE, #c.tiles * step - ORDER_GAP))
	end
	c.Refresh()
	return c
end

local function BuildRowOrder(page)
	page:Section(L["Order"])
	page:Row(L["Order"], L["Drag a tile to its place. Right click hides or shows it. The row stays the way you set it."],
		OrderControl)
end

local function BuildStrikes(page)
	PaladinButtons(page, { "strip" })
	page:Section(L["Strikes"])
	PaladinPiece(page, "strip",
		L["Judgement, Holy Strike and Hammer of Justice in a row, each with its cooldown and key. Up in every fight."])
	page:Check(L["Show when you target an enemy"], L["Up as soon as you target something you can attack, before the fight."], -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.onTarget ~= false
		end, function(v)
			ns.db.paladin.strip.onTarget = v and true or false
			PaladinApply()
		end)
	page:Check(L["Your seal"], L["In the row: the seal you have up and the seconds it has left. Dim when none is up."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.seal ~= false
		end, function(v)
			ns.db.paladin.strip.seal = v and true or false
			PaladinApply()
		end)
	page:Check(L["Racial"], nil, function()
		return ns.db.paladin.strip.racial ~= false
	end, function(v)
		ns.db.paladin.strip.racial = v and true or false
		PaladinApply()
	end)
	page:Check(L["Trinket slot"], L["Your on-use trinket. It glows while you are stunned or feared."], function()
		return ns.db.paladin.strip.trinket ~= false
	end, function(v)
		ns.db.paladin.strip.trinket = v and true or false
		PaladinApply()
	end)
	page:Check(L["Click to cast"], L["Click a tile to cast it. Off: the tiles only show."], function()
		return ns.db.paladin.strip.clickable ~= false
	end, function(v)
		ns.db.paladin.strip.clickable = v and true or false
		PaladinApply()
	end)
	page:Check(L["Glow the next one"], L["The one to press next glows: Judgement, then Holy Strike. A missing seal comes first."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.glow ~= false
		end, function(v)
			ns.db.paladin.strip.glow = v and true or false
			PaladinApply()
		end)
	page:Check(L["Stop a cast"], L["When your target starts a cast, Hammer of Justice glows. Repentance takes over on humanoids when the hammer is not ready."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.stop ~= false
		end, function(v)
			ns.db.paladin.strip.stop = v and true or false
			PaladinApply()
		end)
	page:Check(L["Judgement on the target"], L["At the end of the row while it runs: the effect your Judgement left on the enemy and about how long it has."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.judged ~= false
		end, function(v)
			ns.db.paladin.strip.judged = v and true or false
			PaladinApply()
		end)
	page:Check(L["Consecration on 3 or more"], L["With 3 or more enemies in the fight, Consecration glows first when it is ready."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.strip.pack ~= false
		end, function(v)
			ns.db.paladin.strip.pack = v and true or false
			PaladinApply()
		end)
	BuildRowOrder(page)
end

local function BuildPaladinHealth(page)
	BuildHealth(page)
	page:Section(L["Rescue"])
	PaladinPiece(page, "rescue", L["Lay on Hands and Divine Protection show beside it when your health is low and they are ready."])  -- luacheck: no max line length
	page:Check(L["Click to cast"], L["Click an icon to cast it on yourself. The icons only show when your health is low."],  -- luacheck: no max line length
		function()
			return ns.db.paladin.rescue.clickable ~= false
		end, function(v)
			ns.db.paladin.rescue.clickable = v and true or false
			PaladinApply()
		end)
	page:Slider(L["Show below"], nil, 10, 90, 5, function()
		return ns.db.paladin.rescue.threshold or 35
	end, function(v)
		ns.db.paladin.rescue.threshold = math.floor(v + 0.5)
		PaladinApply()
	end, function(v)
		return math.floor(v + 0.5) .. "%"
	end)
end

local function BuildPaladinCommands(page)
	page:Table({
		{ "/panic options", L["This window"] },
		{ "/panic test", L["Shows every cue, again to close"] },
		{ "/panic unlock", L["Drag everything, /panic lock when done"] },
		{ "/panic scale 1.2", L["Size of everything"] },
		{ "/panic reset", L["Default spots"] },
		false,
		{ "/panic log", L["The addon log"] },
	})
end

local PALADIN_PAGES = {
	{ group = "PanicProtocol" },
	{ key = "general", icon = MEDIA .. "page-options",
		label = L["General"], subtitle = L["On, size, spots."], build = BuildPaladinGeneral },
	{ key = "commands", icon = MEDIA .. "page-commands",
		label = L["Commands"], subtitle = L["Type these in chat."], build = BuildPaladinCommands },
	{ group = L["Cues"] },
	{ key = "seal", icon = MEDIA .. "page-seal",
		label = L["Seal"], subtitle = L["No seal up in a fight, and its time left."], build = BuildSeal },
	{ key = "upkeep", icon = MEDIA .. "page-upkeep",
		label = L["Aura and blessing"], subtitle = L["Gone after a death or login? One click each."],
		build = BuildUpkeep },
	{ key = "strikes", icon = MEDIA .. "page-strikes",
		label = L["Strikes"], subtitle = L["Judgement, Holy Strike, Hammer of Justice: what is ready."],
		build = BuildStrikes },
	{ key = "health", icon = MEDIA .. "page-health",
		label = L["Low health"], subtitle = L["Your health percent, where you are looking, when it drops."],
		build = BuildPaladinHealth },
	{ key = "mana", icon = MEDIA .. "page-mana",
		label = L["Low mana"], subtitle = L["Your mana percent when it runs low."],
		build = BuildMana },
	{ key = "food", icon = MEDIA .. "page-food",
		label = L["Food buff"], subtitle = L["Well Fed gone? One click eats."], build = BuildFood },
	{ key = "sleep", icon = MEDIA .. "page-sleep",
		label = L["Sleeping bag"], subtitle = L["Its experience buff running out or gone."],
		build = BuildSleep },
	{ key = "alerts", icon = MEDIA .. "page-alerts",
		label = L["Fight alerts"], subtitle = L["Break free with your trinket, a new enemy joining."],
		build = BuildFightAlerts },
}

-- ----------------------------------------------------------------- reset page

-- The settings "Reset page" may put back: ns.DEFAULTS without what the addon learned on this
-- client (totem times, monster traits, spell IDs), your matchups (they have their own reset) and
-- the lock, which the Unlock buttons own.
local function Resettable()
	local skip = { locked = true, totemDurations = true, totemBuffs = true, totemRadius = true, traits = true,
		matchups = true, cooldowns = true, probe = true, fights = true }
	local inner = { storm = { ids = true }, picker = { face = true },
		paladin = { durations = true } }
	local out = {}
	for key, value in pairs(ns.DEFAULTS) do
		if not skip[key] then
			if inner[key] then
				local copy = {}
				for k, v in pairs(value) do
					if not inner[key][k] then
						copy[k] = v
					end
				end
				value = copy
			end
			out[key] = value
		end
	end
	return out
end

-- Settings changed under the addon ("Reset page" or its undo): every piece follows, as if each
-- setting had been set by hand. Each step is on its own, so one that fails does not stop the rest.
local function ApplyAll()
	local steps = ns.IsPaladin() and {
		{ ns.HealthCue, "Apply" }, { ns.HealthCue, "Place" }, { ns.HealthCue, "Refresh" }, { ns.ManaCue, "Apply" },
		{ ns.Paladin, "Apply" },
	} or {
		{ ns.Keybinds, "Scan" }, { ns.TotemRange, "Build" }, { ns.Display, "ApplyScales" }, { ns.AlertMover, "Apply" },
		{ ns.CDM, "ApplyHide" }, { ns.StormAura, "Build" }, { ns.HealthCue, "Apply" }, { ns.HealthCue, "Place" },
		{ ns.HealthCue, "Refresh" }, { ns.ManaCue, "Apply" }, { ns.FightAlerts, "Place" }, { ns.TrackingCue, "Place" },
		{ ns.HerbRing, "Refresh" },
		{ ns.FoodCue, "Place" }, { ns.AnkhCue, "Place" }, { ns.TankCue, "Place" },
		{ ns.TotemPicker, "Rebuild" }, { ns.TotemPicker, "Place" },
		{ ns.TotemPicker, "ApplyFade" }, { ns.HUD, "PlaceGroup" }, { ns.HUD, "ApplyClicks" }, { ns.HUD, "Relayout" },
		{ ns.Display, "Refresh" },
	}
	for _, step in ipairs(steps) do
		local fn = step[1] and step[1][step[2]]
		if type(fn) == "function" then
			local ok, err = pcall(fn)
			if not ok then
				ns.Log("reset: " .. step[2] .. ": " .. tostring(err))
			end
		end
	end
end
Options.ApplyAll = ApplyAll -- for tests

-- A spec swap (or a pinned mode): every piece redraws for the new mode.
ns.Spec.OnChange(function()
	ApplyAll()
	Options.Refresh()
end)

-- ----------------------------------------------------------------- the window

local win

local function Window()
	if win then
		return win
	end
	-- Pages save in parts of the settings (db.hud, db.shield) and show others too, so "Reset
	-- page" works on the whole table. Matchups has "Reset this class" instead.
	local pages = ns.IsPaladin() and PALADIN_PAGES or PAGES
	local scope = { db = DB(), defaults = Resettable() }
	for _, def in ipairs(pages) do
		if def.build then
			def.reset = def.key ~= "matchups" and scope or false
		end
	end
	win = Kit.NewSettings({
		name = "PanicProtocolSettings",
		boxes = true,
		db = DB(),
		-- The logo (media/art/logo.png -> media/logo.tga by ForeverKit's tools/make-banner.py).
		header = { texture = "Interface\\AddOns\\" .. ns.ADDON .. "\\media\\logo", width = 528, height = 256,
			texWidth = 1024, texHeight = 256 },
		pages = pages,
		onReset = ApplyAll,
		footer = { { L["Test"], 80, function()
			Stage().Test()
		end } },
		onError = ns.Log,
		version = Kit.Version(ns.ADDON),
		suite = "PanicProtocol",
	})
	Options.pages = win.pages -- for tests
	Options.window = function() -- for tests
		return win
	end
	return win
end

-- Opens the window on page key (or the last page shown).
function Options.Open(key)
	Window():Open(key or ns.db.settingsPage or "general")
end

-- Opens or closes the window.
function Options.Toggle()
	if win and win:IsShown() then
		win:Close()
	else
		Options.Open()
	end
end

-- Reloads the open page (after a slash command changed a setting).
function Options.Refresh()
	if win and win:IsShown() then
		win:Refresh()
	end
end

-- ----------------------------------------------------------------- entry points

-- A small page under Options > AddOns with a button that opens the window.
local function AddOnsPage()
	local S = _G.Settings
	if not (type(S) == "table" and type(S.RegisterCanvasLayoutCategory) == "function") then
		return
	end
	local panel = CreateFrame("Frame")
	panel:Hide() -- created hidden, or the first open shows nothing
	panel.name = ns.TITLE
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(ns.TITLE)
	local info = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	info:SetText(L["Settings have their own window. Also on the minimap button and /panic options."])
	local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	open:SetSize(160, 26)
	open:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -14)
	open:SetText(L["Open settings"])
	open:SetScript("OnClick", function()
		Options.Open()
	end)
	local category = S.RegisterCanvasLayoutCategory(panel, panel.name)
	S.RegisterAddOnCategory(category)
end

-- AddOn Compartment (the addons button by the minimap), when the client has it.
local function Compartment()
	local compartment = _G.AddonCompartmentFrame
	if type(compartment) == "table" and type(compartment.RegisterAddon) == "function" then
		compartment:RegisterAddon({
			text = ns.TITLE,
			icon = ICON,
			notCheckable = true,
			func = function()
				Options.Toggle()
			end,
		})
	end
end

ns.OnAwake("PLAYER_LOGIN", function()
	if not ns.db then
		return
	end
	-- The other Forever addons' settings windows offer this one at the foot of their menu.
	Kit.RegisterSuite({ key = "PanicProtocol", title = ns.TITLE, icon = ICON, open = function()
		Options.Open()
	end, window = Window })
	for name, fn in pairs({ options = AddOnsPage, compartment = Compartment }) do
		local ok, err = pcall(fn)
		if not ok then
			ns.Log(name .. ": " .. tostring(err))
		end
	end
	local ok, err = pcall(function()
		Options.minimap = Kit.NewMinimapButton({
			name = "PanicProtocol",
			icon = ICON,
			db = DB(),
			onClick = function()
				Options.Toggle()
			end,
			tooltip = function(tip)
				tip:AddLine(ns.TITLE)
				tip:AddLine(L["Click: settings"], C.dim[1], C.dim[2], C.dim[3])
			end,
		})
	end)
	if not ok then
		ns.Log("minimap: " .. tostring(err))
	end
end)

-- EllesmereUI's unlock mode: unlock our pieces while it is open, and lock them again when it
-- closes, unless they were already unlocked by hand. Out of combat only (secure click spots).
local euiOpened = false
function Options.EllesmereUnlock(active)
	if not ns.db or ns.db.euiUnlock == false or InCombatLockdown() then
		return
	end
	if active and ns.db.locked ~= false then
		euiOpened = true
		Stage().SetUnlocked(true)
	elseif not active and euiOpened then
		euiOpened = false
		if ns.db.locked == false then
			Stage().SetUnlocked(false)
		end
	else
		return
	end
	Options.SyncLock()
end
-- A fight started while unlocked (by hand or by EllesmereUI): lock everything so it is clickable.
-- Stays locked after the fight; unlock again by hand or by reopening EllesmereUI's unlock mode.
function Options.LockForFight()
	euiOpened = false
	Stage().SetUnlocked(false)
	Options.SyncLock()
end
ns.OnAwake("PLAYER_LOGIN", function()
	local eui = _G.EllesmereUI
	if type(eui) == "table" and type(eui.RegisterUnlockModeListener) == "function" then
		eui:RegisterUnlockModeListener("PanicProtocol", function(active)
			Options.EllesmereUnlock(active)
		end)
	end
end)

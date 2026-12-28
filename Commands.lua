-- /panic commands. Chat lines only ever answer a command you typed.

local _, ns = ...
local L = ns.L
local Display = ns.Display
local Kit = ns.Kit

local window = Kit.NewTextWindow("PanicProtocolTextWindow")

-- Who owns the cues on this character: the Paladin's pieces, else the Shaman's display. Both
-- answer SetUnlocked, SetScale, ResetSpots, Refresh and Test.
local function Stage()
	return ns.IsPaladin() and ns.Paladin or Display
end

-- Prints one answer line in chat, with the addon's name in front.
local function Say(text)
	print("|cff7fd4ffPanicProtocol|r: " .. text)
end

-- What /panic mob says about a monster's spell school.
local CASTS = { fire = L["casts fire"], nature = L["casts nature"], frost = L["casts frost"] }

local HELP = {
	{ "/panic options", L["opens the settings window"] },
	{ "/panic test [situation]", L["shows the HUD and every cue until you run it again (or /panic clear)"] },
	{ "/panic hud", L["turns the matchup HUD on or off"] },
	{ "/panic skip <totem>", L["your party keeps that totem up: left out until the group changes (or Shift + right click its tile)"] },  -- luacheck: no max line length
	{ "/panic spec [auto|enh|resto]", L["Enhancement or Restoration mode (auto follows your talents)"] },
	{ "/panic vs <class>", L["shows and pins a matchup (rogue, mage, ...) until Test or /panic clear"] },
	{ "/panic clear", L["closes that preview, the HUD follows your target's class again"] },
	{ "/panic keys", L["shows or hides keybinds on the HUD icons"] },
	{ "/panic hudsize 36", L["HUD icon size (24 to 56, needs /reload)"] },
	{ "/panic unlock", L["drag the cues where you want them, /panic lock when done"] },
	{ "/panic scale 1.2", L["makes both cues bigger (0.5 to 2.5)"] },
	{ "/panic reset", L["puts the cues back in their default spots"] },
	{ "/panic shield auto|water|lightning", L["which shield icon pops up (auto = last one you cast)"] },
	{ "/panic shield ooc", L["also show the shield popup out of combat (toggle)"] },
	{ "/panic cdm", L["shows or hides Blizzard's Cooldown Manager icons (hidden by default)"] },
	{ "/panic weapon", L["turns the weapon buff popup on or off"] },
	{ "/panic totems [fire|earth|water|air]", L["turns the totem popups (or one element) on or off"] },
	{ "/panic mob [clear]", L["what your target (a monster) does; clear forgets what your fights taught"] },
	{ "/panic immune [nature|fire|frost|clear]", L["your target (a monster) shrugs that off: the HUD swaps the spell"] },
	{ "/panic storm", L["turns the Stormstrike cue on or off"] },
	{ "/panic estimate", L["turns the cast-based Stormstrike guess on or off"] },
	{ "/panic label <text>", L["the words under the Stormstrike cue"] },
	{ "/panic log", L["opens the addon log"] },
	{ "/panic on | off", L["turns the whole addon on or off"] },
}

-- Turns a setting on or off and says which.
local function Toggle(tbl, key, label)
	tbl[key] = not tbl[key]
	Say((tbl[key] and L["%s on."] or L["%s off."]):format(label))
	Display.Refresh()
	if ns.Options then
		ns.Options.Refresh()
	end
end

local COMMANDS = {}

COMMANDS.test = function(arg)
	local s = arg and Display.Scene(arg)
	if arg and not s then
		local keys = {}
		for _, scene in ipairs(Display.SCENES) do
			keys[#keys + 1] = scene.key
		end
		Say(L["No such preview. Try: %s"]:format(table.concat(keys, ", ")))
		return
	end
	if Display.Show(s and s.key) then
		Say(L["%s is up. The same command again or /panic clear closes it."]:format(s and s.label or L["Test"]))
	else
		Say(L["Preview closed."])
	end
end

COMMANDS.spec = function(arg)
	if arg == "auto" or arg == "enh" or arg == "resto" then
		ns.Spec.Set(arg)
		if ns.Options then
			ns.Options.Refresh()
		end
	end
	local label = ns.Options.ModeLabel(ns.Spec.Mode())
	Say(ns.Spec.Setting() == "auto" and L["Mode: %s (automatic). Pin one: /panic spec enh|resto"]:format(label)
		or L["Mode: %s (pinned). Follow your talents: /panic spec auto"]:format(label))
end

COMMANDS.clear = function()
	ns.versus = nil
	Display.EndTest()
	ns.HUD.Relayout()
	Display.Refresh()
	Say(L["Preview closed. HUD follows your target's class."])
end

COMMANDS.immune = function(arg)
	local M = ns.Matchup
	local t = M.ReadTarget()
	if not t.exists or t.player then
		Say(L["target the monster first."])
		return
	end
	arg = (arg or ""):lower()
	if arg == "" then
		local known = M.Immune(t)
		local list = {}
		for school in pairs(known or {}) do
			list[#list + 1] = school
		end
		Say((#list > 0 and L["%s is immune to %s. Mark: /panic immune nature|fire|frost, or clear."]
			or L["%s has no immunity marked. Mark: /panic immune nature|fire|frost, or clear."]):format(tostring(t.name), table.concat(list, ", ")))  -- luacheck: no max line length
		return
	end
	if arg ~= "clear" and arg ~= "nature" and arg ~= "fire" and arg ~= "frost" then
		Say(L["use nature, fire, frost or clear."])
		return
	end
	M.MarkImmune(t, arg ~= "clear" and arg or nil)
	ns.HUD.Relayout()
	ns.Refresh()
	Say(arg == "clear" and L["%s: immunities cleared."]:format(tostring(t.name))
		or L["%s marked immune to %s."]:format(tostring(t.name), L[arg]))
end

COMMANDS.mob = function(arg)
	local M = ns.Matchup
	local t = M.ReadTarget()
	if not t.exists or t.player then
		Say(L["target the monster first."])
		return
	end
	if (arg or ""):lower() == "clear" then
		M.ForgetTraits(t)
		ns.HUD.Relayout()
		Say(L["%s: back to the list."]:format(tostring(t.name)))
		return
	end
	local traits = M.Traits(t) or {}
	local list = {}
	for _, th in ipairs(ns.HUD.THREATS) do
		if traits[th[1]] then
			list[#list + 1] = th[3]:lower()
		end
	end
	for _, school in ipairs({ "fire", "nature", "frost" }) do
		if traits[school] then
			list[#list + 1] = CASTS[school]
		end
	end
	if traits.elite then
		list[#list + 1] = L["elite"]
	end
	Say(tostring(t.name) .. ": " .. (#list > 0 and table.concat(list, ", ") or L["nothing known"]) .. ".")
end

COMMANDS.hud = function()
	Toggle(ns.db.hud, "enabled", L["matchup HUD"])
end

COMMANDS.vs = function(arg)
	local key = arg and arg:upper()
	if not arg or arg == "auto" then
		ns.versus = nil
		Say(L["HUD follows your target's class."])
	elseif ns.Matchup.PROFILES[key] and not ns.Matchup.MONSTER[key] then
		ns.versus = key
		Say(L["HUD shows %s until Test or /panic clear."]:format(arg))
		ns.HUD.Preview(nil, key) -- stays up until Test or /panic clear
	else
		Say(L["classes: %s, or auto."]:format(table.concat(ns.Matchup.CLASSES, ", "):lower()))
		return
	end
	ns.HUD.Relayout()
	Display.Refresh()
end

COMMANDS.keys = function()
	Toggle(ns.db.hud, "keybinds", L["HUD keybinds"])
	ns.Keybinds.Scan()
	ns.HUD.Relayout()
end

COMMANDS.hudsize = function(arg)
	local n = tonumber(arg)
	if not n or n < 24 or n > 56 then
		Say(L["HUD icon size is %s. Use 24 to 56."]:format(ns.db.hud.size))
		return
	end
	ns.db.hud.size = math.floor(n)
	Say(L["HUD icon size %s after /reload."]:format(ns.db.hud.size))
end

COMMANDS.unlock = function()
	Stage().SetUnlocked(true)
	Say(L["cues unlocked. Drag them, then type /panic lock."])
end

COMMANDS.lock = function()
	Stage().SetUnlocked(false)
	Say(L["cues locked."])
end

COMMANDS.scale = function(arg)
	local n = tonumber(arg)
	if not n or n < 0.5 or n > 2.5 then
		Say(L["scale is %s. Use a number from 0.5 to 2.5."]:format(ns.db.scale))
		return
	end
	Stage().SetScale(n)
	Say(L["scale %s."]:format(n))
end

COMMANDS.reset = function()
	Stage().ResetSpots()
	Say(L["cues back in their default spots."])
end

COMMANDS.shield = function(arg)
	if arg == "auto" or arg == "water" or arg == "lightning" then
		ns.db.shield.which = arg
		Say(L["shield popup uses %s."]:format(arg))
		Display.Refresh()
	elseif arg == "ooc" then
		Toggle(ns.db.shield, "outOfCombat", L["shield popup out of combat"])
	else
		Toggle(ns.db.shield, "enabled", L["shield popup"])
	end
end

COMMANDS.cdm = function()
	ns.db.shield.hideCDM = not ns.db.shield.hideCDM
	ns.CDM.ApplyHide()
	local hidden = ns.db.shield.hideCDM
	Say(hidden and L["Blizzard's Cooldown Manager icons hidden."] or L["Blizzard's Cooldown Manager icons shown."])
end

COMMANDS.weapon = function()
	Toggle(ns.db.weapon, "enabled", L["weapon buff popup"])
end

COMMANDS.totems = function(arg)
	if arg and ns.Reminders.TOTEM_KEYS[arg] then
		Toggle(ns.db.totems, arg, L[arg .. " totem popup"])
	else
		Toggle(ns.db.totems, "enabled", L["totem popups"])
	end
end

-- /panic skip <totem>: your party keeps that totem up (left out until the group changes).
-- /panic skip clear: suggest everything again. /panic skip: list.
COMMANDS.skip = function(arg)
	if arg == "clear" then
		ns.Matchup.ClearCovered()
		Say(L["every totem is suggested again."])
		if ns.HUD and ns.HUD.Relayout then
			ns.HUD.Relayout()
		end
		return
	end
	if arg then
		for name in pairs(ns.Matchup.TOTEM_ELEMENT) do
			local here = ns.Loc(name)
			if name:lower() == arg or name:lower() == arg .. " totem"
				or (type(here) == "string" and (here:lower() == arg or here:lower():find(arg, 1, true) == 1)) then
				ns.HUD.ToggleCovered(name)
				return
			end
		end
		Say(L["no totem by that name."])
		return
	end
	local list = {}
	for name in pairs(ns.Matchup.covered) do
		list[#list + 1] = ns.Loc(name)
	end
	Say(#list > 0 and table.concat(list, ", ") or L["no totem is left out."])
end

COMMANDS.storm = function()
	Toggle(ns.db.storm, "enabled", L["Stormstrike cue"])
	ns.StormAura.Build()
end

COMMANDS.estimate = function()
	Toggle(ns.db.storm, "estimate", L["Stormstrike guess from your casts"])
end

COMMANDS.label = function(arg)
	ns.db.storm.label = arg or ""
	Say(L["Stormstrike label is now \"%s\"."]:format(ns.db.storm.label))
	ns.StormAura.Build()
end

-- Dev builds only: Probe.lua is not packaged, so players never get this command.
COMMANDS.probe = ns.Probe and function(arg)
	if arg == "now" then
		ns.Probe.Take("by hand")
		Say("snapshot taken.")
		window:Show(ns.TITLE .. " probe", ns.Probe.Text())
	elseif arg == "clear" then
		ns.db.probe.reports = {}
		ns.db.probe.playerReports = {}
		Say("probe reports cleared.")
	elseif arg == "on" or arg == "off" then
		ns.db.probe.enabled = arg == "on"
		Say("probe " .. arg .. ".")
	else
		window:Show(ns.TITLE .. " probe", ns.Probe.Text())
	end
end

-- /panic fights: the recorded fights. /panic fights off | on | clear.
COMMANDS.fights = function(arg)
	if arg == "clear" then
		ns.Recorder.Clear()
		Say("recorded fights cleared.")
	elseif arg == "on" or arg == "off" then
		ns.db.fights.enabled = arg == "on"
		Say("fight recorder " .. arg .. ".")
	else
		window:Show(ns.TITLE .. " fights", ns.Recorder.Text())
	end
end

COMMANDS.log = function()
	local log = ns.db.log or {}
	window:Show(ns.TITLE .. " " .. L["log"], #log > 0 and table.concat(log, "\n") or L["(empty)"])
end

COMMANDS.options = function()
	ns.Options.Toggle()
end
COMMANDS.config = COMMANDS.options

COMMANDS.on = function()
	ns.db.enabled = true
	Say(L["on."])
	Stage().Refresh()
end

COMMANDS.off = function()
	ns.db.enabled = false
	Say(L["off."])
	Stage().Refresh()
end

-- On a Paladin: the commands that are not about Shaman pieces.
local PALADIN_HELP = {
	{ "/panic options", L["opens the settings window"] },
	{ "/panic test", L["shows every cue until you run it again"] },
	{ "/panic unlock", L["drag the cues where you want them, /panic lock when done"] },
	{ "/panic scale 1.2", L["makes every cue bigger (0.5 to 2.5)"] },
	{ "/panic reset", L["puts the cues back in their default spots"] },
	{ "/panic log", L["opens the addon log"] },
	{ "/panic on | off", L["turns the whole addon on or off"] },
}
local PALADIN = {
	options = COMMANDS.options, config = COMMANDS.options, log = COMMANDS.log, fights = COMMANDS.fights,
	unlock = COMMANDS.unlock,
	lock = COMMANDS.lock, scale = COMMANDS.scale, reset = COMMANDS.reset, on = COMMANDS.on, off = COMMANDS.off,
	test = function()
		if ns.Paladin.Test() then
			Say(L["%s is up. The same command again closes it."]:format(L["Test"]))
		else
			Say(L["Preview closed."])
		end
	end,
}

ns.Commands = { Log = COMMANDS.log }

SLASH_PANICPROTOCOL1 = "/panic"
SLASH_PANICPROTOCOL2 = "/panicprotocol"
SlashCmdList.PANICPROTOCOL = function(msg)
	if ns.Dormant() then
		Say(L["only runs on Shamans and Paladins."])
		return
	end
	if not ns.db or Kit.IsBlocked() then
		return
	end
	local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if arg == "" then
		arg = nil
	end
	local paladin = ns.IsPaladin()
	local fn = (paladin and PALADIN or COMMANDS)[cmd]
	if fn then
		fn(cmd == "label" and arg or (arg and arg:lower()))
	else
		Say(L["commands:"])
		for _, line in ipairs(paladin and PALADIN_HELP or HELP) do
			print("  " .. line[1] .. "  " .. line[2])
		end
	end
end

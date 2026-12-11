-- /panic commands. Chat lines only ever answer a command you typed.

local _, ns = ...
local Display = ns.Display
local Kit = ns.Kit

local window = Kit.NewTextWindow("PanicProtocolTextWindow")

-- Prints one answer line in chat, with the addon's name in front.
local function Say(text)
	print("|cff7fd4ffPanicProtocol|r: " .. text)
end

local HELP = {
	"/panic options  opens the settings window",
	"/panic test [situation]  shows the HUD and every cue until you run it again (or /panic clear)",
	"/panic hud  turns the matchup HUD on or off",
	"/panic vs <class>  shows and pins a matchup (rogue, mage, ...) until Test or /panic clear",
	"/panic clear  closes that preview, the HUD follows your target's class again",
	"/panic keys  shows or hides keybinds on the HUD icons",
	"/panic hudsize 36  HUD icon size (24 to 56, needs /reload)",
	"/panic unlock  drag the cues where you want them, /panic lock when done",
	"/panic scale 1.2  makes both cues bigger (0.5 to 2.5)",
	"/panic reset  puts the cues back in their default spots",
	"/panic shield auto|water|lightning  which shield icon pops up (auto = last one you cast)",
	"/panic shield ooc  also show the shield popup out of combat (toggle)",
	"/panic cdm  shows or hides Blizzard's Cooldown Manager buff icons (hidden by default)",
	"/panic weapon  turns the weapon buff popup on or off",
	"/panic totems [fire|earth|water|air]  turns the totem popups (or one element) on or off",
	"/panic mob [clear]  what your target (a monster) does; clear forgets what your fights taught",
	"/panic immune [nature|fire|frost|clear]  your target (a monster) shrugs that off: the HUD swaps the spell",
	"/panic storm  turns the Stormstrike cue on or off",
	"/panic estimate  turns the cast-based Stormstrike guess on or off",
	"/panic label <text>  the words under the Stormstrike cue",
	"/panic log  opens the addon log",
	"/panic on | off  turns the whole addon on or off",
}

-- Turns a setting on or off and says which.
local function Toggle(tbl, key, label)
	tbl[key] = not tbl[key]
	Say(label .. (tbl[key] and " on." or " off."))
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
		Say("No such preview. Try: " .. table.concat(keys, ", "))
		return
	end
	if Display.Show(s and s.key) then
		Say((s and s.label or "Test") .. " is up. The same command again or /panic clear closes it.")
	else
		Say("Preview closed.")
	end
end

COMMANDS.clear = function()
	ns.versus = nil
	Display.EndTest()
	ns.HUD.Relayout()
	Display.Refresh()
	Say("Preview closed. HUD follows your target's class.")
end

COMMANDS.immune = function(arg)
	local M = ns.Matchup
	local t = M.ReadTarget()
	if not t.exists or t.player then
		Say("target the monster first.")
		return
	end
	arg = (arg or ""):lower()
	if arg == "" then
		local known = M.Immune(t)
		local list = {}
		for school in pairs(known or {}) do
			list[#list + 1] = school
		end
		Say(tostring(t.name) .. (#list > 0 and (" is immune to " .. table.concat(list, ", ")) or " has no immunity marked")
			.. ". Mark: /panic immune nature|fire|frost, or clear.")
		return
	end
	if arg ~= "clear" and arg ~= "nature" and arg ~= "fire" and arg ~= "frost" then
		Say("use nature, fire, frost or clear.")
		return
	end
	M.MarkImmune(t, arg ~= "clear" and arg or nil)
	ns.HUD.Relayout()
	ns.Refresh()
	Say(arg == "clear" and (tostring(t.name) .. ": immunities cleared.")
		or (tostring(t.name) .. " marked immune to " .. arg .. "."))
end

COMMANDS.mob = function(arg)
	local M = ns.Matchup
	local t = M.ReadTarget()
	if not t.exists or t.player then
		Say("target the monster first.")
		return
	end
	if (arg or ""):lower() == "clear" then
		M.ForgetTraits(t)
		ns.HUD.Relayout()
		Say(tostring(t.name) .. ": back to the list.")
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
			list[#list + 1] = "casts " .. school
		end
	end
	if traits.elite then
		list[#list + 1] = "elite"
	end
	Say(tostring(t.name) .. ": " .. (#list > 0 and table.concat(list, ", ") or "nothing known") .. ".")
end

COMMANDS.hud = function()
	Toggle(ns.db.hud, "enabled", "matchup HUD")
end

COMMANDS.vs = function(arg)
	local key = arg and arg:upper()
	if not arg or arg == "auto" then
		ns.versus = nil
		Say("HUD follows your target's class.")
	elseif ns.Matchup.PROFILES[key] and not ns.Matchup.MONSTER[key] then
		ns.versus = key
		Say("HUD shows " .. arg .. " until Test or /panic clear.")
		ns.HUD.Preview(nil, key) -- stays up until Test or /panic clear
	else
		Say("classes: " .. table.concat(ns.Matchup.CLASSES, ", "):lower() .. ", or auto.")
		return
	end
	ns.HUD.Relayout()
	Display.Refresh()
end

COMMANDS.keys = function()
	Toggle(ns.db.hud, "keybinds", "HUD keybinds")
	ns.Keybinds.Scan()
	ns.HUD.Relayout()
end

COMMANDS.hudsize = function(arg)
	local n = tonumber(arg)
	if not n or n < 24 or n > 56 then
		Say("HUD icon size is " .. ns.db.hud.size .. ". Use 24 to 56.")
		return
	end
	ns.db.hud.size = math.floor(n)
	Say("HUD icon size " .. ns.db.hud.size .. " after /reload.")
end

COMMANDS.unlock = function()
	Display.SetUnlocked(true)
	Say("cues unlocked. Drag them, then type /panic lock.")
end

COMMANDS.lock = function()
	Display.SetUnlocked(false)
	Say("cues locked.")
end

COMMANDS.scale = function(arg)
	local n = tonumber(arg)
	if not n or n < 0.5 or n > 2.5 then
		Say("scale is " .. ns.db.scale .. ". Use a number from 0.5 to 2.5.")
		return
	end
	Display.SetScale(n)
	Say("scale " .. n .. ".")
end

COMMANDS.reset = function()
	Display.ResetSpots()
	Say("cues back in their default spots.")
end

COMMANDS.shield = function(arg)
	if arg == "auto" or arg == "water" or arg == "lightning" then
		ns.db.shield.which = arg
		Say("shield popup uses " .. arg .. ".")
		Display.Refresh()
	elseif arg == "ooc" then
		Toggle(ns.db.shield, "outOfCombat", "shield popup out of combat")
	else
		Toggle(ns.db.shield, "enabled", "shield popup")
	end
end

COMMANDS.cdm = function()
	ns.db.shield.hideCDM = not ns.db.shield.hideCDM
	ns.CDM.ApplyHide()
	Say("Blizzard's buff icons " .. (ns.db.shield.hideCDM and "hidden." or "shown."))
end

COMMANDS.weapon = function()
	Toggle(ns.db.weapon, "enabled", "weapon buff popup")
end

COMMANDS.totems = function(arg)
	if arg and ns.Reminders.TOTEM_KEYS[arg] then
		Toggle(ns.db.totems, arg, arg .. " totem popup")
	else
		Toggle(ns.db.totems, "enabled", "totem popups")
	end
end

COMMANDS.storm = function()
	Toggle(ns.db.storm, "enabled", "Stormstrike cue")
	ns.StormAura.Build()
end

COMMANDS.estimate = function()
	Toggle(ns.db.storm, "estimate", "Stormstrike guess from your casts")
end

COMMANDS.label = function(arg)
	ns.db.storm.label = arg or ""
	Say('Stormstrike label is now "' .. ns.db.storm.label .. '".')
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
		Say("probe reports cleared.")
	elseif arg == "on" or arg == "off" then
		ns.db.probe.enabled = arg == "on"
		Say("probe " .. arg .. ".")
	else
		window:Show(ns.TITLE .. " probe", ns.Probe.Text())
	end
end

COMMANDS.log = function()
	local log = ns.db.log or {}
	window:Show(ns.TITLE .. " log", #log > 0 and table.concat(log, "\n") or "(empty)")
end

COMMANDS.options = function()
	ns.Options.Toggle()
end
COMMANDS.config = COMMANDS.options

COMMANDS.on = function()
	ns.db.enabled = true
	Say("on.")
	Display.Refresh()
end

COMMANDS.off = function()
	ns.db.enabled = false
	Say("off.")
	Display.Refresh()
end

ns.Commands = { Log = COMMANDS.log }

SLASH_PANICPROTOCOL1 = "/panic"
SLASH_PANICPROTOCOL2 = "/panicprotocol"
SlashCmdList.PANICPROTOCOL = function(msg)
	if not ns.db then
		return
	end
	local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if arg == "" then
		arg = nil
	end
	local fn = COMMANDS[cmd]
	if fn then
		fn(cmd == "label" and arg or (arg and arg:lower()))
	else
		Say("commands:")
		for _, line in ipairs(HELP) do
			print("  " .. line)
		end
	end
end

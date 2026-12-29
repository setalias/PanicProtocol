-- What tools/check-locales.lua checks in PanicProtocol: the files whose L["..."] texts need a
-- translation, plus texts built from parts in Commands.lua (L[arg .. " totem popup"] and the like).
-- Spell names stay English in the code: ns.Loc turns them into the game's own names.
-- The addon log (ns.Log), the probe and the monster data are English only.
return {
	code = {
		"Core.lua", "Spells.lua", "Spec.lua", "Icon.lua", "CDM.lua", "Detect.lua", "Reminders.lua", "Matchup.lua",
		"Keybinds.lua", "HUD.lua", "TotemRange.lua", "Display.lua", "AlertMover.lua", "HealthCue.lua", "ManaCue.lua", "TrackingCue.lua", "FightAlerts.lua", "FoodCue.lua", "SleepCue.lua", "AnkhCue.lua", "TankCue.lua",
		"StormAura.lua", "Paladin.lua", "Options.lua", "Commands.lua", "TotemPicker.lua",
	},
	data = function()
		local out = {}
		for _, school in ipairs({ "fire", "nature", "frost" }) do
			out[#out + 1] = school
		end
		for _, element in ipairs({ "fire", "earth", "water", "air" }) do
			out[#out + 1] = element .. " totem popup"
		end
		out[#out + 1] = "Shock now" -- the Stormstrike cue's default words (DEFAULTS.storm.label)
		return out
	end,
}

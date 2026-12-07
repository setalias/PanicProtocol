std = "lua51"
max_line_length = 120
exclude_files = { "tools/**", ".luacheckrc", "Libs/**", "tests/**" }
globals = { "ShockTherapyDB", "SLASH_SHOCKTHERAPY1", "SLASH_SHOCKTHERAPY2", "SlashCmdList" }
read_globals = {
	"LibStub", "issecretvalue", "issecrettable", "CreateFrame", "UIParent", "C_Timer", "C_Spell", "C_Secrets",
	"C_UnitAuras", "C_Texture", "C_CombatLog", "C_ActionBar", "C_CooldownViewer", "GetTime", "date",
	"InCombatLockdown", "UnitAffectingCombat", "UnitExists", "UnitGUID", "UnitIsDead", "UnitName", "UnitIsPlayer",
	"UnitClass", "UnitCanAttack", "UnitHealth", "UnitHealthMax", "GetTotemInfo", "GetTotemTimeLeft",
	"GetWeaponEnchantInfo", "GetBuildInfo", "GetSpecialization", "GetActiveTalentGroup",
	"CombatLogGetCurrentEventInfo", "unpack", "_G",
}

std = "lua51"
max_line_length = 120
exclude_files = { "tools/**", ".luacheckrc", "Libs/**", "tests/**" }
globals = { "PanicProtocolDB", "SLASH_PANICPROTOCOL1", "SLASH_PANICPROTOCOL2", "SlashCmdList" }
read_globals = {
	"LibStub", "C_AddOns", "hooksecurefunc", "C_Item", "Enum", "GetInventoryItemID", "issecretvalue", "issecrettable", "CreateFrame", "UIParent", "C_Timer", "C_Spell", "C_Secrets",
	"C_UnitAuras", "C_Texture", "C_CombatLog", "C_ActionBar", "C_CooldownViewer", "GetTime", "date",
	"InCombatLockdown", "UnitAffectingCombat", "UnitExists", "RAID_CLASS_COLORS", "C_SpellActivationOverlay", "UnitCreatureType", "GetInstanceInfo", "UnitCastingInfo", "UnitIsDeadOrGhost", "UnitOnTaxi", "IsInInstance", "UnitChannelInfo", "UnitGUID", "UnitIsDead", "UnitName", "UnitIsPlayer",
	"UnitClass", "UnitCanAttack", "UnitHealth", "UnitHealthMax", "GetTotemInfo", "GetTotemTimeLeft",
	"GetWeaponEnchantInfo", "GetBuildInfo", "GetSpecialization", "GetActiveTalentGroup",
	"CombatLogGetCurrentEventInfo", "unpack", "_G", "GetActionInfo", "GetMacroSpell", "UnitPosition", "GetMacroBody", "GetActionText", "GetBindingKey",
	"GetInventoryItemTexture", "GetInventoryItemCooldown", "UnitPower", "UnitPowerMax", "UnitHealthPercent", "EnumerateFrames", "Minimap", "GameTooltip",
}
files["Locales/**"] = { max_line_length = false }

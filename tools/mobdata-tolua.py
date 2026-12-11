import json, sys
d = json.load(open(sys.argv[1]))
L = ["-- PanicProtocol: what classic monsters do, by creature ID (generated, do not edit by hand).",
"-- Facts drawn from the CMaNGOS classic-db (GPL v3): creature_template (MechanicImmuneMask,",
"-- resistances, rank), each monster's spells (creature_template_spells, creature_spell_list,",
"-- creature_ai_scripts) joined to spell_template (mechanic, dispel type, school), and the",
"-- flee-at-low-health scripts. Forever may differ from classic: what you see in your fights wins.",
"-- Letters: T fears/charms/sleeps, P poisons, D diseases, H casts heals, B buffs itself (Purge),",
"-- C casts spells, I can't be interrupted, R runs at low health, S can't be slowed, E elite,",
"-- f/n/r deals Fire/Nature/Frost spell damage, 1/2/3 high Fire/Nature/Frost resistance.",
"local _, ns = ...", "", "ns.MOB_DATA = {"]
row = []
for k in sorted(d['mobs'], key=int):
    row.append('[%s]="%s",' % (k, d['mobs'][k]))
    if len(row) == 7: L.append('\t' + ' '.join(row)); row = []
if row: L.append('\t' + ' '.join(row))
L.append("}")
L.append("")
L.append("-- Dungeons and raids by map ID: what many of their monsters do, most common first (same letters).")
L.append("ns.DUNGEON_DATA = {")
for k, v in sorted(d['dung'].items(), key=lambda x: int(x[0])):
    if v[0]: L.append('\t[%s] = "%s", -- %s' % (k, v[0], v[3].replace('instance_', '').replace('_', ' ') or 'map %s' % k))
L.append("}")
open(sys.argv[2], 'w').write('\n'.join(L) + '\n')

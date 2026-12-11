import pickle, collections, json, sys
T = pickle.load(open(sys.argv[1],'rb'))
I = lambda v: int(float(v)) if v not in ('', 'NULL') else 0
spells = {I(r['Id']): r for r in T['spell_template']}
tmpl = {I(r['Entry']): r for r in T['creature_template']}
mob_spells = collections.defaultdict(set); flee = set()
for r in T['creature_template_spells']:
    for k in range(1, 11):
        s = I(r['spell%d' % k])
        if s: mob_spells[I(r['entry'])].add(s)
lists = collections.defaultdict(set)
for r in T['creature_spell_list']: lists[I(r['Id'])].add(I(r['SpellId']))
for e, r in tmpl.items():
    if I(r['SpellList']): mob_spells[e] |= lists[I(r['SpellList'])]
for r in T['creature_ai_scripts']:
    e = I(r['creature_id'])
    for a in (1, 2, 3):
        t = I(r['action%d_type' % a])
        if t == 11: mob_spells[e].add(I(r['action%d_param1' % a]))
        if t == 25: flee.add(e)
SELF, FRIEND = {1}, {1, 5, 20, 21, 30, 31, 33, 37, 57, 60, 61}
HOSTILE = {6, 15, 16, 22, 23, 24, 25, 28, 53, 54, 77}
def info(sid):
    s = spells.get(sid)
    if not s: return None
    eff = [I(s['Effect%d' % i]) for i in (1, 2, 3)]
    aura = [I(s['EffectApplyAuraName%d' % i]) for i in (1, 2, 3)]
    ta = [I(s['EffectImplicitTargetA%d' % i]) for i in (1, 2, 3)]
    tb = [I(s['EffectImplicitTargetB%d' % i]) for i in (1, 2, 3)]
    mech = {I(s['Mechanic'])} | {I(s['EffectMechanic%d' % i]) for i in (1, 2, 3)}
    harmful = any(t in HOSTILE for t in ta + tb) or 2 in eff
    friendly = not harmful and all(t in FRIEND or t == 0 for t in ta)
    return dict(eff=eff, aura=aura, mech=mech, harmful=harmful, friendly=friendly,
        dispel=I(s['Dispel']), school=I(s['School']), cast=I(s['CastingTimeIndex']) != 1,
        name=s['SpellName'])
SCHOOL = {2: 'f', 3: 'n', 4: 'r'}
out = {}; stats = collections.Counter()
for e, r in tmpl.items():
    fl = set()
    for sid in mob_spells.get(e, ()):
        x = info(sid)
        if not x: continue
        hasAura = 6 in x['eff'] or 27 in x['eff'] or 35 in x['eff']
        if x['harmful'] and (x['mech'] & {1, 5, 10} or 6 in x['aura'] or 7 in x['aura']): fl.add('T')
        if x['harmful'] and hasAura and x['dispel'] == 4: fl.add('P')
        if x['harmful'] and hasAura and x['dispel'] == 3: fl.add('D')
        if (10 in x['eff'] or 8 in x['aura']) and not x['harmful'] and x['cast']: fl.add('H')
        if x['friendly'] and hasAura and x['dispel'] == 1 and not (10 in x['eff'] or 8 in x['aura']): fl.add('B')
        if x['harmful'] and x['cast']: fl.add('C')
        if x['harmful'] and (2 in x['eff'] or 3 in x['aura']) and x['school'] in SCHOOL: fl.add(SCHOOL[x['school']])
    if e in flee: fl.add('R')
    m = I(r['MechanicImmuneMask'])
    if m >> 25 & 1: fl.add('I')
    if m >> 10 & 1 or m >> 6 & 1: fl.add('S')
    for col, ch in (('ResistanceFire', '1'), ('ResistanceNature', '2'), ('ResistanceFrost', '3')):
        if I(r[col]) >= 100: fl.add(ch)
    if fl and I(r['Rank']) >= 1: fl.add('E')
    if fl:
        order = 'TPDHBCIRSEfnr123'
        out[e] = ''.join(c for c in order if c in fl)
        for c in fl: stats[c] += 1
print(len(out), sorted(stats.items()), file=sys.stderr)
# dungeons
names = {I(r['map']): r['ScriptName'] for r in T['instance_template']}
bymap = collections.defaultdict(set)
for r in T['creature']:
    m = I(r['map'])
    if m in names: bymap[m].add(I(r['id']))
dung = {}
for m, ids in bymap.items():
    hostile = [i for i in ids if i in tmpl and I(tmpl[i]['NpcFlags']) == 0]
    if not hostile: continue
    c = collections.Counter(ch for i in hostile for ch in out.get(i, ''))
    n = len(hostile)
    cand = [(c[ch] / n, ch) for ch in 'TPD' if c[ch] / n >= 0.1] + [(c[ch] / n, ch) for ch in 'fnr' if c[ch] / n >= 0.2]
    pick = ''.join(ch for _, ch in sorted(cand, reverse=True))
    dung[m] = (pick, n, {k: round(v / n, 2) for k, v in c.items() if k in 'TPDfnr'}, names[m])
json.dump({'mobs': out, 'dung': dung, 'names': {e: tmpl[e]['Name'] for e in out}}, open(sys.argv[2], 'w'))
for m, d in sorted(dung.items()): print(m, d, file=sys.stderr)

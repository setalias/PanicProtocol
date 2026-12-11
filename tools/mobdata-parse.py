# Builds MobData.lua from a CMaNGOS classic-db dump: python3 mobdata-parse.py db.sql.gz <tables> db.pkl
import gzip, re, sys, pickle
WANT = set(sys.argv[2].split(','))
def parse_values(s):
    out, i, n = [], 0, len(s)
    while i < n:
        if s[i] == '(':
            i += 1; row = []; cur = ''; inq = False
            while True:
                c = s[i]
                if inq:
                    if c == '\\': cur += s[i+1]; i += 2; continue
                    if c == "'":
                        if i+1 < n and s[i+1] == "'": cur += "'"; i += 2; continue
                        inq = False; i += 1; continue
                    cur += c; i += 1; continue
                if c == "'": inq = True; i += 1; continue
                if c == ',': row.append(cur); cur = ''; i += 1; continue
                if c == ')': row.append(cur); i += 1; break
                cur += c; i += 1
            out.append(row)
        else: i += 1
    return out
tables = {}; cols = {}; cur = None
with gzip.open(sys.argv[1], 'rt', encoding='utf-8', errors='replace') as f:
    for line in f:
        m = re.match(r'CREATE TABLE `(\w+)`', line)
        if m:
            cur = m.group(1) if m.group(1) in WANT else None
            if cur: cols[cur] = []
            continue
        if cur and cols.get(cur) is not None and not tables.get(cur):
            m2 = re.match(r'\s+`(\w+)`', line)
            if m2: cols[cur].append(m2.group(1)); continue
        m = re.match(r'INSERT INTO `(\w+)`', line)
        if m and m.group(1) in WANT:
            t = m.group(1); c = cols[t]
            for r in parse_values(line[line.index('VALUES')+6:]):
                if len(r) == len(c): tables.setdefault(t, []).append(dict(zip(c, r)))
for t in WANT: print(t, len(tables.get(t, [])), file=sys.stderr)
pickle.dump(tables, open(sys.argv[3], 'wb'))

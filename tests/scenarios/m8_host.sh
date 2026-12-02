#!/bin/bash
# Milestone 8 in host mode (a player who is also the server, "Host and play"), with a
# REAL client: the host takes test items, opens their own stash at their footlocker and
# moves items in; a client (Cy) does the same with his own; the host restarts and
# everything is still there.
source "$(dirname "$0")/_common.sh"
P=7899
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
rm -f "$USERDIR/profiles/m8hhal.key" "$USERDIR/profiles/m8hcy.key"
H="$G --headless --path . -s $D -- --host --port=$P --world=m8host --name=Hal --player=m8hhal --logevery=100"
C="$G --headless --path . -s $D -- --join=127.0.0.1 --port=$P --name=Cy --player=m8hcy --logevery=100"
$H --fresh --tag=H --quitat=24 --tpinv=3,Hal:shelf --tpinv=4,Cy:shelf --tpinv=5,Cy:shelf --tpinv=6,Cy:shelf --inv=5,supplies --tpinv=8,Hal:locker --tpinv=8,Cy:locker --tpinv=9,Cy:locker \
  --inv=10,quick:bp:0 --inv=10.5,quick:bp:5 --inv=11,move:bp:1:st:3:4 --inv=12,state --sinv=13,Cy > "$OUT/m8h_H1.log" 2>&1 &
sleep 2
$C --tag=C --quitat=18 --inv=5,supplies --inv=9.5,quick:bp:2 --inv=10.5,state > "$OUT/m8h_C1.log" 2>&1
wait
$H --tag=H --quitat=8 --tpinv=3,Hal:locker --inv=5,state > "$OUT/m8h_H2.log" 2>&1
OUT="$OUT" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = {t: open(f'{out}/m8h_{t}.log', errors='replace').read() for t in ['H1', 'C1', 'H2']}
inv = lambda t: [json.loads(m) for m in re.findall(r'INV (\{.*\})', L[t])]
tot = lambda c: sum(s['qty'] for s in (c or {}).get('slots', []) if s)
h1, c1, h2 = inv('H1')[-1]['view'], inv('C1')[-1]['view'], inv('H2')[-1]['view']
check('Hal: test supplies' in L['H1'] and 'Cy: test supplies' in L['H1'], "the host and the client both take test bundles")
check(h1.get('st') and tot(h1['bp']) + tot(h1['st']) == 20 and tot(h1['st']) == 2 + 1 + 4, "the host's own stash opens at their footlocker; 7 items moved in (%s)" % (tot(h1.get('st')) if h1.get('st') else '-'))
check(c1.get('st') and tot(c1['st']) == 3 and h1['st'] != c1['st'], "the client has his own, separate stash (3 items)")
check(h2.get('bp') == h1['bp'] and h2.get('st') == h1['st'], "after the host restarts, the host's backpack and stash are the same")
for t in L:
    check('SCRIPT ERROR' not in L[t], f"no script errors in {t}")
print("M8 HOST: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

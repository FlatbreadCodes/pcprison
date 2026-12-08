#!/bin/bash
# Milestone 9 in host mode (a player who is also the server, "Host and play"), with a REAL
# client: the host (Hal) takes a bundle, starts a run, searches the workshop bench, takes
# everything and extracts via the laundry drain hatch; a client (Cy) joins the same run, picks
# up a floor item (and sees the bench's tag as not searched by him) and extracts via the east gate.
# Then the host restarts: both backpacks are what they carried out.
source "$(dirname "$0")/_common.sh"
P=7976
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
rm -f "$USERDIR/profiles/m9hhal.key" "$USERDIR/profiles/m9hcy.key"
H="$G --headless --path . -s $D -- --host --port=$P --world=m9host --name=Hal --player=m9hhal --loot-seed=7 --logevery=100"
C="$G --headless --path . -s $D -- --join=127.0.0.1 --port=$P --name=Cy --player=m9hcy --logevery=100"
$H --fresh --tag=H --quitat=34 --tpinv=3,Hal:shelf --inv=4,supplies --tpdeploy=6,* --inst=7,create --tpspot=9,Hal:WsBench1 \
  --raid=10,search:WsBench1 --raid=13,takeall --raid=14,state --tpspot=15,Cy:FloorCorridorW --tpext=19,Hal:DrainHatch \
  --raid=20,extract --tpext=21,Cy:EastGate --raid=25,state --inv=26,state --sraid=30,state > "$OUT/m9h_H1.log" 2>&1 &
sleep 2
$C --tag=C --quitat=28 --inst=7,join:1 --raid=10,state --raid=14,pickup:FloorCorridorW --raid=15.5,state --raid=20,extract \
  --raid=25,state --inv=25.5,state > "$OUT/m9h_C1.log" 2>&1
wait
$H --tag=H --quitat=8 --inv=5,state > "$OUT/m9h_H2.log" 2>&1
OUT="$OUT" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = {t: open(f'{out}/m9h_{t}.log', errors='replace').read() for t in ['H1', 'C1', 'H2']}
raid = lambda t: [json.loads(m) for m in re.findall(r'RAID (\{.*\})', L[t])]
inv = lambda t: [json.loads(m) for m in re.findall(r'INV (\{.*\})', L[t])]
def tot(lst):
    t = {}
    for x in lst:
        d, q = x.rsplit(' x', 1); t[d] = t.get(d, 0) + int(q)
    return t
def bp(view): return tot(["%s x%d" % (s['def'], s['qty']) for s in view['bp']['slots'] if s])
H, C = raid('H1'), raid('C1')
check("Hal deployed into #1" in L['H1'] and "Cy deployed into #1" in L['H1'], "the host starts a run; the client joins it")
check("Hal searched WsBench1" in L['H1'] and "Hal took" in L['H1'] and H and H[0]['view'].get('stacks') == [], "the host searches the bench and takes everything (the host's requests go through the same server checks)")
check(H and sum(H[0]['spots'].values()) == 35 and len(H[0]['floor']) > 0, "the host's own screen gets the run's loot state (container tags, floor items) %s" % (H[0]['spots'] if H else None))
check(C and C[0]['spots'].get('new', 0) == 35, "the client sees every container as not searched by him")
check(len(C) > 1 and 'FloorCorridorW' not in C[1]['floor'] and "Cy took" in L['H1'], "the client picks up a floor item")
check("Hal extracted from #1 via Laundry drain hatch" in L['H1'], "the host extracts via the laundry drain hatch")
check("Cy extracted from #1 via East gate" in L['H1'], "the client extracts via the east gate")
hal_carry = tot(H[0]['carry']) if H else None
check(inv('H1') and bp(inv('H1')[-1]['view']) == hal_carry and not inv('H1')[-1]['view'].get('raid'), "the host is back in the prison with what they carried")
check(inv('C1') and bp(inv('C1')[-1]['view']) == tot(C[1]['carry']), "the client is back with what he carried")
check(inv('H2') and bp(inv('H2')[-1]['view']) == hal_carry, "after the host restarts, the host's backpack is still what they carried out")
check("#1 closed" in L['H1'], "the run closes once both have left")
for t in L:
    check('SCRIPT ERROR' not in L[t], f"m9h_{t}.log: no script errors")
print("M9 HOST: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

#!/bin/bash
# Milestone 9: the reconnect window (D2) and reservations (D8), with real processes.
# The window is shortened to 10 s for the test (--raid-reconnect-seconds=10; normally 180).
#   Ann takes a supply bundle, deploys into run #1 (capacity 2 for the test) and takes the
#   workshop bench's contents; Bea joins #1. Ann's game quits mid-raid.
#   Cal tries to join #1: refused (Bea + Ann's held place = 2/2).
#   Ann starts her game again within the window: she's back in #1 with her carry.
#   Ann quits again. A second server starts; Ann tries to join it: refused (her save is
#   still held by the first server, which keeps her place). The window runs out: the run
#   is abandoned (she keeps the backpack she took in; the carry is lost) and Cal can join.
#   Ann joins the first server again: she's in the prison with her pre-raid backpack and
#   is told the run was abandoned.
source "$(dirname "$0")/_common.sh"
P=7972
P2=7973
W=m9rec
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m9rann.key" "$USERDIR/profiles/m9rbea.key" "$USERDIR/profiles/m9rcal2.key"
waitlog() { for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; echo "TIMEOUT: no '$2' in $(basename "$1")"; return 1; }
ann() { "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --name=Ann --player=m9rann --logevery=100 "$@"; }
"$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --fresh --loot-seed=3 --instance-capacity=2 --raid-reconnect-seconds=10 \
  --tag=S --quitat=75 --logevery=100 --keepat=Cal:deploy --tpinv=3,Ann:shelf --tpdeploy=7,* --tpspot=10,Ann:WsBench1 --sraid=16,state > "$OUT/m9r_S.log" 2>&1 &
sleep 2
ann --port=$P --tag=A1 --quitat=15 --inv=3,supplies --inst=7,create --raid=9,state --raid=10,search:WsBench1 \
  --raid=13,takeall --raid=14.5,state > "$OUT/m9r_A1.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Bea --player=m9rbea --tag=B --quitat=70 --logevery=100 \
  --inst=8,join:1 --inst=66,state > "$OUT/m9r_B.log" 2>&1 &
waitlog "$OUT/m9r_S.log" "Ann disconnected in #1" 40 || exit 1
# Cal tries while Ann's place is held.
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Cal --player=m9rcal2 --tag=C1 --quitat=6 --logevery=100 \
  --inst=3,join:1 --inst=5,state > "$OUT/m9r_C1.log" 2>&1
# Ann comes back within the window.
ann --port=$P --tag=A2 --quitat=6 --raid=4,state --inv=4.5,state > "$OUT/m9r_A2.log" 2>&1
waitlog "$OUT/m9r_S.log" "Ann disconnected in #1" 5
# A second server: Ann's save is still held by the first.
"$G" --headless --path . -s "$D" -- --server --port=$P2 --world=${W}2 --fresh --tag=S2 --quitat=9 --logevery=100 > "$OUT/m9r_S2.log" 2>&1 &
sleep 2
ann --port=$P2 --tag=A3 --quitat=5 > "$OUT/m9r_A3.log" 2>&1
waitlog "$OUT/m9r_S.log" "abandoned" 20
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Cal --player=m9rcal2 --tag=C2 --quitat=6 --logevery=100 \
  --inst=3,join:1 --inst=5,state > "$OUT/m9r_C2.log" 2>&1
ann --port=$P --tag=A4 --quitat=6 --raid=4,state --inv=4.5,state > "$OUT/m9r_A4.log" 2>&1
wait
OUT="$OUT" USERDIR="$USERDIR" python3 - <<'PY'
import json, os, re, sys, glob
out = os.environ['OUT']; ud = os.environ['USERDIR']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
def log(t): return open(f'{out}/m9r_{t}.log', errors='replace').read()
def raid(t): return [json.loads(m) for m in re.findall(r'RAID (\{.*\})', log(t))]
def inv(t): return [json.loads(m) for m in re.findall(r'INV (\{.*\})', log(t))]
def space(t): return [json.loads(m) for m in re.findall(r'SPACE (\{.*\})', log(t))]
def tot(lst):
    t = {}
    for x in lst:
        d, q = x.rsplit(' x', 1); t[d] = t.get(d, 0) + int(q)
    return t
def bp(view): return tot(["%s x%d" % (s['def'], s['qty']) for s in view['bp']['slots'] if s])
S = log('S')
for t in ['S', 'A1', 'A2', 'A3', 'A4', 'B', 'C1', 'C2', 'S2']:
    errs = [l for l in log(t).splitlines() if 'SCRIPT ERROR' in l or 'Parse Error' in l]
    check(not errs, f"{t}: no script errors {errs[:2]}")
a1 = raid('A1')
before = tot(a1[0]['carry']); carried = tot(a1[-1]['carry'])
check(a1[0]['in_raid'] and carried != before, "Ann deployed with her bundle and took the bench's contents %s -> %s" % (before, carried))
check("Ann disconnected in #1: their place and carry are held for 10 s" in S, "Ann's game quits mid-raid: her place and carry are held")
c1 = space('C1')
check("C1" and re.search(r"Refused Cal.*full|#1 is full|full \(2/2\)", S + log('C1')) is not None and c1 and c1[-1]['space'] == 0, "Cal can't join #1 while Ann's place is held (2/2) %s" % (c1[-1] if c1 else None))
a2 = raid('A2')
check("Ann reconnected: back in #1 with their carry" in S, "Ann starts her game again within the window: back in #1")
check(a2 and a2[0]['in_raid'] and tot(a2[0]['carry']) == carried, "she has exactly the carry she left with %s" % (a2[0]['carry'] if a2 else None))
check("Reconnected" in log('A2'), "she's told she reconnected")
check(re.search(r"(in play|held) .*(another server|elsewhere)|another server", log('S2') + log('A3'), re.I) is not None and "Ann entered" not in log('S2'), "a second server refuses Ann while the first holds her save")
check(re.search(r"Ann's raid .* abandoned \(.*\): they keep the backpack they took in", S) is not None, "the window runs out: the run is abandoned")
c2 = space('C2')
check(c2 and c2[-1]['space'] == 1, "after that, Cal can join #1 %s" % (c2[-1] if c2 else None))
a4 = inv('A4')
check(a4 and not a4[-1]['view'].get('raid') and bp(a4[-1]['view']) == before, "Ann joins again: in the prison with the backpack she took in %s" % (bp(a4[-1]['view']) if a4 else None))
check("ended before you extracted" in log('A4'), "she's told the run was abandoned")
ident = re.search(r"registered as 'Ann' \(inmate, identity (player-[0-9a-f]+)\)", S).group(1)
p = json.load(open(f'{ud}/player_profiles/{ident}.json'))
check(p['names'][-1] == 'Ann' and p['raid'] == {} and p['raid_log'][-1]['outcome'] == 'abandoned', "Ann's profile: no marker, raid_log says abandoned %s" % p['raid_log'])
check('untold' not in p['raid_log'][-1], "and it's marked as told, so she isn't told again")
sys.exit(1 if fails else 0)
PY

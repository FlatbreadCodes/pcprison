#!/bin/bash
# Milestone 9: a scavenging raid with real clients on one dedicated server (loot seed 7).
#   Ann creates run #1 with a bundle of supplies; Bea joins it; Cal joins it late.
#   Ann searches the workshop bench, takes one stack, then the rest, and forges requests.
#   Bea picks up a floor item (refused from 5 m, done next to it); Cal, joining after,
#   must see the bench searched-by-someone state only as "new" for him and the floor item gone.
#   Bea starts extracting and releases E (cancelled), starts again and walks out (cancelled),
#   then extracts via the east gate. Ann extracts via the laundry drain hatch.
# Checks: loot only from the server, per-instance state to members only, first wins,
# forged requests refused, nothing written to the profile until extraction, and the
# carry saved exactly once at extraction (raid_log entry, marker cleared).
source "$(dirname "$0")/_common.sh"
P=7971
W=m9raid
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m9ann.key" "$USERDIR/profiles/m9bea.key" "$USERDIR/profiles/m9cal.key" "$USERDIR/profiles/m9dee.key"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --fresh --loot-seed=7 --tag=S --quitat=50 --logevery=100 \
  --tpinv=3,Ann:shelf --tpdeploy=7,* \
  --sraid=11,state --tpspot=11.5,Ann:WsBench1 --tpspot=11.5,Bea:FloorCorridorW:far \
  --sraid=17,container:1:WsBench1 --tpspot=20,Bea:FloorCorridorW --tpspot=26,Ann:WsBench1:far \
  --tpdeploy=22,Dee --tpdeploy=24,Cal --tpext=27,Dee:EastGate --sraid=27.5,state --tpext=28,Bea:EastGate --tpspot=33,Bea:Crate1 --tpext=35,Bea:EastGate \
  --tpext=36,Ann:DrainHatch --sraid=38,state --sraid=45,state > "$OUT/m9_S.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Ann --player=m9ann --tag=A --quitat=46 --logevery=100 \
  --inv=3,supplies --inv=5,state --inst=7,create --raid=9,state --raid=10.5,search:WsBench1 --raid=11,state \
  --raid=13.5,state --raid=14,take:0 --raid=15,state --raid=16,forge:replay:1 --raid=17,takeall --raid=18,state \
  --raid=19,forge:take:WsBench2:0 --raid=19.5,search:WsBench2 --raid=20,forge:types --raid=20.5,forge:slot \
  --raid=21,forge:takeuid --inv=21.5,supplies --inv=22,discard:0 --raid=22.5,forge:pickup:FloorCorridorE \
  --raid=25,state --raid=26,forge:flood:WsBench1 --raid=31,state --inv=31.5,state \
  --raid=34.5,extract --raid=35.5,extract --raid=39,state --raid=40.5,extract --inv=40,state > "$OUT/m9_A.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Bea --player=m9bea --tag=B --quitat=46 --logevery=100 \
  --inst=8,join:1 --raid=10,state --raid=11,pickup:FloorCorridorW --raid=12,state --raid=19,pickup:FloorCorridorW \
  --raid=20,state --raid=21,pickup:FloorCorridorW --raid=27,extract --raid=28,release --raid=28.5,state \
  --raid=30,extract --raid=32,state --raid=33.5,extract --raid=37.5,state --inv=38,state > "$OUT/m9_B.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Cal --player=m9cal --tag=C --quitat=40 --logevery=100 \
  --inst=23,join:1 --raid=25,state --inst=25.5,state > "$OUT/m9_C.log" 2>&1 &
# Dee starts a second run: its own loot, nothing taken in run #1 shows there.
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dee --player=m9dee --tag=E --quitat=46 --logevery=100 \
  --inst=23,create --raid=25,state --raid=28.5,extract > "$OUT/m9_E.log" 2>&1 &
# Mid-raid (after Ann's takes, before any extraction): copy the profile files as they are on disk.
rm -rf "$OUT/m9_mid"; mkdir -p "$OUT/m9_mid"
( sleep 27; for id in $(grep -aho 'player-[0-9a-f]*: lease taken' "$OUT/m9_S.log" | cut -d: -f1); do cp "$USERDIR/player_profiles/$id.json" "$OUT/m9_mid/"; done ) &
wait
OUT="$OUT" USERDIR="$USERDIR" W="$W" python3 - <<'PY'
import json, os, re, sys, glob
out = os.environ['OUT']; ud = os.environ['USERDIR']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = {t: open(f'{out}/m9_{t}.log', errors='replace').read() for t in 'SABCE'}
S = L['S']
def raid(t): return [json.loads(m) for m in re.findall(r'RAID (\{.*\})', L[t])]
def inv(t): return [json.loads(m) for m in re.findall(r'INV (\{.*\})', L[t])]
def sraid(): return [json.loads(m) for m in re.findall(r'SRAID (\{.*\})', S)]
A, B, C = raid('A'), raid('B'), raid('C')
print("A states:", len(A), "B:", len(B), "C:", len(C))
for t in 'SABCE':
    errs = [l for l in L[t].splitlines() if 'SCRIPT ERROR' in l or 'Parse Error' in l]
    check(not errs, f"{t}: no script errors {errs[:2]}")
check("#1 loot: seed 7001" in S, "run #1's loot is made by the server from seed 7*1000+1")
st0 = sraid()[0]
check(st0['loot']['1']['containers'] == 35, "35 containers in run #1 (%s)" % st0['loot']['1']['containers'])
check(A[0]['in_raid'] and len(A[0]['carry']) > 0 and A[0]['spots'].get('new', 0) == 35, "Ann is in the raid, carrying her bundle; every container shows as not searched %s" % A[0]['spots'])
# Searching
check(A[1]['searching'] == 'WsBench1', "Ann's search of the bench is running (timed on the server) %s" % A[1])
check(A[2]['view'].get('spot') == 'WsBench1' and len(A[2]['view']['stacks']) > 0, "after its time the bench opens with its items %s" % A[2]['view'])
bench = A[2]['view']['stacks']
def tot(lst):
    t = {}
    for x in lst:
        d, q = x.rsplit(' x', 1); t[d] = t.get(d, 0) + int(q)
    return t
def add(a, b):
    r = dict(a)
    for k, v in b.items(): r[k] = r.get(k, 0) + v
    return r
check(tot(A[3]['carry']) == add(tot(A[0]['carry']), tot(bench[:1])) and A[3]['view']['stacks'] == bench[1:], "Take moves the first stack of the bench into the carry %s" % A[3]['carry'])
check("already handled" in S, "a replayed take (same request number) is refused")
check(A[4]['view']['stacks'] == [] and tot(A[4]['carry']) == add(tot(A[0]['carry']), tot(bench)), "the rest of the bench ends up in the carry; nothing is duplicated %s" % A[4]['carry'])
check("take from WsBench2 without it open" in S, "taking from a container that wasn't searched is refused")
check("Get closer to search that" in S, "searching from across the room is refused")
check("Malformed request" in S, "wrong types / made-up slots and ids are refused")
check(re.search(r"Refused Ann \(#\d+\): Go to the test supply shelf", S) is not None and "Refused Ann (#3): Hand items back" in S, "the prison shelf (supplies, hand back) is refused in a raid")
check("pick up FloorCorridorE from too far away" in S, "a pickup from far away is refused")
check("Too many requests" in S, "a flood of requests is rate-limited")
# Bea: pickup far, then near, then again (gone)
check("pick up FloorCorridorW from too far away" in S, "Bea's pickup from 5 m is refused")
check(len(B[2]['carry']) == len(B[1]['carry']) + 1 and 'FloorCorridorW' not in B[2]['floor'], "Bea picks up the corridor item next to it; it's gone for her")
check("Someone already took that" in S, "a second pickup of the same item is refused (first wins)")
check(B[0]['spots'].get('new', 0) == 35, "Bea sees all containers as not searched by her (the tags are per player)")
# Cal joins late
check(C and 'FloorCorridorW' not in C[0]['floor'] and len(C[0]['floor']) == len(A[0]['floor']) - 1, "Cal, joining late, gets the current loot: the corridor item is gone %s" % (C[0]['floor'] if C else None))
# A second run: its own loot, isolated from run #1
E = raid('E')
st2 = [x for x in sraid() if '2' in x['loot']]
check("#2 loot: seed 7002" in S and E and E[0]['in_raid'] and sum(E[0]['spots'].values()) == 35 and E[0]['spots'].get('new', 0) == 35, "Dee's run #2 has its own loot (seed 7002); all its containers unsearched")
check(E and st2 and sorted(E[0]['floor']) == sorted(st2[0]['loot']['2']['floor']) and E[0]['floor'] != C[0]['floor'], "Dee sees run #2's floor items, not run #1's %s" % (E[0]['floor'] if E else None))
check(st2 and not set(st2[0]['loot']['1']['uids']) & set(st2[0]['loot']['2']['uids']), "no item id is in both runs")
check("Dee extracted from #2 via East gate" in S and "#2 closed" in S, "Dee extracts from run #2; it closes")
# The view closes when Ann walks away
check(A[5]['view'] == {}, "Ann's open container closes when she walks away %s" % A[5]['view'])
# Nothing written to the profile mid-raid
check(inv('A')[1]['view'].get('raid') and len([s for s in inv('A')[1]['view']['bp']['slots'] if s]) == len(A[4]['carry']), "the inventory view shows the carry while in a raid")
# Extraction: Bea cancels by releasing E, then by leaving the zone, then extracts
check("Extraction cancelled" in L['B'], "Bea's extraction is cancelled when she releases E")
check("Bea left the extraction point: cancelled" in S, "Bea's extraction is cancelled when she leaves the zone")
check("Bea extracted from #1 via East gate" in S, "Bea extracts via the east gate")
check("Ann extracted from #1 via Laundry drain hatch" in S, "Ann extracts via the laundry drain hatch")
check(not raid('A')[-1]['in_raid'], "Ann is back in the prison, out of the raid")
final_bp = [s for s in inv('A')[-1]['view']['bp']['slots'] if s]
check(tot(["%s x%d" % (x['def'], x['qty']) for x in final_bp]) == tot(A[4]['carry']), "Ann's backpack in the prison holds exactly what she carried out")
# Profiles on disk: mid-raid unchanged (marker set, the pre-raid backpack); after, the carry and a raid_log entry
ids = re.findall(r'(player-[0-9a-f]+): lease taken', S)
def prof(path): return json.load(open(path))
def bp_tot(p): return {k: v for k, v in tot(["%s x%d" % (x['def'], x['qty']) for x in p['inventory']['backpack']['slots'] if x]).items()}
mid = {prof(f)['names'][-1]: prof(f) for f in glob.glob(f'{out}/m9_mid/player-*.json')}
end = {prof(f'{ud}/player_profiles/{i}.json')['names'][-1]: prof(f'{ud}/player_profiles/{i}.json') for i in ids}
check('Ann' in mid and mid['Ann']['raid'].get('raid_id', '').endswith('-i1-r1') and mid['Ann']['raid_log'] == [], "mid-raid, Ann's profile on disk has her raid marker and no raid_log entry yet")
check('Ann' in mid and bp_tot(mid['Ann']) == tot(A[0]['carry']), "mid-raid, Ann's saved backpack is still the one she took in (loot is not saved until extraction)")
check(end['Ann']['raid'] == {} and end['Ann']['raid_log'][-1]['outcome'] == 'extracted' and len(end['Ann']['raid_log']) == 1, "after extracting: no marker, one raid_log entry 'extracted' %s" % end['Ann']['raid_log'])
fb = [x for x in end['Ann']['inventory']['backpack']['slots'] if x]
check(bp_tot(end['Ann']) == tot(A[4]['carry']) and len({x['uid'] for x in fb}) == len(fb), "Ann's saved backpack is exactly the carry, every item id once")
check(end['Bea']['raid'] == {} and bp_tot(end['Bea']) == {'metal_scrap': 2}, "Bea's saved backpack is her pickup")
cal_raid = sraid()[-1]['sessions'].get('Cal', {}).get('raid_id')
check(cal_raid and end['Cal']['raid'].get('raid_id') == cal_raid, "Cal, disconnected in the raid, still has his raid marker (resumable) %s" % cal_raid)
st = sraid()[-1]
check(list(st['sessions']) == ['Cal'] and st['sessions']['Cal']['away'], "only Cal's session is left, held for his return %s" % st['sessions'])
check("Cal disconnected in #1: their place and carry are held for 180 s" in S, "Cal's place is held for 3 minutes")
check("#1 closed" not in S, "the run stays open while Cal can still come back (his reservation)")
sys.exit(1 if fails else 0)
PY

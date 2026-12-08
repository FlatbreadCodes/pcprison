#!/bin/bash
# Milestone 9: crash safety of raids, with REAL server processes stopped dead (no clean
# shutdown, no saving) and a real client (Ann).
# Setup: Ann takes a supply bundle (her pre-raid backpack). Then, per case, a server
# starts; Ann deploys into run #1, searches the workshop bench and takes everything
# (her carry), and then either extracts via the east gate or quits (her place is held
# for 3 s for the test). The server dies at the case's point. A normal server starts
# (after the lease expires) and Ann joins again. Every time her saved backpack must be
# EITHER her pre-raid backpack (run abandoned: she's told, raid_log says so) OR exactly
# her carry (extracted), each item id once, never anything in between or both.
source "$(dirname "$0")/_common.sh"
P=7974
W=m9crash
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m9cann.key"
srv() { exec "$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --lease-seconds=4 --loot-seed=5 --raid-reconnect-seconds=3 --logevery=100 "$@"; }
cli() { exec "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Ann --player=m9cann --logevery=100 "$@"; }
waitlog() { for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; echo "TIMEOUT: no '$2' in $(basename "$1")"; return 1; }
# Setup: one bundle.
srv --fresh --tag=S0 --quitat=30 --keepat=Ann:shelf > "$OUT/m9c_S0.log" 2>&1 & S=$!
waitlog "$OUT/m9c_S0.log" "Server started" 20
( cli --tag=A0 --quitat=8 --inv=4,supplies --inv=6,state > "$OUT/m9c_A0.log" 2>&1 )
kill -INT $S; wait $S
ID=$(grep -aho "player-[0-9a-f]*: lease taken" "$OUT/m9c_S0.log" | head -1 | cut -d: -f1)
echo "Ann is $ID"
# point | what Ann does (x = extract, q = quit in the raid) | name
CASES=(
  "kill|x|the server is killed mid-raid, after she took the bench's contents"
  "extract_before_write|x|crash at extraction, before the save"
  "write_after_tmp:player_profiles@3|x|crash at extraction, the new profile half-written (.tmp)"
  "write_after_bak:player_profiles@3|x|crash at extraction, the old profile moved aside (.bak), the new one not in place"
  "extract_after_write|x|crash at extraction, right after the save, before she's back in the prison"
  "abandon_before_write|q|she quits; the window runs out; crash before the abandonment is saved"
  "abandon_after_write|q|she quits; the window runs out; crash right after the abandonment is saved"
)
i=0
for c in "${CASES[@]}"; do
	i=$((i + 1))
	IFS='|' read -r point what name <<< "$c"
	echo "=== case $i: $name ($point)"
	arm=(); [ "$point" != kill ] && arm=(--test-crash-at="$point")
	srv --tag=X$i --quitat=60 --keepat=Ann:deploy --tpspot=6,Ann:WsBench1 --tpext=14,Ann:EastGate "${arm[@]}" > "$OUT/m9c_X$i.log" 2>&1 & S=$!
	waitlog "$OUT/m9c_X$i.log" "Server started" 20
	if [ "$what" = x ]; then
		cli --tag=B$i --quitat=40 --inst=3,create --raid=9,search:WsBench1 --raid=12.5,takeall --raid=13.5,state --raid=17,extract > "$OUT/m9c_B$i.log" 2>&1 & C=$!
	else
		cli --tag=B$i --quitat=15 --inst=3,create --raid=9,search:WsBench1 --raid=12.5,takeall --raid=13.5,state > "$OUT/m9c_B$i.log" 2>&1 & C=$!
	fi
	if [ "$point" = kill ]; then
		waitlog "$OUT/m9c_B$i.log" "RAID" 30; kill -KILL $S
	else
		waitlog "$OUT/m9c_X$i.log" "CRASH at" 30
	fi
	wait $S 2>/dev/null; echo "server exit code: $?"
	kill $C 2>/dev/null; wait $C 2>/dev/null
	ls "$USERDIR/player_profiles/" | grep "$ID" | tr '\n' ' ' | sed 's/^/profile files after the crash: /'; echo
	sleep 5   # the crashed server's lease (4 s) expires
	srv --tag=R$i --quitat=40 > "$OUT/m9c_R$i.log" 2>&1 & S=$!
	waitlog "$OUT/m9c_R$i.log" "Server started" 20
	( cli --tag=V$i --quitat=7 --inv=5,state > "$OUT/m9c_V$i.log" 2>&1 )
	kill -INT $S; wait $S 2>/dev/null
	cp "$USERDIR/player_profiles/$ID.json" "$OUT/m9c_profile_$i.json"
done
OUT="$OUT" N=$i ID="$ID" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; n = int(os.environ['N'])
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
def log(t): return open(f'{out}/m9c_{t}.log', errors='replace').read()
def inv(t): return [json.loads(m) for m in re.findall(r'INV (\{.*\})', log(t))]
def raid(t): return [json.loads(m) for m in re.findall(r'RAID (\{.*\})', log(t))]
def tot(lst):
    t = {}
    for x in lst:
        d, q = x.rsplit(' x', 1); t[d] = t.get(d, 0) + int(q)
    return t
def stacks(c): return [s for s in c.get('slots', []) if s]
def ctot(c): return tot(["%s x%d" % (s['def'], s['qty']) for s in stacks(c)])
first = ctot(inv('A0')[-1]['view']['bp'])
print("first pre-raid backpack:", first)
expect = {1: 'abandoned', 2: 'abandoned', 3: 'either', 4: 'either', 5: 'extracted', 6: 'abandoned', 7: 'abandoned'}
for i in range(1, n + 1):
    X, V = log(f'X{i}'), log(f'V{i}')
    # Her pre-raid backpack this time: what the last case left her (an extraction adds to it).
    pre = first if i == 1 else ctot(inv(f'V{i-1}')[-1]['view']['bp'])
    b = raid(f'B{i}')
    carry = tot(b[-1]['carry']) if b else {}
    check(b and carry != pre, f"case {i}: Ann carried the bench's contents too {carry}")
    if i in (2, 3, 4, 5):
        x = X.find("Ann is extracting"); c = X.find("CRASH at")
        check(0 <= x < c, f"case {i}: the crash came during the extraction")
    if i in (6, 7):
        check(X.find("Ann disconnected in #1") < X.find("CRASH at"), f"case {i}: the crash came after her place was held and ran out")
    v = inv(f'V{i}')
    p = json.load(open(f'{out}/m9c_profile_{i}.json'))
    bp = v[-1]['view']['bp'] if v else {}
    saved = ctot(p['inventory']['backpack'])
    outcome = p['raid_log'][-1]['outcome'] if p['raid_log'] else None
    got = 'extracted' if saved == carry and outcome == 'extracted' else ('abandoned' if saved == pre and outcome == 'abandoned' else 'BROKEN')
    ok = got != 'BROKEN' and (expect[i] == 'either' or got == expect[i])
    check(ok, f"case {i}: after a restart her saved backpack is {'her carry (extracted)' if got == 'extracted' else 'her pre-raid backpack (abandoned)' if got == 'abandoned' else 'NEITHER: ' + str(saved)} (expected {expect[i]})")
    print(f"     case {i} outcome: {got}")
    check(v and ctot(bp) == saved and not v[-1]['view'].get('raid'), f"case {i}: in game she's in the prison with that backpack")
    check(p['raid'] == {}, f"case {i}: no raid marker left")
    uids = [s['uid'] for s in stacks(p['inventory']['backpack'])]
    check(len(uids) == len(set(uids)), f"case {i}: every item id once")
    if got == 'abandoned':
        check("ended before you extracted" in V, f"case {i}: she's told the run ended without extraction")
    check(not [l for l in (X + V + log(f'R{i}')).splitlines() if 'SCRIPT ERROR' in l], f"case {i}: no script errors")
sys.exit(1 if fails else 0)
PY

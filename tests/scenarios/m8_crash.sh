#!/bin/bash
# Milestone 8: crash safety of inventory saves, with REAL server processes that are
# stopped dead (CrashPoints: the process kills itself, no clean shutdown, no saving)
# at a chosen point inside a save, and a real client (Ann).
# Setup: Ann takes two test bundles (40 items). Then, for each crash point, a server
# armed to crash there starts; Ann joins at her footlocker and makes one change; the
# server dies in the middle of saving it. A normal server then starts (after her lease
# expires) and Ann joins again. Every time, her backpack + stash must hold exactly the
# same 40 items, each item id exactly once, and the change must be either fully done
# or not done at all (as expected for that point). The files are checked too.
source "$(dirname "$0")/_common.sh"
P=7898
W=m8crash
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m8cann.key"
# (exec: so $! is the game process itself, for kill; foreground calls run in a subshell)
srv() { exec "$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --lease-seconds=4 --logevery=100 "$@"; }
cli() { exec "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Ann --player=m8cann --logevery=100 "$@"; }
waitlog() { for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; echo "TIMEOUT: no '$2' in $(basename "$1")"; return 1; }
# Setup: two bundles.
srv --fresh --tag=S0 --quitat=30 --keepat=Ann:shelf > "$OUT/m8c_S0.log" 2>&1 & S=$!
waitlog "$OUT/m8c_S0.log" "Server started" 20
( cli --tag=A0 --quitat=12 --inv=4,supplies --inv=8,supplies --inv=10,state > "$OUT/m8c_A0.log" 2>&1 )
kill -INT $S; wait $S
ID=$(grep -aho "player-[0-9a-f]*: lease taken" "$OUT/m8c_S0.log" | head -1 | cut -d: -f1)
echo "Ann is $ID"
# point | Ann's change | name
CASES=(
  "write_after_bak:player_profiles@2|move:bp:1:bp:9:5|split in the backpack, crash while its profile is half-written"
  "write_after_tmp:journal|quick:bp:0|transfer, crash before the journal is complete"
  "txn_after_journal|quick:bp:0|transfer, crash right after the journal"
  "write_after_bak:player_profiles@2|quick:bp:1|transfer, crash while the profile is half-written"
  "txn_after_profile|quick:bp:2|transfer, crash after the backpack is saved, before the stash"
  "write_after_bak:$W.stashes|quick:bp:3|transfer, crash while the stash is half-written"
  "txn_after_stash|quick:bp:4|transfer, crash after both are saved, before the journal is removed"
  "write_after_tmp:journal|quick:st:0|transfer back to the backpack, crash before the journal is complete"
  "txn_after_profile|quick:st:0|transfer back to the backpack, crash after the backpack is saved"
)
i=0
for c in "${CASES[@]}"; do
	i=$((i + 1))
	IFS='|' read -r point change name <<< "$c"
	echo "=== case $i: $name ($point)"
	srv --tag=X$i --quitat=60 --keepat=Ann:locker --test-crash-at="$point" > "$OUT/m8c_X$i.log" 2>&1 & S=$!
	waitlog "$OUT/m8c_X$i.log" "Server started" 20
	cli --tag=B$i --quitat=12 --inv=3,state --inv=6,$change > "$OUT/m8c_B$i.log" 2>&1 & C=$!
	waitlog "$OUT/m8c_X$i.log" "CRASH at" 25
	wait $S 2>/dev/null; echo "server exit code: $?"
	kill $C 2>/dev/null; wait $C 2>/dev/null
	ls -la "$USERDIR/player_profiles/journal/" 2>/dev/null | grep -c "$ID" | sed 's/^/journal files after the crash: /'
	find "$USERDIR/player_profiles/journal" "$USERDIR/player_profiles" "$USERDIR/saves/$W.stashes" -maxdepth 1 -name "$ID*" 2>/dev/null | sed "s|$USERDIR/||" > "$OUT/m8c_files_$i.txt"
	sleep 5   # the crashed server's lease (4 s) expires
	srv --tag=R$i --quitat=40 --keepat=Ann:locker > "$OUT/m8c_R$i.log" 2>&1 & S=$!
	waitlog "$OUT/m8c_R$i.log" "Server started" 20
	( cli --tag=V$i --quitat=8 --inv=5,state > "$OUT/m8c_V$i.log" 2>&1 )
	kill -INT $S; wait $S 2>/dev/null
done
OUT="$OUT" N=$i ID="$ID" USERDIR="$USERDIR" W="$W" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; n = int(os.environ['N']); ident = os.environ['ID']; ud = os.environ['USERDIR']; W = os.environ['W']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
def log(t): return open(f'{out}/m8c_{t}.log', errors='replace').read()
def inv(t): return [json.loads(m) for m in re.findall(r'INV (\{.*\})', log(t))]
stacks = lambda c: [s for s in (c or {}).get('slots', []) if s]
def totals(*cs):
    t = {}
    for c in cs:
        for s in stacks(c): t[s['def']] = t.get(s['def'], 0) + s['qty']
    return t
uids = lambda *cs: [s['uid'] for c in cs for s in stacks(c)]
start = inv('A0')[-1]['view']
given = totals(start['bp'])
check(sum(given.values()) == 40, "setup: Ann has two bundles (40 items) in her backpack: %s" % given)
expect_done = {1: False, 2: False, 3: True, 4: True, 5: True, 6: True, 7: True, 8: False, 9: True}
cases = [l for l in open(os.path.join(os.path.dirname(os.path.abspath('tests/scenarios/m8_crash.sh')), 'm8_crash.sh')).read().split('CASES=(')[1].split(')\n')[0].strip().splitlines()]
for i in range(1, n + 1):
    point, change, name = cases[i - 1].strip().strip('"').split('|')
    point = point.replace('$W', W)
    X = log(f'X{i}'); R = log(f'R{i}')
    before = inv(f'B{i}')[0]['view']
    after = inv(f'V{i}')[-1]['view']
    b_bp, b_st, a_bp, a_st = before.get('bp'), before.get('st'), after.get('bp'), after.get('st')
    crashed = 'CRASH at %s' % point.split('@')[0] in X
    check(crashed, f"case {i}: the server died at {point} ({name})")
    check(totals(a_bp, a_st) == given, f"case {i}: after restarting, backpack + stash still hold exactly the 40 items: {totals(a_bp, a_st)}")
    u = uids(a_bp, a_st)
    check(len(u) == len(set(u)), f"case {i}: no item id appears twice")
    kind, *rest = change.split(':')
    src = rest[0]; slot = int(rest[1])
    moved_uid = (b_bp if src == 'bp' else b_st)['slots'][slot]['uid']
    if kind == 'quick':
        dst = a_st if src == 'bp' else a_bp
        srcc = a_bp if src == 'bp' else a_st
        done = moved_uid in uids(dst) and moved_uid not in uids(srcc)
        not_done = moved_uid in uids(srcc) and moved_uid not in uids(dst)
        check((done if expect_done[i] else not_done), f"case {i}: the transfer is {'fully done' if expect_done[i] else 'not done at all'} ({'in the ' + ('stash' if done == (src == 'bp') else 'backpack')})")
    else:
        same = sorted(u) == sorted(uids(b_bp, b_st))
        check(same == (not expect_done[i]), f"case {i}: the split was {'done' if not same else 'not done (the half-written save fell back to the last good one)'}")
    if expect_done[i] and kind == 'quick' and point not in ('write_after_tmp:journal',):
        check('finished transfer' in R, f"case {i}: on rejoining, the server finished the interrupted transfer from its journal: " + (re.search(r'finished transfer [^\n]*', R).group(0) if 'finished transfer' in R else 'no'))
    check(not os.path.exists(f'{ud}/player_profiles/journal/{ident}.json'), f"case {i}: no journal left after recovery")
    check('SCRIPT ERROR' not in X + R + log(f'V{i}'), f"case {i}: no script errors")
p = json.load(open(f'{ud}/player_profiles/{ident}.json'))
s = json.load(open(f'{ud}/saves/{W}.stashes/{ident}.json'))
check(totals(p['inventory']['backpack'], s['stash']) == given, "the files on disk hold the 40 items too")
print("M8 CRASH: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

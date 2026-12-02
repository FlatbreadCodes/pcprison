#!/bin/bash
# Milestone 8: the player lease, with two REAL server processes on one machine (they
# share the profile folder, like two servers would) and real clients, all using
# Ann's one player key (so one identity). Leases last 8 s here (--lease-seconds=8)
# instead of 60, so expiry can be tested quickly. Each step waits for the log line
# that shows the previous one happened.
#   1. Ann plays on server A; the same Ann trying server B is refused.
#   2. Ann leaves A cleanly; she can join B at once (the lease was released) and takes items.
#   3. Server B is killed (kill -9, no clean shutdown) while Ann is on it. She joins A
#      straight away: A sees B's server process is gone (its pid is in the lease) and
#      takes the lease over at once; the items she took on B are there.
#   4. Server A freezes (SIGSTOP) with Ann on it. Its lease expires; Ann joins a new
#      server B and takes more items there. A wakes up (SIGCONT): it must not write
#      anything for Ann (its lease is gone), so her profile keeps B's newer items.
source "$(dirname "$0")/_common.sh"
PA=7895; PB=7896
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m8lann.key"
srv() { exec "$G" --headless --path . -s "$D" -- --server --lease-seconds=8 --logevery=100 --keepat=Ann:shelf "$@"; }
cli() { exec "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --name=Ann --player=m8lann --logevery=100 "$@"; }
waitlog() {  # file, text, seconds
	for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done
	echo "TIMEOUT: no '$2' in $(basename "$1") after $3 s"; return 1
}
note() { echo "$(date +%T) $*"; }
srv --port=$PA --world=m8la --fresh --tag=SA --quitat=400 > "$OUT/m8l_SA.log" 2>&1 & SA=$!
srv --port=$PB --world=m8lb --fresh --tag=SB --quitat=400 > "$OUT/m8l_SB.log" 2>&1 & SB=$!
waitlog "$OUT/m8l_SA.log" "Server started" 20; waitlog "$OUT/m8l_SB.log" "Server started" 20
cli --port=$PA --tag=A1 --quitat=40 > "$OUT/m8l_A1.log" 2>&1 & A1=$!
waitlog "$OUT/m8l_SA.log" "lease taken by this server" 20 && note "1. Ann is on server A"
cli --port=$PB --tag=A2 --quitat=6 > "$OUT/m8l_A2.log" 2>&1 & A2=$!
waitlog "$OUT/m8l_A2.log" "Session ended" 20; wait $A2; note "1. the same Ann tried server B"
kill -INT $A1; wait $A1 2>/dev/null
waitlog "$OUT/m8l_SA.log" "lease released" 20 && note "2. Ann left A"
cli --port=$PB --tag=A3 --quitat=200 --inv=6,supplies --inv=8,state > "$OUT/m8l_A3.log" 2>&1 & A3=$!
waitlog "$OUT/m8l_SB.log" "Ann: test supplies" 30 && note "2. Ann is on B and took items"
sleep 1
kill -9 $SB; note "3. KILLED server B (kill -9) with Ann on it"
kill $A3 2>/dev/null; wait $A3 2>/dev/null
cli --port=$PA --tag=A5 --quitat=400 --inv=4,state > "$OUT/m8l_A5.log" 2>&1 & A5=$!
waitlog "$OUT/m8l_A5.log" '\] INV ' 30 && note "3. Ann joined A straight away"
srv --port=$PB --world=m8lb --tag=SB2 --quitat=400 > "$OUT/m8l_SB2.log" 2>&1 & SB2=$!
waitlog "$OUT/m8l_SB2.log" "Server started" 20
kill -STOP $SA; note "4. FROZE server A (SIGSTOP) with Ann on it"
sleep 11
cli --port=$PB --tag=A6 --quitat=200 --inv=6,supplies --inv=8,state > "$OUT/m8l_A6.log" 2>&1 & A6=$!
waitlog "$OUT/m8l_SB2.log" "Ann: test supplies" 30 && note "4. Ann is on the new B and took more items"
sleep 1
kill -INT $A6; wait $A6 2>/dev/null
waitlog "$OUT/m8l_SB2.log" "lease released" 20 && note "4. Ann left B"
ID=$(grep -aho "player-[0-9a-f]*: lease taken" "$OUT/m8l_SA.log" | head -1 | cut -d: -f1)
cp "$USERDIR/player_profiles/$ID.json" "$OUT/m8l_profile_before_A_wakes.json"
kill -CONT $SA; note "4. WOKE server A (SIGCONT)"
waitlog "$OUT/m8l_SA.log" "lease lost" 30 && note "4. A noticed it lost the lease"
sleep 3
kill -INT $A5 2>/dev/null; wait $A5 2>/dev/null
sleep 2
kill -INT $SA $SB2 2>/dev/null; sleep 3; kill $SA $SB2 2>/dev/null
wait 2>/dev/null
cp "$USERDIR/player_profiles/$ID.json" "$OUT/m8l_profile_end.json"
OUT="$OUT" ID="$ID" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; ident = os.environ['ID']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = {t: open(f'{out}/m8l_{t}.log', errors='replace').read() for t in ['SA', 'SB', 'SB2', 'A1', 'A2', 'A3', 'A5', 'A6']}
inv = lambda t: [json.loads(m) for m in re.findall(r'INV (\{.*\})', L[t])]
tot = lambda c: sum(s['qty'] for s in (c or {}).get('slots', []) if s)
check(ident.startswith('player-'), "Ann's identity: %s" % ident)
check('%s: lease taken by this server (epoch 1)' % ident in L['SA'] and 'Joined the server' in L['A1'], "1. Ann joins server A and takes her lease (epoch 1)")
check('Refused %s: this character is in play on another server' % ident in L['SB'] and 'in play on another server' in L['A2'] and 'Joined the server' not in L['A2'],
      "14. the same Ann trying server B while she's on A is refused: 'in play on another server'")
check(re.search(r'%s: lease released' % ident, L['SA']) is not None, "2. when Ann leaves A cleanly, A releases her lease")
check('%s: lease taken by this server (epoch 2)' % ident in L['SB'] and 'Took 2 Bandages' in L['A3'], "2. she can then join B straight away (epoch 2), and takes a test bundle there")
check(re.search(r"server \w+ held the lease but its process \(pid \d+\) is no longer running; taken over at once as epoch 3", L['SA']) is not None and 'Joined the server' in L['A5'],
      "15. B is killed with Ann on it: she joins A straight away; A sees B's process is gone and takes the lease over at once (epoch 3)")
a5 = inv('A5')
check(a5 and tot(a5[-1]['view'].get('bp')) == 20, "15. the items she took on B before it was killed are in her backpack on A (%s of 20)" % (tot(a5[-1]['view'].get('bp')) if a5 else '?'))
check(re.search(r"the lease of server \w+ had expired \(it stopped without releasing it\); taken over as epoch 4", L['SB2']) is not None and 'Took ' in L['A6'],
      "15. while A is frozen its lease expires; Ann joins the new B, which takes it over (epoch 4), and takes more items")
before = json.load(open(f'{out}/m8l_profile_before_A_wakes.json'))
end = json.load(open(f'{out}/m8l_profile_end.json'))
check(tot(before['inventory']['backpack']) == 40 and before['lease_epoch'] == 4, "B saved her backpack with both bundles (40 items) under epoch 4")
check('lease lost' in L['SA'] and 'Nothing more is saved for them here' in L['SA'], "15. when A wakes up it finds its lease gone ('lease lost') and stops saving for Ann")
check(end == before, "15. after A wakes up, kicks Ann's old connection and shuts down, her profile is exactly what B wrote: the stale server overwrote nothing")
for t in L:
    check('SCRIPT ERROR' not in L[t], f"no script errors in {t}")
print("M8 LEASES: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

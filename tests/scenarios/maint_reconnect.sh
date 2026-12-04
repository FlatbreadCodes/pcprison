#!/bin/bash
# Maintenance fix P1: reconnecting with the same player key, with REAL clients on one
# dedicated server. Every client uses Ann's one player key (so one identity); each
# connection has its own name (Ann1, Ann2, ...) so the logs can tell them apart.
#   setup  Ann takes a test bundle and puts two stacks in her cell stash.
#   (a)    Ann1's game is killed (kill -9: the server isn't told). Ann2 connects at once,
#          long before ENet's timeout: the old connection doesn't answer, so the server
#          hands the player over. Ann2 has Ann's identity, backpack and stash.
#   (b)    the same, timed: it happens well inside the server's normal disconnect timeout.
#   (c)    Ann2 is killed; we wait until the server notices by itself (ENet timeout);
#          Ann3 then joins normally.
#   (d)    Ann4 connects while Ann3 is really playing: Ann3 answers, so Ann4 gets a
#          session-only identity (no saved inventory) and Ann3 is untouched.
#   (e)    Ann3's network is cut (iptables) while her game keeps running; she sends a
#          backpack move that can't arrive. Ann5 connects; Ann3 can't answer, so Ann5
#          takes over. The network comes back: Ann3's delayed move must change nothing.
#   end    the backpack and stash files hold exactly the setup's items.
# Needs root for iptables (step e); without it, (e) is skipped and says so.
source "$(dirname "$0")/_common.sh"
P=7881
W=rctest
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/rcann.key" "$OUT"/rc_* 2>/dev/null
mkdir -p "$OUT"
srv() { exec "$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --logevery=100 "$@"; }
cli() { exec "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --player=rcann --logevery=100 "$@"; }
waitlog() { for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; echo "TIMEOUT: no '$2' in $(basename "$1") after $3 s"; return 1; }
now() { date +%s.%N; }
note() { echo "$(date +%T) $*"; }
udp_port() { lsof -a -p "$1" -iUDP -nP 2>/dev/null | awk 'NR>1 {split($9, a, ":"); print a[length(a)]; exit}'; }
# --- setup: a bundle, two stacks into the stash
srv --fresh --tag=S0 --quitat=30 --keepat=Ann0:shelf > "$OUT/rc_S0.log" 2>&1 & S=$!
waitlog "$OUT/rc_S0.log" "Server started" 20
( cli --name=Ann0 --tag=C0 --quitat=8 --inv=4,supplies --inv=6,state > "$OUT/rc_C0.log" 2>&1 )
kill -INT $S; wait $S
srv --tag=S1 --quitat=30 --keepat=Ann0:locker > "$OUT/rc_S1.log" 2>&1 & S=$!
waitlog "$OUT/rc_S1.log" "Server started" 20
( cli --name=Ann0 --tag=C1 --quitat=9 --inv=4,quick:bp:0 --inv=5,quick:bp:1 --inv=7,state > "$OUT/rc_C1.log" 2>&1 )
kill -INT $S; wait $S
note "setup done"
# --- the real test: one server for (a)-(e)
KEEP="--keepat=Ann1:locker --keepat=Ann2:locker --keepat=Ann3:locker --keepat=Ann4:locker --keepat=Ann5:locker"
srv --tag=S --quitat=600 $KEEP > "$OUT/rc_S.log" 2>&1 & S=$!
waitlog "$OUT/rc_S.log" "Server started" 20
cli --name=Ann1 --tag=A1 --quitat=500 --inv=4,state > "$OUT/rc_A1.log" 2>&1 & A1=$!
waitlog "$OUT/rc_A1.log" '\] INV ' 30 && note "(a) Ann1 is playing"
sleep 1
kill -9 $A1; T_KILL=$(now); note "(a) KILLED Ann1's game (the server isn't told)"
cli --name=Ann2 --tag=A2 --quitat=500 --inv=8,state > "$OUT/rc_A2.log" 2>&1 & A2=$!
waitlog "$OUT/rc_S.log" "registered as 'Ann2'" 30; T_IN=$(now); note "(a) Ann2 is in"
waitlog "$OUT/rc_A2.log" '\] INV ' 30
echo "$T_KILL $T_IN" > "$OUT/rc_times_a.txt"
kill -9 $A2; note "(c) KILLED Ann2's game"
waitlog "$OUT/rc_S.log" "(Ann2) left\|Player [0-9]* left" 60 && note "(c) the server noticed Ann2 was gone by itself"
cli --name=Ann3 --tag=A3 --quitat=500 --inv=6,state --onfile="$OUT/rc_trigger_3",move:bp:2:bp:11:3 > "$OUT/rc_A3.log" 2>&1 & A3=$!
waitlog "$OUT/rc_A3.log" '\] INV ' 30 && note "(c) Ann3 joined normally"
cli --name=Ann4 --tag=A4 --quitat=500 --inv=6,state > "$OUT/rc_A4.log" 2>&1 & A4=$!
waitlog "$OUT/rc_A4.log" '\] INV ' 30 && note "(d) Ann4 connected while Ann3 plays"
kill -INT $A4; wait $A4 2>/dev/null
PORT=$(udp_port $A3)
if [ "$(id -u)" = "0" ] && command -v iptables >/dev/null && [ -n "$PORT" ]; then
	iptables -I INPUT -p udp -s 127.0.0.1 --sport "$PORT" -j DROP
	iptables -I INPUT -p udp -d 127.0.0.1 --dport "$PORT" -j DROP
	note "(e) CUT Ann3's network (UDP port $PORT); her game keeps running"
	touch "$OUT/rc_trigger_3"   # Ann3 sends a backpack move that can't arrive
	waitlog "$OUT/rc_A3.log" "trigger rc_trigger_3" 10
	cli --name=Ann5 --tag=A5 --quitat=500 --inv=9,state > "$OUT/rc_A5.log" 2>&1 & A5=$!
	waitlog "$OUT/rc_S.log" "registered as 'Ann5'" 30 && note "(e) the server handed the player to Ann5"
	iptables -D INPUT -p udp -s 127.0.0.1 --sport "$PORT" -j DROP
	iptables -D INPUT -p udp -d 127.0.0.1 --dport "$PORT" -j DROP
	note "(e) RESTORED Ann3's network: her delayed move now arrives"
	echo "ran" > "$OUT/rc_e.txt"
	sleep 8
	waitlog "$OUT/rc_A5.log" '\] INV ' 30
else
	echo "skipped (needs root, iptables and the client's port)" > "$OUT/rc_e.txt"; note "(e) SKIPPED"
fi
kill -INT $A3 $A5 2>/dev/null; sleep 2
kill -INT $S; wait $S 2>/dev/null
ID=$(grep -aho "player-[0-9a-f]*: lease taken" "$OUT/rc_S0.log" | head -1 | cut -d: -f1)
cp "$USERDIR/player_profiles/$ID.json" "$OUT/rc_profile_end.json"
cp "$USERDIR/saves/$W.stashes/$ID.json" "$OUT/rc_stash_end.json"
OUT="$OUT" ID="$ID" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; ident = os.environ['ID']; fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
def log(t):
    p = f'{out}/rc_{t}.log'
    return open(p, errors='replace').read() if os.path.exists(p) else ''
inv = lambda t: [json.loads(m) for m in re.findall(r'INV (\{.*\})', log(t))]
stacks = lambda c: [s for s in (c or {}).get('slots', []) if s]
def items(bp, st):
    return sorted((s['uid'], s['def'], s['qty']) for c in (bp, st) for s in stacks(c))
S = log('S')
base = inv('C1')[-1]['view']
B = items(base.get('bp'), base.get('st'))
check(len(B) == 6 and base.get('st') is not None, "setup: Ann has a bundle, two stacks of it in her cell stash")
peer = lambda name: re.search(r"Player (\d+) registered as '%s' \(inmate, identity ([\w-]+)\)" % name, S)
p1, p2, p3, p4 = (peer(n) for n in ['Ann1', 'Ann2', 'Ann3', 'Ann4'])
# (a)
check(p1 and p1.group(2) == ident, "(a) Ann1 plays as Ann's saved identity %s" % ident)
check(f"connected again as peer {p2.group(1) if p2 else '?'}" in S and "didn't answer" in S and f"Handing {ident} over to peer {p2.group(1) if p2 else '?'}" in S,
      "(a) Ann1's game is killed; Ann2 connects: the server checks Ann1, gets no answer and hands the player over")
check(p2 and p2.group(2) == ident, "(a) Ann2 gets Ann's own identity (not a session-only one)")
a2 = inv('A2')[-1]['view'] if inv('A2') else {}
check(a2.get('why') == '' and items(a2.get('bp'), a2.get('st')) == B, "(a) Ann2 has Ann's backpack and cell stash, exactly as before")
ep = [int(e) for e in re.findall(r'%s: lease taken by this server \(epoch (\d+)\)' % ident, S)]
check(len(ep) >= 2 and ep[1] == ep[0] + 1 and f"{ident}: lease released" in S, "(a) the lease passed from the old connection to the new one (epoch %s)" % ep[:2])
# (b)
tk, ti = map(float, open(f'{out}/rc_times_a.txt').read().split())
left1 = re.search(r"Player %s left\." % (p1.group(1) if p1 else 'x'), S)
check(ti - tk < 15 and not left1, "(b) Ann2 was in %.1f s after Ann1's game was killed, before the server's own disconnect timeout (5-30 s) ever fired for Ann1" % (ti - tk))
# (c)
check(p3 and p3.group(2) == ident and f"connected again as peer {p3.group(1)}" not in S, "(c) after the server noticed Ann2 was gone by itself, Ann3 joins normally with Ann's identity")
a3 = inv('A3')[0]['view'] if inv('A3') else {}
check(items(a3.get('bp'), a3.get('st')) == B, "(c) Ann3 has Ann's backpack and stash")
# (d)
check(p4 and p4.group(2).startswith('session-') and "answered: it's still playing" in S, "(d) Ann4 connects while Ann3 is playing: Ann3 answers, so Ann4 gets a session-only identity")
a4 = inv('A4')[-1]['view'] if inv('A4') else {}
check('already in use' in a4.get('why', '') and 'bp' not in a4, "(d) Ann4 has no saved inventory: 'player key already in use'")
check(f"Retire" not in S.split("registered as 'Ann4'")[1].split("lease")[0] if "registered as 'Ann4'" in S else False, "(d) Ann3 was not disturbed")
# (e)
e = open(f'{out}/rc_e.txt').read().strip()
if e == 'ran':
    p5 = peer('Ann5')
    check(p5 and p5.group(2) == ident and f"Peer {p3.group(1)} (Ann3) didn't answer" in S, "(e) with Ann3's network cut, Ann5 takes the player over")
    a5 = inv('A5')[-1]['view'] if inv('A5') else {}
    check(items(a5.get('bp'), a5.get('st')) == B, "(e) after Ann3's network comes back, her delayed backpack move changed nothing: Ann5's backpack and stash are as before")
    check(not re.search(r"\[Inventory\] Ann3: moved", S), "(e) the server never applied a move from Ann3 after the handover")
    print("     what the server did with Ann3's delayed messages: " + (", ".join(sorted(set(re.findall(r"(Ignored a message from retired peer \d+|Refused \d+ \(#\d+\): You're not in the game\.|Retired peer \d+ is gone)", S)))) or "dropped before reaching the game (the connection was already closed)"))
else:
    print("SKIP (e): " + e)
# end
prof = json.load(open(f'{out}/rc_profile_end.json')); st = json.load(open(f'{out}/rc_stash_end.json'))
check(items(prof['inventory']['backpack'], st['stash']) == B, "end: the saved backpack and stash files hold exactly the setup's items")
for t in ['S0', 'S1', 'S', 'A2', 'A4', 'A5']:
    check('SCRIPT ERROR' not in log(t), f"no script errors in {t}")
print("RECONNECT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

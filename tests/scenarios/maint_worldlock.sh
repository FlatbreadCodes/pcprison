#!/bin/bash
# Maintenance fix P3: one server per prison world, with REAL server processes.
#   1. Server A (dedicated) runs world wlA and takes its lock.
#   2. Server B (dedicated) on wlA is refused (exit code 1); A keeps running.
#   3. Server C on another world (wlB) runs alongside A.
#   4. A host (host-plays mode) on wlA is refused too, and goes back to the menu.
#   5. A is frozen (SIGSTOP: alive but not responding): D on wlA is still refused.
#   6. A is killed (kill -9): E on wlA sees A's process is gone, takes the lock over and
#      runs; a player joins E with their saved backpack. E stops normally (its own quit,
#      as when its window is closed): world saved, lock released. (Ctrl+C / SIGINT is not
#      a normal stop for Godot: nothing is saved; the next server takes the lock over.)
#   7. A host on wlA then takes the lock, and releases it when it leaves.
source "$(dirname "$0")/_common.sh"
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
LOCK="$USERDIR/saves/wlA.lock"
rm -rf "$OUT"/wl_* 2>/dev/null; rm -f "$USERDIR/profiles/wlpat.key"
srv() { exec "$G" --headless --path . -s "$D" -- --server --logevery=100 "$@"; }
waitlog() { for _ in $(seq 1 $(($3 * 10))); do grep -aq -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; echo "TIMEOUT: no '$2' in $(basename "$1")"; return 1; }
note() { echo "$(date +%T) $*"; }
srv --port=7861 --world=wlA --fresh --tag=A --quitat=600 --keepat=Pat:shelf > "$OUT/wl_A.log" 2>&1 & A=$!
waitlog "$OUT/wl_A.log" "Server started" 20 && note "1. A runs wlA"
cp "$LOCK/owner.json" "$OUT/wl_lock_A.json"
( "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=7861 --name=Pat --player=wlpat --logevery=100 --quitat=8 --inv=4,supplies --inv=6,state > "$OUT/wl_P1.log" 2>&1 )
( srv --port=7862 --world=wlA --tag=B --quitat=10 > "$OUT/wl_B.log" 2>&1 ); echo $? > "$OUT/wl_B.exit"; note "2. B tried wlA (exit $(cat "$OUT/wl_B.exit"))"
srv --port=7863 --world=wlB --fresh --tag=C --quitat=600 > "$OUT/wl_C.log" 2>&1 & C=$!
waitlog "$OUT/wl_C.log" "Server started" 20 && note "3. C runs wlB alongside A"
( exec "$G" --headless --path . -s "$D" -- --host --port=7864 --world=wlA --name=Hal --player=wlhal --tag=H --quitat=6 --logevery=100 > "$OUT/wl_H1.log" 2>&1 ); note "4. a host tried wlA"
kill -STOP $A; note "5. FROZE A"
( srv --port=7865 --world=wlA --tag=D --quitat=10 > "$OUT/wl_D.log" 2>&1 ); echo $? > "$OUT/wl_D.exit"; note "5. D tried wlA while A is frozen (exit $(cat "$OUT/wl_D.exit"))"
kill -CONT $A; sleep 1
grep -aq "Server started" "$OUT/wl_A.log" && kill -0 $A && echo alive > "$OUT/wl_A_alive.txt"
kill -9 $A; wait $A 2>/dev/null; note "6. KILLED A"
srv --port=7861 --world=wlA --tag=E --quitat=14 > "$OUT/wl_E.log" 2>&1 & E=$!
waitlog "$OUT/wl_E.log" "Server started" 20 && note "6. E took wlA over"
( "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=7861 --name=Pat --player=wlpat --logevery=100 --quitat=6 --inv=4,state > "$OUT/wl_P2.log" 2>&1 )
wait $E 2>/dev/null; note "6. E stopped normally (its own quit, like closing the window)"
[ -d "$LOCK" ] && echo yes > "$OUT/wl_lock_after_E.txt" || echo no > "$OUT/wl_lock_after_E.txt"
( exec "$G" --headless --path . -s "$D" -- --host --port=7864 --world=wlA --name=Hal --player=wlhal --tag=H2 --quitat=6 --logevery=100 > "$OUT/wl_H2.log" 2>&1 ); note "7. a host ran wlA and left"
[ -d "$LOCK" ] && echo yes > "$OUT/wl_lock_after_H2.txt" || echo no > "$OUT/wl_lock_after_H2.txt"
kill -INT $C; wait $C 2>/dev/null
OUT="$OUT" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']; fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
def log(t):
    p = f'{out}/wl_{t}.log'
    return open(p, errors='replace').read() if os.path.exists(p) else ''
rd = lambda n: open(f'{out}/wl_{n}').read().strip() if os.path.exists(f'{out}/wl_{n}') else ''
A, B, C, D, E, H1, H2 = (log(t) for t in ['A', 'B', 'C', 'D', 'E', 'H1', 'H2'])
lockA = json.load(open(f'{out}/wl_lock_A.json'))
check("Lock taken for world 'wlA'" in A and "Server started" in A and lockA['mode'] == 'dedicated' and lockA['world'] == 'wlA' and lockA['pid'] > 0,
      "1. server A takes the lock for wlA (owner: dedicated, pid %s, start %s)" % (lockA['pid'], lockA.get('start')))
check("REFUSED" in B and "already running on this computer" in B and "Server started" not in B and rd('B.exit') == '1',
      "2. server B on the same world is refused with a clear message, and exits with code 1")
check("World] Saved" not in B and "New world" not in B and "Restored world" not in B, "2. B never loaded or wrote the world")
check("Lock taken for world 'wlB'" in C and "Server started" in C, "3. server C on a different world runs at the same time")
check("REFUSED" in H1 and "already running on this computer" in H1 and "Server started" not in H1, "4. host mode on the same world is refused too (back to the menu with the reason)")
check("REFUSED" in D and "already running on this computer" in D and rd('D.exit') == '1', "5. while A is frozen (alive but not responding), D is refused: a live server isn't mistaken for a stopped one")
check(rd('A_alive.txt') == 'alive', "5. A was still alive after being frozen and resumed")
check(re.search(r"locked by a server that is no longer running \(dedicated server \(pid %d\).*which has stopped\); taking it over" % lockA['pid'], E) is not None and "Server started" in E,
      "6. after A is killed, E sees A's process is gone and takes the lock over")
p1 = [json.loads(m) for m in re.findall(r'INV (\{.*\})', log('P1'))]
p2 = [json.loads(m) for m in re.findall(r'INV (\{.*\})', log('P2'))]
check(p1 and p2 and p1[-1]['view'].get('bp') == p2[-1]['view'].get('bp') and any(p2[-1]['view']['bp']['slots']), "6. a player's saved backpack is untouched by all this (same on E as on A)")
check("World] Saved 'wlA'" in E and "Lock released for world 'wlA'" in E and rd('lock_after_E.txt') == 'no', "6. E stops normally: it saves the world, then releases the lock (the lock folder is gone)")
check("Lock taken for world 'wlA'" in H2 and "Lock released for world 'wlA'" in H2 and rd('lock_after_H2.txt') == 'no', "7. a host can then run wlA, and releases the lock when it leaves")
for t, text in [('A', A), ('B', B), ('C', C), ('D', D), ('E', E), ('H1', H1), ('H2', H2)]:
    check('SCRIPT ERROR' not in text, f"no script errors in {t}")
print("WORLD LOCK: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

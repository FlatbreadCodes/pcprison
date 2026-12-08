#!/bin/bash
# Milestone 7: instance capacity with 21 REAL clients (21 separate game processes on
# this machine, each a real network client of one dedicated server). P01 starts run
# #1, P02-P20 join it, then P21 tries: 20 get in, P21 is refused. Everyone then leaves, the
# run closes, and P21 starts a fresh one. Also prints the server's frame time with
# 20 players in a run (BENCH lines).
source "$(dirname "$0")/_common.sh"
P=7894
N=21
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m7cap --fresh --tag=S --quitat=70 --logevery=100 \
  --tpdeploy=16,* --tpdeploy=18,* --tpdeploy=20,* --tpdeploy=22,* --tpdeploy=24,* --tpdeploy=26,* --tpdeploy=28,* \
  --do=37,insts --do=37.5,bench --tpexit=39,* --tpexit=41,* --tpexit=43,* --tpexit=45,* --do=52,insts \
  --tpdeploy=53,* --tpdeploy=55,* --do=62,insts > "$OUT/m7c_S.log" 2>&1 &
sleep 2
for i in $(seq 1 $N); do
	n=$(printf "P%02d" $i)
	if [ $i -eq 1 ]; then first="--inst=16,create"; else first="--inst=$(awk "BEGIN{print 16 + 0.4 * $i}"),join:1"; fi
	last=""
	# (The checks come 8 s after the last join: with 22 processes starting at once on one
	# machine, the last ones can take several seconds longer to load.)
	# The 21st asks 2 s after the others, so it's always the one refused (22 processes
	# start with clocks up to a second apart: 0.4 s gaps alone could swap P20 and P21).
	[ $i -eq $N ] && first="--inst=26.4,join:1" && last="--inst=28,state --inst=52,create --inst=56,state"
	"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=$n --player=m7c$n --tag=$n --quitat=64 --logevery=100 \
	  $first --inst=$(awk "BEGIN{print 40 + 0.2 * $i}"),return --inst=$(awk "BEGIN{print 43 + 0.2 * $i}"),return --inst=34,state $last > "$OUT/m7c_$n.log" 2>&1 &
	sleep 0.1
done
wait
OUT="$OUT" N=$N python3 - <<'PY'
import json, os, re, sys
out, n = os.environ['OUT'], int(os.environ['N'])
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
S = open(f'{out}/m7c_S.log').read()
logs = {i: open(f'{out}/m7c_P%02d.log' % i).read() for i in range(1, n + 1)}
check("#1 created (slot 0" in S, "P01 starts run #1")
entered = re.findall(r"(P\d\d) entered #1 \((\d+)/20\)", S)
check(len(entered) == 20 and entered[-1][1] == '20', "exactly 20 players got into run #1 (last: %s)" % str(entered[-1] if entered else None))
refused = re.findall(r"Refused (P\d\d): Instance #1 is full \(20/20\)\.", S)
check(len(refused) == 1, "one player refused because run #1 is full: %s" % refused)
check(refused == ['P21'], "the one refused is P21, the last to ask")
late = refused[0] if refused else ''
st = [json.loads(m) for m in re.findall(r'SPACE (\{.*\})', logs[int(late[1:])])] if late else []
check(st and st[0]['space'] == 0 and any(r['id'] == 1 and r['full'] for r in st[0]['list']), "the refused player is still in the prison and their menu shows run #1 FULL")
check("#1 slot 0 at x=1000: 20/20" in S, "the server reports run #1 at 20/20")
inside = [json.loads(m) for m in re.findall(r'SPACE (\{.*\})', logs[1])]
check(inside and inside[0]['space'] == 1 and len(inside[0]['players']) == 20, "P01 (inside) has all 20 players in run #1: %d" % (len(inside[0]['players']) if inside else -1))
check("#1 closed (empty)" in S, "run #1 closes after its last player leaves")
check(re.search(r"#2 created \(slot 0", S) and f"{late} entered #2 (1/20)" in S, f"{late} then starts a fresh run #2 (slot 0 reused)")
for m in re.findall(r"BENCH frames (\d+), average process ([\d.]+) ms, worst ([\d.]+) ms", S):
    print("INFO server with 21 clients connected, 20 in one run: average %s ms a frame (worst %s ms, includes the bench loop)" % (m[1], m[2]))
bad = [k for k, t in logs.items() if 'SCRIPT ERROR' in t] + (['S'] if 'SCRIPT ERROR' in S else [])
check(not bad, "no script errors in 22 logs %s" % bad)
print("M7 CAPACITY: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

#!/bin/bash
# Milestone 7: scavenging instances, with real clients on one dedicated server.
# (Since Milestone 9 leaving is a 3-second extraction: the timings allow for it.)
#   Ann (inmate) and Bea (officer) share run #1; Cal (inmate) is alone in run #2;
#   Dan (officer) stays in the prison; Eve connects later and joins run #1.
# Checks who each game actually has (players, NPCs, instances), that forged
# requests across spaces are refused, returns, closing when empty, and re-creating.
source "$(dirname "$0")/_common.sh"
P=7893
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m7test --fresh --tag=S --quitat=42 --logevery=100 \
  --tpdeploy=4,* --tp=4.2,Dan:0:-5 --do=9,insts --tpexit=12,Bea --do=18,insts --tpdeploy=20,Eve \
  --tpexit=23,* --do=29.5,insts --tpdeploy=30,Dan --do=32,insts --tpexit=33,Dan --do=39,insts > "$OUT/m7_S.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Ann --player=m7ann --tag=A --quitat=38 --logevery=1 \
  --inst=3,list --inst=3.5,create --inst=7,state --forge=8,talkkevin --inst=16.5,state --inst=20.5,state --inst=22,state --inst=22.5,return --inst=27,state > "$OUT/m7_A.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Bea --role=officer --player=m7bea --tag=B --quitat=38 --logevery=100 \
  --inst=4.5,join:1 --inst=7,state --forge=8.3,count --forge=8.6,door --forge=8.9,return --inst=10.5,return --inst=15,state > "$OUT/m7_B.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Cal --player=m7cal --tag=C --quitat=38 --logevery=100 \
  --inst=5.5,create --inst=7,state --inst=22,return --inst=27,state > "$OUT/m7_C.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dan --role=officer --player=m7dan --tag=D --quitat=38 --logevery=1 \
  --inst=7,state --forge=7.5,disc:Cal --forge=9,joinrun:1 --inst=12,state --inst=28.5,create --inst=30.5,state --inst=31.5,return --inst=36,state > "$OUT/m7_D.log" 2>&1 &
sleep 14
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Eve --player=m7eve --tag=E --quitat=15 --logevery=100 \
  --inst=5,join:1 --inst=6,state --inst=8,return --inst=12.5,state > "$OUT/m7_E.log" 2>&1 &
wait
OUT="$OUT" python3 - <<'PY'
import json, os, re, sys
out = os.environ['OUT']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = {t: open(f'{out}/m7_{t}.log').read() for t in 'SABCDE'}
def states(t):
    return [json.loads(m) for m in re.findall(r'SPACE (\{.*\})', L[t])]
S = L['S']
A, B, C, D, E = (states(t) for t in 'ABCDE')
has = lambda text, s: s in text
check(has(S, "#1 created (slot 0") and has(S, "Ann entered #1 (1/20)") and has(S, "Bea entered #1 (2/20)"), "Ann creates run #1; Bea joins it (2/20)")
check(has(S, "#2 created (slot 1") and has(S, "Cal entered #2 (1/20)"), "Cal creates a second, separate run #2")
check(A[0]['space'] == 1 and A[0]['players'] == ['Ann', 'Bea'] and A[0]['npcs'] == 0 and A[0]['instances'] == [1], "Ann's game: only Ann and Bea, no prison NPCs, only run #1 %s" % A[0])
check(B[0]['space'] == 1 and B[0]['players'] == ['Ann', 'Bea'] and B[0]['instances'] == [1], "Bea's game: same two players, run #1")
check(C[0]['space'] == 2 and C[0]['players'] == ['Cal'] and C[0]['npcs'] == 0 and C[0]['instances'] == [2], "Cal's game: only Cal, only run #2 (can't see run #1) %s" % C[0])
check(D[0]['space'] == 0 and D[0]['players'] == ['Dan'] and D[0]['npcs'] > 0 and D[0]['instances'] == [], "Dan's game (prison): only Dan and the NPCs, no runs, no raid players %s" % {k: D[0][k] for k in ('players', 'npcs', 'instances')})
check('SCAVENGING RUN' in A[0]['banner'] and '#1' in A[0]['banner'] and '2 in this run' in A[0]['banner'], "Ann sees the in-run banner: %r" % A[0]['banner'])
check(A[0]['pos'][0] > 900, "Ann is physically in the run area, far from the prison (x=%s)" % A[0]['pos'][0])
check(A[0]['inst_x'] == [1000.0] and C[0]['inst_x'] == [1200.0], "each client's copy of its run is where the server put it (slots at x=1000 and 1200): %s %s" % (A[0]['inst_x'], C[0]['inst_x']))
check('Extract via' in A[3]['prompt'], "at the exit, Ann's screen offers [Hold E] Extract via...: %r" % A[3]['prompt'])
check(has(S, "Refused from Dan: panel on nobody"), "prison officer can't open discipline on Cal, who is in a run")
check('TALKING to' not in L['A'], "Ann (in a run) can't talk to a prison NPC")
check('[Count]' not in S, "Bea (officer, in a run) can't run a prison count")
check(D[1]['door_open'] == D[0]['door_open'], "Bea (in a run) can't operate the prison door")
check(has(S, "Refused Bea: extraction away from an extraction point"), "Bea can't leave without being at an extraction point")
check(has(S, "Refused Dan: Use the service tunnel hatch to deploy."), "Dan can't join a run away from the hatch")
check(has(S, "Bea returned to the prison from #1 (1/20 left inside)"), "Bea returns; Ann stays in run #1")
# (Eve has just connected and is in the prison at this moment, so Bea seeing her is right.)
check(B[1]['space'] == 0 and 'Dan' in B[1]['players'] and 'Ann' not in B[1]['players'] and 'Cal' not in B[1]['players'] and B[1]['npcs'] > 0 and B[1]['instances'] == [],
      "Bea back in the prison: sees Dan and the NPCs, not Ann or Cal (in runs) %s" % B[1]['players'])
check(A[1]['players'] == ['Ann'], "Ann's game no longer has Bea (she left the run)")
check(has(S, "Eve entered #1 (2/20)"), "Eve, who connected later, joins the running run #1")
check(E[0]['players'] == ['Ann', 'Eve'] and A[2]['players'] == ['Ann', 'Eve'], "Eve and Ann see each other")
check(has(S, "#1 closed (empty)") and has(S, "#2 closed (empty)"), "both runs close when their last player leaves")
check(has(S, "SERVER INSTANCES 0 running"), "no runs left running")
check(has(S, "#3 created (slot 0"), "a new run can be created after the old ones closed (#3, slot reused)")
check(D[2]['space'] == 3 and D[2]['players'] == ['Dan'] and D[2]['npcs'] == 0, "Dan in run #3: alone, no NPCs")
check(has(S, "#3 closed (empty)") and D[3]['space'] == 0 and D[3]['npcs'] > 0, "Dan returns; run #3 closes; prison NPCs are back for him")
check(A[4]['space'] == 0 and 'Ann' in A[4]['players'] and A[4]['npcs'] > 0, "Ann back in the prison sees NPCs again")
for t in 'SABCDE':
    check('SCRIPT ERROR' not in L[t], f"m7_{t}.log: no script errors")
print("M7 INSTANCES: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

#!/bin/bash
# Milestone 8: items and inventory, with REAL clients on one dedicated server.
#   Ann (inmate): takes test bundles, fills her backpack (partly), combines, splits,
#     moves stacks into her cell stash and back, a partial move onto a full stack;
#     leaves and rejoins (reconnect), then joins again after a server restart.
#   Cal (inmate): fills his backpack until it's full; stands at Ann's footlocker and
#     tries her stash; sends forged, repeated and replayed requests.
#   Bea (officer): has a backpack but no cell stash.
# Run 2 restarts the server on the same world: Ann's backpack (profile) and stash
# (world) and her cell must be exactly as they were.
source "$(dirname "$0")/_common.sh"
P=7894
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/m8ann.key" "$USERDIR/profiles/m8cal.key" "$USERDIR/profiles/m8bea.key"   # brand-new players
S="$G --headless --path . -s $D -- --server --port=$P --world=m8test --tag=S --logevery=100"
C="$G --headless --path . -s $D -- --join=127.0.0.1 --port=$P --logevery=100"
# ---- Run 1 (server times; each client starts 2 s after the server, so its clock is ~2-3 s behind)
$S --fresh --quitat=56 \
  --tpinv=4,Ann:shelf --tpinv=4,Cal:shelf --tpinv=4,Bea:shelf --sinv=15,Ann --tpinv=17,Ann:locker \
  --sinv=26,Ann --tpinv=28,Cal:locker_of:Ann --tpinv=28,Bea:locker_of:Ann --tpinv=34,Cal:yard --sinv=37,Ann --sinv=37,Cal \
  --sinv=50,Ann --tpinv=51,Ann:locker --sinv=54,Ann > "$OUT/m8i_S1.log" 2>&1 &
sleep 2
$C --name=Ann --player=m8ann --tag=A --quitat=50 --rejoinat=41 --port=$P \
  --inv=1.5,state --inv=3.5,supplies --inv=7,supplies --inv=10.5,supplies --inv=11.5,state \
  --inv=12,move:bp:10:bp:1:4 --inv=12.5,move:bp:1:bp:10:5 --inv=13,move:bp:3:bp:11:3 --inv=13.5,state \
  --inv=17,quick:bp:2 --inv=17.5,quick:bp:0 --inv=18,move:bp:1:st:5:3 --inv=18.5,move:bp:10:bp:2:4 --inv=19,state \
  --inv=19.5,move:bp:10:st:5:5 --inv=20,quick:bp:7 --inv=20.5,quick:st:1 --inv=21,state \
  --inv=21.5,move:st:0:bp:0:4 --inv=22,move:bp:2:st:5:4 --inv=22.5,move:bp:1:st:5:12 --inv=23,state --inv=23.5,forge:replay:9:10 --inv=24.5,state \
  --inv=47,state --inv=49.5,state > "$OUT/m8i_A1.log" 2>&1 &
$C --name=Cal --player=m8cal --tag=C --quitat=46 \
  --inv=3.5,supplies --inv=7,supplies --inv=10.5,supplies --inv=14,supplies --inv=17.5,supplies --inv=21,supplies --inv=24.5,supplies --inv=25.5,state \
  --inv=27,state --inv=27.5,quick:bp:0 --inv=28,move:bp:0:st:0:1 \
  --inv=33,forge:resend:2:3:it-1a2b3c4d5e6-9-abcdefabcdef --inv=33.5,forge:qty:1:2 --inv=34,forge:slot:1 \
  --inv=34.5,forge:uid:1:2 --inv=35,forge:types --inv=35.5,forge:discard:1 --inv=36,forge:oldseq:1:2 --inv=36.5,forge:stash:3 --inv=37.5,state > "$OUT/m8i_C1.log" 2>&1 &
$C --name=Bea --role=officer --player=m8bea --tag=B --quitat=40 \
  --inv=3.5,supplies --inv=5,state --inv=27,state --inv=27.5,quick:bp:0 --inv=28.5,state > "$OUT/m8i_B1.log" 2>&1 &
wait
cp "$USERDIR/saves/m8test.json" "$OUT/m8i_world_after_run1.json" 2>/dev/null
# ---- Run 2: the server restarts (same world, not --fresh). Ann and Cal come back.
$S --quitat=20 --tpinv=10,Ann:locker --sinv=14,Ann --sinv=14,Cal > "$OUT/m8i_S2.log" 2>&1 &
sleep 2
$C --name=Ann --player=m8ann --tag=A --quitat=15 --inv=2,state --inv=11,state > "$OUT/m8i_A2.log" 2>&1 &
$C --name=Cal --player=m8cal --tag=C --quitat=15 --inv=2,state > "$OUT/m8i_C2.log" 2>&1 &
wait
cp "$USERDIR/saves/m8test.json" "$OUT/m8i_world_after_run2.json" 2>/dev/null
OUT="$OUT" USERDIR="$USERDIR" python3 tests/scenarios/m8_inventory_check.py

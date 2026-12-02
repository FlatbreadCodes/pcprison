#!/bin/bash
# Milestone 8 screenshots: Ann (inmate) as a rendered client of a dedicated server:
# the supply shelf, the backpack screen, picking up half a stack, the player wing,
# her cell and footlocker, and the backpack with her cell stash open.
source "$(dirname "$0")/../scenarios/_common.sh"
P=7897
O=$OUT/shots; mkdir -p "$O"
export DISPLAY=:88; Xvfb :88 -screen 0 1280x720x24 >/dev/null 2>&1 & XP=$!; sleep 1
R="$G --path . --rendering-driver opengl3 --resolution 1280x720 --script "$D" --"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m8shots --fresh --tag=S --quitat=36 --logevery=100 \
  --tpinv=5,Ann:shelf --tp=16,Ann:-15:-18.65 --tpinv=21,Ann:locker > "$OUT/m8v_S.log" 2>&1 &
sleep 2
$R --join=127.0.0.1 --port=$P --name=Ann --player=m8vann --tag=A --quitat=32 --logevery=100 --camyaw=1.2 \
  --shot=7,$O/m8_01_supply_shelf.png --inv=7.5,supplies --inv=8.5,move:bp:1:bp:8:3 \
  --inv=10,open --shot=11,$O/m8_02_backpack.png --inv=11.5,pick:bp:2:2 --shot=12.5,$O/m8_03_holding_half.png --inv=13,close \
  --yaw=14,1.5708 --shot=17.5,$O/m8_04_player_wing.png --yaw=18,0 --shot=21,$O/m8_05_cell_footlocker.png \
  --inv=22,open --shot=23.5,$O/m8_06_backpack_and_stash.png --inv=24,quick:bp:0 --inv=25,quick:bp:3 --inv=26,move:bp:1:st:9:2 --shot=27.5,$O/m8_07_items_stashed.png \
  --inv=28,state > "$OUT/m8v_A.log" 2>&1 &
wait
kill $XP

#!/bin/bash
source "$(dirname "$0")/../scenarios/_common.sh"
# Milestone 5: NPC reactions to discipline, and the repeat rule for a minor incident.
P=7876
O=$OUT/shots; mkdir -p "$O"
export DISPLAY=:87; Xvfb :87 -screen 0 1280x720x24 >/dev/null 2>&1 & XP=$!; sleep 1
R="$G --path . --rendering-driver opengl3 --resolution 1280x720 --script "$D" --"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m5npcshots --fresh --timescale=12 --start=11:26 --tag=S --quitat=96 --logevery=100 \
  --tp=4,Morgan:8.5:-15.0 --tp=4,Reyes:5:-15.0 --tp=4,Dex:-9:-16.2 \
  --tpobs=12,Morgan --tpobs=15,Morgan --tpobs=18,Morgan --tpobs=21,Morgan --tpobs=24,Morgan \
  --tp=16.5,Dex:2:-16.2 --tp=16.5,Reyes:3.2:-15.8 --tp=22,Reyes:5:-15.0 --tp=60,Dex:-9:-16.2 \
  --tpnpc=62,Morgan:deacon --tpnpc=64.5,Morgan:gauge --tpnpc=67,Morgan:fifty --tpnpc=69.5,Morgan:callahan --tpnpc=72,Morgan:spoke \
  --tpobs=75,Morgan --tpobs=78,Morgan \
  --tp=74,Dex:2:-16.2 --tp=74,Reyes:3.2:-15.8 --do=86,disc > "$OUT/m5n_S.log" 2>&1 &
SP=$!
sleep 2
$R --join=127.0.0.1 --port=$P --name=Morgan --role=officer --player=morgan --tag=A --quitat=90 --logevery=100 \
  --do=7,count --discobs=11,1 --act=11.9,1:warning --discobs=14,1 --hud=14.05,disc --shot=14.5,$O/01_officer_panel_incidents.png --hudsel=14.55,1 --shot=14.8,$O/02_officer_panel_actions.png --act=14.9,1:warning --shot=15.6,$O/03_npc_reaction.png --hud=15.9,none --discobs=17,1 --act=17.9,1:warning --shot=18.6,$O/03b_npc_reaction.png \
  --discobs=20,1 --act=20.9,1:warning --discobs=23,1 --act=23.9,1:warning \
  --talk=60.8,deacon --choose=61.6,instruct --talk=63.3,gauge --choose=64.1,instruct --talk=65.8,fifty --choose=66.6,instruct \
  --talk=68.3,callahan --choose=69.1,instruct --talk=70.8,spoke --choose=71.6,instruct \
  --discobs=73.8,1 --act=74.6,1:writeup:disobeying --discobs=76.8,1 --act=77.6,1:writeup:disobeying > "$OUT/m5n_A.log" 2>&1 &
AP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --player=reyes --tag=B --quitat=91 --logevery=100 --camyaw=1.57 \
  --disc=15.2,player:Dex --act=16,1:writeup:disorderly --act=16.8,1:warning \
  --disc=72.8,player:Dex --do=73.6,panel --act=74.4,2:writeup:disorderly --act=75.2,2:writeup:disorderly > "$OUT/m5n_B.log" 2>&1 &
BP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --player=dex --tag=C --quitat=92 --logevery=100 --camyaw=-1.57 \
  --walk=move_forward,10,12 --walk=sprint,10,12 --walk=move_forward,67,69 --walk=sprint,67,69 --do=80,record > "$OUT/m5n_C.log" 2>&1 &
CP=$!
wait $AP $BP $CP $SP
kill $XP

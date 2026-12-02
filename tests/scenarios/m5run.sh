#!/bin/bash
source "$(dirname "$0")/_common.sh"
# Milestone 5 multiplayer test: dedicated server, two officer players and one inmate player.
P=7871
W=${1:-m5test}
"$G" --headless --path . -s "$D" -- --server --port=$P --world=$W --fresh --timescale=12 --start=06:10 --tag=S --quitat=72 --logevery=100 \
  --tp=4,Morgan:8.5:-15.0 --tp=4,Reyes:0:-16.2 --tp=4,Dex:-7:2 \
  --tpobs=14,Morgan --tpobs=17,Morgan --tpobs=20,Morgan --tpobs=23,Morgan --do=25,disc \
  --tpnpc=36,Morgan:moss --tpnpc=38.5,Morgan:deacon --tpnpc=41,Morgan:gauge --tpnpc=43.5,Morgan:spoke --tpobs=46,Morgan \
  --tp=48,Dex:10.6:-17.4 --tp=48,Reyes:5:-17.5 --tp=49,Morgan:6:-16.3 --tp=52,Reyes:9.6:-16.9 --tp=53,Morgan:9.9:-18.2 --tp=56,Reyes:0:5 \
  --tpnpc=62,Dex:kevin --do=66,disc --do=66.5,board > "$OUT/m5_S.log" 2>&1 &
SP=$!
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Morgan --role=officer --player=morgan --tag=A --quitat=66 --logevery=100 \
  --do=9.5,count --discobs=13,1 --act=13.9,1:warning --discobs=16,1 --act=16.9,1:warning \
  --discobs=19,1 --act=19.7,1:writeup:out_of_bounds --act=20.4,1:warning --discobs=22,1 --act=22.9,1:warning \
  --talk=34.8,moss --choose=35.6,instruct --talk=37.3,deacon --choose=38.1,instruct --talk=39.8,gauge --choose=40.6,instruct --talk=42.3,spoke --choose=43.1,instruct \
  --discobs=44.8,1 --act=45.6,1:writeup:staff_area --act=46.3,1:writeup:disobeying --yaw=45.5,-1.45 \
  --disc=51.5,player:Dex --do=52.5,panel --act=53,1:warning --actref=53.6,r999:warning --actref=54.2,r1:warning --act=55,2:warning --do=56,panel --do=62,state > "$OUT/m5_A.log" 2>&1 &
AP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --player=reyes --tag=B --quitat=67 --logevery=100 \
  --yaw=45,-1.55 --disc=50.5,player:Dex --act=51.5,1:writeup:staff_area --act=52.5,1:writeup:staff_area --do=53.5,panel --act=55,1:writeup:staff_area --do=62,state > "$OUT/m5_B.log" 2>&1 &
BP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --player=dex --tag=C --quitat=68 --logevery=100 \
  --do=53,record --forge=56,ack --do=57,record --forge=57.5,act --forge=58,panel --forge=58.5,badtarget --do=59,state \
  --talk=60.8,kevin --choose=61.6,whats_up > "$OUT/m5_C.log" 2>&1 &
CP=$!
wait $AP $BP $CP $SP

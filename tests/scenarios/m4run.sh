#!/bin/bash
source "$(dirname "$0")/_common.sh"
# Milestone 4 multiplayer test: dedicated server, two officer players and one inmate player.
# (Since Milestone 8 an inmate player's cell is in the player wing: Dex has W1, door at -12.5, -19.3.)
P=7861
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m4test --fresh --timescale=12 --start=06:10 --tag=S --quitat=60 --logevery=100 \
  --tp=4,Morgan:8.5:-15.0 --tp=4,Reyes:0:-16.2 --tp=4,Dex:-7:2 --do=6,board --tp=8,Reyes:-6:-20.8 \
  --do=19,npcs --tp=22,Dex:-12.5:-19.3 --tp=23,Reyes:9:-15.4 \
  --tp=25.5,Morgan:10:7 --tpnpc=27,Morgan:pops --tp=27.5,Reyes:-6.8:1.5 --tp=29.5,Reyes:10:7.3 --tpnpc=30,Morgan:kevin --tp=31.5,Reyes:-13.2:9.2 \
  --tpnpc=33,Morgan:fifty --tpnpc=36,Morgan:kevin --tpnpc=39,Morgan:callahan \
  --tp=41,Reyes:5:-17.5 --tp=41,Morgan:6:-16.3 --tp=41,Dex:10.8:-17.6 --tpnpc=48,Dex:kevin --do=42,bench --do=54,bench \
  --do=55,board > "$OUT/m4_S.log" 2>&1 &
SP=$!
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Morgan --role=officer --tag=A --quitat=56 --logevery=100 \
  --do=18,count --talk=25.8,pops --choose=26.6,welfare --choose=27.3,leave --talk=28.8,kevin --choose=29.6,welfare --choose=30.3,leave \
  --talk=31.8,fifty --choose=32.6,welfare --choose=33.3,leave --talk=34.8,kevin --choose=35.6,intel --choose=36.4,instruct \
  --talk=37.8,callahan --choose=38.6,instruct --yaw=38,-1.45 --do=40.5,state --file=42.5,1 --file=43.5,1 --file=44.5,1 --do=49,list --do=52,state > "$OUT/m4_A.log" 2>&1 &
AP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --tag=B --quitat=57 --logevery=100 \
  --do=10,state --do=23,count --yaw=38,-1.55 --file=43,1 --do=49,list --do=52,state > "$OUT/m4_B.log" 2>&1 &
BP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --tag=C --quitat=58 --logevery=100 \
  --do=10,state --do=44,count --do=44.5,fakefile --do=45,fakefile2 --do=45.5,fakelist --door=46,x \
  --talk=46.8,kevin --choose=47.6,instruct --choose=48.4,whats_up --choose=49.4,leave --do=52,state > "$OUT/m4_C.log" 2>&1 &
CP=$!
wait $AP $BP $CP $SP
echo done

#!/bin/bash
source "$(dirname "$0")/_common.sh"
# Milestone 5: three write-ups after lock-in trigger a review; then restart the server and rejoin.
P=7873
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m5night --fresh --timescale=30 --start=22:20 --tag=S --quitat=62 --logevery=100 \
  --tp=3,Dex:-7:2 --tp=3,Reyes:-5:2 --do=58,disc --do=58.5,board > "$OUT/m5r1_S.log" 2>&1 &
SP=$!
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --player=reyes --tag=B --quitat=58 --logevery=100 --camyaw=1.57 \
  --disc=6,player:Dex --act=7,last:writeup:out_of_bounds --disc=27,player:Dex --act=28,last:writeup:out_of_bounds \
  --disc=48,player:Dex --act=49,last:writeup:disobeying --do=50.5,panel --do=51,state > "$OUT/m5r1_B.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --player=dex --tag=C --quitat=59 --logevery=100 --do=52,record --do=52.5,state > "$OUT/m5r1_C.log" 2>&1 &
wait
echo "--- restart"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m5night --timescale=30 --tag=S --quitat=20 --logevery=100 \
  --tp=3,Reyes:-5:2 --tp=3,Dex:-7:2 --do=12,disc --do=12.5,board > "$OUT/m5r2_S.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --player=reyes --tag=B --quitat=16 --logevery=100 --camyaw=1.57 \
  --disc=5,player:Dex --do=6,panel --do=6.5,list --do=7,state > "$OUT/m5r2_B.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --player=dex --tag=C --quitat=17 --logevery=100 --do=6,record --forge=7,ack --do=8,record > "$OUT/m5r2_C.log" 2>&1 &
wait

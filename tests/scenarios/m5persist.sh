#!/bin/bash
source "$(dirname "$0")/_common.sh"
P=7874
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m5test --timescale=12 --tag=S --quitat=20 --logevery=100 \
  --do=2.5,disc --tpnpc=4,Morgan:deacon --do=13,disc --do=13.5,board > "$OUT/m5p_S.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Morgan --role=officer --player=morgan --tag=A --quitat=15 --logevery=100 \
  --disc=4,npc:deacon --do=5,panel --do=6,list --do=7,state > "$OUT/m5p_A.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --player=dex --tag=C --quitat=16 --logevery=100 --do=6,record > "$OUT/m5p_C.log" 2>&1 &
wait

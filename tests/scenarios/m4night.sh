#!/bin/bash
source "$(dirname "$0")/_common.sh"
P=7863
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m4night --fresh --timescale=120 --start=21:20 --tag=S --quitat=40 --logevery=100 \
  --tp=3,Dex:-7:2 --do=4,board --do=16,board --tp=22,Night:8.5:-15.0 --do=33,board > "$OUT/m4n_S.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Night --role=officer --tag=A --quitat=36 --logevery=100 --do=21.5,count --do=26.5,count --do=28,state > "$OUT/m4n_A.log" 2>&1 &
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --tag=C --quitat=37 --logevery=100 > "$OUT/m4n_C.log" 2>&1 &
wait

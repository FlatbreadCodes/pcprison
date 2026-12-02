#!/bin/bash
source "$(dirname "$0")/_common.sh"
P=7862
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m4test --timescale=12 --tag=S --quitat=14 --logevery=100 --do=3,board > "$OUT/m4p_S.log" 2>&1 &
SP=$!
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Morgan --role=officer --tag=A --quitat=10 --logevery=100 --do=3,list --do=5,state > "$OUT/m4p_A.log" 2>&1 &
wait

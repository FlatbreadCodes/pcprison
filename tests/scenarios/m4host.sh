#!/bin/bash
source "$(dirname "$0")/_common.sh"
P=7865
"$G" --headless --path . -s "$D" -- --host --port=$P --name=Hostess --role=officer --world=m4host --fresh --timescale=12 --start=06:10 --tag=H --quitat=34 --logevery=10 \
  --teleportat=3,8.5:-15.0:1.08 --do=16,count --tpnpc=18,Hostess:pops --talk=19,pops --choose=19.8,welfare --choose=20.5,leave \
  --tp=21,Dex:10.6:-17.4 --teleportat=21,6:-16.3:-1.45 --file=26,1 --do=28,list --do=30,state > "$OUT/m4h_H.log" 2>&1 &
sleep 2
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Dex --role=inmate --tag=C --quitat=30 --logevery=10 --do=12,count --do=28,state > "$OUT/m4h_C.log" 2>&1 &
wait

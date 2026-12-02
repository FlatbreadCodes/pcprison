#!/bin/bash
source "$(dirname "$0")/../scenarios/_common.sh"
O=$OUT/shots; mkdir -p "$O"
P=7864
export DISPLAY=:85; Xvfb :85 -screen 0 1280x720x24 >/dev/null 2>&1 & XP=$!; sleep 1
R="$G --path . --rendering-driver opengl3 --resolution 1280x720 --script "$D" --"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m4shots --fresh --timescale=12 --start=06:10 --tag=S --quitat=66 --logevery=100 \
  --tp=4,Morgan:8.3:-14.6 --tp=4,Reyes:0:-16.2 --tp=4,Dex:-7:2 --tp=8,Reyes:-6:-20.8 \
  --tp=22,Dex:2.15:-21.35 --tp=23,Reyes:9:-15.4 \
  --tp=25.5,Morgan:10:7 --tpnpc=27,Morgan:pops --tp=27.5,Reyes:-6.8:1.5 --tp=29.5,Reyes:10:7.3 --tpnpc=30,Morgan:kevin --tp=31.5,Reyes:-13.2:9.2 \
  --tpnpc=33,Morgan:fifty --tpnpc=36,Morgan:kevin --tpnpc=39,Morgan:callahan \
  --tp=41,Reyes:5:-17.5 --tp=41,Morgan:6:-16.3 --tp=41,Dex:10.6:-17.4 > "$OUT/m4s_S.log" 2>&1 &
SP=$!
sleep 2
$R --join=127.0.0.1 --port=$P --name=Morgan --role=officer --tag=A --quitat=62 --logevery=100 --camyaw=1.08 \
  --shot=13,$O/01_officer_count_due.png --do=18,count --shot=19.5,$O/02_count_result.png \
  --talk=25.8,pops --shot=26.4,$O/03_officer_talk_options.png --choose=26.6,welfare --shot=27.2,$O/04_welfare_reply.png --choose=27.6,leave \
  --talk=28.8,kevin --choose=29.6,welfare --choose=30.3,leave --talk=31.8,fifty --choose=32.6,welfare --choose=33.3,leave \
  --talk=34.8,kevin --choose=35.6,intel --shot=36.1,$O/05_intel_reply.png --choose=36.6,leave \
  --talk=37.8,callahan --choose=38.6,instruct --shot=39.1,$O/06_instruction_followed.png \
  --yaw=39.5,-1.45 --hud=43,file --shot=43.8,$O/07_report_choose.png --file=44.5,1 --hud=44.6,none --file=45.5,1 \
  --hud=50,log --shot=51.5,$O/08_report_log.png --hud=53,none --shot=54,$O/09_duties_done.png > "$OUT/m4s_A.log" 2>&1 &
AP=$!
"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=Reyes --role=officer --tag=B --quitat=63 --logevery=100 \
  --do=23,count --yaw=38,-1.55 --file=43,1 > "$OUT/m4s_B.log" 2>&1 &
BP=$!
$R --join=127.0.0.1 --port=$P --name=Dex --role=inmate --tag=C --quitat=64 --logevery=100 --camyaw=2.6 \
  --shot=10,$O/10_inmate_cell.png --do=44,count --do=44.5,fakelist --shot=45.5,$O/11_inmate_refused.png > "$OUT/m4s_C.log" 2>&1 &
CP=$!
wait $AP $BP $CP $SP
kill $XP

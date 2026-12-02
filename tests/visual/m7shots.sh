#!/bin/bash
# Milestone 7 screenshots: Ann (inmate) and Bea (officer) as rendered clients of a
# dedicated server: the hatch, the run menu, inside a run together, the exit, back in the prison.
source "$(dirname "$0")/../scenarios/_common.sh"
P=7896
O=$OUT/shots; mkdir -p "$O"
export DISPLAY=:89; Xvfb :89 -screen 0 1280x720x24 >/dev/null 2>&1 & XP=$!; sleep 1
R="$G --path . --rendering-driver opengl3 --resolution 1280x720 --script "$D" --"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m7shots --fresh --tag=S --quitat=34 --logevery=100 \
  --tpdeploy=7,* --tpexit=20,Ann --do=22,insts > "$OUT/m7v_S.log" 2>&1 &
sleep 2
$R --join=127.0.0.1 --port=$P --name=Ann --player=m7vann --tag=A --quitat=30 --logevery=100 --camyaw=-1.57 \
  --shot=8,$O/m7_01_hatch_prompt.png --hud=8.5,deploy --shot=9.5,$O/m7_02_run_menu_empty.png --inst=10,create \
  --shot=12.5,$O/m7_03_in_run_alone.png --shot=16.5,$O/m7_04_in_run_with_bea.png --shot=19,$O/m7_05_exit_prompt.png \
  --inst=19.5,return --shot=21.5,$O/m7_06_back_in_prison.png > "$OUT/m7v_A.log" 2>&1 &
AP=$!
$R --join=127.0.0.1 --port=$P --name=Bea --role=officer --player=m7vbea --tag=B --quitat=30 --logevery=100 --camyaw=1.57 \
  --hud=11,deploy --shot=12,$O/m7_07_bea_menu_shows_run.png --inst=13,join:1 --shot=16,$O/m7_08_bea_in_run_sees_ann.png > "$OUT/m7v_B.log" 2>&1 &
BP=$!
wait $AP $BP
wait
kill $XP

#!/bin/bash
# Milestone 9 screenshots: Ann as a rendered client of a dedicated server, in a raid:
# the run banner with the extraction points, the search prompt, a search in progress,
# the container beside her carry, after Take all, a floor item, the extraction prompt,
# extracting, and back in the prison.
source "$(dirname "$0")/../scenarios/_common.sh"
P=7975
O=$OUT/shots; mkdir -p "$O"
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
rm -f "$USERDIR/profiles/m9vann.key"   # a new Ann each time (one supply bundle)
export DISPLAY=:89; Xvfb :89 -screen 0 1280x720x24 >/dev/null 2>&1 & XP=$!; sleep 1
R="$G --path . --rendering-driver opengl3 --resolution 1280x720 --script "$D" --"
"$G" --headless --path . -s "$D" -- --server --port=$P --world=m9shots --fresh --loot-seed=7 --tag=S --quitat=46 --logevery=100 \
  --tpinv=7,Ann:shelf --tpdeploy=10,Ann --tpspot=14,Ann:WsBench1 --tpspot=25,Ann:FloorCorridorE --tpext=30,Ann:EastGate > "$OUT/m9v_S.log" 2>&1 &
sleep 2
$R --join=127.0.0.1 --port=$P --name=Ann --player=m9vann --tag=A --quitat=40 --logevery=100 --camyaw=${YAW:-3.14} \
  --inv=6,supplies --inst=9,create --shot=14,$O/m9_01_search_prompt.png --raid=15,search:WsBench1 --shot=16,$O/m9_02_searching.png \
  --shot=18.5,$O/m9_03_container_open.png --raid=19.5,takeall --shot=20.5,$O/m9_04_taken.png --inv=21.5,close \
  --shot=25.5,$O/m9_05_pickup_prompt.png --raid=26.5,pickup:FloorCorridorE \
  --shot=30,$O/m9_06_extract_prompt.png --raid=31,extract --shot=32.5,$O/m9_07_extracting.png --shot=36,$O/m9_08_back_in_prison.png \
  --raid=37,state > "$OUT/m9v_A.log" 2>&1 &
wait
kill $XP

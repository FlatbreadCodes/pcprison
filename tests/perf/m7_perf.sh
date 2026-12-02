#!/bin/bash
# Milestone 7 performance: the dedicated server's own CPU use with 21 real clients
# connected, in three layouts (Linux only: reads /proc). Not part of run_all.sh.
#   hub    everyone stays in the prison (the Milestone 6 situation)
#   one    20 players in one scavenging run, 1 in the prison
#   three  three runs of 7 players each
# Prints the server's CPU % over a 6 s window (100% = one full core) and its
# memory. The clients run on the same machine, so compare the layouts with each
# other rather than reading the numbers as absolute.
source "$(dirname "$0")/../scenarios/_common.sh"
P=7895
N=21
for MODE in hub one three; do
	"$G" --headless --path . -s "$D" -- --server --port=$P --world=m7perf --fresh --tag=S --quitat=48 --logevery=100 \
	  --tpdeploy=14,* --tpdeploy=17,* --tpdeploy=20,* --tpdeploy=23,* --do=34,insts > "$OUT/m7perf_${MODE}_S.log" 2>&1 &
	SP=$!
	sleep 2
	for i in $(seq 1 $N); do
		n=$(printf "Q%02d" $i)
		act=""
		if [ $MODE = one ]; then
			if [ $i -eq 1 ]; then act="--inst=14,create"; elif [ $i -le 20 ]; then act="--inst=$(awk "BEGIN{print 15 + 0.4 * $i}"),join:1"; fi
		elif [ $MODE = three ]; then
			if [ $i -eq 1 ] || [ $i -eq 8 ] || [ $i -eq 15 ]; then act="--inst=$(awk "BEGIN{print 13 + $i * 0.15}"),create"
			else act="--inst=$(awk "BEGIN{print 18 + 0.3 * $i}"),join:$(( (i - 1) / 7 + 1 ))"; fi
		fi
		"$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --name=$n --player=m7p$n --tag=$n --quitat=44 --logevery=100 $act > "$OUT/m7perf_${MODE}_$n.log" 2>&1 &
		sleep 0.1
	done
	sleep 28
	a=$(awk '{print $14 + $15}' /proc/$SP/stat); sleep 6; b=$(awk '{print $14 + $15}' /proc/$SP/stat)
	rss=$(awk '/VmRSS/ {print $2}' /proc/$SP/status)
	echo "$MODE: server CPU $(awk "BEGIN{printf \"%.0f\", ($b - $a) / $(getconf CLK_TCK) / 6 * 100}")% of one core, memory $((rss / 1024)) MB"
	wait
	grep "SERVER INSTANCES" "$OUT/m7perf_${MODE}_S.log" | cut -c1-140
done

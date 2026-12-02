#!/bin/bash
# Runs every automated test: the script parse check, the multiplayer scenarios
# (headless servers and clients on 127.0.0.1), the log checks and the Milestone 6
# save and profile tests, and the Milestone 7 instance tests. Takes about 15 minutes. Exits 1 if anything failed.
#   GODOT=/path/to/Godot_v4.5.1 tests/run_all.sh          (default: "godot" on PATH)
#   tests/run_all.sh quick        just the parse check, the M6 tests and the M7 instance test (about 3 minutes)
cd "$(dirname "$0")/.."
G="${GODOT:-godot}"
export OUT="${OUT:-$PWD/tests/out}"
mkdir -p "$OUT"
results=()
run() {  # name, command...
	local name=$1; shift
	echo "=== $name"
	if "$@" > "$OUT/run_$name.txt" 2>&1; then results+=("PASS  $name"); else results+=("FAIL  $name   (see tests/out/run_$name.txt)"); fi
	tail -1 "$OUT/run_$name.txt"
}
"$G" --headless --path . --import > "$OUT/import.txt" 2>&1
run parse "$G" --headless --path . -s res://tests/driver/parse_check.gd
if [ "$1" != "quick" ]; then
	# Order matters: each *persist test restarts the world its *run test made.
	for s in m4run m4persist m4night m4host m5run m5persist m5npc m5night; do
		echo "=== $s (scenario)"
		tests/scenarios/$s.sh > "$OUT/scenario_$s.txt" 2>&1
		run "$s" python3 tests/check.py "$s"
	done
fi
run m6_saves tests/scenarios/m6_saves.sh
run m6_profiles tests/scenarios/m6_profiles.sh
run m7_instances tests/scenarios/m7_instances.sh
if [ "$1" != "quick" ]; then
	run m7_capacity tests/scenarios/m7_capacity.sh   # 21 real clients: about 1 minute, heavy on CPU
fi
echo
echo "=== Summary"
printf '%s\n' "${results[@]}"
for r in "${results[@]}"; do [[ $r == FAIL* ]] && exit 1; done
exit 0

#!/bin/bash
# Runs every automated test: the script parse check, the multiplayer scenarios
# (headless servers and clients on 127.0.0.1), the log checks and the Milestone 6
# save and profile tests, the Milestone 7 instance tests and the Milestone 8 inventory,
# lease and crash tests, and the Milestone 9 raid tests. Takes about 35 minutes.
# Exits 1 if anything failed.
#   GODOT=/path/to/Godot_v4.5.1 tests/run_all.sh          (default: "godot" on PATH)
#   tests/run_all.sh quick        just the parse check, the M6 tests, the M7 instance test and the
#                                 M8 and M9 unit tests, the M8 inventory test and the M9 raid test
#                                 (about 8 minutes)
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
run m8_unit "$G" --headless --path . -s res://tests/driver/m8_unit.gd   # simulated: item rules, leases, journal recovery
run m8_inventory tests/scenarios/m8_inventory.sh                          # real clients
run m8_host tests/scenarios/m8_host.sh                                    # host mode + a real client
run m9_unit "$G" --headless --path . -s res://tests/driver/m9_unit.gd   # simulated: loot tables, loot generation, takes, profile v3
run m9_host tests/scenarios/m9_host.sh                                    # host mode + a real client in one raid
run m9_raid tests/scenarios/m9_raid.sh                                    # real clients: search, take, pick up, forged requests, late join, extraction
run maint_unit "$G" --headless --path . -s res://tests/driver/maint_unit.gd  # simulated: world lock decisions, process checks
run maint_worldlock tests/scenarios/maint_worldlock.sh                       # real servers: one server per world
if [ "$1" != "quick" ]; then
	run m7_capacity tests/scenarios/m7_capacity.sh   # 21 real clients: about 1 minute, heavy on CPU
	run m8_leases tests/scenarios/m8_leases.sh       # two real servers sharing profiles: about 2 minutes
	run m8_crash tests/scenarios/m8_crash.sh         # servers killed mid-save: about 4 minutes
	run m9_reconnect tests/scenarios/m9_reconnect.sh       # real clients: the reconnect window, reservations, a second server: about 1 minute
	run m9_extract_crash tests/scenarios/m9_extract_crash.sh   # servers killed mid-raid and at extraction: about 5 minutes
	run maint_reconnect tests/scenarios/maint_reconnect.sh   # real clients reconnecting with one key: about 2 minutes (step e needs root)
fi
echo
echo "=== Summary"
printf '%s\n' "${results[@]}"
for r in "${results[@]}"; do [[ $r == FAIL* ]] && exit 1; done
exit 0

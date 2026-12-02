# Shared setup for the scenario scripts (sourced, not run).
#   GODOT  the Godot 4.5.1 executable (default: "godot" on your PATH)
#   OUT    where logs and screenshots go (default: tests/out, ignored by git)
# Scenario scripts run real headless servers and clients on 127.0.0.1 and write
# test worlds (named m4test, m5test, ...) and player keys in Godot's user folder.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
G="${GODOT:-godot}"
D="$ROOT/tests/driver/drive.gd"
OUT="${OUT:-$ROOT/tests/out}"
mkdir -p "$OUT"
cd "$ROOT"

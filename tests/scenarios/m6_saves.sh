#!/bin/bash
# Milestone 6: save versioning. Old saves (M2-M5) load and are migrated with a
# backup; a save from a newer game, a damaged one and one that can't be migrated
# are refused and left byte-for-byte untouched; --fresh archives instead of deleting.
source "$(dirname "$0")/_common.sh"
P=7891
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
SAVES="$USERDIR/saves"
mkdir -p "$SAVES"
rm -f "$SAVES"/t6-*.json* "$SAVES"/backups/t6-*  # this test's own worlds only
run_server() {  # world name, extra args...; prints the exit code
	local w=$1; shift
	"$G" --headless --path . -s "$D" -- --server --port=$P --world=$w --tag=S --quitat=4 --logevery=100 "$@" > "$OUT/m6s_$w.log" 2>&1
	echo $?
}
for f in m2 m3 m4 m5 m7 newer damaged broken; do
	cp "tests/fixtures/saves/${f}_world.json" "$SAVES/t6-$f.json"
	code=$(run_server t6-$f)
	echo "$code" > "$OUT/m6s_t6-$f.exit"
done
# A migrated save loads again as it is (no second migration).
cp "$OUT/m6s_t6-m5.log" "$OUT/m6s_t6-m5-first.log"
code=$(run_server t6-m5); echo "$code" > "$OUT/m6s_t6-m5-again.exit"; mv "$OUT/m6s_t6-m5.log" "$OUT/m6s_t6-m5-again.log"
mv "$OUT/m6s_t6-m5-first.log" "$OUT/m6s_t6-m5.log"
# --fresh moves the old save aside (a copy of the M4 world under another name).
cp tests/fixtures/saves/m4_world.json "$SAVES/t6-fresh.json"
code=$(run_server t6-fresh --fresh); echo "$code" > "$OUT/m6s_t6-fresh.exit"
# A host (not a dedicated server) with a save from a newer game: back to the menu with the reason.
cp tests/fixtures/saves/newer_world.json "$SAVES/t6-hostnewer.json"
"$G" --headless --path . -s "$D" -- --host --port=$P --world=t6-hostnewer --name=Host --tag=H --quitat=4 --logevery=100 > "$OUT/m6s_t6-hostnewer.log" 2>&1
echo $? > "$OUT/m6s_t6-hostnewer.exit"
SAVES="$SAVES" ROOT="$ROOT" OUT="$OUT" python3 - <<'PY'
import json, os, glob, hashlib, sys
saves, root, out = os.environ['SAVES'], os.environ['ROOT'], os.environ['OUT']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1
def log(name): return open(f'{out}/m6s_{name}.log').read()
def code(name): return open(f'{out}/m6s_{name}.exit').read().strip()
def sha(p): return hashlib.sha256(open(p,'rb').read()).hexdigest()
def same(a, b):  # Godot reads every JSON number back as a float: 375 and 375.0 are the same value
    norm = lambda x: json.loads(json.dumps(x), parse_int=float)
    return json.dumps(norm(a), sort_keys=True) == json.dumps(norm(b), sort_keys=True)
for f in ['m2', 'm3', 'm4', 'm5', 'm7']:
    fx = json.load(open(f'{root}/tests/fixtures/saves/{f}_world.json'))
    v = int(fx.get('save_version', 1))
    w = f't6-{f}'
    text = log(w)
    total = fx['clock_minutes']; m = int(total) % 1440
    stamp = "Day %d, %02d:%02d" % (int(total) // 1440 + 1, m // 60, m % 60)
    backups = glob.glob(f'{saves}/backups/{w}-v{v}-*.json')
    if True:  # (every migrated fixture)
        check(f"Restored world '{w}': {stamp}" in text, f"{f}: restored at the saved time ({stamp})")
        check(f"Updated from save version {v} to 3" in text, f"{f}: migrated from version {v} to 3")
        check(code(w) == '0', f"{f}: server ran and stopped normally")
        check(len(backups) == 1 and sha(backups[0]) == sha(f'{root}/tests/fixtures/saves/{f}_world.json'), f"{f}: the original kept byte-for-byte in saves/backups")
        new = json.load(open(f'{saves}/{w}.json'))
        check(new.get('save_version') == 3 and new.get('migrations', [{}])[-1].get('from') == v, f"{f}: written back as version 3, with its migration recorded")
        check(isinstance(new.get('player_cells'), dict), f"{f}: has the player_cells section (Milestone 8)")
        check(set(new['npcs']) == set(fx['npcs']), f"{f}: all {len(fx['npcs'])} NPCs kept")
        same_rel = same(new['relationships'], fx['relationships'])
        check(same_rel, f"{f}: relationships kept")
        for section in ['officer', 'reports', 'discipline']:
            if section in fx:
                check(same(new[section], fx[section]), f"{f}: {section} kept exactly")
again = open(f'{out}/m6s_t6-m5-again.log').read()
check("Restored world 't6-m5'" in again and "Updated from save version" not in again, "m5 again: a version-3 save loads with no second migration")
for f, why in [('newer', 'newer game'), ('damaged', "can't be read"), ('broken', 'failed')]:
    w = f't6-{f}'
    text = log(w)
    check(f"REFUSED to start world '{w}'" in text and why in text, f"{f}: refused ({why})")
    check(code(w) == '1', f"{f}: the dedicated server stopped with exit code 1")
    check(sha(f'{saves}/{w}.json') == sha(f'{root}/tests/fixtures/saves/{f}_world.json'), f"{f}: the save file is untouched")
host = log('t6-hostnewer')
check("REFUSED to start world 't6-hostnewer'" in host and "Session ended. Can't start world 't6-hostnewer'" in host, "host: a refused world ends the session with the reason (back to the menu)")
check(sha(f'{saves}/t6-hostnewer.json') == sha(f'{root}/tests/fixtures/saves/newer_world.json'), "host: the save file is untouched")
fresh = log('t6-fresh')
moved = glob.glob(f'{saves}/backups/t6-fresh-replaced-*.json')
check("Starting 't6-fresh' over: the old save was moved to" in fresh and len(moved) == 1, "--fresh: the old save was moved to saves/backups, not deleted")
check(len(moved) == 1 and sha(moved[0]) == sha(f'{root}/tests/fixtures/saves/m4_world.json'), "--fresh: the moved file is the old world, byte-for-byte")
check("New world 't6-fresh'" in fresh and code('t6-fresh') == '0', "--fresh: a new world started")
for name in glob.glob(f'{out}/m6s_*.log'):
    t = open(name).read()
    bad = [l for l in t.splitlines() if l.startswith('SCRIPT ERROR')]
    check(not bad, f"{os.path.basename(name)}: no script errors")
print("M6 SAVES: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

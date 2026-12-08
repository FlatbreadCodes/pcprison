#!/bin/bash
# Milestone 6: player profiles. A profile is created on first join, updated on
# every join and leave, survives a server restart (same identity), is never made
# for a session-only identity (a key already in use), stays out of the world save,
# and a damaged profile is left untouched (the player plays without one).
source "$(dirname "$0")/_common.sh"
P=7892
USERDIR="$("$G" --headless --path . -s res://tests/driver/userdir.gd 2>/dev/null | sed -n 's/^USERDIR=//p')"
[ -n "$USERDIR" ] || { echo "FAIL could not find Godot's user folder"; exit 1; }
rm -f "$USERDIR/profiles/t6ann.key"   # a brand-new player
server() { "$G" --headless --path . -s "$D" -- --server --port=$P --world=t6-prof --tag=S --logevery=100 "$@"; }
client() { "$G" --headless --path . -s "$D" -- --join=127.0.0.1 --port=$P --tag=C --logevery=100 "$@"; }
# Run 1: Ann joins, leaves, joins again while "Annie" tries the same key.
server --fresh --quitat=16 > "$OUT/m6p_S1.log" 2>&1 &
sleep 2
client --name=Ann --player=t6ann --quitat=4 > "$OUT/m6p_C1.log" 2>&1
client --name=Ann --player=t6ann --quitat=8 > "$OUT/m6p_C2.log" 2>&1 &
sleep 2
client --name=Annie --player=t6ann --quitat=4 > "$OUT/m6p_C3.log" 2>&1
wait
# Run 2: the server restarts; Ann comes back.
server --quitat=8 > "$OUT/m6p_S2.log" 2>&1 &
sleep 2
client --name=Ann --player=t6ann --quitat=4 > "$OUT/m6p_C4.log" 2>&1
wait
KEY="$(cat "$USERDIR/profiles/t6ann.key")"
ID="player-$(printf '%s' "$KEY" | sha256sum | cut -c1-16)"
PROFILE="$USERDIR/player_profiles/$ID.json"
cp "$PROFILE" "$OUT/m6p_profile_after_run2.json"
# Run 3: the profile file is damaged; Ann joins anyway, and the file must stay as it is.
printf '{"identity": "%s", "sessions": 3, ' "$ID" > "$PROFILE"
cp "$PROFILE" "$OUT/m6p_damaged_before.json"
server --quitat=8 > "$OUT/m6p_S3.log" 2>&1 &
sleep 2
client --name=Ann --player=t6ann --quitat=4 > "$OUT/m6p_C5.log" 2>&1
wait
cp "$PROFILE" "$OUT/m6p_damaged_after.json"
cp "$OUT/m6p_profile_after_run2.json" "$PROFILE"   # leave a good profile behind
# Run 4 (Milestone 8): a profile written by the 0.7.0 game (profile version 1, no
# inventory) and its player key. Joining migrates it to the current version (3 since
# Milestone 9: 1 -> 2 -> 3) with a backup.
OLDID=player-9bdf3ebbe7ae00e2
cp tests/fixtures/profiles/m7_profile.key "$USERDIR/profiles/t6old.key"
rm -f "$USERDIR/player_profiles/backups/$OLDID-v1-"* "$USERDIR/player_profiles/leases/$OLDID.json" "$USERDIR/player_profiles/journal/$OLDID.json"
cp tests/fixtures/profiles/m7_profile.json "$USERDIR/player_profiles/$OLDID.json"
server --quitat=8 > "$OUT/m6p_S4.log" 2>&1 &
sleep 2
client --name=Oldie --player=t6old --quitat=5 --inv=3,state > "$OUT/m6p_C6.log" 2>&1
wait
ID="$ID" OLDID="$OLDID" ROOT="$ROOT" USERDIR="$USERDIR" OUT="$OUT" python3 - <<'PY'
import json, os, glob, sys
ident, user, out = os.environ['ID'], os.environ['USERDIR'], os.environ['OUT']
fails = 0
def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what); fails += 0 if ok else 1
L = lambda n: open(f'{out}/m6p_{n}.log').read()
s1, s2, s3 = L('S1'), L('S2'), L('S3')
check(f"identity {ident})" in s1 and f"Created {ident} profile for Ann: session 1" in s1, "first join creates a profile (session 1)")
check(f"Loaded {ident} profile for Ann: session 2" in s1, "rejoining the same server: session 2")
check("That player key is already in use" in s1 and "registered as 'Annie' (inmate, identity session-" in s1, "a second game with the same key gets a session-only identity")
check("profile for Annie" not in s1, "no profile is made for the session-only identity")
check(f"registered as 'Ann' (inmate, identity {ident})" in s2 and f"Loaded {ident} profile for Ann: session 3" in s2, "after a server restart: same identity, session 3")
p = json.load(open(f'{out}/m6p_profile_after_run2.json'))
check(p['identity'] == ident and p['profile_version'] == 3, "the profile file names its identity and version (3 since Milestone 9)")
check(p['sessions'] == 3 and p['names'] == ['Ann'] and p['last_role'] == 'inmate', "sessions 3, names [Ann], last role inmate")
check('t6-prof' in p['worlds'] and p['play_seconds'] >= 4, "worlds visited and play time recorded (%s s)" % p['play_seconds'])
check(p['lease'] == {}, "the lease is cleared once the player left")
check(not glob.glob(f'{user}/player_profiles/session-*'), "no profile files for session-only identities")
world = open(f'{user}/saves/t6-prof.json').read()
check('play_seconds' not in world and '"sessions"' not in world and 'lease' not in world, "nothing from the profile is in the world save")
check("Playing without a profile; the file is left untouched" in s3, "a damaged profile: the player joins without one")
check(open(f'{out}/m6p_damaged_before.json').read() == open(f'{out}/m6p_damaged_after.json').read(), "a damaged profile file is left untouched")
import hashlib, re
old, root = os.environ['OLDID'], os.environ['ROOT']
s4 = L('S4')
check(f"{old}: updated from profile version 1 to 3" in s4 and f"Loaded {old} profile for Oldie: session 2" in s4, "a 0.7.0 profile (version 1) is updated to the current version (3) when its player joins")
bk = glob.glob(f'{user}/player_profiles/backups/{old}-v1-*.json')
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
check(len(bk) == 1 and sha(bk[0]) == sha(f'{root}/tests/fixtures/profiles/m7_profile.json'), "the version-1 original is kept byte-for-byte in player_profiles/backups")
np = json.load(open(f'{user}/player_profiles/{old}.json'))
fx = json.load(open(f'{root}/tests/fixtures/profiles/m7_profile.json'))
check(np['profile_version'] == 3 and np['raid'] == {} and np['realm'] == 'local' and np['inventory']['backpack']['size'] == 12 and not any(np['inventory']['backpack']['slots']), "it now has an empty 12-slot backpack, no raid marker and realm local")
check(np['created_unix'] == fx['created_unix'] and np['names'] == ['Oldie'] and np['sessions'] == 2, "everything it had is kept (created time, names, sessions + 1)")
view = json.loads(re.findall(r'INV (\{.*\})', L('C6'))[-1])['view']
check(view.get('why') == '' and view['bp']['size'] == 12, "the player's game shows the (empty) backpack")
for n in ['S1', 'S2', 'S3', 'S4', 'C1', 'C2', 'C3', 'C4', 'C5', 'C6']:
    check('SCRIPT ERROR' not in L(n), f"m6p_{n}.log: no script errors")
print("M6 PROFILES: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
PY

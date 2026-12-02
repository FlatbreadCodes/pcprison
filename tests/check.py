#!/usr/bin/env python3
"""Checks the logs the Milestone 4 and 5 scenarios write (tests/out) against what
must have happened. Prints PASS/FAIL per check and exits 1 if anything failed.

    python3 tests/check.py [scenario ...]     (default: every scenario with logs)

Only outcomes the game decides the same way every run are checked. NPC choices
that depend on the exact prison minute (which inmate refuses an order) are not.
"""
import os, re, sys

OUT = os.environ.get("OUT", os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
# Lines Godot prints that are not our errors (they come from the test machine).
ALLOWED_ERRORS = [
    "Unable to send packet on channel",   # ENet: a client closed at the same instant the server sent to it
]
fails = 0


def log(name):
    path = os.path.join(OUT, name + ".log")
    return open(path, encoding="utf-8", errors="replace").read() if os.path.exists(path) else None


def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1


def has(name, pattern, what=None, count=None):
    text = log(name) or ""
    n = len(re.findall(pattern, text))
    ok = n == count if count is not None else n > 0
    check(ok, "%s: %s%s" % (name, what or pattern, "" if ok else "  (found %d)" % n))


def clean(names):
    for name in names:
        text = log(name)
        if text is None:
            check(False, "%s: log exists" % name)
            continue
        bad = [l for l in text.splitlines() if (l.startswith("SCRIPT ERROR") or l.startswith("ERROR:"))
               and not any(a in l for a in ALLOWED_ERRORS)]
        check(not bad, "%s: no errors%s" % (name, "" if not bad else "  (" + bad[0][:120] + ")"))


def m4run():
    clean(["m4_S", "m4_A", "m4_B", "m4_C"])
    has("m4_S", r"\[Count\] Morning count at Day 1 06:\d\d by Morgan: 10 of 11 accounted for; not where expected: Dex", "Morgan's count: Dex missing")
    has("m4_S", r"\[Count\] Morning count at Day 1 06:\d\d by Reyes: 11 of 11 accounted for\.", "Reyes's recount: 11 of 11")
    has("m4_S", r"\[Report\] #1 In a staff area: Dex at the staff door", "staff-area report filed")
    has("m4_S", r'"kind":"patrol"[^}]*"status":"done"', "patrol 5/5 done")
    has("m4_S", r'"kind":"welfare"[^}]*"status":"done"', "welfare 3/3 done")
    has("m4_S", r"Morning count \(06:15\)\",\"result\":\"10/11\",\"status\":\"done\"", "count credited once, to the first count")
    has("m4_C", r"Only officers can run a count\.", "inmate refused a count")
    has("m4_C", r"Officers only\.", "inmate refused report actions")


def m4persist():
    clean(["m4p_S", "m4p_A"])
    has("m4p_S", r"Restored world 'm4test'", "world restored")
    has("m4p_A", r"Morning count \(06:15\): done by Morgan", "duty board restored")
    has("m4p_A", r'REPORT LOG \["#', "reports restored")


def m4night():
    clean(["m4n_S", "m4n_A", "m4n_C"])
    has("m4n_S", r"Evening count \(21:30\) was missed", "evening count missed at 22:00")
    has("m4n_S", r"Night shift started", "night shift board")
    has("m4n_S", r"\[Count\] Cell count at Day 2 00:\d\d by Night", "overnight cell count")
    has("m4n_A", r"Overnight cell count: done by Night", "overnight count credited")


def m4host():
    clean(["m4h_H", "m4h_C"])
    has("m4h_H", r"by Hostess: 10 of 11", "host officer runs a count")
    has("m4h_C", r"Only officers can run a count\.", "inmate refused a count")


def m5run():
    clean(["m5_S", "m5_A", "m5_B", "m5_C"])
    has("m5_S", r"Sgt\. Morrow gives Dex a warning: In a staff area", "NPC officer's call-out is a warning")
    has("m5_S", r"Reyes gives Dex a write-up: In a staff area", "write-up")
    has("m5_S", r"Reyes gives Dex a write-up", "only one write-up for that incident", count=1)
    has("m5_S", r"Refused from Reyes: write-up not allowed \(Already written up", "duplicate write-up refused")
    has("m5_S", r"Refused from Morgan: no matching incident \(r999\)", "made-up incident refused")
    has("m5_S", r"Morgan gives Dex a warning: Missing at count", "warning from own observation")
    has("m5_S", r"Refused from Reyes: too far from Dex", "too far refused")
    has("m5_S", r"Dex acknowledged 3 record entries", "inmate acknowledges")
    has("m5_S", r"Refused from Dex: not an officer", "inmate's forged requests refused", count=3)


def m5persist():
    clean(["m5p_S", "m5p_A", "m5p_C"])
    has("m5p_S", r"Restored world 'm5test'", "world restored")
    has("m5p_C", r'"summary":"2 warnings, 1 write-up on record"', "Dex's record after a restart")


def m5npc():
    clean(["m5n_S", "m5n_A", "m5n_B", "m5n_C"])
    text = log("m5n_S") or ""
    check(len(re.findall(r"Morgan gives .* a warning: Missing at count", text)) >= 3, "m5n_S: at least 3 NPC warnings")
    check(len(re.findall(r"'s response: (accepted|disputed|hostile)", text)) >= 3, "m5n_S: NPCs respond to discipline")
    has("m5n_S", r"Refused from Reyes: write-up not allowed \(Already warned", "minor incident: warning only")
    has("m5n_S", r"Reyes gives Dex a write-up: Running on the block", "repeat: second running incident written up", count=1)


def m5night():
    clean(["m5r1_S", "m5r1_B", "m5r1_C", "m5r2_S", "m5r2_B", "m5r2_C"])
    has("m5r1_S", r"Dex's record is flagged for review: 3 write-ups", "review after 3 write-ups")
    has("m5r2_S", r"Restored world 'm5night'", "world restored")
    ids = [re.findall(r"registered as 'Dex' \(inmate, identity (player-[0-9a-f]+)\)", log(n) or "") for n in ("m5r1_S", "m5r2_S")]
    check(ids[0] and ids[1] and ids[0][0] == ids[1][0], "m5night: Dex keeps the same identity after a restart")
    has("m5r2_C", r'"review":true', "review flag after a restart")
    has("m5r2_S", r"Dex acknowledged 3 record entries", "acknowledge after a restart")


SCENARIOS = {"m4run": m4run, "m4persist": m4persist, "m4night": m4night, "m4host": m4host,
             "m5run": m5run, "m5persist": m5persist, "m5npc": m5npc, "m5night": m5night}

if __name__ == "__main__":
    for name in sys.argv[1:] or SCENARIOS:
        print("--- " + name)
        SCENARIOS[name]()
    print("CHECKS: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
    sys.exit(1 if fails else 0)

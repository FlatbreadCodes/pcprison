extends RefCounted
## CrashPoints: testing only. Lets the crash tests stop the server process dead
## (no clean shutdown, no saving) at a named point inside an inventory transfer or
## a file write, to prove nothing is duplicated or lost when that happens for real.
##
## Armed only by the command-line option --test-crash-at=<point>[@N] (main.gd). In a
## normal game `armed` is empty and at() does nothing.
##
## Points (see inventory_service.gd and safe_json.gd):
##   txn_after_journal     a transfer's journal is written, nothing else yet
##   txn_after_profile     ...and the backpack (profile) is written, not the stash
##   txn_after_stash       ...and the stash is written, the journal not yet removed
##   write_after_tmp:<folder>  inside a crash-safe write of a file in <folder> ("player_profiles",
##                         "journal", "<world>.stashes", "leases"): the new data is in <file>.tmp,
##                         the old file not yet moved
##   write_after_bak:<folder>  ...the old file has been moved to .bak, the new one not yet in place
##   extract_before_write  Milestone 9: an extraction, before its one profile write (profiles.gd end_raid)
##   extract_after_write   ...right after it, before the player is moved back to the prison
##   abandon_before_write  a raid abandoned (reconnect window ran out), before its write
##   abandon_after_write   ...right after it

## "point" or "point@N" (only the Nth time that point is reached).
static var armed := ""
static var _hits := 0


static func at(point: String) -> void:
	if armed == "" or point != armed.get_slice("@", 0):
		return
	_hits += 1
	if armed.contains("@") and _hits != int(armed.get_slice("@", 1)):
		return
	printerr("[TEST] CRASH at %s: stopping the process now (no clean shutdown)." % point)
	OS.kill(OS.get_process_id())
	OS.delay_msec(5000)

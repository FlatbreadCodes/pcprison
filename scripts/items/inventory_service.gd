extends Node
## InventoryService: backpacks and cell stashes. The server decides everything.
##
## What a player has:
##   - a backpack (ItemDB.backpack_slots() slots), saved in their player profile:
##     it goes wherever they go (Profiles autoload, profile_store.gd);
##   - a cell stash (ItemDB.stash_slots() slots) in each prison, saved with that
##     prison's world (stash_store.gd), opened at the footlocker in their own cell.
##
## Clients only ask: "move this stack (uid) from that slot to this slot", "move it to
## the other container", "give me the test bundle", "throw this away". The server
## checks who is asking (their identity and lease), that the stack really is where
## they say (its uid), the slots, quantities and stack limits, and for the stash that
## they are an inmate standing at their own footlocker. It works the result out on a
## copy (inventory.gd), checks nothing was created, lost or doubled (audit), saves it,
## and only then makes it live and sends the player their new view.
##
## Saving (crash safety):
##   - a change inside the backpack: one crash-safe write of the profile;
##   - a change inside the stash: one crash-safe write of the stash file;
##   - a move between them: the transfer journal (inventory_journal.gd): journal,
##     profile, stash, then the journal is deleted; a crash anywhere is finished
##     the next time the player's data is loaded.
## Every write is lease-checked (Profiles.guarded / leases.gd).
##
## Repeated or replayed requests: every request carries a number that must be higher
## than the last one this peer sent, and names the exact stack (uid) and slot it
## moves. A request that arrives twice finds the stack gone and is refused, so it
## can't move (let alone copy) anything twice. Only the server makes uids.
##
## Raids (Milestone 9): while a player is in a scavenging run their backpack is the
## raid's *carry* (raid_sessions.gd), an in-memory copy. "bp" then means the carry:
## rearranging it changes only memory, nothing is written until they extract (one
## write, in profiles.gd). The stash and the supply shelf are in the prison, so they
## can't be used from a raid.
##
## Lives at Simulation/Inventory, the same path on every peer (RPCs).

## Client: this game's view changed (the HUD redraws).
signal changed

const ItemDB := preload("res://scripts/items/item_db.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const StashStore := preload("res://scripts/persistence/stash_store.gd")
const ProfileStore := preload("res://scripts/persistence/profile_store.gd")
const InventoryJournal := preload("res://scripts/persistence/inventory_journal.gd")
const CrashPoints := preload("res://scripts/persistence/crash_points.gd")

## How close (metres) to the footlocker in your cell to open your stash.
const LOCKER_RANGE := 1.7
const SHELF_RANGE := 2.0
const SUPPLY_COOLDOWN := 3.0
## At most this many requests a second from one player (more are ignored).
const MAX_REQUESTS_PER_SECOND := 12

## Client: the view the server sent (see _view_for). Empty until it arrives.
var view := {}
## Client: the result of this game's last request {"ok", "text", "seq"}.
var last_result := {}
var _seq := 0

# Server state.
var _stashes := {}        # identity -> {"data": stash file data, "why": String ("" = usable)}
var _last_seq := {}       # peer -> highest request number handled
var _budget := {}         # peer -> [window start msec, count]
var _supply_at := {}      # peer -> msec of the last bundle
var _sent_access := {}    # peer -> last "where am I" flags sent (to resend when they change)
var _access_timer := 0.0
var _clients_ready := {}  # peer -> true once their game has the world (asked for a view)

@onready var world: Node3D = owner if owner else get_parent().get_parent()
@onready var players_root: Node3D = world.get_node("Players")


func _ready() -> void:
	add_to_group("inventory_service")
	set_process(true)
	if not multiplayer.is_server():
		request_view.call_deferred()
		return
	Profiles.inventory_ready.connect(_on_inventory_ready)
	Network.player_departed.connect(_on_departed)
	# Entering or leaving a raid changes what "backpack" means (the carry): resend the view.
	Network.player_space_changed.connect(func(peer: int, _space: int) -> void: _push(peer))
	for identity in Profiles.online:   # the host, loaded before the world existed
		_on_inventory_ready(identity)


# --- Client side ---------------------------------------------------------------------------

func request_view() -> void:
	_req_view.rpc_id(Network.SERVER_ID)


## Move `qty` of the stack in from_c[from_slot] to to_c[to_slot] ("bp" = backpack, "st" = stash).
func move(from_c: String, from_slot: int, to_c: String, to_slot: int, qty: int) -> void:
	var s := _view_stack(from_c, from_slot)
	if s.is_empty():
		return
	_seq += 1
	_req_move.rpc_id(Network.SERVER_ID, _seq, from_c, from_slot, str(s.uid), to_c, to_slot, qty)


## Move the whole stack to the other container (backpack <-> stash).
func quick(from_c: String, from_slot: int) -> void:
	var s := _view_stack(from_c, from_slot)
	if s.is_empty():
		return
	_seq += 1
	_req_quick.rpc_id(Network.SERVER_ID, _seq, from_c, from_slot, str(s.uid))


func take_supplies() -> void:
	_seq += 1
	_req_supplies.rpc_id(Network.SERVER_ID, _seq)


## Hand a backpack stack back at the supply shelf (it's thrown away).
func discard(from_slot: int) -> void:
	var s := _view_stack("bp", from_slot)
	if s.is_empty():
		return
	_seq += 1
	_req_discard.rpc_id(Network.SERVER_ID, _seq, "bp", from_slot, str(s.uid))


## Testing only: send a request exactly as given (to check the server refuses forged ones).
func raw_request(kind: String, args: Array) -> void:
	match kind:
		"move":
			_req_move.rpc_id.callv([Network.SERVER_ID] + args)
		"quick":
			_req_quick.rpc_id.callv([Network.SERVER_ID] + args)
		"discard":
			_req_discard.rpc_id.callv([Network.SERVER_ID] + args)


func next_seq() -> int:
	_seq += 1
	return _seq


## Client: show a message from elsewhere (raid_sessions.gd) like a request's result.
func note(ok: bool, text: String) -> void:
	last_result = {"seq": -1, "ok": ok, "text": text, "at": Time.get_ticks_msec()}
	changed.emit()


func _view_stack(c: String, slot: int) -> Dictionary:
	var cont: Variant = view.get(c)
	if not (cont is Dictionary):
		return {}
	return Inventory.stack(cont, slot)


@rpc("authority", "call_local", "reliable")
func _view(data: Dictionary) -> void:
	view = data
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _result(seq: int, ok: bool, text: String) -> void:
	print("[Inventory] %s #%d: %s" % ["OK" if ok else "Refused", seq, text])
	last_result = {"seq": seq, "ok": ok, "text": text, "at": Time.get_ticks_msec()}
	changed.emit()


# --- Requests (server) ---------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func _req_view() -> void:
	if multiplayer.is_server():
		_clients_ready[_sender()] = true
		_push(_sender())


@rpc("any_peer", "call_local", "reliable")
func _req_move(seq: Variant, from_c: Variant, from_slot: Variant, uid: Variant, to_c: Variant, to_slot: Variant, qty: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var ctx := _begin(peer, seq)
	if ctx.has("error"):
		_answer(peer, seq, false, ctx.error)
		return
	if not (_is_c(from_c) and _is_c(to_c) and _is_int(from_slot) and _is_int(to_slot) and _is_int(qty) and ItemDB.is_uid(uid)):
		_answer(peer, seq, false, "Malformed request.")
		return
	var touches_stash: bool = from_c == "st" or to_c == "st"
	if touches_stash:
		var why := _stash_access(peer, ctx.identity)
		if why != "":
			_answer(peer, seq, false, why)
			return
	var a := _container(ctx.identity, from_c)
	var b := _container(ctx.identity, to_c)
	if from_slot < 0 or from_slot >= int(a.size) or to_slot < 0 or to_slot >= int(b.size):
		_answer(peer, seq, false, "No such slot.")
		return
	var r := Inventory.move(a, from_slot, b, to_slot, int(qty), uid, from_c == "st", to_c == "st")
	if not r.ok:
		_answer(peer, seq, false, _sentence(r.error))
		return
	var stack_def: String = Inventory.stack(a, from_slot).def
	var verb: String = {"split": "Split off", "swapped": "Swapped"}.get(r.note, "Moved")
	var text := "%s %d %s." % [verb, int(r.moved), _name(stack_def)]
	if int(r.moved) < int(qty) and r.note != "swapped":
		text = "Moved %d of %d %s (that stack is full)." % [int(r.moved), int(qty), _name(stack_def)]
	_apply(peer, seq, ctx.identity, from_c, r.src, to_c, r.dst, text, "%s %s[%d] -> %s[%d] x%d %s" % [verb.to_lower(), from_c, from_slot, to_c, to_slot, int(r.moved), stack_def])


@rpc("any_peer", "call_local", "reliable")
func _req_quick(seq: Variant, from_c: Variant, from_slot: Variant, uid: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var ctx := _begin(peer, seq)
	if ctx.has("error"):
		_answer(peer, seq, false, ctx.error)
		return
	if not (_is_c(from_c) and _is_int(from_slot) and ItemDB.is_uid(uid)):
		_answer(peer, seq, false, "Malformed request.")
		return
	var why := _stash_access(peer, ctx.identity)
	if why != "":
		_answer(peer, seq, false, why)
		return
	var to_c := "st" if from_c == "bp" else "bp"
	var a := _container(ctx.identity, from_c)
	var b := _container(ctx.identity, to_c)
	if from_slot < 0 or from_slot >= int(a.size):
		_answer(peer, seq, false, "No such slot.")
		return
	var def_id: String = Inventory.stack(a, from_slot).get("def", "")
	var had: int = Inventory.stack(a, from_slot).get("qty", 0)
	var r := Inventory.quick_move(a, from_slot, b, uid, from_c == "bp")
	if not r.ok:
		_answer(peer, seq, false, ("Your %s is full." % ("stash" if to_c == "st" else "backpack")) if r.error == "no room" else _sentence(r.error))
		return
	var where := "your stash" if to_c == "st" else "your backpack"
	var text := "Put %d %s in %s." % [int(r.moved), _name(def_id), where]
	if int(r.moved) < had:
		text = "Only %d of %d %s fitted in %s." % [int(r.moved), had, _name(def_id), where]
	_apply(peer, seq, ctx.identity, from_c, r.src, to_c, r.dst, text, "transfer %s[%d] -> %s x%d %s" % [from_c, int(from_slot), to_c, int(r.moved), def_id])


@rpc("any_peer", "call_local", "reliable")
func _req_supplies(seq: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var ctx := _begin(peer, seq)
	if ctx.has("error"):
		_answer(peer, seq, false, ctx.error)
		return
	if not _at_shelf(peer):
		_answer(peer, seq, false, "Go to the test supply shelf in the yard first.")
		return
	var now := Time.get_ticks_msec()
	if now - int(_supply_at.get(peer, -100000)) < SUPPLY_COOLDOWN * 1000:
		_answer(peer, seq, false, "Wait a moment before taking another bundle.")
		return
	if _raid_of(ctx.identity):
		_answer(peer, seq, false, "The test supply shelf is in the prison.")
		return
	var bp := _bp(ctx.identity)
	var got := PackedStringArray()
	var missed := PackedStringArray()
	for entry: Array in ItemDB.test_supplies():
		var r := Inventory.add(bp, entry[0], entry[1])
		if r.ok:
			bp = r.c
			got.append("%d %s" % [int(r.added), _name(entry[0])])
			if int(r.added) < int(entry[1]):
				missed.append("%d %s" % [int(entry[1]) - int(r.added), _name(entry[0])])
		else:
			missed.append("%d %s" % [int(entry[1]), _name(entry[0])])
	if got.is_empty():
		_answer(peer, seq, false, "Your backpack is full.")
		return
	_supply_at[peer] = now
	var text := "Took %s." % ", ".join(got)
	if not missed.is_empty():
		text += " No room for %s." % ", ".join(missed)
	_apply(peer, seq, ctx.identity, "bp", bp, "", {}, text, "test supplies: +%s" % ", ".join(got), true)


@rpc("any_peer", "call_local", "reliable")
func _req_discard(seq: Variant, from_c: Variant, from_slot: Variant, uid: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var ctx := _begin(peer, seq)
	if ctx.has("error"):
		_answer(peer, seq, false, ctx.error)
		return
	if from_c != "bp" or not _is_int(from_slot) or not ItemDB.is_uid(uid):
		_answer(peer, seq, false, "Malformed request.")
		return
	if not _at_shelf(peer):
		_answer(peer, seq, false, "Hand items back at the test supply shelf.")
		return
	if _raid_of(ctx.identity):
		_answer(peer, seq, false, "Hand items back at the test supply shelf, in the prison.")
		return
	var bp := _bp(ctx.identity)
	if from_slot < 0 or from_slot >= int(bp.size):
		_answer(peer, seq, false, "No such slot.")
		return
	var r := Inventory.take(bp, from_slot, uid)
	if not r.ok:
		_answer(peer, seq, false, _sentence(r.error))
		return
	var s: Dictionary = r.taken
	_apply(peer, seq, ctx.identity, "bp", r.c, "", {}, "Handed back %d %s." % [int(s.qty), _name(s.def)], "handed back %d %s (%s)" % [int(s.qty), s.def, s.uid], true)


# --- Server: checks -------------------------------------------------------------------------

## The common checks for every change request. Returns {"identity"} or {"error"}.
func _begin(peer: int, seq: Variant) -> Dictionary:
	var info: Dictionary = Network.players.get(peer, {})
	if info.is_empty() or players_root.get_node_or_null(str(peer)) == null:
		return {"error": "You're not in the game."}
	if not _is_int(seq) or int(seq) <= int(_last_seq.get(peer, 0)):
		print("[Inventory] Refused %s: repeated or out-of-order request #%s (last was #%d)." % [info.name, str(seq), int(_last_seq.get(peer, 0))])
		return {"error": "That request was already handled."}
	_last_seq[peer] = int(seq)
	var window: Array = _budget.get(peer, [0, 0])
	var now := Time.get_ticks_msec()
	if now - int(window[0]) >= 1000:
		window = [now, 0]
	window[1] = int(window[1]) + 1
	_budget[peer] = window
	if int(window[1]) > MAX_REQUESTS_PER_SECOND:
		return {"error": "Too many requests; slow down."}
	var identity: String = info.identity
	var problem := Profiles.inventory_problem(identity)
	if problem != "":
		return {"error": problem}
	if InventoryJournal.exists(identity):
		Profiles.suspend_inventory(identity, "an unfinished transfer is waiting to be finished")
		return {"error": "Your inventory is paused: an unfinished transfer will be finished when you next join."}
	return {"identity": identity}


## "" if this peer may use their stash right now, else why not.
func _stash_access(peer: int, identity: String) -> String:
	var info: Dictionary = Network.players.get(peer, {})
	var player: Node3D = players_root.get_node_or_null(str(peer))
	if player == null:
		return "You're not in the game."
	if info.get("role", "") != "inmate":
		return "Officers don't have a cell stash."
	if not player.in_hub():
		return "Your stash is in your cell, back in the prison."
	var duties := get_tree().get_first_node_in_group("officer_duties")
	var cell: String = duties.cell_of(identity) if duties else ""
	if cell == "":
		return "You have no cell assigned."
	var director := world.get_node_or_null("Simulation/NpcDirector")
	var pcell: Dictionary = director.player_cell(cell) if director else {}
	if pcell.is_empty():
		return "Your cell (%s) has no footlocker." % cell
	var pos := player.global_position
	var locker: Vector3 = pcell.locker
	if not director.in_cell(cell, pos) or Vector2(pos.x - locker.x, pos.z - locker.z).length() > LOCKER_RANGE:
		return "Open your stash at the footlocker in your cell (%s)." % cell
	var stash: Dictionary = _stashes.get(identity, {})
	if stash.is_empty():
		return "Your stash isn't loaded."
	if str(stash.why) != "":
		return str(stash.why)
	return ""


func _at_shelf(peer: int) -> bool:
	var player: Node3D = players_root.get_node_or_null(str(peer))
	if player == null or not player.in_hub():
		return false
	for shelf in get_tree().get_nodes_in_group("supply_shelves"):
		if shelf.near(player.global_position, SHELF_RANGE):
			return true
	return false


func _container(identity: String, c: String) -> Dictionary:
	return _bp(identity) if c == "bp" else _stashes[identity].data.stash


## The backpack as it is now: the raid's carry during a raid, else the saved one.
func _bp(identity: String) -> Dictionary:
	return _raid.carry(identity) if _raid_of(identity) else Profiles.backpack(identity)


## Is this player in a raid? (Then "bp" is the carry and nothing is saved here.)
func _raid_of(identity: String) -> bool:
	return _raid != null and _raid.in_raid(identity)


var _raid: Node:
	get:
		return get_tree().get_first_node_in_group("raid_sessions") if is_inside_tree() else null


func _is_c(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING and v in ["bp", "st"]


func _is_int(v: Variant) -> bool:
	return typeof(v) == TYPE_INT


# --- Server: saving changes ---------------------------------------------------------------

## Checks and saves a change, then makes it live. `a_c`/`b_c` name the changed
## containers ("" = none). `creates` is true for the shelf (items appear/disappear);
## every other change must keep exactly the same items.
func _apply(peer: int, seq: Variant, identity: String, a_c: String, a: Dictionary, b_c: String, b: Dictionary, text: String, log_text: String, creates := false) -> void:
	var same := a_c == b_c
	var in_raid := _raid_of(identity)
	var new_bp: Dictionary = a if a_c == "bp" else (b if b_c == "bp" else _bp(identity))
	var new_st: Variant = a if a_c == "st" else (b if b_c == "st" else (_stashes[identity].data.stash if _stash_ok(identity) else null))
	var before: Array = [_bp(identity)]
	var after: Array = [new_bp]
	if _stash_ok(identity):
		before.append(_stashes[identity].data.stash)
		after.append(new_st)
	var problem := Inventory.audit(after)
	if problem == "" and not creates and Inventory.totals(before) != Inventory.totals(after):
		problem = "item totals changed (%s -> %s)" % [str(Inventory.totals(before)), str(Inventory.totals(after))]
	if problem != "":
		push_error("[Inventory] BLOCKED a change for %s that failed its check: %s" % [identity, problem])
		_answer(peer, seq, false, "That change was blocked by a safety check; nothing changed.")
		return
	var name: String = Network.players.get(peer, {}).get("name", identity)
	var bp_changed := a_c == "bp" or b_c == "bp"
	var st_changed := a_c == "st" or b_c == "st"
	var err := ""
	if in_raid and (st_changed or creates):
		err = "Not possible during a scavenging run."   # (refused earlier; never saved from a raid)
	elif in_raid and bp_changed:
		_raid.set_carry(identity, new_bp)   # memory only: saved when (if) they extract
	elif bp_changed and st_changed:
		err = _commit_transfer(identity, new_bp, new_st)
	elif bp_changed:
		err = Profiles.commit_backpack(identity, new_bp)
	elif st_changed:
		err = _commit_stash(identity, new_st)
	if err != "":
		print("[Inventory] %s: %s NOT done: %s" % [name, log_text, err])
		_answer(peer, seq, false, err)
		return
	if in_raid:
		print("[Inventory] %s: %s (in a raid: the carry, not saved)." % [name, log_text])
	else:
		print("[Inventory] %s: %s (backpack save %d%s)." % [name, log_text, Profiles.backpack_rev(identity),
				", stash save %d" % int(_stashes[identity].data.rev) if _stash_ok(identity) else ""])
	_answer(peer, seq, true, text)
	_push(peer)


func _stash_ok(identity: String) -> bool:
	var s: Dictionary = _stashes.get(identity, {})
	return not s.is_empty() and str(s.why) == ""


func _commit_stash(identity: String, new_st: Dictionary) -> String:
	var data: Dictionary = _stashes[identity].data.duplicate(true)
	data.stash = new_st
	data.rev = int(data.rev) + 1
	data.lease_epoch = Profiles.lease_epoch(identity)
	var world := Network.current_world()
	var result := Profiles.guarded(identity, func() -> Error: return StashStore.save_stash(world, identity, data))
	if not result.ok:
		return "Not saved (%s); nothing changed." % result.reason
	_stashes[identity].data = data
	return ""


## A move between backpack and stash: journal, profile, stash, remove journal (all
## inside the lease guard). See inventory_journal.gd.
func _commit_transfer(identity: String, new_bp: Dictionary, new_st: Dictionary) -> String:
	var world := Network.current_world()
	var epoch := Profiles.lease_epoch(identity)
	var prof := Profiles.profile_with(identity, new_bp)
	var st: Dictionary = _stashes[identity].data.duplicate(true)
	st.stash = new_st
	st.rev = int(st.rev) + 1
	st.lease_epoch = epoch
	var entry := {"txn": "tx-" + ItemDB.new_uid().substr(3), "identity": identity, "server": Network.server_run_id(), "epoch": epoch,
			"created_unix": int(Time.get_unix_time_from_system()),
			"profile": {"rev": int(prof.inventory.rev), "backpack": new_bp},
			"stash": {"world": world, "rev": int(st.rev), "container": new_st}}
	var stage := [""]
	var result := Profiles.guarded(identity, func() -> Error:
		var e := InventoryJournal.write(identity, entry)
		if e != OK:
			return e
		stage[0] = "journal"
		CrashPoints.at("txn_after_journal")
		e = ProfileStore.save_profile(identity, prof)
		if e != OK:
			return e
		stage[0] = "profile"
		CrashPoints.at("txn_after_profile")
		e = StashStore.save_stash(world, identity, st)
		if e != OK:
			return e
		stage[0] = "stash"
		CrashPoints.at("txn_after_stash")
		InventoryJournal.remove(identity)
		return OK)
	if result.ok:
		Profiles.adopt(identity, prof)
		_stashes[identity].data = st
		return ""
	if stage[0] == "":
		InventoryJournal.remove(identity)   # (only a .tmp could exist: not a transfer)
		return "Not saved (%s); nothing changed." % result.reason
	# The journal is written, so the transfer *will* happen: it's finished from the
	# journal when this player's data is next loaded. Until then, pause their inventory.
	Profiles.adopt(identity, prof)
	_stashes[identity].data = st
	Profiles.suspend_inventory(identity, "saving a transfer failed after it was recorded (%s)" % result.reason)
	return "Saving was interrupted; the move is recorded and will be finished when you next join. Your inventory is paused until then."


# --- Server: loading stashes, views ---------------------------------------------------------

func _on_inventory_ready(identity: String) -> void:
	if not multiplayer.is_server():
		return
	var world := Network.current_world()
	if Profiles.inventory_problem(identity) != "" or world == "":
		_stashes[identity] = {"data": {}, "why": "Your stash isn't available this session."}
	else:
		var out := {}
		var result := Profiles.guarded(identity, func() -> Error:
			out.loaded = StashStore.load_stash(world, identity)
			return OK)
		var loaded: Dictionary = out.get("loaded", {})
		if not result.ok:
			_stashes[identity] = {"data": {}, "why": "Your stash couldn't be loaded (%s)." % result.reason}
		elif loaded.result == StashStore.Load.UNUSABLE:
			push_error("[Inventory] %s: %s; their stash is closed this session and the file is left untouched." % [identity, loaded.message])
			_stashes[identity] = {"data": {}, "why": "Your stash file can't be read, so it's closed this session (it's kept as it is)."}
		else:
			var problem := Inventory.audit([Profiles.backpack(identity), loaded.data.stash], false)
			if problem != "":
				push_error("[Inventory] %s: backpack and stash together are inconsistent (%s); inventory paused, files untouched." % [identity, problem])
				Profiles.suspend_inventory(identity, "Your backpack and stash disagree (%s); paused for this session." % problem)
				_stashes[identity] = {"data": {}, "why": "Your stash is paused this session."}
			else:
				_stashes[identity] = {"data": loaded.data, "why": ""}
	var peer := Network.peer_for_identity(identity)
	if peer != 0:
		_push(peer)


func _on_departed(peer: int, info: Dictionary) -> void:
	_stashes.erase(info.get("identity", ""))
	for d in [_last_seq, _budget, _supply_at, _sent_access, _clients_ready]:
		d.erase(peer)


func _process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_access_timer += delta
	if _access_timer < 0.3:
		return
	_access_timer = 0.0
	# Resend a player's view when they walk to or from their footlocker or the shelf.
	for peer in Network.players:
		var identity: String = Network.players[peer].identity
		var flags := "%s|%s" % [_stash_access(peer, identity) == "", _at_shelf(peer)]
		if _sent_access.get(peer, "") != flags:
			_push(peer)


## What the player's game shows.
func _view_for(peer: int) -> Dictionary:
	var info: Dictionary = Network.players.get(peer, {})
	var identity: String = info.get("identity", "")
	var problem := Profiles.inventory_problem(identity)
	var duties := get_tree().get_first_node_in_group("officer_duties")
	var data := {"why": problem, "cell": duties.cell_of(identity) if duties else "", "shelf": _at_shelf(peer),
			"bp_slots": ItemDB.backpack_slots(), "st_slots": ItemDB.stash_slots()}
	if problem == "":
		data.bp = _bp(identity)
		data.raid = _raid_of(identity)
		var why := _stash_access(peer, identity)
		data.st_why = why
		if why == "":
			data.st = _stashes[identity].data.stash
	else:
		data.st_why = problem
	_sent_access[peer] = "%s|%s" % [data.st_why == "", data.shelf]
	return data


func _push(peer: int) -> void:
	if Network.players.has(peer) and (_clients_ready.has(peer) or peer == multiplayer.get_unique_id()):
		_view.rpc_id(peer, _view_for(peer))


func _answer(peer: int, seq: Variant, ok: bool, text: String) -> void:
	if not ok:
		print("[Inventory] Refused %s (#%s): %s" % [Network.players.get(peer, {}).get("name", str(peer)), str(seq), text])
	if Network.players.has(peer) and (_clients_ready.has(peer) or peer == multiplayer.get_unique_id()):
		_result.rpc_id(peer, int(seq) if _is_int(seq) else -1, ok, text)


func _sentence(text: String) -> String:
	return text if text == "" else text[0].to_upper() + text.substr(1) + "."


func _name(def_id: String) -> String:
	return str(ItemDB.def(def_id).get("name", def_id))


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


# --- Server: questions for tests and other systems -----------------------------------------

## Server: a player's backpack and stash (copies) for logs and tests.
func describe(identity: String) -> Dictionary:
	var out := {"bp": {}, "st": {}, "bp_rev": -1, "st_rev": -1}
	if Profiles.online.has(identity) and Profiles.profile_of(identity).has("inventory"):
		out.bp = Profiles.backpack(identity).duplicate(true)
		out.bp_rev = Profiles.backpack_rev(identity)
		if _raid_of(identity):
			out.carry = _raid.carry(identity).duplicate(true)
	if _stash_ok(identity):
		out.st = _stashes[identity].data.stash.duplicate(true)
		out.st_rev = int(_stashes[identity].data.rev)
	return out

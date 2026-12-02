extends RefCounted
## NpcAwareness: which NPCs notice which players. Server only.
##
## Runs twice a second (not every frame), and only while players are connected.
## For each player it checks the distance to each NPC, which is cheap. An NPC
## *reacts* only when a player newly comes near (they were apart for a while),
## and at most once per cooldown, so nobody reacts every time someone walks past.
## Officers also check nearby inmate players for suspicious behaviour.
##
## Scaling note: this is players x NPCs distance checks per tick (13 NPCs x a
## few players is nothing). For hundreds of NPCs, bucket them by area first.

const INMATE_RANGE := 7.0
const OFFICER_RANGE := 10.0
## Inside and outside the cell block can't see each other, except this close (the doorway).
const THROUGH_WALL_RANGE := 3.0
## A player who has been out of range this long counts as a new encounter (real seconds).
const NEW_ENCOUNTER_AFTER := 30.0
## The least time between two reactions of the same NPC to the same player (real seconds).
const REACT_COOLDOWN := 90.0
## The least time between two call-outs of the same kind (real seconds).
const CALLOUT_COOLDOWN := 60.0

var _director: Node
var _seen := {}       # "npc|identity" -> {"last": seconds, "react": seconds}
var _callouts := {}   # "npc|identity|kind" -> seconds


func _init(director: Node) -> void:
	_director = director


func tick(players: Array) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for player: Node3D in players:
		if player.identity == "":
			continue
		var player_pos := player.global_position
		var player_inside: bool = _director.in_cell_block(player_pos)
		var suspicious: Array = _director.suspicious_behaviour(player) if player.role == "inmate" else []
		for mind in _director.minds:
			if not mind.present:
				continue
			var reach := OFFICER_RANGE if mind.def.is_officer() else INMATE_RANGE
			var distance: float = mind.position.distance_to(player_pos)
			if distance > reach:
				continue
			if _director.in_cell_block(mind.position) != player_inside and distance > THROUGH_WALL_RANGE:
				continue
			var key := "%s|%s" % [mind.id, player.identity]
			var entry: Dictionary = _seen.get(key, {"last": -INF, "react": -INF})
			var new_encounter: bool = now - entry.last > NEW_ENCOUNTER_AFTER
			entry.last = now
			if new_encounter and now - entry.react >= REACT_COOLDOWN:
				entry.react = now
				_director.react_to_player(mind, player)
			_seen[key] = entry
			if mind.def.is_officer() and mind.on_duty:
				for kind: String in suspicious:
					var ckey := "%s|%s" % [key, kind]
					if now - _callouts.get(ckey, -INF) >= CALLOUT_COOLDOWN:
						_callouts[ckey] = now
						_director.officer_callout(mind, player, kind)
	_forget_old(now)


func _forget_old(now: float) -> void:
	if _seen.size() < 500:
		return
	for key in _seen.keys():
		if now - _seen[key].last > REACT_COOLDOWN * 4.0:
			_seen.erase(key)

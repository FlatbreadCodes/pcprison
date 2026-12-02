extends RefCounted
## NpcAwareness: which NPCs notice which players, and how much attention they
## pay. Server only. Runs twice a second (not every frame), and only while
## players are connected.
##
## Noticing a player takes, in this order (cheapest first, so most pairs stop early):
##   1. Range: within 7 m (inmates) or 10 m (officers).
##   2. Facing: in front of the NPC (120 degrees for inmates, 150 for officers),
##      or very close (1.5 m), or sprinting nearby (they hear it, 6 m).
##   3. Line of sight: one ray from the NPC's eyes to the player's chest against
##      the prison's solid geometry (walls, closed doors). Open doorways and
##      cell bars' gaps let it through; players and NPCs don't block it.
## Asleep NPCs notice nothing.
##
## Each NPC keeps a state per player:
##   UNAWARE        hasn't noticed them (or has forgotten them).
##   NOTICED        has spotted them; may have nodded. Loses interest after a while.
##   WATCHING       keeps turning to keep an eye on them (suspicious, hostile, or an
##                  officer watching a known troublemaker). How long depends on personality.
##   ENGAGING       walking over to greet or confront them, or talking with them.
##   LOST_INTEREST  done with them; back to normal. After they've been out of sight
##                  for a while, the NPC is UNAWARE again and may react afresh.
##
## Scaling note: players x NPCs range checks per tick, and a ray only for pairs
## that pass range and facing. Fine for this population; bucket NPCs by area
## if it ever grows into the hundreds (see the profile in the README).

enum State { UNAWARE, NOTICED, WATCHING, ENGAGING, LOST_INTEREST }

const INMATE_RANGE := 7.0
const OFFICER_RANGE := 10.0
const INMATE_VIEW_DEGREES := 120.0
const OFFICER_VIEW_DEGREES := 150.0
## Noticed whatever way they face: this close, or sprinting this close.
const TOUCH_RANGE := 1.5
const HEARING_RANGE := 6.0
const SPRINT_SPEED := 4.5
## Heights (above the NPC's feet / seat, and above the player's feet) for the sight ray.
const EYE_HEIGHT := 1.55
const SEATED_EYE_HEIGHT := 0.75
const CHEST_HEIGHT := 1.2

## Out of sight this long and a NOTICED/WATCHING NPC loses interest (real seconds).
const LOSE_SIGHT_AFTER := 5.0
## A noticed (not watched) player stops holding attention after this long.
const NOTICED_SECONDS := 10.0
## Out of sight this long and the NPC forgets the encounter (back to UNAWARE).
const FORGET_AFTER := 30.0
## The least time between two reactions of the same NPC to the same player.
const REACT_COOLDOWN := 90.0
const CALLOUT_COOLDOWN := 60.0

## For tests and the README's profile: time spent in the last tick and the worst one.
var last_tick_usec := 0
var max_tick_usec := 0
var rays_last_tick := 0
var ticks := 0
var total_usec := 0
var total_rays := 0

var _director: Node
## identity -> Array with one entry per NPC (in the director's roster order),
## null until that NPC first sees them. No strings are built in the hot loop.
var _pairs := {}
var _callouts := {}   # "npc|identity|kind" -> seconds
var _query := PhysicsRayQueryParameters3D.new()
var _inmate_cos := cos(deg_to_rad(INMATE_VIEW_DEGREES * 0.5))
var _officer_cos := cos(deg_to_rad(OFFICER_VIEW_DEGREES * 0.5))


func _init(director: Node) -> void:
	_director = director
	_query.collision_mask = 1  # the "world" layer: walls, doors, furniture


func tick(players: Array) -> void:
	var started := Time.get_ticks_usec()
	var now := Time.get_ticks_msec() / 1000.0
	var space: PhysicsDirectSpaceState3D = _director.world.get_world_3d().direct_space_state
	rays_last_tick = 0
	for player: Node3D in players:
		if player.identity == "":
			continue
		var player_pos := player.global_position
		var v: Vector3 = player.velocity
		var sprinting := Vector2(v.x, v.z).length() > SPRINT_SPEED
		var suspicious: Array = []
		var suspicious_checked := false
		var entries: Array = _entries_for(player.identity)
		for i in _director.minds.size():
			var mind = _director.minds[i]
			var entry = entries[i]
			var visible: bool = mind.present and _sees(mind, player_pos, sprinting, space)
			if entry == null:
				if not visible:
					continue
				entry = _entry(player)
				entries[i] = entry
			entry.player = player
			if visible:
				entry.last_seen = now
			_update(mind, player, entry, visible, now)
			# Officers on duty call out what they can actually see.
			if visible and mind.def.is_officer() and mind.on_duty and player.role == "inmate":
				if not suspicious_checked:
					suspicious = _director.suspicious_behaviour(player)
					suspicious_checked = true
				for kind: String in suspicious:
					var ckey := "%s|%s|%s" % [mind.id, player.identity, kind]
					if now - _callouts.get(ckey, -INF) >= CALLOUT_COOLDOWN:
						_callouts[ckey] = now
						_director.officer_callout(mind, player, kind)
						_set_state(mind, entry, State.WATCHING, now)
						entry.watch_until = now + _director.watch_span(mind, player, true)
	_refresh_attention_text()
	last_tick_usec = Time.get_ticks_usec() - started
	max_tick_usec = maxi(max_tick_usec, last_tick_usec)
	ticks += 1
	total_usec += last_tick_usec
	total_rays += rays_last_tick


func _entries_for(identity: String) -> Array:
	if not _pairs.has(identity):
		var entries := []
		entries.resize(_director.minds.size())
		_pairs[identity] = entries
	return _pairs[identity]


func _entry(player: Node3D) -> Dictionary:
	return {"state": State.UNAWARE, "since": 0.0, "last_seen": -INF, "react": -INF, "watch_until": 0.0, "player": player}


## Can this NPC see the player right now? Cheapest tests first.
func _sees(mind, player_pos: Vector3, sprinting: bool, space: PhysicsDirectSpaceState3D) -> bool:
	if mind.activity == &"sleep" and not mind.is_moving():
		return false
	var officer: bool = mind.def.is_officer()
	var to_player: Vector3 = player_pos - mind.position
	to_player.y = 0.0
	var distance := to_player.length()
	if distance > (OFFICER_RANGE if officer else INMATE_RANGE):
		return false
	if distance > TOUCH_RANGE and not (sprinting and distance <= HEARING_RANGE):
		var forward := Vector3(-sin(mind.yaw), 0.0, -cos(mind.yaw))
		if forward.dot(to_player / distance) < (_officer_cos if officer else _inmate_cos):
			return false
	_query.from = mind.position + Vector3.UP * (SEATED_EYE_HEIGHT if mind.seated else EYE_HEIGHT)
	_query.to = player_pos + Vector3.UP * CHEST_HEIGHT
	rays_last_tick += 1
	return space.intersect_ray(_query).is_empty()


func _update(mind, player: Node3D, entry: Dictionary, visible: bool, now: float) -> void:
	match entry.state:
		State.UNAWARE:
			if visible:
				if now - entry.react >= REACT_COOLDOWN:
					entry.react = now
					var reaction: int = _director.react_to_player(mind, player)
					_set_state(mind, entry, _state_for(reaction), now)
					if entry.state == State.WATCHING:
						entry.watch_until = now + _director.watch_span(mind, player, false)
				else:
					_set_state(mind, entry, State.NOTICED, now)  # seen again too soon: quietly noticed
		State.NOTICED:
			if now - entry.last_seen > LOSE_SIGHT_AFTER or now - entry.since > NOTICED_SECONDS:
				_set_state(mind, entry, State.LOST_INTEREST, now)
		State.WATCHING:
			if visible and now < entry.watch_until:
				_director.face(mind, player, 1.0)  # keep turning to them while they're in view
			elif now - entry.last_seen > LOSE_SIGHT_AFTER or now >= entry.watch_until:
				_set_state(mind, entry, State.LOST_INTEREST, now)
				_director.lose_interest(mind, player)
		State.ENGAGING:
			if not _director.is_engaged_with(mind, player):
				_set_state(mind, entry, State.LOST_INTEREST, now)
		State.LOST_INTEREST:
			if now - entry.last_seen > FORGET_AFTER:
				_set_state(mind, entry, State.UNAWARE, now)


func _state_for(reaction: int) -> State:
	match reaction:
		1:  # NOD
			return State.NOTICED
		2:  # WATCH
			return State.WATCHING
		3, 4:  # APPROACH, CONFRONT
			return State.ENGAGING
	return State.NOTICED  # IGNORE: noticed, nothing visible


func _set_state(_mind, entry: Dictionary, state: State, now: float) -> void:
	if entry.state != state:
		entry.state = state
		entry.since = now


## Conversations and visits start ENGAGING (called by the director).
func set_engaging(mind, player: Node3D) -> void:
	var entries: Array = _entries_for(player.identity)
	var i: int = _director.minds.find(mind)
	var entry = entries[i]
	if entry == null:
		entry = _entry(player)
		entries[i] = entry
	entry.player = player
	entry.last_seen = Time.get_ticks_msec() / 1000.0
	_set_state(mind, entry, State.ENGAGING, entry.last_seen)


## A player left the game: drop everything about them, so no NPC stays turned
## towards (or engaged with) someone who is gone.
func forget_player(identity: String) -> void:
	_pairs.erase(identity)
	for key in _callouts.keys():
		if ("|%s|" % identity) in key:
			_callouts.erase(key)
	_refresh_attention_text()


## What the NPC is paying attention to, for the F3 label on every player's
## screen (the strongest state across players). Only changes when it changes.
const _RANK := [0, 2, 3, 4, 1]  # by State: how much attention each state shows
const _TEXT := ["", "Noticed %s", "Watching %s", "With %s", "Lost interest in %s"]

func _refresh_attention_text() -> void:
	for i in _director.minds.size():
		var best = null
		for identity in _pairs:
			var entry = _pairs[identity][i]
			if entry != null and _RANK[entry.state] > 0 and (best == null or _RANK[entry.state] > _RANK[best.state]):
				best = entry
		var text := ""
		if best != null:
			text = _TEXT[best.state] % (best.player.display_name if is_instance_valid(best.player) else "someone")
		var mind = _director.minds[i]
		if mind.attention_text != text:
			mind.attention_text = text


## For tests: this NPC's state towards a player identity, as a word.
func state_name(npc_id: StringName, identity: String) -> String:
	var i: int = _director.minds.find(_director.mind_by_id(npc_id))
	var entries: Array = _pairs.get(identity, [])
	return State.keys()[entries[i].state] if i >= 0 and i < entries.size() and entries[i] != null else "UNAWARE"

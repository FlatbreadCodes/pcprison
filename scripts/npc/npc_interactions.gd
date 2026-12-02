extends Node
## NpcInteractions: talking to NPCs over the network.
##
## A player's game can only *ask*: "I'd like to talk to this NPC" and "I chose
## this option in conversation N". The server checks everything (that the sender
## is a registered player with a character, close enough, in that conversation,
## picking an option it was actually offered, and not spamming) before the
## NpcDirector answers. Relationship and memory changes happen only on the
## server, once per accepted choice, so nothing a client sends can change them
## directly or twice.
##
## Lives at Simulation/Interactions in the world scene, so it has the same path
## on every peer (needed for RPCs).

## Client: the conversation shown in this game opened, changed or closed.
signal changed

## Talking range (metres), and how far a player can drift before it ends.
const TALK_RANGE := 3.0
const WALK_AWAY_RANGE := 4.5
## A conversation with no choice for this long ends (real seconds).
const IDLE_TIMEOUT := 30.0
## The least time between two requests from the same player (real seconds).
const MIN_REQUEST_INTERVAL := 0.3

## Client: the conversation in this game, or empty.
## {"id": int, "npc": StringName, "line": String, "options": Array of [id, label]}
var active := {}
## Client: the NPC's last line when a conversation closed (shown briefly).
var closing_line := ""

var _conversations := {}  # server: peer id -> {"id", "npc", "options", "time"}
var _next_id := 1
var _last_request := {}   # server: peer id -> seconds
var _check_timer := 0.0

@onready var director: Node = $"../NpcDirector"
@onready var players_root: Node3D = owner.get_node("Players")


func _ready() -> void:
	add_to_group("npc_interactions")
	set_process(multiplayer.is_server())
	if multiplayer.is_server():
		Network.player_left.connect(func(peer: int) -> void: _end(peer, ""))
		director.conversation_dismissed.connect(_on_dismissed)


# --- Called by this game's HUD ---------------------------------------------------

func talk(npc_id: StringName) -> void:
	_request_talk.rpc_id(Network.SERVER_ID, npc_id)


func choose(option_id: String) -> void:
	if not active.is_empty():
		_choose.rpc_id(Network.SERVER_ID, int(active.id), option_id)


# --- Server -------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func _request_talk(npc_id: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if not _accept_request(peer) or typeof(npc_id) not in [TYPE_STRING, TYPE_STRING_NAME]:
		return
	var player := _player_node(peer)
	var mind = director.mind_by_id(StringName(npc_id))
	if player == null or mind == null or not mind.present:
		return
	if player.global_position.distance_to(mind.position) > TALK_RANGE:
		return
	if _conversations.has(peer):
		_end(peer, "")
	var result: Dictionary = director.open_conversation(mind, player)
	if result.end:
		_close.rpc_id(peer, 0, result.line)
		return
	var id := _next_id
	_next_id += 1
	mind.talking_to = player
	_conversations[peer] = {"id": id, "npc": mind.id, "options": result.options, "time": _now()}
	_show.rpc_id(peer, id, mind.id, mind.def.display_name(), result.line, result.options)


@rpc("any_peer", "call_local", "reliable")
func _choose(conversation_id: Variant, option_id: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if not _accept_request(peer):
		return
	var conversation: Dictionary = _conversations.get(peer, {})
	if conversation.is_empty() or conversation.id != conversation_id:
		return  # stale or forged conversation id
	var offered := false
	for option: Array in conversation.options:
		offered = offered or option[0] == option_id
	if not offered:
		return  # not an option we gave them
	var player := _player_node(peer)
	var mind = director.mind_by_id(conversation.npc)
	if player == null or mind == null or player.global_position.distance_to(mind.position) > WALK_AWAY_RANGE:
		_end(peer, "")
		return
	var result: Dictionary = director.answer(mind, player, str(option_id))
	if option_id == "greet":
		conversation.options = conversation.options.filter(func(o: Array) -> bool: return o[0] != "greet")
	if result.end:
		_conversations.erase(peer)
		director.end_conversation(mind)
		_close.rpc_id(peer, conversation.id, result.line)
		return
	conversation.time = _now()
	_show.rpc_id(peer, conversation.id, mind.id, mind.def.display_name(), result.line, conversation.options)


## Ends conversations whose player walked away, went quiet, or left.
func _process(delta: float) -> void:
	_check_timer += delta
	if _check_timer < 0.5:
		return
	_check_timer = 0.0
	for peer in _conversations.keys():
		var conversation: Dictionary = _conversations[peer]
		var player := _player_node(peer)
		var mind = director.mind_by_id(conversation.npc)
		if player == null or mind == null:
			_conversations.erase(peer)
		elif player.global_position.distance_to(mind.position) > WALK_AWAY_RANGE or _now() - conversation.time > IDLE_TIMEOUT:
			_end(peer, "")


## The NPC ended it themselves (they had somewhere to be).
func _on_dismissed(npc_id: StringName, line: String) -> void:
	for peer in _conversations.keys():
		if _conversations[peer].npc == npc_id:
			var conversation: Dictionary = _conversations[peer]
			_conversations.erase(peer)
			if peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers():
				_close.rpc_id(peer, conversation.id, line)


func _end(peer: int, line: String) -> void:
	var conversation: Dictionary = _conversations.get(peer, {})
	_conversations.erase(peer)
	var mind = director.mind_by_id(conversation.get("npc", &""))
	if mind:
		director.end_conversation(mind)
	if peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers():
		_close.rpc_id(peer, conversation.get("id", 0), line)


func _accept_request(peer: int) -> bool:
	if not Network.players.has(peer):
		return false
	var now := _now()
	if now - _last_request.get(peer, -INF) < MIN_REQUEST_INTERVAL:
		return false
	_last_request[peer] = now
	return true


## The peer's character, only while they're in the prison hub (NPCs live there;
## a player in a scavenging instance can't talk to them).
func _player_node(peer: int) -> Node3D:
	var player := players_root.get_node_or_null(str(peer))
	return player if player and player.in_hub() else null


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- Client (the player who is talking) -------------------------------------

@rpc("authority", "call_local", "reliable")
func _show(conversation_id: int, npc_id: StringName, npc_name: String, line: String, options: Array) -> void:
	active = {"id": conversation_id, "npc": npc_id, "name": npc_name, "line": line, "options": options}
	closing_line = ""
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _close(_conversation_id: int, line: String) -> void:
	active = {}
	closing_line = line
	changed.emit()

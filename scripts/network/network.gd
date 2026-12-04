extends Node
## Network (autoload): the one place that starts, joins and ends multiplayer sessions.
##
## How a session works:
##   1. A server is started with host_game() (the host also plays) or as a dedicated server.
##   2. A client calls join_game(). Once ENet connects, the client sends its game
##      version, a fingerprint of its starting data (roster and schedule) and its
##      name to the server (_register). The server checks both and either
##      accepts the player or refuses them.
##   3. Accepted players are kept in `players` (server only) and announced with
##      player_registered. The world listens to that signal and spawns a character.
##
## Player identity (who NPCs remember, and whose disciplinary record is whose):
## there are no accounts yet, so each copy of the game keeps a random *player
## key* in user://profiles/<profile>.key and sends it when joining. The server
## turns it into an identity ("player-<hash>"), so the same game gets the same
## identity on every server and after restarts. The key itself is never stored
## or shown by the server. Two games sharing one key (two windows on one PC
## with the same profile) can't both use it: the second gets a session-only
## identity. Use --player=NAME to give each window its own profile.
## When accounts exist, _identity_for() is the one place to change.
##
## Reconnecting (maintenance fix P1): ENet takes 5-30 s to notice a game that
## vanished (crash, cable pulled). If the same player key connects again in that
## time, the server checks whether the old connection is still alive: it asks it
## to answer (_probe) and listens for its heartbeat (every client sends one each
## second). No answer within HANDOVER_WAIT seconds: the old connection is retired
## (it leaves, is disconnected, and anything it still sends is ignored) and the new
## connection gets the player's own identity, profile and lease back. An answer:
## the old one is really playing, so the new one gets a session-only identity, as
## before. Only the holder of the player key can do this; nothing about who may
## claim an identity changed.

## The server (peer id 1) is the authority on all gameplay state. Clients only
## send requests and inputs.

## Client: the server accepted us and we are now in the game.
signal joined_server
## Any peer: the session is over (we left, lost the connection, or were refused).
signal session_ended(reason: String)
## Server only: a player passed the handshake and should get a character.
signal player_registered(peer_id: int, info: Dictionary)
## Server only: a registered player disconnected.
signal player_left(peer_id: int)
## Server only: the same, with the player's info (name, role, identity), sent first.
signal player_departed(peer_id: int, info: Dictionary)
## Server only: a player moved between the prison hub (0) and a scavenging instance.
signal player_space_changed(peer_id: int, space: int)

const GameData := preload("res://scripts/data/game_data.gd")

const ROLES := ["inmate", "officer"]

const DEFAULT_PORT := 7777
## Clients send a heartbeat this often; the server uses it to tell a live
## connection from one that has vanished but not timed out yet.
const HEARTBEAT_SECONDS := 1.0
## How long the server waits for an old connection to answer before handing its
## player over to a new connection with the same player key.
const HANDOVER_WAIT := 4.0
## How many players one server accepts. A scavenging instance holds 20, and the
## prison hub has its own players too (was 16 until Milestone 7).
const MAX_CLIENTS := 64
const SERVER_ID := 1

## The name this game asks to be called. The server cleans it up before using it.
var player_name := "Inmate"
## The role this game asks to play: "inmate" or "officer". (Anyone may pick officer for now.)
var player_role := "inmate"
## True when running a server with no local player.
var dedicated := false
## Server only: every registered player, by peer id.
## Each value is {"name": String, "role": "inmate"/"officer", "identity": String,
## "persistent": bool (false for a session-only identity)}.
var players: Dictionary = {}

## Which local player profile this game uses (--player=NAME). Each has its own key file.
var player_profile := "player"
var _player_key := ""
## Server only: this server run's id, and how many session-only identities it handed out.
var _run_id := ""
var _session_count := 0
## Server only: the world (save name) this server is running, set by main.gd.
var world_name := ""

var _refuse_reason := ""
## Client: accepted by the server (sends heartbeats).
var _joined := false
var _heartbeat_timer := 0.0
## Server: when each peer was last heard from (msec), peers retired by a handover
## (anything they still send is ignored), and handovers being checked (identity -> new peer).
var _last_heard := {}
var _retired := {}
var _handovers := {}


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


## Server: an id for this run of the server (changes every time it starts).
func server_run_id() -> String:
	return _run_id


## Server: the world name set for this server (even before the session is fully up).
func current_world_name() -> String:
	return world_name


## Server: disconnects a player, telling them why first.
func kick(id: int, reason: String) -> void:
	if multiplayer.is_server() and id != SERVER_ID:
		_refuse(id, reason)


## Server: the world this server is running ("" if none).
func current_world() -> String:
	return world_name if is_in_session() and multiplayer.is_server() else ""


## The game version from Project Settings. Server and client must match exactly,
## so every server runs the same map, rules and code.
func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


func is_in_session() -> bool:
	return not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)


## Starts a server. If as_dedicated is false, this game also plays as peer 1.
func host_game(port: int, as_dedicated := false) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	dedicated = as_dedicated
	players.clear()
	_session_count = 0
	_run_id = "%x" % (Time.get_unix_time_from_system() * 1000.0)
	_refuse_reason = ""
	if not dedicated:
		var identity := _identity_for(player_key())
		var refused := Profiles.admit(identity)
		if refused != "":
			# The host's own character is held by another server: play this session
			# without a saved profile or inventory rather than not at all.
			push_warning("[Network] %s Hosting with a session-only identity." % refused)
			_session_count += 1
			identity = "session-%s-%d" % [_run_id, _session_count]
		_add_player(SERVER_ID, player_name, player_role, identity)
	print("[Network] Server started on port %d%s." % [port, " (dedicated)" if dedicated else ""])
	return OK


## Connects to a server. Success or failure is reported later through
## joined_server or session_ended.
func join_game(address: String, port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	dedicated = false
	players.clear()
	_refuse_reason = ""
	print("[Network] Connecting to %s:%d..." % [address, port])
	return OK


## Ends the session (closing the server if we are hosting) and goes offline.
func leave_game(reason := "") -> void:
	if not is_in_session():
		return
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	_joined = false
	_last_heard.clear()
	_retired.clear()
	_handovers.clear()
	dedicated = false
	print("[Network] Session ended. %s" % reason)
	session_ended.emit(reason)


## Round-trip time to the server in milliseconds, or -1 if unknown (or we are the server).
func ping_ms() -> int:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or multiplayer.is_server():
		return -1
	var server := peer.get_peer(SERVER_ID)
	if server == null:
		return -1
	return int(server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


## Turns whatever a player typed into a safe display name.
static func clean_name(raw: Variant) -> String:
	var text := str(raw) if typeof(raw) == TYPE_STRING else ""
	var regex := RegEx.create_from_string("[^A-Za-z0-9 _\\-]")
	text = regex.sub(text, "", true).strip_edges().left(16)
	return text if text.length() >= 2 else "Inmate"


# --- Handshake ---------------------------------------------------------------

func _on_connected_to_server() -> void:
	_register.rpc_id(SERVER_ID, game_version(), GameData.fingerprint(), player_name, player_role, player_key())


## Client -> server: "here is my version, my starting-data fingerprint, the name
## and role I'd like, and my session token".
@rpc("any_peer", "call_remote", "reliable")
func _register(version: Variant, data_fingerprint: Variant, requested_name: Variant, requested_role: Variant, token: Variant) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		return
	if typeof(version) != TYPE_STRING or version != game_version():
		_refuse(id, "Version mismatch: the server runs %s, you run %s." % [game_version(), str(version)])
		return
	if data_fingerprint != GameData.fingerprint():
		_refuse(id, "Game data mismatch: your prison population or schedule differs from the server's.")
		return
	if _retired.has(id):
		return
	var identity := _persistent_identity(token)
	if identity == "":
		identity = _new_session_identity()
	elif peer_for_identity(identity) != 0:
		# The same player key is connected already: a reconnect, or a second game.
		identity = await _resolve_duplicate(id, identity)
		if identity == "":
			return
	if not is_in_session() or not (id in multiplayer.get_peers()) or players.has(id):
		return  # the new connection went away while we were checking
	# Milestone 8: a saved character can only be in play on one server at a time.
	var refused := Profiles.admit(identity)
	if refused != "":
		_refuse(id, refused)
		return
	_add_player(id, requested_name, requested_role, identity)
	_last_heard[id] = Time.get_ticks_msec()
	_accepted.rpc_id(id)


## Server -> client: "you're in".
@rpc("authority", "call_remote", "reliable")
func _accepted() -> void:
	print("[Network] Joined the server as peer %d." % multiplayer.get_unique_id())
	_joined = true
	joined_server.emit()


## Server -> client: "you can't join, and here's why". The server then disconnects them.
@rpc("authority", "call_remote", "reliable")
func _refused(reason: String) -> void:
	_refuse_reason = reason


func _refuse(id: int, reason: String) -> void:
	print("[Network] Refused peer %d: %s" % [id, reason])
	_refused.rpc_id(id, reason)
	# Give the message a moment to arrive before cutting the connection.
	await get_tree().create_timer(0.5).timeout
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer and id in multiplayer.get_peers():
		peer.disconnect_peer(id)


func _add_player(id: int, requested_name: Variant, requested_role: Variant, identity: String) -> void:
	var role: String = requested_role if requested_role in ROLES else "inmate"
	var info := {"name": clean_name(requested_name), "role": role, "identity": identity, "persistent": identity.begins_with("player-")}
	players[id] = info
	print("[Network] Player %d registered as '%s' (%s, identity %s)." % [id, info.name, role, info.identity])
	player_registered.emit(id, info)


## Server: the identity for a player key. The same key always gives the same
## identity, unless a connected player is already using it. (Used for the host's own
## player; joining players go through _register, which can hand an identity over.)
func _identity_for(token: Variant) -> String:
	var identity := _persistent_identity(token)
	if identity != "" and peer_for_identity(identity) == 0:
		return identity
	if identity != "":
		print("[Network] That player key is already in use: giving a session-only identity.")
	return _new_session_identity()


## The persistent identity a player key stands for, or "" if it isn't a valid key.
func _persistent_identity(token: Variant) -> String:
	var key := str(token) if typeof(token) == TYPE_STRING else ""
	if key.length() >= 16 and key.length() <= 128:
		return "player-" + key.sha256_text().left(16)
	return ""


func _new_session_identity() -> String:
	_session_count += 1
	return "session-%s-%d" % [_run_id, _session_count]


# --- Reconnecting: handing a player over to a new connection (P1) -------------------------

## Server: peer `id` brings a player key whose identity another peer holds. Waits up to
## HANDOVER_WAIT for the old peer to show it's alive. Returns the identity the new peer
## gets: the player's own (the old connection was retired), a session-only one (the old
## connection is alive), or "" (refused: the new peer has been told why).
func _resolve_duplicate(id: int, identity: String) -> String:
	# Another connection with this key is being checked already: wait for that to finish,
	# then decide against whoever holds the identity by then (never two checks at once).
	var waited := Time.get_ticks_msec()
	while _handovers.has(identity):
		if Time.get_ticks_msec() - waited > (HANDOVER_WAIT * 3.0 + 3.0) * 1000.0:
			_refuse(id, "This character is already reconnecting from another game. Try again in a few seconds.")
			return ""
		await get_tree().create_timer(0.1).timeout
		if not is_in_session() or not (id in multiplayer.get_peers()):
			return ""
	var old := peer_for_identity(identity)
	if old == 0:
		return identity   # the other connection let go meanwhile: the identity is free
	if old == SERVER_ID or old == multiplayer.get_unique_id():
		# The host's own character: the host is always here.
		print("[Network] That player key is already in use (by the host): giving a session-only identity.")
		return _new_session_identity()
	_handovers[identity] = id
	var asked := Time.get_ticks_msec()
	print("[Network] The player key of %s (peer %d) connected again as peer %d: checking whether peer %d is still there..." % [players[old].name, old, id, old])
	if old in multiplayer.get_peers():
		_probe.rpc_id(old)
	var alive := false
	while Time.get_ticks_msec() - asked < HANDOVER_WAIT * 1000.0:
		await get_tree().create_timer(0.1).timeout
		if not is_in_session() or peer_for_identity(identity) != old:
			break  # the old connection ended by itself (or the server stopped)
		if int(_last_heard.get(old, 0)) > asked:
			alive = true
			break
	_handovers.erase(identity)
	if not is_in_session() or not (id in multiplayer.get_peers()):
		return ""  # the new connection went away meanwhile; nothing changed
	if alive:
		print("[Network] Peer %d answered: it's still playing. That player key is already in use: giving a session-only identity." % old)
		return _new_session_identity()
	var holder := peer_for_identity(identity)
	if holder == old:
		_retire(old, "You connected again from another game, so this connection was closed.")
	elif holder != 0:
		_refuse(id, "Couldn't safely hand this character over (it changed hands meanwhile). Try again.")
		return ""
	print("[Network] Handing %s over to peer %d." % [identity, id])
	return identity


## Server: ends an old connection whose player is being handed over. It leaves the
## game exactly as if it had disconnected (its profile is saved and its lease released
## first, then taken again by the new connection), and from now on nothing it sends is
## accepted: it isn't in `players` any more, it has no character, and SceneMultiplayer
## drops it.
func _retire(old: int, reason: String) -> void:
	if not players.has(old):
		return
	var info: Dictionary = players[old]
	_retired[old] = true
	players.erase(old)
	_last_heard.erase(old)
	print("[Network] Peer %d (%s) didn't answer for %d s: treated as disconnected, its player is handed over." % [old, info.name, int(HANDOVER_WAIT)])
	player_departed.emit(old, info)
	player_left.emit(old)
	if old in multiplayer.get_peers():
		_refused.rpc_id(old, reason)
		(multiplayer as SceneMultiplayer).disconnect_peer(old)


## Server -> client: "are you still there?" The client answers at once.
@rpc("authority", "call_remote", "reliable")
func _probe() -> void:
	_heartbeat_reply.rpc_id(SERVER_ID)


## Client -> server: "still here" (every HEARTBEAT_SECONDS, unreliable).
@rpc("any_peer", "call_remote", "unreliable")
func _heartbeat() -> void:
	_heard(multiplayer.get_remote_sender_id())


## Client -> server: the answer to _probe (reliable).
@rpc("any_peer", "call_remote", "reliable")
func _heartbeat_reply() -> void:
	_heard(multiplayer.get_remote_sender_id())


func _heard(id: int) -> void:
	if not multiplayer.is_server():
		return
	if _retired.has(id):
		print("[Network] Ignored a message from retired peer %d (its player was handed over)." % id)
	elif players.has(id):
		_last_heard[id] = Time.get_ticks_msec()


## Server: is this peer a current, registered player (not retired by a handover)?
func is_current_peer(id: int) -> bool:
	return players.has(id) and not _retired.has(id)


func _process(delta: float) -> void:
	if not _joined or not is_in_session() or multiplayer.is_server():
		return
	_heartbeat_timer += delta
	if _heartbeat_timer >= HEARTBEAT_SECONDS:
		_heartbeat_timer = 0.0
		_heartbeat.rpc_id(SERVER_ID)


## This game's player key, made the first time it's needed and kept on disk.
func player_key() -> String:
	if _player_key != "":
		return _player_key
	var path := "user://profiles/%s.key" % player_profile
	if FileAccess.file_exists(path):
		_player_key = FileAccess.get_file_as_string(path).strip_edges()
	if _player_key.length() < 16:
		_player_key = Marshalls.raw_to_base64(Crypto.new().generate_random_bytes(24))
		DirAccess.make_dir_recursive_absolute("user://profiles")
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_string(_player_key)
	return _player_key


## Server: the peer id of a connected player with this identity, or 0.
func peer_for_identity(identity: String) -> int:
	for id in players:
		if players[id].identity == identity:
			return id
	return 0


# --- Disconnections ----------------------------------------------------------

func _on_peer_disconnected(id: int) -> void:
	_last_heard.erase(id)
	if _retired.has(id):
		_retired.erase(id)  # its player was already handed over; nothing more to do
		print("[Network] Retired peer %d is gone." % id)
		return
	if multiplayer.is_server() and players.has(id):
		var info: Dictionary = players[id]
		players.erase(id)
		print("[Network] Player %d left." % id)
		player_departed.emit(id, info)
		player_left.emit(id)


func _on_connection_failed() -> void:
	leave_game("Could not connect to the server.")


func _on_server_disconnected() -> void:
	var reason := _refuse_reason if _refuse_reason != "" else "Lost connection to the server."
	leave_game(reason)

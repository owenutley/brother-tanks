extends Node
## Autoload "Net": LAN co-op for two brothers.
##
## One player hosts and the other joins over the local network (ENet on port 24680). The host
## runs the whole game; the joining player only sends their controls and draws what the host
## sends back, so the two screens can never disagree.
##
## Finding games: a hosting game shouts "here I am" on the LAN once a second (UDP broadcast on
## port 24681), and the LAN screen lists every game it hears. Typing the host's IP works too,
## for networks that block broadcasts.
##
## Every RPC lives here (/root/Net exists on both machines all the time) and is handed on to
## the tank game when one is running. Messages from an older match are ignored (match_id).

signal peer_joined
signal peer_left
signal joined
signal join_failed
signal hosts_changed

const PORT := 24680
const DISCOVERY_PORT := 24681
const BEACON_TAG := "BROTHERTANKS1"
## How long a found game stays listed without hearing from it again.
const HOST_TIMEOUT_MS := 4000

## The running tank game (set by tank_game.gd), or null.
var current_game: Node = null
## Bumped by the host each time a match starts; both machines then ignore older messages.
var match_id: int = 0
## Games heard on the LAN: ip -> {"name": String, "seen": msec}
var found_hosts: Dictionary = {}

var _beacon: PacketPeerUDP = null
var _beacon_timer: float = 0.0
var _listener: PacketPeerUDP = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func() -> void: joined.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	if _beacon:
		_beacon_timer -= delta
		if _beacon_timer <= 0.0:
			_beacon_timer = 1.0
			_beacon.put_packet(("%s|%s|%d" % [BEACON_TAG, _machine_name(), PORT]).to_utf8_buffer())
	if _listener:
		var changed := false
		while _listener.get_available_packet_count() > 0:
			var text := _listener.get_packet().get_string_from_utf8()
			var ip := _listener.get_packet_ip()
			var parts := text.split("|")
			if parts.size() >= 2 and parts[0] == BEACON_TAG and ip != "":
				if not found_hosts.has(ip):
					changed = true
				found_hosts[ip] = {"name": parts[1], "seen": Time.get_ticks_msec()}
		for ip in found_hosts.keys():
			if Time.get_ticks_msec() - int(found_hosts[ip]["seen"]) > HOST_TIMEOUT_MS:
				found_hosts.erase(ip)
				changed = true
		if changed:
			hosts_changed.emit()


# --- State -------------------------------------------------------------------------------------

func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer is ENetMultiplayerPeer \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func is_client() -> bool:
	return is_online() and not multiplayer.is_server()


func is_connecting() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer is ENetMultiplayerPeer \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING


## True for the host once the brother has joined.
func has_brother() -> bool:
	return is_host() and multiplayer.get_peers().size() > 0


## This machine's LAN addresses (IPv4), most likely first: what to tell your brother to type.
func local_ips() -> PackedStringArray:
	var good := PackedStringArray()
	var other := PackedStringArray()
	for ip in IP.get_local_addresses():
		if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		if ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."):
			good.append(ip)
		else:
			other.append(ip)
	good.append_array(other)
	return good


# --- Hosting and joining -----------------------------------------------------------------------

## Opens a game on the LAN for one brother to join. Returns OK or the error.
func host() -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	_start_beacon()
	return OK


## Starts connecting to a host; `joined` or `join_failed` follows.
func join(ip: String) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


## Drops the connection (or stops hosting) and goes back to playing alone.
func leave() -> void:
	_stop_beacon()
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## Listen for games on the LAN (while the LAN screen is open).
func start_listening() -> void:
	if _listener:
		return
	_listener = PacketPeerUDP.new()
	if _listener.bind(DISCOVERY_PORT) != OK:
		# Another copy of the game on this PC is already listening; typing the IP still works.
		_listener = null


func stop_listening() -> void:
	if _listener:
		_listener.close()
	_listener = null
	found_hosts.clear()


func _start_beacon() -> void:
	_stop_beacon()
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_beacon_timer = 0.0


func _stop_beacon() -> void:
	if _beacon:
		_beacon.close()
	_beacon = null


func _machine_name() -> String:
	for key in ["COMPUTERNAME", "HOSTNAME", "USERNAME", "USER"]:
		var v := OS.get_environment(key)
		if v != "":
			return v.left(24)
	return "Brother Tanks"


func _on_peer_connected(_id: int) -> void:
	if multiplayer.is_server():
		_stop_beacon()  # the game's full
		peer_joined.emit()


func _on_peer_disconnected(_id: int) -> void:
	if multiplayer.is_server():
		_start_beacon()
		peer_left.emit()
		if current_game:
			current_game.on_peer_left()


func _on_connection_failed() -> void:
	leave()
	join_failed.emit()


func _on_server_disconnected() -> void:
	leave()
	Game.menu_message = "Lost the connection to the host."
	Game.go_to_menu_local()


# --- Messages ----------------------------------------------------------------------------------

## Host: start a match on both machines.
func start_match(mode: String, level: int, reset_score: bool) -> void:
	match_id += 1
	_rpc_start.rpc(mode, level, reset_score, match_id)
	Game.begin_match(mode, level, reset_score)


@rpc("authority", "call_remote", "reliable")
func _rpc_start(mode: String, level: int, reset_score: bool, id: int) -> void:
	match_id = id
	Game.begin_match(mode, level, reset_score)


## Host: send both machines back to the menu (still connected).
func send_go_menu() -> void:
	_rpc_menu.rpc()


@rpc("authority", "call_remote", "reliable")
func _rpc_menu() -> void:
	Game.go_to_menu_local()


## Client: my tank game has loaded.
func send_client_ready() -> void:
	_rpc_ready.rpc_id(1, match_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ready(id: int) -> void:
	if id == match_id and current_game:
		current_game.on_client_ready()


## Client: my controls this frame. `shots` counts every shot ever asked for this match, so a
## lost packet never loses a shot.
func send_input(move: Vector2, turret: float, shots: int) -> void:
	_rpc_input.rpc_id(1, match_id, move, turret, shots)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_input(id: int, move: Vector2, turret: float, shots: int) -> void:
	if id == match_id and current_game:
		current_game.on_remote_input(move, turret, shots)


## Client: the upgrade card I picked.
func send_pick(id: String) -> void:
	_rpc_pick.rpc_id(1, match_id, id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_pick(id: int, upgrade: String) -> void:
	if id == match_id and current_game:
		current_game.on_remote_pick(upgrade)


## Host: where everything is this frame.
func send_snapshot(snap: PackedByteArray) -> void:
	_rpc_snapshot.rpc(match_id, snap)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(id: int, snap: PackedByteArray) -> void:
	if id == match_id and current_game:
		current_game.on_snapshot(snap)


## Host: something that mustn't get lost (score, the map changing, a banner, game over...).
func send_event(event: String, args: Array) -> void:
	_rpc_event.rpc(match_id, event, args)


@rpc("authority", "call_remote", "reliable")
func _rpc_event(id: int, event: String, args: Array) -> void:
	if id == match_id and current_game:
		current_game.on_net_event(event, args)

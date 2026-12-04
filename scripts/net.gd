extends Node
## Autoload "Net": LAN co-op for two brothers.
##
## One player hosts and the other joins over the local network (ENet on port 24680). The host
## runs the whole game; the joining player only sends their controls and draws what the host
## sends back, so the two screens can never disagree.
##
## Finding games: the LAN screen asks "anyone hosting?" about once a second (UDP, port 24681),
## and a hosting game answers it directly. The question goes out as a broadcast AND to every
## address on this machine's /24 subnet(s), because broadcasts often get lost: Windows sends them
## out of only one network adapter, and many routers and phones drop them on Wi-Fi. Answers are
## plain unicast packets, which get through almost everywhere. Typing the host's IP works too.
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
const PROBE_TAG := "BROTHERTANKS1?"
## How often the LAN screen asks, and how long a found game stays listed without answering.
const PROBE_INTERVAL := 1.0
const HOST_TIMEOUT_MS := 4000

## The running tank game (set by tank_game.gd), or null.
var current_game: Node = null
## Bumped by the host each time a match starts; both machines then ignore older messages.
var match_id: int = 0
## Games heard on the LAN: host id -> {"name": String, "ip": String, "seen": msec}
var found_hosts: Dictionary = {}

## Hosting: answers "anyone hosting?" on DISCOVERY_PORT (null when not hosting or full).
var _responder: PacketPeerUDP = null
## LAN screen: asks around from a throwaway port and collects the answers.
var _searcher: PacketPeerUDP = null
var _probe_timer: float = 0.0
## Tells one hosting game apart from another (a host on this PC answers on several addresses).
var _host_id: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func() -> void: joined.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	if _responder:
		_answer_probes()
	if _searcher:
		_probe_timer -= delta
		if _probe_timer <= 0.0:
			_probe_timer = PROBE_INTERVAL
			_send_probes()
		_collect_answers()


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
	_start_responder()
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
	_stop_responder()
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## Look for games on the LAN (while the LAN screen is open).
func start_listening() -> void:
	if _searcher:
		return
	_searcher = PacketPeerUDP.new()
	_searcher.set_broadcast_enabled(true)
	# Port 0: any free port, so two copies of the game on one PC never fight over it.
	if _searcher.bind(0) != OK:
		_searcher = null
		return
	_probe_timer = 0.0


func stop_listening() -> void:
	if _searcher:
		_searcher.close()
	_searcher = null
	found_hosts.clear()


## Where to send "anyone hosting?": broadcasts, every address on each local /24, and this PC.
func _probe_targets() -> PackedStringArray:
	var targets := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for ip in local_ips():
		var parts := ip.split(".")
		if parts.size() != 4:
			continue
		var prefix := "%s.%s.%s." % [parts[0], parts[1], parts[2]]
		for i in range(1, 256):  # .255 is the subnet's own broadcast address
			targets.append(prefix + str(i))
	return targets


func _send_probes() -> void:
	var probe := PROBE_TAG.to_utf8_buffer()
	for ip in _probe_targets():
		_searcher.set_dest_address(ip, DISCOVERY_PORT)
		_searcher.put_packet(probe)


func _collect_answers() -> void:
	var changed := false
	var now := Time.get_ticks_msec()
	while _searcher.get_available_packet_count() > 0:
		var text := _searcher.get_packet().get_string_from_utf8()
		var ip := _searcher.get_packet_ip()
		var parts := text.split("|")
		# BROTHERTANKS1|id|name|port
		if parts.size() < 4 or parts[0] != BEACON_TAG or ip == "":
			continue
		var id := parts[1]
		if not found_hosts.has(id):
			found_hosts[id] = {"name": parts[2], "ip": ip, "seen": now}
			changed = true
		else:
			var entry: Dictionary = found_hosts[id]
			entry["seen"] = now
			# A host on this PC answers on 127.0.0.1 and on its LAN address: show the LAN one.
			if String(entry["ip"]).begins_with("127.") and not ip.begins_with("127."):
				entry["ip"] = ip
				changed = true
	for id in found_hosts.keys():
		if now - int(found_hosts[id]["seen"]) > HOST_TIMEOUT_MS:
			found_hosts.erase(id)
			changed = true
	if changed:
		hosts_changed.emit()


func _start_responder() -> void:
	_stop_responder()
	_responder = PacketPeerUDP.new()
	if _responder.bind(DISCOVERY_PORT) != OK:
		# Something else holds the port; the brother can still type our IP.
		_responder = null
		return
	if _host_id == "":
		_host_id = "%x" % (randi() ^ Time.get_ticks_usec())


func _stop_responder() -> void:
	if _responder:
		_responder.close()
	_responder = null


func _answer_probes() -> void:
	var answer := ("%s|%s|%s|%d" % [BEACON_TAG, _host_id, _machine_name(), PORT]).to_utf8_buffer()
	while _responder.get_available_packet_count() > 0:
		var text := _responder.get_packet().get_string_from_utf8()
		if text != PROBE_TAG:
			continue
		_responder.set_dest_address(_responder.get_packet_ip(), _responder.get_packet_port())
		_responder.put_packet(answer)


func _machine_name() -> String:
	for key in ["COMPUTERNAME", "HOSTNAME", "USERNAME", "USER"]:
		var v := OS.get_environment(key)
		if v != "":
			return v.left(24)
	return "Brother Tanks"


func _on_peer_connected(_id: int) -> void:
	if multiplayer.is_server():
		_stop_responder()  # the game's full
		peer_joined.emit()


func _on_peer_disconnected(_id: int) -> void:
	if multiplayer.is_server():
		_start_responder()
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

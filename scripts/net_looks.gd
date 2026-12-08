class_name NetLooks
extends Node
## Hats: who wears what. A child of NetSession named "Looks", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

var looks: Dictionary = {} # id -> Progress.HATS index, on every peer
var rng_looks := RandomNumberGenerator.new()

@rpc("any_peer", "reliable")
func _rpc_look(hat: int) -> void:
	if multiplayer.is_server():
		host_look(multiplayer.get_remote_sender_id(), hat)

func host_look(sender: int, hat: int) -> bool:
	if hat < 0 or hat >= Progress.HATS.size():
		return false
	looks[sender] = hat
	broadcast_looks()
	return true

func request_look(hat: int) -> void:
	if multiplayer.is_server():
		host_look(1, hat)
	elif net.is_online():
		_rpc_look.rpc_id(1, hat)

func broadcast_looks() -> void:
	for id in net.ready_peers:
		_rpc_looks.rpc_id(id, looks)
	apply_looks(looks)

@rpc("authority", "reliable")
func _rpc_looks(all: Dictionary) -> void:
	apply_looks(all)

func apply_looks(all: Dictionary) -> void:
	looks = all.duplicate()
	net.game.progress.on_looks()


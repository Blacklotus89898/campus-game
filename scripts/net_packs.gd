class_name NetPacks
extends Node
## Health packs on the pack spots (Strike). A child of NetSession named "Packs", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

const PACK_RESPAWN := 20.0
const PACK_REACH := 1.8
var pack_on: Array = [] # host: one flag per Game.pack_spots
var pack_timer: Array = []

func host_reset_packs() -> void:
	pack_on = []
	pack_timer = []
	for i in net.game.pack_spots.size():
		pack_on.append(true)
		pack_timer.append(0.0)
	_send_packs()

func _send_packs() -> void:
	for id in net.ready_peers:
		_rpc_packs.rpc_id(id, pack_on)
	net.game.show_packs(pack_on)

func host_check_packs(delta: float) -> void:
	if pack_on.size() != net.game.pack_spots.size():
		host_reset_packs()
	var changed := false
	for i in pack_on.size():
		if not pack_on[i]:
			pack_timer[i] -= delta
			if pack_timer[i] <= 0.0:
				pack_on[i] = true
				changed = true
			continue
		for id in net.strike.teams:
			if not net.strike.is_alive(id) or not net._on_foot(id):
				continue
			var where := net._pos_of(id)
			if Vector2(where.x, where.z).distance_to(Vector2(net.game.pack_spots[i].x, net.game.pack_spots[i].z)) > PACK_REACH:
				continue
			if net.strike.heal(id):
				pack_on[i] = false
				pack_timer[i] = PACK_RESPAWN
				changed = true
				net.broadcast_strike(false)
				break
	if changed:
		_send_packs()

@rpc("authority", "reliable")
func _rpc_packs(flags: Array) -> void:
	net.game.show_packs(flags)

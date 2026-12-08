class_name NetWalls
extends Node
## Walls players put up (Q). A child of NetSession named "Walls", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

func request_wall(pos: Vector3, yaw: float) -> void:
	if multiplayer.is_server():
		host_wall(1, pos, yaw)
	elif net.is_online():
		_rpc_place_wall.rpc_id(1, pos, yaw)

@rpc("any_peer", "reliable")
func _rpc_place_wall(pos: Vector3, yaw: float) -> void:
	if multiplayer.is_server():
		host_wall(multiplayer.get_remote_sender_id(), pos, yaw)

func host_wall(sender: int, pos: Vector3, yaw: float) -> bool:
	if not pos.is_finite() or not is_finite(yaw) or net.game.player_of(sender) == null:
		return false
	if sender != 1 and not net.ready_peers.has(sender):
		return false
	if net.strike_mode and (not net.strike.is_alive(sender) or net.strike.phase == Strike.OVER):
		return false
	if not net._on_foot(sender) or net._pos_of(sender).distance_to(pos) > Paint.WALL_REACH:
		return false
	if net.wall_counts.get(sender, 0) >= Paint.WALLS_PER_ROUND:
		return false
	if net.game.wall_blocked(pos):
		return false
	net.wall_counts[sender] = net.wall_counts.get(sender, 0) + 1
	for id in net.ready_peers:
		_rpc_wall.rpc_id(id, pos, yaw)
	apply_wall(pos, yaw)
	return true

@rpc("authority", "reliable")
func _rpc_wall(pos: Vector3, yaw: float) -> void:
	apply_wall(pos, yaw)

func apply_wall(pos: Vector3, yaw: float) -> void:
	net.walls.append([pos, yaw])
	while net.walls.size() > Paint.MAX_WALLS:
		net.walls.pop_front()
	net.game.add_wall(pos, yaw)

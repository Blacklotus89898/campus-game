class_name NetHarness
extends RefCounted

var tree: SceneTree
var peers: Dictionary = {} # label -> Game
var viewports: Array[SubViewport] = []

func _init(t: SceneTree) -> void:
	tree = t

# Each peer gets its own physics world and its own multiplayer API.
func add_peer(label: String) -> Game:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	tree.set_multiplayer(SceneMultiplayer.new(), NodePath("/root/" + label))
	var game := Game.new()
	game.name = "Game"
	game.net.check_moves = false # tests teleport players; test_anticheat turns it back on
	viewport.add_child(game)
	viewports.append(viewport)
	peers[label] = game
	return game

func host(label: String, port: int) -> Game:
	var game := add_peer(label)
	game.net.bind_ip = "127.0.0.1"
	assert(game.net.host(label, port) == OK)
	return game

func join(label: String, port: int) -> Game:
	var game := add_peer(label)
	assert(game.net.join(label, "127.0.0.1", port) == OK)
	return game

# A server that accepts connections but runs no game code.
func silent_server(label: String, port: int) -> ENetMultiplayerPeer:
	var viewport := SubViewport.new()
	viewport.name = label
	tree.root.add_child(viewport)
	tree.set_multiplayer(SceneMultiplayer.new(), NodePath("/root/" + label))
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip("127.0.0.1")
	peer.create_server(port, 5)
	viewport.multiplayer.multiplayer_peer = peer
	viewports.append(viewport)
	return peer

func wait_until(cond: Callable, max_frames := 300) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await tree.physics_frame
	return cond.call()

func close_all() -> void:
	for game: Game in peers.values():
		if is_instance_valid(game):
			game.net.leave()

class_name GameMagic
extends RefCounted
## Magic mode on this peer: casting keys, spell and burst effects, runes. Split out of Game; holds the game it belongs to.

var game: Game

func _init(owner: Game) -> void:
	game = owner

var spell_ready: Dictionary = {} # kind -> when this player may cast it again (the host checks too)

func magic_on() -> bool:
	return not game.net.strike_mode and game.net.party.mode == Party.MAGIC

# Cast at whatever is under the crosshair.
func try_spell(kind: int) -> bool:
	if game.local_car != null or not game.player.active or not game.player.can_shoot() or NetSession.now() < spell_ready.get(kind, -INF):
		return false
	var from := game.camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - game.camera.global_transform.basis.z * 150.0)
	query.exclude = [game.player.get_rid()]
	var hit := game.get_world_3d().direct_space_state.intersect_ray(query)
	var point: Vector3 = hit.position if not hit.is_empty() else from - game.camera.global_transform.basis.z * 150.0
	var eye := game.player.global_position + Vector3.UP * 1.4
	spell_ready[kind] = NetSession.now() + Magic.wait_of(kind, game.net.magic.hasted(game.multiplayer.get_unique_id()))
	game.net.magic.request_spell(kind, eye, point - eye)
	return true

func show_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	var far := game.player.global_position.distance_to(from)
	game.sfx.play("throw", Sfx.volume_for(far))
	if kind == Magic.FIREBALL:
		var ball := game.glow_ball(0.35, Magic.COLORS[kind])
		game.add_child(ball)
		ball.global_position = from
		var tween := ball.create_tween()
		tween.tween_property(ball, "global_position", to, maxf(delay, 0.02))
		tween.tween_callback(ball.queue_free)
	elif kind == Magic.BLAST:
		var ring := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = Magic.RADIUS[kind]
		mesh.bottom_radius = Magic.RADIUS[kind]
		mesh.height = 0.06
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(Magic.COLORS[kind], 0.35)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = material
		ring.mesh = mesh
		game.add_child(ring)
		ring.global_position = to + Vector3.UP * 0.08
		ring.scale = Vector3(0.2, 1, 0.2)
		var tween := ring.create_tween()
		tween.tween_property(ring, "scale", Vector3.ONE, maxf(delay, 0.02))
		tween.tween_callback(ring.queue_free)
	if caster == game.multiplayer.get_unique_id():
		spell_ready[kind] = maxf(spell_ready.get(kind, 0.0), NetSession.now() + Magic.wait_of(kind, game.net.magic.hasted(caster)) - 0.1)

func show_burst(kind: int, center: Vector3, size := 1.0) -> void:
	game.shake_near(center, 25.0, 0.45 * size)
	game.sfx.play("boom", Sfx.volume_for(game.player.global_position.distance_to(center)) - (6.0 if kind == Magic.FIREBALL else 0.0))
	var radius: float = Magic.RADIUS[kind] * size
	for i in 14:
		var blob := game.glow_ball(0.25 if kind == Magic.FIREBALL else 0.4, Magic.COLORS[kind])
		game.add_child(blob)
		blob.global_position = center + Vector3.UP * 0.3
		var out := Vector3(randf_range(-1, 1), randf_range(0.1, 1.0), randf_range(-1, 1)).normalized() * radius * randf_range(0.6, 1.0)
		var tween := blob.create_tween()
		tween.tween_property(blob, "global_position", center + out, 0.35)
		tween.parallel().tween_property(blob, "scale", Vector3.ONE * 0.2, 0.35)
		tween.tween_callback(blob.queue_free)

var rune_nodes: Array[MeshInstance3D] = []

# Magic: runes float where the packs are, coloured by kind; 0 = taken.
func show_runes(kinds: Array) -> void:
	while rune_nodes.size() < game.pack_spots.size():
		var rune := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.55, 0.55, 0.55)
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		mesh.material = m
		rune.mesh = mesh
		rune.rotation = Vector3(PI / 4.0, 0.0, PI / 4.0)
		game.add_child(rune)
		rune.position = game.pack_spots[rune_nodes.size()] + Vector3.UP * 0.6
		rune_nodes.append(rune)
	for i in rune_nodes.size():
		var k: int = kinds[i] if i < kinds.size() else 0
		rune_nodes[i].visible = k != 0 and magic_on()
		if k != 0:
			var m := (rune_nodes[i].mesh as BoxMesh).material as StandardMaterial3D
			m.albedo_color = Magic.RUNE_COLORS[k]
			m.emission = Magic.RUNE_COLORS[k]

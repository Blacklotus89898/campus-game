class_name Game
extends Node3D

const ENTER_RANGE := 3.0
const MAX_EXIT_SPEED := 1.0
const SPAWN := Vector3(0, 0.1, 29)
# x, z on the main street; cars face +X.
const CAR_SPOTS: Array[Vector2] = [Vector2(6, 19), Vector2(-14, 19), Vector2(26, 19)]

var world := World.new()
var player := Player.new()
var cars: Array[Car] = []
var car: Car # the first car
var local_car: Car
var camera := FollowCamera.new()
var prompt := Label.new()
var roster := Label.new()
var toast := Label.new()
var toast_left := 0.0
var net := NetSession.new()
var local_color := 0 # palette index
var hopper := Paint.Hopper.new() # local copy, for the HUD and quick refusal
var splats: Array[MeshInstance3D] = []
var flash := ColorRect.new()
var crosshair := Label.new()
var scoreboard := Label.new()
var round_label := Label.new()
var sfx := Sfx.new()
var marker := Label.new()
var hit_arrows := HitArrows.new()
var announce := Label.new() # streak callouts, big and short
var announce_left := 0.0
var streaks := Streaks.new()
var scope := ScopeOverlay.new()
var marker_left := 0.0
var feed := Label.new()
# First-game tips: one at a time at the bottom of the screen, then never again (Settings.tips_done).
const TIPS: Array[String] = [
	"WASD to move, mouse to look, Space to jump, Shift to run",
	"Left click shoots. Hold right click to aim: closer view, tighter shots",
	"E gets in or out of a car. Shift while driving drifts",
	"Tab shows the scores, N the big map, Enter opens chat",
	"Esc opens the menu: settings, keys and leaving",
]
const STRIKE_TIPS: Array[String] = [
	"Strike: Blue and Orange take turns attacking. First to 7 rounds wins",
	"In the warm-up, buy with 1-5: weapons, a smoke or a flash",
	"Attackers: one of you carries the bomb. Hold F on a yellow site to plant it",
	"Defenders: hold F at a planted bomb to defuse it. Q builds a wall, G throws",
	"V opens the quick radio. Teammates show on the map; enemies do not",
]
const TIP_TIME := 7.0
var tip := Label.new()
var tips: Array[String] = []
var tip_left := 0.0
var _strike_tips_queued := false
var hill_ring: MeshInstance3D
var help_label := Label.new()
var it_mark: MeshInstance3D
var feed_lines: Array[String] = []
var feed_left := 0.0
var _last_beep := 0.0
var _last_phase := -1
var status := Label.new()
var local_team := -1 # menu preference: -1 auto, 0 blue, 1 orange
var sites: Array[Vector3] = []
var defender_spots: Array[Vector3] = []
var _zombie_spots: Array[Vector3] = []
var wall_nodes: Array[StaticBody3D] = []
var building_outlines: Array = []
var pack_spots: Array[Vector3] = []
var pack_nodes: Array[MeshInstance3D] = []
var cover_plan: Array = []
var spectate_index := 0
var killer_id := 0
var kill_cam_left := 0.0 # after a death: watch the killer for a moment
var pings: Array = [] # [position, name, seconds left, Label3D]
const PING_TIME := 8.0
var chat_edit := LineEdit.new()
var chat_log := Label.new()
var chat_lines: Array = [] # [time, text]
var chat_team := false
var radio_label := Label.new()
var radio_open := false
var _radio_block := 0.0
var _last_bomb := 0
var _last_carrier := 0
var bomb_mark := MeshInstance3D.new()
var _using := false
var banner := Label.new()
var hopper_label := Label.new()
var remotes: Dictionary = {} # peer id -> Player
var pause_panel := SettingsPanel.new()
var minimap := Minimap.new()
var sun: DirectionalLight3D
var smokes: Array = [] # [centre, ends at, node]
var fire_nodes: Array = [] # [centre, ends at, node]
var blind_left := 0.0
var area_ring: MeshInstance3D
var _area_full: Array = [] # [centre (x, z), radius] of the small play area
var pause_open := false

func _ready() -> void:
	add_child(world)
	queue_tips.call_deferred()
	world.build()
	_make_sites()
	player.color = Palette.COLORS[Palette.clamp_index(local_color)]
	player.position = SPAWN
	add_child(player)
	player.figure.set_hat(my_hat())
	for i in CAR_SPOTS.size():
		var spot := CAR_SPOTS[i]
		var c := Car.new()
		c.base_color = Palette.COLORS[i]
		c.position = Vector3(spot.x, 0.1, spot.y)
		c.rotation.y = -PI / 2
		add_child(c)
		cars.append(c)
	car = cars[0]
	net.name = "Net"
	net.game = self
	add_child(net)
	camera.target = player
	add_child(camera)
	camera.yaw = 0.0
	camera.snap()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_add_light_and_hud()

func _add_light_and_hud() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = Settings.shadows
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.75, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.45, 0.5)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var hud := CanvasLayer.new()
	help_label.text = help_text(false)
	help_label.position = Vector2(12, 8)
	hud.add_child(help_label)
	var credit := Label.new()
	credit.text = "Map data (c) OpenStreetMap contributors"
	credit.position = Vector2(12, 30)
	hud.add_child(credit)
	prompt.text = "Press E to drive"
	prompt.add_theme_font_size_override("font_size", 28)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 80)
	prompt.visible = false
	hud.add_child(prompt)
	toast.add_theme_font_size_override("font_size", 26)
	toast.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 60)
	hud.add_child(toast)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(0, 0, 0, 0)
	hud.add_child(flash)
	status.add_theme_font_size_override("font_size", 22)
	status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	status.position.y -= 60
	hud.add_child(status)
	chat_log.add_theme_font_size_override("font_size", 18)
	chat_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	chat_log.position.y -= 230
	hud.add_child(chat_log)
	chat_edit.custom_minimum_size = Vector2(520, 0)
	chat_edit.max_length = Chat.MAX_LENGTH
	chat_edit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	chat_edit.position.y -= 110
	chat_edit.visible = false
	chat_edit.text_submitted.connect(func(text: String): send_chat(text))
	chat_edit.gui_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			close_chat()
			chat_edit.accept_event())
	hud.add_child(chat_edit)
	radio_label.add_theme_font_size_override("font_size", 20)
	radio_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	var radio_text := "RADIO (1-6, V to close)"
	for i in Chat.RADIO.size():
		radio_text += "\n%d  %s" % [i + 1, Chat.RADIO[i]]
	radio_label.text = radio_text
	radio_label.visible = false
	hud.add_child(radio_label)
	round_label.add_theme_font_size_override("font_size", 26)
	round_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 10)
	hud.add_child(round_label)
	banner.add_theme_font_size_override("font_size", 40)
	banner.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 100)
	banner.visible = false
	hud.add_child(banner)
	scoreboard.add_theme_font_size_override("font_size", 28)
	scoreboard.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	scoreboard.visible = false
	hud.add_child(scoreboard)
	add_child(sfx)
	player.jumped.connect(func(): sfx.play("jump"))
	player.dashed.connect(func():
		sfx.play("jump")
		camera.kick_fov(8.0))
	player.mantled.connect(func(): sfx.play("step"))
	scope.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(scope)
	hud.move_child(scope, 0)
	marker.text = "x"
	marker.add_theme_font_size_override("font_size", 40)
	marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	marker.visible = false
	hud.add_child(marker)
	hit_arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hit_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(hit_arrows)
	announce.add_theme_font_size_override("font_size", 44)
	announce.add_theme_color_override("font_color", Color(1, 0.85, 0.2))
	announce.add_theme_color_override("font_outline_color", Color(0.25, 0.1, 0))
	announce.add_theme_constant_override("outline_size", 8)
	announce.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	announce.position.y += 110
	announce.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	announce.grow_horizontal = Control.GROW_DIRECTION_BOTH
	announce.visible = false
	hud.add_child(announce)
	feed.add_theme_font_size_override("font_size", 20)
	feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	feed.position.y += 230 # below the minimap
	feed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud.add_child(feed)
	crosshair.text = "+"
	crosshair.add_theme_font_size_override("font_size", 30)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hud.add_child(crosshair)
	tip.add_theme_font_size_override("font_size", 22)
	tip.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	tip.add_theme_color_override("font_outline_color", Color.BLACK)
	tip.add_theme_constant_override("outline_size", 6)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	tip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	tip.offset_top = -190
	tip.offset_bottom = -130
	tip.visible = false
	hud.add_child(tip)
	hopper_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	hud.add_child(hopper_label)
	roster.position = Vector2(12, 52)
	hud.add_child(roster)
	minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(minimap)
	pause_panel.visible = false
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_panel.changed.connect(func():
		sfx.set_music(Settings.music)
		camera.fov = Settings.fov
		sun.shadow_enabled = Settings.shadows
		if player.figure.hat != my_hat():
			player.figure.set_hat(my_hat())
			net.hats.request_look(my_hat()))
	pause_panel.closed.connect(resume)
	hud.add_child(pause_panel)
	var resume_button := Button.new()
	resume_button.text = "Resume"
	resume_button.pressed.connect(resume)
	pause_panel.extra.add_child(resume_button)
	var leave_button := Button.new()
	leave_button.text = "Leave game"
	leave_button.pressed.connect(func():
		var main := get_parent()
		if main != null and main.has_method("leave"):
			main.leave(""))
	pause_panel.extra.add_child(leave_button)
	add_child(hud)

# What the map shows. In Strike only teammates (and yourself) are on it, never the other team.
func minimap_blips() -> Array:
	var out: Array = []
	var me := multiplayer.get_unique_id()
	var s := net.strike
	var strike := net.strike_mode
	for i in sites.size():
		out.append({pos = Vector2(sites[i].x, sites[i].z), kind = "text", text = "ABCDEFGH"[i], color = Color(1, 0.85, 0.1)})
	for c in cars:
		out.append({pos = Vector2(c.global_position.x, c.global_position.z), kind = "square", size = 3.0, color = Color(0.7, 0.7, 0.7)})
	for i in pack_nodes.size():
		if pack_nodes[i].visible:
			out.append({pos = Vector2(pack_spots[i].x, pack_spots[i].z), kind = "square", size = 3.0, color = Color(0.2, 0.9, 0.3)})
	for i in rune_nodes.size():
		if rune_nodes[i].visible:
			out.append({pos = Vector2(pack_spots[i].x, pack_spots[i].z), kind = "square", size = 3.0, color = Magic.RUNE_COLORS[net.magic.runes[i]] if i < net.magic.runes.size() and net.magic.runes[i] != 0 else Color.WHITE})
	for cloud in smokes:
		out.append({pos = Vector2(cloud[0].x, cloud[0].z), kind = "ring", size = Throwable.SMOKE_RADIUS, color = Color(0.8, 0.8, 0.8)})
	if not strike and net.party.mode == Party.HILL and not hill_spots().is_empty():
		var hill: Vector3 = hill_spots()[net.party.hill_index % hill_spots().size()]
		out.append({pos = Vector2(hill.x, hill.z), kind = "ring", size = Party.HILL_RADIUS, color = Color(0.2, 1.0, 0.3)})
	for ping in pings:
		out.append({pos = Vector2(ping[0].x, ping[0].z), kind = "text", text = "!", color = Color(1, 0.85, 0.1)})
	for id in remotes:
		var p: Player = remotes[id]
		if strike:
			if s.teams.get(id, -2) != s.teams.get(me, -1) or not s.is_alive(id):
				continue
			out.append({pos = Vector2(p.global_position.x, p.global_position.z), color = s.team_color(s.teams[id])})
		else:
			out.append({pos = Vector2(p.global_position.x, p.global_position.z), color = p.own_color})
	if strike and s.bomb == Strike.PLANTED:
		out.append({pos = Vector2(s.bomb_pos.x, s.bomb_pos.z), kind = "square", size = 5.0, color = Color(1, 0.1, 0.1)})
	elif strike and s.bomb == Strike.NO_BOMB and s.phase == Strike.LIVE and s.teams.get(me, -1) == s.attacker_team():
		# Attackers always know where their bomb is: with a teammate or on the ground.
		var at := s.bomb_pos
		if s.carrier != 0 and player_of(s.carrier) != null:
			at = player_of(s.carrier).global_position
		out.append({pos = Vector2(at.x, at.z), kind = "square", size = 4.0, color = Color(1, 0.3, 0.1) if s.carrier == 0 else Color(1, 0.8, 0.2)})
	var eye: Node3D = local_car if local_car != null else player
	out.append({pos = Vector2(eye.global_position.x, eye.global_position.z), kind = "me", yaw = camera.yaw, color = Color.WHITE})
	return out

func update_minimap(big: bool) -> void:
	var eye: Node3D = local_car if local_car != null else (camera.target if camera.target != null else player)
	minimap.center = Vector2(eye.global_position.x, eye.global_position.z)
	minimap.yaw = camera.yaw
	minimap.big = big
	minimap.blips = minimap_blips()
	var area := play_area()
	minimap.area_center = area[0]
	minimap.area_radius = area[1]
	if big:
		if _map_box.size == Vector2.ZERO:
			var b: Array = World.load_data().bounds
			_map_box = Rect2(b[0], b[2], b[1] - b[0], b[3] - b[2])
		var reach: float = area[1] if area[1] > 0.0 else maxf(_map_box.size.x, _map_box.size.y) / 2.0
		minimap.big_center = area[0] if area[1] > 0.0 else _map_box.get_center()
		minimap.big_scale = reach * 1.1 / (minf(minimap.size.x, minimap.size.y) * 0.45 if minimap.size.x > 0.0 else 300.0)

var _map_box := Rect2() # the whole map (x, z), for the big map

# --- smoke and flash ---------------------------------------------------------------

func try_throw() -> void:
	if magic_on():
		try_spell(Magic.FIREBALL)
		return
	if local_car != null or not player.active or not net.strike_mode:
		return
	var aim := -camera.global_transform.basis.z
	aim.y += 0.25 # a little upwards: a lob
	net.throws.request_throw(player.global_position + Vector3.UP * 1.5, aim.normalized())

# --- magic -------------------------------------------------------------------

var spell_ready: Dictionary = {} # kind -> when this player may cast it again (the host checks too)

func magic_on() -> bool:
	return not net.strike_mode and net.party.mode == Party.MAGIC

# Cast at whatever is under the crosshair.
func try_spell(kind: int) -> bool:
	if local_car != null or not player.active or not player.can_shoot() or NetSession.now() < spell_ready.get(kind, -INF):
		return false
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - camera.global_transform.basis.z * 150.0)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var point: Vector3 = hit.position if not hit.is_empty() else from - camera.global_transform.basis.z * 150.0
	var eye := player.global_position + Vector3.UP * 1.4
	spell_ready[kind] = NetSession.now() + Magic.wait_of(kind, net.magic.hasted(multiplayer.get_unique_id()))
	net.magic.request_spell(kind, eye, point - eye)
	return true

func show_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	var far := player.global_position.distance_to(from)
	sfx.play("throw", Sfx.volume_for(far))
	if kind == Magic.FIREBALL:
		var ball := _glow_ball(0.35, Magic.COLORS[kind])
		add_child(ball)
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
		add_child(ring)
		ring.global_position = to + Vector3.UP * 0.08
		ring.scale = Vector3(0.2, 1, 0.2)
		var tween := ring.create_tween()
		tween.tween_property(ring, "scale", Vector3.ONE, maxf(delay, 0.02))
		tween.tween_callback(ring.queue_free)
	if caster == multiplayer.get_unique_id():
		spell_ready[kind] = maxf(spell_ready.get(kind, 0.0), NetSession.now() + Magic.wait_of(kind, net.magic.hasted(caster)) - 0.1)

func show_burst(kind: int, center: Vector3, size := 1.0) -> void:
	shake_near(center, 25.0, 0.45 * size)
	sfx.play("boom", Sfx.volume_for(player.global_position.distance_to(center)) - (6.0 if kind == Magic.FIREBALL else 0.0))
	var radius: float = Magic.RADIUS[kind] * size
	for i in 14:
		var blob := _glow_ball(0.25 if kind == Magic.FIREBALL else 0.4, Magic.COLORS[kind])
		add_child(blob)
		blob.global_position = center + Vector3.UP * 0.3
		var out := Vector3(randf_range(-1, 1), randf_range(0.1, 1.0), randf_range(-1, 1)).normalized() * radius * randf_range(0.6, 1.0)
		var tween := blob.create_tween()
		tween.tween_property(blob, "global_position", center + out, 0.35)
		tween.parallel().tween_property(blob, "scale", Vector3.ONE * 0.2, 0.35)
		tween.tween_callback(blob.queue_free)

func magic_status_text() -> String:
	var parts: Array[String] = ["MAGIC: click lightning"]
	for kind in [Magic.FIREBALL, Magic.BLAST]:
		var left: float = spell_ready.get(kind, 0.0) - NetSession.now()
		parts.append("%s %s %s" % ["G" if kind == Magic.FIREBALL else "F", Magic.NAMES[kind], "ready" if left <= 0.0 else "%.1f s" % left])
	parts.append("Q stone wall   C dash (+Space: up)")
	var b: Array = net.magic.buffs.get(multiplayer.get_unique_id(), [0, 0.0])
	if b[0] == Magic.HASTE:
		parts.append("HASTE %d s" % ceili(b[1] - NetSession.now()))
	elif b[0] != 0:
		parts.append("%s ready" % Magic.RUNE_NAMES[b[0]].to_upper())
	return "   ".join(parts)

# A throwable flies along the host's points, then goes off.
func show_throw(_sender: int, kind: int, points: Array) -> void:
	if points.is_empty():
		return
	var thrower := player_of(_sender)
	if thrower != null:
		sfx.play("throw", Sfx.volume_for(player.global_position.distance_to(thrower.global_position)))
	var ball := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.15
	mesh.height = 0.3
	var material := StandardMaterial3D.new()
	material.albedo_color = [Color.WHITE, Color(0.5, 0.5, 0.5), Color(1, 1, 0.7), Color(1, 0.4, 0.1)][clampi(kind, 0, 3)]
	mesh.material = material
	ball.mesh = mesh
	add_child(ball)
	ball.global_position = points[0]
	var tween := create_tween()
	for i in range(1, points.size()):
		tween.tween_property(ball, "global_position", points[i], Throwable.STEP)
	var at: Vector3 = points[points.size() - 1]
	tween.tween_callback(func():
		ball.queue_free()
		net.throws.detonate(kind, at, _sender))

var decoys: Array = [] # [where, next fake shot at, ends at]: plays gunfire, makes nothing happen

func add_decoy(at: Vector3) -> void:
	var t := NetSession.now()
	decoys.append([at, t, t + Throwable.DECOY_TIME])

func add_smoke(at: Vector3) -> void:
	var cloud := Node3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.82, 0.82, 0.85)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.x * 13.0 + at.z * 7.0)
	for i in 14: # overlapping balls: solid enough to hide behind
		var puff := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		var r := rng.randf_range(2.2, 3.4)
		mesh.radius = r
		mesh.height = r * 2.0
		mesh.material = material
		puff.mesh = mesh
		var a := TAU * i / 14.0
		var spread := Throwable.SMOKE_RADIUS - r * 0.6
		puff.position = Vector3(cos(a) * spread * rng.randf_range(0.2, 1.0), rng.randf_range(1.0, 3.5), sin(a) * spread * rng.randf_range(0.2, 1.0))
		cloud.add_child(puff)
	add_child(cloud)
	cloud.global_position = at
	smokes.append([at, NetSession.now() + Throwable.SMOKE_TIME, cloud])

func add_fire(at: Vector3) -> void:
	var root := Node3D.new()
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1, 0.35, 0.05)
	glow.emission_enabled = true
	glow.emission = Color(1, 0.4, 0.05)
	glow.emission_energy_multiplier = 2.0
	var disc := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = Throwable.FIRE_RADIUS
	dm.bottom_radius = Throwable.FIRE_RADIUS
	dm.height = 0.08
	var floor_mat := glow.duplicate()
	floor_mat.albedo_color = Color(0.9, 0.25, 0.05, 0.55)
	floor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.material = floor_mat
	disc.mesh = dm
	disc.position.y = 0.06
	root.add_child(disc)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(at)
	for i in 10:
		var flame := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = rng.randf_range(0.3, 0.6)
		cone.height = rng.randf_range(0.8, 1.6)
		cone.material = glow
		flame.mesh = cone
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (Throwable.FIRE_RADIUS - 0.5)
		flame.position = Vector3(cos(a) * r, cone.height / 2.0, sin(a) * r)
		root.add_child(flame)
	add_child(root)
	root.global_position = at
	fire_nodes.append([at, NetSession.now() + Throwable.FIRE_TIME, root])
	sfx.play("boom", Sfx.volume_for(player.global_position.distance_to(at)) - 6.0)
	shake_near(at, 15.0, 0.3)

func douse_fires(smoke_at: Vector3) -> void:
	for f in fire_nodes:
		if Throwable.doused(f[0], smoke_at) and is_instance_valid(f[2]):
			f[2].queue_free()
	fire_nodes = fire_nodes.filter(func(f): return not Throwable.doused(f[0], smoke_at))

func on_flash(at: Vector3) -> void:
	var eye := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(eye, at)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var clear: bool = hit.is_empty() or hit.position.distance_to(at) < 0.6
	var t := Throwable.blind_time(eye, -camera.global_transform.basis.z, at, clear and not Throwable.smoked(eye, at, net.throws.smokes))
	sfx.play("boom", Sfx.volume_for(eye.distance_to(at)))
	shake_near(at, 15.0, 0.25)
	if t > 0.0:
		blind_left = maxf(blind_left, t)

func _tick_effects(delta: float) -> void:
	_tick_figures()
	for r in rune_nodes:
		if r.visible:
			r.rotate_y(delta * 2.0)
	_tick_progress()
	var t := NetSession.now()
	for cloud in smokes:
		if cloud[1] <= t and is_instance_valid(cloud[2]):
			cloud[2].queue_free()
	smokes = smokes.filter(func(c): return c[1] > t)
	for f in fire_nodes:
		if f[1] <= t and is_instance_valid(f[2]):
			f[2].queue_free()
		elif is_instance_valid(f[2]): # flicker
			f[2].scale.y = 0.85 + 0.15 * sin(t * 13.0 + f[0].x)
	fire_nodes = fire_nodes.filter(func(f): return f[1] > t)
	net.throws.expire_smokes()
	for d in decoys:
		if t >= d[1] and t < d[2]:
			d[1] = t + (randf_range(0.08, 0.14) if randf() < 0.6 else randf_range(0.5, 1.1)) # bursts and pauses
			sfx.play("shot", Sfx.volume_for(player.global_position.distance_to(d[0])))
			add_puff(d[0] + Vector3.UP * 0.3, Color(1.0, 0.85, 0.4))
	decoys = decoys.filter(func(d): return d[2] > t)
	if blind_left > 0.0:
		blind_left = maxf(blind_left - delta, 0.0)
		flash.color = Color(1, 1, 1, clampf(blind_left / 1.2, 0.0, 1.0))

# --- the small play area ------------------------------------------------------------

# [centre (x, z), radius]; radius 0 means the whole campus.
func play_area() -> Array:
	if not (net.strike_mode and net.strike.small):
		return [Vector2.ZERO, 0.0]
	if _area_full.is_empty():
		_area_full = small_area_of(sites, defender_spots)
	return _area_full

# Around the bomb sites and both spawns, with room to move.
static func small_area_of(site_list: Array, defenders: Array) -> Array:
	var pts: Array[Vector2] = []
	for p: Vector3 in site_list + defenders:
		pts.append(Vector2(p.x, p.z))
	for i in 8:
		var s := start_spot(i)
		pts.append(Vector2(s.x, s.z))
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	var centre := box.get_center()
	var reach := 0.0
	for p in pts:
		reach = maxf(reach, centre.distance_to(p))
	return [centre, reach + 25.0]

# Keep a body inside the area: returns where it may be.
static func clamp_to_area(pos: Vector3, area: Array) -> Vector3:
	var radius: float = area[1]
	if radius <= 0.0:
		return pos
	var flat := Vector2(pos.x, pos.z)
	var centre: Vector2 = area[0]
	if flat.distance_to(centre) <= radius:
		return pos
	var inside := centre + (flat - centre).normalized() * (radius - 0.2)
	return Vector3(inside.x, pos.y, inside.y)

func _keep_in_area() -> void:
	var area := play_area()
	if area_ring != null:
		area_ring.visible = area[1] > 0.0
	if area[1] <= 0.0:
		return
	if area_ring == null:
		area_ring = MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = area[1]
		mesh.bottom_radius = area[1]
		mesh.height = 8.0
		mesh.cap_top = false
		mesh.cap_bottom = false
		mesh.radial_segments = 96
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1, 0.2, 0.2, 0.25)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = material
		area_ring.mesh = mesh
		add_child(area_ring)
		area_ring.global_position = Vector3(area[0].x, 2.0, area[0].y)
	var body: Node3D = local_car if local_car != null else player
	var kept := clamp_to_area(body.global_position, area)
	if kept != body.global_position:
		body.global_position = kept
		if body == local_car:
			local_car.speed = -local_car.speed * 0.3
			local_car.travel = Vector3.ZERO
		else:
			player.velocity = Vector3.ZERO
		notify("Stay inside the red ring")

# Esc: the pause menu with settings. Resume or a click on the game closes it.
func open_pause() -> void:
	pause_open = true
	pause_panel.sync_from_settings()
	pause_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func resume() -> void:
	pause_open = false
	pause_panel.visible = false
	pause_panel.waiting = ""
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# Everyone, best first: "1. Name  3".
func scoreboard_text() -> String:
	var ids: Array = net.names.keys()
	if ids.is_empty():
		ids = [multiplayer.get_unique_id()]
	ids.sort_custom(func(a, b): return net.scores.get(a, 0) > net.scores.get(b, 0) or (net.scores.get(a, 0) == net.scores.get(b, 0) and a < b))
	var lines := []
	for i in ids.size():
		lines.append("%d. %s  %d" % [i + 1, net.names.get(ids[i], "You"), net.scores.get(ids[i], 0)])
	return "\n".join(lines)

# Eight spread-out spots on open ground near the main street.
static func start_spot(index: int) -> Vector3:
	return Vector3(-35.0 + 10.0 * (index % 8), 0.1, 30.0)

func _make_sites() -> void:
	var data := World.load_data()
	var outlines: Array = []
	for e in data.buildings:
		outlines.append(World.points(e.pts))
	# Outdoor stairs up to doors are solid too: no props, walls or bots' straight lines through them.
	# (The bomb sites are placed from the buildings alone, as before.)
	building_outlines = outlines.duplicate()
	for p in world.interiors:
		for door in p.doors:
			if not door.stair.is_empty():
				building_outlines.append(door.stair.footprint)
	for kind in ["library_low", "museum"]:
		for e in data.buildings:
			if e.kind != kind:
				continue
			var outline := World.points(e.pts)
			var box := Rect2(outline[0], Vector2.ZERO)
			for p in outline:
				box = box.expand(p)
			var x := box.get_center().x
			var spot := Strike.free_spot(Vector2(x, World.front_z(outline, x) + 12.0), outlines)
			sites.append(Vector3(spot.x, World.height(spot.x, spot.y), spot.y))
	var mid := (sites[0] + sites[1]) / 2.0
	for i in 8:
		var spot := Strike.free_spot(Vector2(mid.x - 10.0 + i * 2.5, mid.z), outlines)
		defender_spots.append(Vector3(spot.x, World.height(spot.x, spot.y) + 0.1, spot.y))
	for i in sites.size():
		var disc := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = Strike.SITE_RADIUS
		mesh.bottom_radius = Strike.SITE_RADIUS
		mesh.height = 0.05
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1.0, 0.85, 0.1, 0.5)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mesh.material = material
		disc.mesh = mesh
		disc.position = sites[i] + Vector3.UP * 0.05
		add_child(disc)
		var tag := Label3D.new()
		tag.text = "ABCDEFGH"[i]
		tag.font_size = 256
		tag.pixel_size = 0.01
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.position = sites[i] + Vector3.UP * 6.0
		add_child(tag)
	bomb_mark.mesh = BoxMesh.new()
	bomb_mark.mesh.size = Vector3(0.8, 0.5, 0.8)
	var bomb_material := StandardMaterial3D.new()
	bomb_material.albedo_color = Color(0.9, 0.1, 0.1)
	bomb_mark.mesh.material = bomb_material
	bomb_mark.visible = false
	add_child(bomb_mark)
	# Health packs: beside each site, and on the main street.
	var spots: Array[Vector2] = []
	for s in sites:
		spots.append(Vector2(s.x + 10.0, s.z))
	spots.append(Vector2(sites[0].x - 12.0, sites[0].z + 14.0))
	spots.append(Vector2(0.0, 24.0))
	for v in spots:
		var spot := Strike.free_spot(v, building_outlines)
		pack_spots.append(Vector3(spot.x, World.height(spot.x, spot.y) + 0.6, spot.y))
	for pos in pack_spots:
		var pack := MeshInstance3D.new()
		pack.mesh = BoxMesh.new()
		pack.mesh.size = Vector3(0.7, 0.7, 0.7)
		var pack_material := StandardMaterial3D.new()
		pack_material.albedo_color = Color(0.2, 0.9, 0.3)
		pack.mesh.material = pack_material
		pack.position = pos
		pack.visible = false
		add_child(pack)
		pack_nodes.append(pack)

	_make_cover(building_outlines)

# Cover props for the Strike fights (also nice to drive around in free-for-all).
func _make_cover(outlines: Array) -> void:
	var spawns: Array = defender_spots.duplicate()
	for i in 12:
		spawns.append(start_spot(i))
	cover_plan = Cover.plan(sites, spawns, pack_spots, outlines)
	for c in cover_plan:
		var def: Dictionary = Cover.KINDS[c.kind]
		var size: Vector3 = def.size
		var ground := World.height(c.pos.x, c.pos.y)
		var block := World.make_block("Cover" + str(c.kind).capitalize(), Vector3(c.pos.x, ground + size.y / 2.0, c.pos.y), size, def.color)
		block.rotation.y = c.yaw
		add_child(block)

var rune_nodes: Array[MeshInstance3D] = []

# Magic: runes float where the packs are, coloured by kind; 0 = taken.
func show_runes(kinds: Array) -> void:
	while rune_nodes.size() < pack_spots.size():
		var rune := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.55, 0.55, 0.55)
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		mesh.material = m
		rune.mesh = mesh
		rune.rotation = Vector3(PI / 4.0, 0.0, PI / 4.0)
		add_child(rune)
		rune.position = pack_spots[rune_nodes.size()] + Vector3.UP * 0.6
		rune_nodes.append(rune)
	for i in rune_nodes.size():
		var k: int = kinds[i] if i < kinds.size() else 0
		rune_nodes[i].visible = k != 0 and magic_on()
		if k != 0:
			var m := (rune_nodes[i].mesh as BoxMesh).material as StandardMaterial3D
			m.albedo_color = Magic.RUNE_COLORS[k]
			m.emission = Magic.RUNE_COLORS[k]

func show_packs(flags: Array) -> void:
	for i in pack_nodes.size():
		pack_nodes[i].visible = i < flags.size() and flags[i]

func _my_weapon() -> int:
	return net.weapon_of(multiplayer.get_unique_id())

# Free modes: someone switched weapon (the hopper follows on the next shot).
func on_weapons() -> void:
	if hopper.weapon != _my_weapon():
		hopper = Paint.Hopper.new(_my_weapon())

# Where this player starts a Strike round: attackers on the main street, defenders between the two bomb sites.
func team_spawn(s: Strike, id: int) -> Vector3:
	var mates: Array = []
	for other in s.teams:
		if s.teams[other] == s.teams[id]:
			mates.append(other)
	mates.sort()
	var index := mates.find(id)
	if s.zombies and s.teams[id] == Strike.ZOMBIES:
		var spots := zombie_spots()
		return spots[(index * 5) % spots.size()] # spread round the ring
	if s.teams[id] == s.attacker_team():
		return start_spot(index)
	return defender_spots[index % defender_spots.size()]

# Zombie waves come from a ring about 45 m round the survivors' spawn, off buildings and cover.
const ZOMBIE_RING := 45.0

func zombie_spots() -> Array[Vector3]:
	if not _zombie_spots.is_empty():
		return _zombie_spots
	var centre := Vector2.ZERO
	for d in defender_spots:
		centre += Vector2(d.x, d.z) / defender_spots.size()
	for k in 12:
		var dir := Vector2.from_angle(k * TAU / 12.0)
		for reach in [ZOMBIE_RING, ZOMBIE_RING - 8.0, ZOMBIE_RING + 6.0, ZOMBIE_RING - 16.0]:
			var at := Strike.free_spot(centre + dir * reach, building_outlines + world.ramp_footprints, 3.0)
			var clear := true
			for c in cover_plan:
				clear = clear and at.distance_to(c.pos) > 3.0
			if clear:
				_zombie_spots.append(Vector3(at.x, World.height(at.x, at.y) + 0.3, at.y))
				break
	if _zombie_spots.is_empty():
		_zombie_spots.append(start_spot(0))
	return _zombie_spots

# True if a wall may not go here: in or beside a building, on a bomb site or spawn, or on a player.
func wall_blocked(pos: Vector3) -> bool:
	var flat := Vector2(pos.x, pos.z)
	if not Strike._clear(flat, building_outlines, Paint.WALL_BUILDING_GAP):
		return true
	if net.strike_mode:
		for s in sites:
			if flat.distance_to(Vector2(s.x, s.z)) < Strike.SITE_RADIUS:
				return true
		var spawns: Array = defender_spots.duplicate()
		for i in 12:
			spawns.append(start_spot(i))
		for spawn: Vector3 in spawns:
			if flat.distance_to(Vector2(spawn.x, spawn.z)) < Paint.WALL_SPAWN_GAP:
				return true
	var all: Array = [player]
	all.append_array(remotes.values())
	for p: Player in all:
		if p.visible and flat.distance_to(Vector2(p.global_position.x, p.global_position.z)) < Paint.WALL_PLAYER_GAP:
			return true
	return false

func add_wall(pos: Vector3, yaw: float) -> void:
	var wall := World.make_block("Wall", pos, Paint.WALL_SIZE, Color(0.55, 0.5, 0.45))
	wall.rotation.y = yaw
	add_child(wall)
	wall_nodes.append(wall)
	while wall_nodes.size() > Paint.MAX_WALLS:
		wall_nodes.pop_front().queue_free()

func place_wall() -> void:
	if local_car != null or not player.active:
		return
	var f := -camera.global_transform.basis.z
	f.y = 0.0
	f = f.normalized()
	net.walling.request_wall(player.global_position + f * 3.0 + Vector3.UP * Paint.WALL_SIZE.y / 2.0, atan2(f.x, f.z))

func teleport_local(spot: Vector3) -> void:
	if local_car != null:
		return
	player.global_position = spot
	player.velocity = Vector3.ZERO

# The host's clock changed phase or restarted the round.
func on_round(fresh: bool) -> void:
	if fresh:
		for w in wall_nodes:
			w.queue_free()
		wall_nodes.clear()
		net.walls.clear()
		net.wall_counts.clear()
		for s in splats:
			s.queue_free()
		splats.clear()
		for cloud in smokes:
			if is_instance_valid(cloud[2]):
				cloud[2].queue_free()
		smokes.clear()
		net.throws.smokes.clear()
		for f in fire_nodes:
			if is_instance_valid(f[2]):
				f[2].queue_free()
		fire_nodes.clear()
		net.throws.fires.clear()
		blind_left = 0.0
		hopper = Paint.Hopper.new(_my_weapon())
		for p in [player] + remotes.values():
			p.slow_left = 0.0
			p.stun_left = 0.0
			p.knock = Vector3.ZERO
			p.body_material.albedo_color = p.own_color

# New Strike state arrived from the host.
func on_strike(fresh: bool) -> void:
	var s := net.strike
	help_label.text = help_text(true)
	queue_strike_tips()
	if fresh:
		on_round(true)
	var me := multiplayer.get_unique_id()
	for id in s.teams:
		var p := player_of(id)
		if p == null:
			continue
		p.own_color = s.team_color(s.teams[id])
		var kind := s.kind_of(id)
		p.set_size(Strike.ZOMBIE_SIZE[kind] if kind >= 0 else 1.0)
		if kind == Strike.BRUTE or kind == Strike.BOSS:
			p.own_color = p.own_color.darkened(0.35) if kind == Strike.BRUTE else Color(0.55, 0.1, 0.12)
		if p.slow_left <= 0.0 and p.stun_left <= 0.0:
			p.body_material.albedo_color = p.own_color
		var alive := s.is_alive(id)
		if id == me:
			p.frozen = s.phase == Strike.WARMUP
			p.active = alive and local_car == null
			p.visible = alive and local_car == null
			p.collider.set_deferred("disabled", not alive)
			camera.target = local_car if local_car != null else (p if alive else _spectate_target(s))
		else:
			p.visible = alive and p.visible if not fresh else alive
			p.collider.set_deferred("disabled", not alive)
	if hopper.weapon != _my_weapon():
		hopper = Paint.Hopper.new(_my_weapon())
	# Planted, or lying where its carrier fell (anyone can see a dropped bomb).
	bomb_mark.visible = not s.zombies and (s.bomb == Strike.PLANTED or (s.bomb == Strike.NO_BOMB and s.phase == Strike.LIVE and s.carrier == 0))
	bomb_mark.position = s.bomb_pos + Vector3.UP * 0.3
	if s.carrier != _last_carrier:
		if s.carrier == multiplayer.get_unique_id() and s.phase == Strike.LIVE:
			sfx.play("pickup")
		elif _last_carrier != 0 and s.carrier == 0 and s.bomb == Strike.NO_BOMB and s.phase == Strike.LIVE and s.teams.get(multiplayer.get_unique_id(), -1) == s.attacker_team():
			add_feed("The bomb was dropped: walk over it to pick it up", false)
		_last_carrier = s.carrier

# Who an eliminated player watches: living teammates first, then anyone alive. Click to switch.
func _spectate_target(s: Strike) -> Node3D:
	var me := multiplayer.get_unique_id()
	if kill_cam_left > 0.0 and killer_id != me and s.is_alive(killer_id) and player_of(killer_id) != null:
		return player_of(killer_id)
	var mates: Array = []
	var others: Array = []
	for id in s.teams:
		if id != me and s.is_alive(id) and player_of(id) != null:
			(mates if s.teams[id] == s.teams.get(me, -1) else others).append(id)
	mates.sort()
	others.sort()
	var pool := mates if not mates.is_empty() else others
	if pool.is_empty():
		return player
	return player_of(pool[spectate_index % pool.size()])

func on_killed_by(killer: int, killer_name: String) -> void:
	killer_id = killer
	kill_cam_left = 3.0
	notify("Killed by %s" % killer_name)

func on_melee(shooter: int, victim: int) -> void:
	var me := multiplayer.get_unique_id()
	var from_player := player_of(shooter)
	var far := 0.0 if from_player == null or shooter == me else player.global_position.distance_to(from_player.global_position)
	sfx.play("stab", Sfx.volume_for(far))
	if victim != 0 and (shooter == me or victim == me):
		sfx.play("hit")
		if shooter == me:
			marker.text = "x"
			marker.modulate = Color.WHITE
			marker.visible = true
			marker_left = 0.2

# A map ping: a floating mark and a dot on the minimap for a few seconds.
func add_ping(who: String, pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = "! " + who
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.02
	label.modulate = Color(1, 0.85, 0.1)
	label.position = pos + Vector3.UP * 2.0
	add_child(label)
	pings.append([pos, who, PING_TIME, label])
	while pings.size() > 6:
		var old: Array = pings.pop_front()
		old[3].queue_free()
	sfx.play("beep")

func try_mark() -> void:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - camera.global_transform.basis.z * 300.0)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		net.melee.request_mark(hit.position)

func _tick_pings(delta: float) -> void:
	for ping in pings.duplicate():
		ping[2] -= delta
		if ping[2] <= 0.0:
			ping[3].queue_free()
			pings.erase(ping)
	if kill_cam_left > 0.0:
		kill_cam_left -= delta
		if kill_cam_left <= 0.0 and net.strike_mode and not net.strike.is_alive(multiplayer.get_unique_id()) and local_car == null:
			camera.target = _spectate_target(net.strike)

func cycle_spectate() -> void:
	if not net.strike_mode or net.strike.is_alive(multiplayer.get_unique_id()):
		return
	kill_cam_left = 0.0
	spectate_index += 1
	camera.target = _spectate_target(net.strike)

func strike_banner_text() -> String:
	var s := net.strike
	if s.phase == Strike.OVER:
		return s.message
	if s.phase == Strike.WARMUP:
		if not s.can_start():
			return "Waiting for players on both teams"
		if s.zombies:
			return "Wave %d: %d zombies in %d" % [s.round_no, Strike.wave_size(s.round_no), ceili(s.left)]
		return "Round %d starts in %d" % [s.round_no, ceili(s.left)]
	return ""

# "A 34 m  B 80 m": how far the bomb sites are (they are hard to find on a big campus).
func site_distances_text(from: Vector3) -> String:
	var parts: Array[String] = []
	for i in sites.size():
		parts.append("%s %d m" % ["ABCDEFGH"[i], roundi(Vector2(from.x, from.z).distance_to(Vector2(sites[i].x, sites[i].z)))])
	return "  ".join(parts)

# Where the king-of-the-hill ring can be: the two sites (it alternates).
func hill_spots() -> Array[Vector3]:
	return sites

# The key line at the top: Strike keys only in Strike.
static func help_text(strike: bool, guns := false, magic := false) -> String:
	var keys := "WASD move    Shift run/drift    Click shoot    Right click aim    E car    Space jump/brake    C dash    "
	if strike:
		keys += "Q wall    F plant/defuse    G throw    1-8 buy    V radio    X knife    B ping    Ctrl crouch    "
	else:
		keys += "hits change your gun    " if guns else ("G fireball    F blast    Q wall    " if magic else "1-5 weapon    ")
	return keys + "Tab scores    N map    Enter chat    Esc settings + keys"

func party_status_text() -> String:
	var p := net.party
	var me := multiplayer.get_unique_id()
	match p.mode:
		Party.HILL:
			var spots := hill_spots()
			if spots.is_empty():
				return ""
			var center: Vector3 = spots[p.hill_index % spots.size()]
			var d := roundi(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(center.x, center.z)))
			var here := d <= Party.HILL_RADIUS
			return "KING OF THE HILL: hold the green ring alone for points (%d m)%s   moves in %d s" % [d, "  - you are in it!" if here else "", ceili(p.hill_left)]
		Party.TAG:
			if p.it == me:
				return "YOU ARE IT: shoot someone to pass it on. Everyone else is scoring!"
			if p.it != 0:
				return "TAG: %s is it (green cone). Run! A point a second while you are not it" % net.names.get(p.it, "Someone")
		Party.MAGIC:
			return magic_status_text()
		Party.GUNS:
			var score: int = net.scores.get(me, 0)
			var step := mini(score / Party.HITS_PER_GUN, Party.LADDER.size() - 1)
			return "GUN GAME: gun %d of %d (%s)   %d hits to win" % [step + 1, Party.LADDER.size(), Weapon.get_def(Party.gun_for(score)).name, maxi(Party.GUN_WIN - score, 0)]
	return ""

# Show the hill ring and who is "it".
func on_party() -> void:
	var p := net.party
	if not net.strike_mode:
		help_label.text = help_text(false, p.mode == Party.GUNS, p.mode == Party.MAGIC)
	if hill_ring == null:
		hill_ring = MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = Party.HILL_RADIUS
		mesh.bottom_radius = Party.HILL_RADIUS
		mesh.height = 0.3
		mesh.radial_segments = 32
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.2, 1.0, 0.3, 0.35)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = material
		hill_ring.mesh = mesh
		add_child(hill_ring)
	var spots := hill_spots()
	hill_ring.visible = p.mode == Party.HILL and not spots.is_empty()
	if hill_ring.visible:
		var c: Vector3 = spots[p.hill_index % spots.size()]
		hill_ring.global_position = c + Vector3.UP * 0.15
	if it_mark == null:
		it_mark = MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.35
		cone.height = 0.7
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(0.2, 1.0, 0.3)
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cone.material = cm
		it_mark.mesh = cone
		it_mark.rotation.x = PI # point down at the head
		add_child(it_mark)
	_place_it_mark()

func _place_it_mark() -> void:
	if it_mark == null:
		return
	var p := net.party
	var who := player_of(p.it) if p.mode == Party.TAG and p.it != 0 else null
	it_mark.visible = who != null and who.visible
	if it_mark.visible:
		it_mark.global_position = who.global_position + Vector3.UP * 2.6

func strike_status_text() -> String:
	var s := net.strike
	var me := multiplayer.get_unique_id()
	if not s.teams.has(me):
		return ""
	if s.zombies:
		return zombie_status_text()
	var role := "ATTACK" if s.teams[me] == s.attacker_team() else "DEFEND"
	var line := "%s %s   HP %d" % [Strike.TEAM_NAMES[s.teams[me]], role, s.hp.get(me, 0)]
	if not s.is_alive(me) and s.phase != Strike.WARMUP:
		line += "   (out until next round)"
	var eye: Node3D = local_car if local_car != null else (camera.target if camera.target != null else player)
	line += "   " + site_distances_text(eye.global_position)
	line += "   $%d  %s" % [s.money.get(me, 0), Weapon.get_def(s.weapon.get(me, 0)).name]
	if s.utility.get(me, 0) != Strike.NO_UTILITY:
		line += " + %s (G)" % Strike.UTILITY_NAMES[s.utility[me]]
	if s.phase == Strike.WARMUP:
		var menu: Array[String] = []
		for i in Weapon.TABLE.size():
			menu.append("%d %s%s" % [i + 1, Weapon.TABLE[i].name, "" if Weapon.TABLE[i].price == 0 else " $" + str(Weapon.TABLE[i].price)])
		menu.append("%d Smoke $%d" % [Strike.BUY_SMOKE + 1, Strike.UTILITY_PRICES[Strike.SMOKE]])
		menu.append("%d Flash $%d" % [Strike.BUY_FLASH + 1, Strike.UTILITY_PRICES[Strike.FLASH]])
		menu.append("%d Fire $%d" % [Strike.BUY_FIRE + 1, Strike.UTILITY_PRICES[Strike.FIRE]])
		menu.append("%d Decoy $%d" % [Strike.BUY_DECOY + 1, Strike.UTILITY_PRICES[Strike.DECOY]])
		line += "\nBUY: " + "   ".join(menu)
	if s.bomb == Strike.PLANTED:
		line += "\nBOMB PLANTED  %s   %s" % [Round.clock_text(s.bomb_left), "hold F near it to defuse" if role == "DEFEND" else "protect it"]
	elif s.bomb == Strike.NO_BOMB and s.phase == Strike.LIVE:
		var bomb_line := "stop them planting at A or B"
		if role == "ATTACK":
			if s.carrier == me:
				bomb_line = "YOU HAVE THE BOMB: hold F on a yellow site to plant it"
			elif s.carrier == 0:
				bomb_line = "the bomb is on the ground: pick it up (orange square on the map)"
			else:
				bomb_line = "%s has the bomb: cover them to a site" % net.names.get(s.carrier, "A teammate")
		line += "\n" + bomb_line
	if s.progress > 0.0:
		line += "   %d%%" % int(s.progress * 100.0)
	return line

func zombie_status_text() -> String:
	var s := net.strike
	var me := multiplayer.get_unique_id()
	var line := "SURVIVOR   HP %d   Wave %d%s: %d zombie(s) left" % [s.hp.get(me, 0), s.round_no, "  BOSS WAVE" if s.round_no % 5 == 0 else "", s.alive(Strike.ZOMBIES)]
	if not s.is_alive(me) and s.phase != Strike.WARMUP:
		line += "   (down until the next wave)"
	line += "   $%d  %s" % [s.money.get(me, 0), Weapon.get_def(s.weapon.get(me, 0)).name]
	if s.utility.get(me, 0) != Strike.NO_UTILITY:
		line += " + %s (G)" % Strike.UTILITY_NAMES[s.utility[me]]
	if s.phase == Strike.WARMUP:
		var menu: Array[String] = []
		for i in Weapon.TABLE.size():
			menu.append("%d %s%s" % [i + 1, Weapon.TABLE[i].name, "" if Weapon.TABLE[i].price == 0 else " $" + str(Weapon.TABLE[i].price)])
		menu.append("%d Smoke $%d" % [Strike.BUY_SMOKE + 1, Strike.UTILITY_PRICES[Strike.SMOKE]])
		menu.append("%d Flash $%d" % [Strike.BUY_FLASH + 1, Strike.UTILITY_PRICES[Strike.FLASH]])
		menu.append("%d Fire $%d" % [Strike.BUY_FIRE + 1, Strike.UTILITY_PRICES[Strike.FIRE]])
		menu.append("%d Decoy $%d" % [Strike.BUY_DECOY + 1, Strike.UTILITY_PRICES[Strike.DECOY]])
		line += "
BUY: " + "   ".join(menu)
	elif s.phase == Strike.LIVE:
		line += "
Zombies only bite up close: keep moving, stick together, and use the upstairs windows"
	return line

func strike_scoreboard_text() -> String:
	var s := net.strike
	var out := []
	for team in [Strike.BLUE, Strike.ORANGE]:
		out.append("%s  %d" % [s.team_name(team).to_upper(), s.wins[team]])
		var ids: Array = []
		for id in s.teams:
			if s.teams[id] == team:
				ids.append(id)
		ids.sort_custom(func(a, b): return net.scores.get(a, 0) > net.scores.get(b, 0) or (net.scores.get(a, 0) == net.scores.get(b, 0) and a < b))
		for id in ids:
			var st: Array = s.stats.get(id, [0, 0, 0, 0, 0, 0])
			var extra := ""
			if st.size() > 4 and st[4] > 0:
				extra += "  dmg %d" % st[4]
			if st.size() > 5 and st[5] > 0:
				extra += "  heads %d" % st[5]
			if st[2] > 0:
				extra += "  plants %d" % st[2]
			if st[3] > 0:
				extra += "  defuses %d" % st[3]
			out.append("  %s   %d / %d%s%s" % [net.names.get(id, "You"), st[0], st[1], extra, "" if s.is_alive(id) or s.phase != Strike.LIVE else "  (out)"])
	out.append("(kills / deaths)")
	var top := s.top_damage()
	if top[0] != 0:
		out.append("Most damage: %s (%d)" % [net.names.get(top[0], "You"), top[1]])
	if s.match_over:
		var best := s.mvp()
		if best != 0:
			var st: Array = s.stats[best]
			out.push_front("MVP: %s  (%d kills, %d plants, %d defuses)\n" % [net.names.get(best, "You"), st[0], st[2], st[3]])
		out.push_front("MATCH OVER: %s %d - %d %s" % [Strike.TEAM_NAMES[0], s.wins[0], s.wins[1], Strike.TEAM_NAMES[1]])
	return "\n".join(out)

func banner_text() -> String:
	if net.strike_mode:
		return strike_banner_text()
	if net.round.phase != Round.ENDED:
		return ""
	var ids := Round.winners(net.scores)
	var who := []
	for id in ids:
		who.append(net.names.get(id, "You"))
	var line := "No points this round" if ids.is_empty() else ("Winner: " if ids.size() == 1 else "Tie: ") + ", ".join(who) + " (%d)" % net.scores[ids[0]]
	return "ROUND OVER\n%s\nNext round in %d" % [line, ceili(net.round.left)]

func on_foot_ids(session: NetSession) -> Array:
	var out := []
	if local_car == null:
		out.append(1)
	for id in session.ready_peers:
		if session.states.has(id) and session.states[id][3] == -1:
			out.append(id)
	return out

func _roster_lines() -> Array:
	var lines := []
	for id in net.names:
		lines.append("%s  %d" % [net.names[id], net.scores.get(id, 0)])
	return lines

# Fire at the crosshair (the middle of the screen). Only on foot.
func try_fire() -> bool:
	if local_car != null or not player.can_shoot() or not hopper.try_fire(NetSession.now()):
		return false
	net.request_fire(camera.global_position, -camera.global_transform.basis.z, camera.aiming)
	# Recoil: the view kicks up a little (less when aiming).
	var kick := RECOIL * (3.0 if _my_weapon() == Weapon.SNIPER else 1.0)
	camera.pitch = clampf(camera.pitch - kick * (0.5 if camera.aiming else 1.0), FollowCamera.MIN_PITCH, FollowCamera.MAX_PITCH)
	camera.yaw += randf_range(-RECOIL, RECOIL) * 0.4
	return true

const RECOIL := 0.012
var _burst_left := 0
const STEP_WALK := 0.45 # seconds between footsteps
const STEP_RUN := 0.3
var _step_left: Dictionary = {} # id -> seconds to the next footstep
var _last_pos: Dictionary = {} # id -> position last frame, for footsteps of others
var _skid_left := 0.0

# Footsteps (yours and others nearby: you can hear people coming), engine and skid sounds.
func _tick_sounds(delta: float) -> void:
	var all: Dictionary = remotes.duplicate()
	all[multiplayer.get_unique_id()] = player
	for id in all:
		var p: Player = all[id]
		var was: Vector3 = _last_pos.get(id, p.global_position)
		_last_pos[id] = p.global_position
		var speed := Vector2(p.global_position.x - was.x, p.global_position.z - was.z).length() / maxf(delta, 0.001)
		if not p.visible or p.crouching or speed < 2.0 or speed > 20.0 or (p == player and not p.is_on_floor()):
			_step_left[id] = 0.0
			continue
		_step_left[id] = _step_left.get(id, 0.0) - delta
		if _step_left[id] <= 0.0:
			_step_left[id] = STEP_RUN if speed > Player.WALK + 1.0 else STEP_WALK
			var far := 0.0 if p == player else player.global_position.distance_to(p.global_position)
			if far < 35.0:
				sfx.play("step", -10.0 + Sfx.volume_for(far) * 1.5)
	for id in _last_pos.keys():
		if not all.has(id):
			_last_pos.erase(id)
			_step_left.erase(id)
	sfx.set_engine(local_car.speed if local_car != null else 0.0, local_car != null)
	_skid_left = maxf(_skid_left - delta, 0.0)
	if local_car != null and not Chat.typing and Input.is_action_pressed("run") and local_car.speed >= Car.DRIFT_MIN_SPEED and _skid_left == 0.0:
		_skid_left = 0.28
		sfx.play("skid", -8.0)

func player_of(id: int) -> Player:
	return player if id == multiplayer.get_unique_id() else remotes.get(id)

func id_of(p: Player) -> int:
	if p == player:
		return multiplayer.get_unique_id()
	for id in remotes:
		if remotes[id] == p:
			return id
	return 0

# Everyone holds what they shoot with (nothing when out of the round).
func _tick_figures() -> void:
	var me := multiplayer.get_unique_id() if net.is_online() else 1
	var ids: Array = net.names.keys() if not net.names.is_empty() else [me]
	for id in ids:
		var p := player if id == me else remotes.get(id) as Player
		if p == null or p.figure == null:
			continue
		var out: bool = net.strike_mode and not net.strike.is_alive(id)
		p.figure.set_item(Figure.NONE if out else net.weapon_of(id))

func show_shot(shooter: int, to: Vector3, color: Color) -> void:
	var from_player := player_of(shooter)
	if from_player == null:
		return
	if from_player.figure != null:
		from_player.figure.kick()
	var from := from_player.global_position + Vector3.UP * 1.4
	var length := from.distance_to(to)
	if length < 0.1:
		return
	var tracer := World.make_mesh(Vector3(0.04, 0.04, length), color)
	tracer.material_override = null
	add_child(tracer)
	tracer.global_position = (from + to) / 2
	tracer.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	get_tree().create_timer(0.08).timeout.connect(tracer.queue_free)
	# Muzzle flash: a short bright ball in front of the shooter.
	var muzzle := _glow_ball(0.18, Color(1.0, 0.85, 0.3))
	add_child(muzzle)
	muzzle.global_position = from + (to - from).normalized() * 0.6
	get_tree().create_timer(0.05).timeout.connect(muzzle.queue_free)

func _glow_ball(radius: float, color: Color) -> MeshInstance3D:
	var ball := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	ball.mesh = mesh
	return ball

# A paint burst where a player was hit: a few blobs fly out and fade.
func add_puff(at: Vector3, color: Color) -> void:
	for i in 6:
		var blob := _glow_ball(0.09, color)
		add_child(blob)
		blob.global_position = at
		var out := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized() * randf_range(0.5, 1.1)
		var tween := blob.create_tween()
		tween.tween_property(blob, "global_position", at + out, 0.25)
		tween.parallel().tween_property(blob, "scale", Vector3.ONE * 0.2, 0.25)
		tween.tween_callback(blob.queue_free)

func add_splat(pos: Vector3, normal: Vector3, color: Color) -> void:
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.1
	mesh.bottom_radius = 0.1
	mesh.height = 0.02
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	disc.mesh = mesh
	add_child(disc)
	var up := normal.normalized()
	var side := up.cross(Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD).normalized()
	disc.global_transform = Transform3D(Basis(side, up, side.cross(up)), pos + up * 0.03)
	splats.append(disc)
	while splats.size() > Paint.MAX_SPLATS:
		splats.pop_front().queue_free()

# Sounds and the hit marker for a shot every peer heard. Local only.
func on_shot_heard(shooter: int, victim: int, head := false) -> void:
	var me := multiplayer.get_unique_id()
	var from_player := player_of(shooter)
	var far := 0.0 if from_player == null or shooter == me else player.global_position.distance_to(from_player.global_position)
	if shooter != me:
		sfx.play("shot", Sfx.volume_for(far))
	if shooter == me:
		sfx.play("shot")
		if victim != 0:
			sfx.play("head" if head else "hit")
			marker.visible = true
			marker.modulate = Color(1, 0.8, 0.1) if head else Color.WHITE
			marker_left = 0.3 if head else 0.2
			marker.text = "X" if head else "x"
	elif victim == me:
		sfx.play("hit")

func add_feed(text: String, mine: bool) -> void:
	feed_lines.append(text)
	while feed_lines.size() > 5:
		feed_lines.pop_front()
	feed.text = "\n".join(feed_lines)
	feed_left = 6.0
	if mine:
		sfx.play("kill")
		marker.modulate = Color(1, 0.2, 0.2)
		marker.visible = true
		marker_left = 0.4

func on_local_hit(color: Color, source := Vector3.INF) -> void:
	flash.color = Color(color.r, color.g, color.b, 0.5)
	hit_arrows.add(source)
	camera.shake(0.35)

# The local player took a kill (or a scoring hit in a free mode): maybe a streak callout.
# Shake the camera for something going off near the local player.
func shake_near(at: Vector3, reach: float, most: float) -> void:
	var d := player.global_position.distance_to(at)
	if d < reach:
		camera.shake(most * (1.0 - d / reach))

func on_local_score() -> void:
	round_xp += Progress.KILL if net.strike_mode else Progress.SCORE
	var line := streaks.kill(NetSession.now())
	if line != "":
		show_announce(line)

func show_announce(line: String) -> void:
	announce.text = line
	announce.visible = true
	announce.scale = Vector2.ONE * 1.4
	announce.pivot_offset = announce.size / 2.0
	announce.create_tween().tween_property(announce, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	announce_left = 2.0
	sfx.play("win", -4.0)

# --- chat ----------------------------------------------------------------------

func open_chat(team: bool) -> void:
	chat_team = team and net.strike_mode
	chat_edit.placeholder_text = "Team message (Enter to send, Esc to cancel)" if chat_team else "Message to everyone (Enter to send, Esc to cancel)"
	chat_edit.text = ""
	chat_edit.visible = true
	Chat.typing = true
	chat_edit.call_deferred("grab_focus")

func close_chat() -> void:
	chat_edit.visible = false
	chat_edit.release_focus()
	Chat.typing = false

func send_chat(text: String) -> void:
	if Chat.clean(text) != "":
		net.chat.request_chat(text, chat_team)
	close_chat()

func add_chat(line: String) -> void:
	chat_lines.append([NetSession.now(), line])
	while chat_lines.size() > Chat.MAX_LINES:
		chat_lines.pop_front()
	_refresh_chat()

func _refresh_chat() -> void:
	var shown: Array[String] = []
	for entry in chat_lines:
		if Chat.typing or NetSession.now() - entry[0] < Chat.SHOW_TIME:
			shown.append(entry[1])
	chat_log.text = "\n".join(shown)

func send_radio(index: int) -> void:
	if index >= 0 and index < Chat.RADIO.size():
		net.chat.request_chat(Chat.RADIO[index], true)
	radio_open = false
	radio_label.visible = false
	_radio_block = 0.25

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo) or Chat.typing:
		return
	if event.keycode == KEY_ESCAPE:
		if pause_open:
			resume()
		else:
			open_pause()
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		open_chat(event.shift_pressed)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_V:
		radio_open = not radio_open
		radio_label.visible = radio_open
	elif radio_open and event.keycode >= KEY_1 and event.keycode <= KEY_6:
		send_radio(event.keycode - KEY_1)
		get_viewport().set_input_as_handled()

func notify(text: String) -> void:
	toast.text = text
	toast_left = 5.0

# Queue the tips this player has not seen yet. Called once the game knows its mode.
func queue_tips() -> void:
	tips.clear()
	if not Settings.tips_done:
		tips.append_array(TIPS)
	tip_left = 1.5 # a moment before the first one

# Strike tips come once the game knows it is a Strike match (clients learn it from the host).
func queue_strike_tips() -> void:
	if _strike_tips_queued or Settings.strike_tips_done or net.strike.zombies:
		return
	_strike_tips_queued = true
	tips.append_array(STRIKE_TIPS)
	if not tip.visible:
		tip_left = minf(tip_left, 1.5)

func _tick_tips(delta: float) -> void:
	if tips.is_empty() and not tip.visible:
		return
	tip_left -= delta
	if tip_left > 0.0:
		return
	if tips.is_empty():
		tip.visible = false
		Settings.tips_done = true
		if net.strike_mode:
			Settings.strike_tips_done = true
		Settings.save()
		return
	var text: String = tips.pop_front()
	tip.text = text if tips.is_empty() else "%s   (%d more)" % [text, tips.size()]
	tip.visible = true
	tip_left = TIP_TIME

func _physics_process(delta: float) -> void:
	marker_left = maxf(marker_left - delta, 0.0)
	announce_left = maxf(announce_left - delta, 0.0)
	announce.visible = announce_left > 0.0
	hit_arrows.from = Vector2(player.global_position.x, player.global_position.z)
	hit_arrows.yaw = camera.yaw
	marker.visible = marker_left > 0.0
	_tick_pings(delta)
	feed_left = maxf(feed_left - delta, 0.0)
	if feed_left == 0.0 and not feed_lines.is_empty():
		feed_lines.clear()
		feed.text = ""
	if not Chat.typing and Input.is_action_just_pressed("mute"):
		notify("Sound off" if sfx.toggle_mute() else "Sound on")
	if net.strike_mode:
		var s := net.strike
		if s.phase != _last_phase:
			_last_phase = s.phase
			sfx.play("round" if s.phase == Strike.LIVE else ("win" if s.phase == Strike.OVER else "beep"))
		if s.bomb != _last_bomb:
			_last_bomb = s.bomb
			if s.bomb == Strike.DEFUSED:
				sfx.play("defuse")
			elif s.bomb == Strike.EXPLODED:
				sfx.play("boom")
				flash.color = Color(1.0, 0.6, 0.2, 0.7)
				shake_near(s.bomb_pos, 60.0, 1.0)
		if s.bomb == Strike.PLANTED:
			_last_beep -= delta
			if _last_beep <= 0.0:
				sfx.play("beep")
				_last_beep = clampf(s.bomb_left / 20.0, 0.15, 1.0)
	toast_left = maxf(toast_left - delta, 0.0)
	toast.visible = toast_left > 0.0
	player.view_yaw = camera.yaw
	var aim_now := not Chat.typing and not pause_open and local_car == null and player.active and Input.is_action_pressed("aim")
	camera.aiming = aim_now
	player.aiming = aim_now
	scope.shown = aim_now and _my_weapon() == Weapon.SNIPER and camera.aim > 0.8
	crosshair.visible = not scope.shown
	crosshair.text = "·" if aim_now else "+"
	_tick_sounds(delta)
	prompt.visible = _nearest_free_car() >= 0 and local_car == null
	roster.text = net.status() + ("\n" + "\n".join(_roster_lines()) if not net.names.is_empty() else "")
	if net.strike_mode:
		var s := net.strike
		round_label.text = "Blue %d : %d Orange    Round %d    %s" % [s.wins[0], s.wins[1], s.round_no, Round.clock_text(s.left) if s.phase == Strike.LIVE else "--:--"]
		status.text = strike_status_text()
	else:
		round_label.text = "Round %d   %s" % [net.round.number, Round.clock_text(net.round.left)] if net.round.phase == Round.RUNNING else "Round %d" % net.round.number
		status.text = party_status_text()
		_place_it_mark()
	update_minimap(not Chat.typing and Input.is_action_pressed("map"))
	if pause_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		pause_open = false # clicked back into the game
		pause_panel.visible = false
	_refresh_chat()
	_radio_block = maxf(_radio_block - delta, 0.0)
	var keys := not Chat.typing # typing a message: keys type, they do not act
	if keys and magic_on() and Input.is_action_just_pressed("use"):
		try_spell(Magic.BLAST)
	var want_use := keys and Input.is_action_pressed("use")
	if want_use != _using:
		_using = want_use
		net.request_use(want_use)
	for i in 9:
		if Input.is_action_just_pressed("buy%d" % (i + 1)) and keys and not radio_open and _radio_block == 0.0:
			if net.strike_mode or i < Weapon.TABLE.size():
				net.request_buy(i)
	if keys and Input.is_action_just_pressed("wall"):
		place_wall()
	if keys and Input.is_action_just_pressed("throw"):
		try_throw()
	if keys and local_car == null and Input.is_action_just_pressed("melee"):
		net.melee.request_melee(-camera.global_transform.basis.z)
	if keys and Input.is_action_just_pressed("ping"):
		try_mark()
	if keys and Input.is_action_just_pressed("team") and net.strike_mode:
		net.request_team(1 - net.strike.teams.get(multiplayer.get_unique_id(), 0))
	banner.text = banner_text()
	if banner.text != "" and xp_summary != "" and (net.round.phase == Round.ENDED or (net.strike_mode and net.strike.phase == Strike.OVER)):
		banner.text += "

" + xp_summary
	banner.visible = banner.text != ""
	scoreboard.visible = (keys and Input.is_action_pressed("scores")) or banner.visible
	if scoreboard.visible:
		scoreboard.text = "SCOREBOARD\n" + (strike_scoreboard_text() if net.strike_mode else scoreboard_text())
	flash.color.a = maxf(flash.color.a - delta * 0.8, 0.0)
	_tick_effects(delta)
	_tick_tips(delta)
	_keep_in_area()
	hopper_label.text = "%s  %s" % [Weapon.get_def(_my_weapon()).name, "|".repeat(hopper.shots(NetSession.now()))] if local_car == null else ""
	camera.aim_zoom = Weapon.aim_zoom(_my_weapon())
	if Input.is_action_just_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cycle_spectate()
	# A burst weapon fires its whole burst from one click.
	if Input.is_action_just_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_burst_left = int(Weapon.get_def(_my_weapon()).get("burst", 0))
	if (_burst_left > 0 or Input.is_action_pressed("fire")) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if try_fire() and _burst_left > 0:
			_burst_left -= 1
	if keys and Input.is_action_just_pressed("interact"):
		interact()
	if Input.is_action_just_pressed("pause"): # controller Start
		if pause_open:
			resume()
		else:
			open_pause()

func interact() -> void:
	if local_car != null:
		_exit_car()
		return
	var idx := _nearest_free_car()
	if idx >= 0:
		net.request_enter(idx)

func _nearest_free_car() -> int:
	var best := -1
	var best_distance := ENTER_RANGE
	for i in cars.size():
		var distance := player.global_position.distance_to(cars[i].global_position)
		if cars[i].driver == 0 and distance <= best_distance:
			best = i
			best_distance = distance
	return best

# Called when the host has given this player a car.
func begin_driving(c: Car) -> void:
	if local_car != null:
		return
	local_car = c
	c.driven = true
	c.puppet = false
	player.active = false
	player.visible = false
	player.collider.disabled = true
	player.velocity = Vector3.ZERO
	camera.target = c

func _end_driving() -> void:
	var c := local_car
	c.driven = false
	local_car = null
	player.active = true
	player.visible = true
	player.collider.disabled = false
	player.velocity = Vector3.ZERO
	camera.target = player
	net.request_exit(cars.find(c))

func _exit_car() -> void:
	if absf(local_car.speed) > MAX_EXIT_SPEED:
		return
	var basis := local_car.global_transform.basis
	for offset: Vector3 in [-basis.x * 2.0, basis.x * 2.0, basis.z * 3.2, -basis.z * 3.2]:
		var spot := local_car.global_position + offset
		if _is_free(spot):
			player.global_position = spot
			_end_driving()
			return

func _is_free(spot: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = player.collider.shape
	# Lifted slightly so the ground does not count as a hit.
	query.transform = Transform3D(Basis(), spot + Vector3.UP * (Player.HEIGHT / 2 + 0.1))
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

# [position, yaw, car index or -1, car speed] of this peer.
func local_state() -> Array:
	if local_car != null:
		return [local_car.global_position, local_car.rotation.y, cars.find(local_car), local_car.speed]
	return [player.global_position, player.rotation.y, -1, 1.0 if player.crouching else 0.0] # on foot, "speed" says whether we crouch

# --- progress (xp, levels, hats) ----------------------------------------------------

var round_xp := 0 # earned this round, banked when it ends
var xp_summary := "" # shown under the round-over banner
var _awarded := "" # the round already banked

func my_hat() -> int:
	var level := Progress.level_of(Settings.xp)
	return Settings.hat if Progress.hat_unlocked(Settings.hat, level) else Progress.best_hat(level)

func on_looks() -> void:
	for id in net.hats.looks:
		var p := player_of(id)
		if p != null and p.figure != null:
			p.figure.set_hat(net.hats.looks[id])

# Bank the round's xp once, when it ends: played + won (+ the wave, in zombies).
func _tick_progress() -> void:
	var key := ""
	var won := false
	var bonus := 0
	var me := multiplayer.get_unique_id()
	if net.strike_mode:
		var s := net.strike
		if s.phase != Strike.OVER or not s.teams.has(me):
			return
		key = "s%d" % s.round_no
		won = s.last_winner == s.teams[me]
		if s.zombies and won:
			bonus = Progress.WAVE * s.round_no
	elif net.is_online():
		if net.round.phase != Round.ENDED:
			return
		key = "r%d" % net.round.number
		won = Round.winners(net.scores).has(me)
	if key == "" or key == _awarded:
		return
	_awarded = key
	xp_summary = bank_xp(round_xp, won, bonus)
	round_xp = 0

# Adds the round to Settings.xp (saved) and returns the summary lines; a level up is also announced.
func bank_xp(earned: int, won: bool, bonus: int) -> String:
	var total := earned + Progress.PLAYED + (Progress.WIN if won else 0) + bonus
	var before := Progress.level_of(Settings.xp)
	Settings.xp += total
	Settings.save()
	var level := Progress.level_of(Settings.xp)
	var bar: Array = Progress.into(Settings.xp)
	var filled := int(20.0 * bar[0] / bar[1])
	var lines := ["+%d XP%s   Level %d  [%s%s]  %d / %d" % [total, "  (win!)" if won else "", level, "#".repeat(filled), "-".repeat(20 - filled), bar[0], bar[1]]]
	if level > before:
		show_announce("LEVEL %d!" % level)
		for h in Progress.unlocked_between(before, level):
			lines.append("New hat: %s (Settings > Hat)" % Progress.HATS[h].name)
		if Settings.hat < 0:
			net.hats.request_look(my_hat()) # wearing the best one: put the new one on
			player.figure.set_hat(my_hat())
	if streaks.best >= 3:
		lines.append("Best streak: %d" % streaks.best)
	return "
".join(lines)

func add_remote(id: int, display_name: String, color_index := -1) -> void:
	if id == multiplayer.get_unique_id() or remotes.has(id):
		return
	var p := Player.new()
	p.color = Palette.COLORS[color_index] if color_index >= 0 else Color.from_hsv(fposmod(id * 0.618, 1.0), 0.7, 0.9)
	p.display_name = display_name
	p.puppet = true
	p.active = false
	p.position = SPAWN
	add_child(p)
	remotes[id] = p
	if net.hats.looks.has(id):
		p.figure.set_hat(net.hats.looks[id])
	notify("%s joined" % display_name)

func remove_remote(id: int) -> void:
	if remotes.has(id):
		notify("%s left" % remotes[id].display_name)
		remotes[id].queue_free()
		remotes.erase(id)

func apply_state(id: int, pos: Vector3, yaw: float, car_idx: int, speed: float) -> void:
	var r: Player = remotes.get(id)
	if r == null:
		return
	if car_idx >= 0 and car_idx < cars.size():
		var c := cars[car_idx]
		c.push_net(pos, yaw)
		c.net_speed = speed
		r.visible = false
		r.collider.set_deferred("disabled", true)
		r.push_net(pos, yaw)
	else:
		var alive := not net.strike_mode or net.strike.is_alive(id)
		r.visible = alive
		r.collider.set_deferred("disabled", not alive)
		r.set_crouch(speed > 0.5)
		r.push_net(pos, yaw)

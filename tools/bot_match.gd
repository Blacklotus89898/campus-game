extends SceneTree
# Bots only: a short Strike match on the small area, then a report of every round.
# "$GD" --headless --path . --script res://tools/bot_match.gd -- --rounds=5 --bots=3 [--zombies | --mode=paint|hill|tag|guns|magic]
# Checks the game plays out on its own: rounds end, bombs get planted, nobody stays stuck.

var game: Game
var rounds := 5
var zombies := false # --zombies: survivor bots (--bots of them) against zombie waves
var report: Array[String] = []
var last_phase := -1
var plants := 0
var kills := 0
var was_alive: Dictionary = {}
var still: Dictionary = {} # bot id -> [position, seconds without moving]
var stuck_reports := 0
var indoor_ticks := 0
var upper_ticks := 0
var live_ticks := 0
var started := 0.0
var free_mode := -1 # --mode=paint|hill|tag|guns|magic: a free-for-all match instead of Strike
var tags := 0
var hill_ticks := 0
var last_it := 0

func _initialize() -> void:
	var bots := 3
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rounds="):
			rounds = int(arg.get_slice("=", 1))
		elif arg.begins_with("--bots="):
			bots = int(arg.get_slice("=", 1))
		elif arg == "--zombies":
			zombies = true
		elif arg.begins_with("--mode="):
			free_mode = Party.parse(arg.get_slice("=", 1))
	_start.call_deferred(bots)

func _start(bots: int) -> void:
	Settings.file = "user://bot_match_settings.cfg" # never touch the player's settings
	game = Game.new()
	game.name = "Game"
	if free_mode >= 0:
		_start_free(bots)
		return
	game.net.strike_mode = true
	game.net.small_area = true
	game.net.bot_fill = bots
	game.net.zombie_mode = zombies
	game.net.bind_ip = "127.0.0.1"
	root.add_child(game)
	await process_frame
	game.net.strike.warmup_time = 3.0
	game.net.strike.over_time = 2.0
	game.net.strike.live_time = 75.0
	if game.net.host("Watcher", 17890) != OK:
		print("could not host")
		quit(1)
		return
	# The watcher does not play: off the teams, parked far away.
	game.net.strike.remove_player(1)
	game.net.host_fill_bots()
	started = Time.get_ticks_msec() / 1000.0
	physics_frame.connect(_watch)

func _watch() -> void:
	if game == null or not game.is_inside_tree():
		return
	var s := game.net.strike
	game.player.global_position = Vector3(0, 0.1, 900)
	game.player.velocity = Vector3.ZERO
	var delta := 1.0 / Engine.physics_ticks_per_second
	if s.phase == Strike.LIVE:
		if s.bomb == Strike.PLANTED and last_phase != 99:
			plants += 1
			last_phase = 99
		for id in game.net.bots:
			var alive := s.is_alive(id)
			if was_alive.get(id, true) and not alive:
				kills += 1
			was_alive[id] = alive
			if not alive:
				still.erase(id)
				continue
			var body: Player = game.net.bots[id].body
			live_ticks += 1
			for plan in game.world.interiors:
				if Geometry2D.is_point_in_polygon(Vector2(body.global_position.x, body.global_position.z), plan.outline):
					indoor_ticks += 1
					if body.global_position.y > plan.ground + 2.0:
						upper_ticks += 1
			var entry: Array = still.get(id, [body.global_position, 0.0])
			if body.global_position.distance_to(entry[0]) > 1.5:
				entry = [body.global_position, 0.0]
			else:
				entry[1] += delta
			still[id] = entry
			if entry[1] > 12.0 and entry[1] - delta <= 12.0 and not game.net.using.get(id, false) and not _holding(body.global_position, s) and not _at_perch(id, body.global_position):
				stuck_reports += 1
				print("  stuck? %s at %s" % [game.net.names.get(id, id), str(body.global_position.snapped(Vector3.ONE))])
				report.append("  stuck? %s at %s (%s)" % [game.net.names.get(id, id), str(body.global_position.snapped(Vector3.ONE)), "attacker" if s.teams.get(id, -1) == s.attacker_team() else "defender"])
	elif s.phase == Strike.OVER and last_phase != Strike.OVER:
		print("round %d: %s (kills %d, planted %s)" % [s.round_no, s.message, kills, plants > 0])
		if s.message.contains("Time ran out"):
			var c := game.player_of(s.carrier)
			var where: Vector3 = c.global_position if c != null else s.bomb_pos
			var near := INF
			for site in game.sites:
				near = minf(near, Vector2(where.x, where.z).distance_to(Vector2(site.x, site.z)))
			print("  bomb %s at %s, %.0f m from the nearest site" % ["carried" if s.carrier != 0 else "on the ground", str(where.snapped(Vector3.ONE)), near])
		report.append("round %d: %s  (kills %d, bomb planted: %s, %.0f s)" % [s.round_no, s.message, kills, "yes" if plants > 0 else "no", Time.get_ticks_msec() / 1000.0 - started])
		kills = 0
		plants = 0
		was_alive.clear()
		still.clear()
		started = Time.get_ticks_msec() / 1000.0
		if report.filter(func(l: String): return l.begins_with("round")).size() >= rounds:
			for line in report:
				print(line)
			print("stuck reports: %d" % stuck_reports)
			print("bot time indoors: %d%%, upstairs: %d%%" % [100 * indoor_ticks / maxi(live_ticks, 1), 100 * upper_ticks / maxi(live_ticks, 1)])
			quit(0)
	if s.phase != Strike.LIVE or last_phase != 99:
		last_phase = s.phase if not (s.phase == Strike.LIVE and last_phase == 99) else 99

# Bots stand still on purpose near a bomb site or the planted bomb (Bot.goal adds up to 5 m of hold_offset).
func _at_perch(id: int, at: Vector3) -> bool:
	var perch: Array = game.net.bots[id].perch
	return not perch.is_empty() and at.distance_to(perch[0]) < 2.0

func _holding(at: Vector3, s: Strike) -> bool:
	var flat := Vector2(at.x, at.z)
	var spots: Array = game.sites.duplicate()
	if s.bomb == Strike.PLANTED or s.carrier == 0:
		spots.append(s.bomb_pos)
	for spot: Vector3 in spots:
		if flat.distance_to(Vector2(spot.x, spot.z)) < Strike.SITE_RADIUS + 2.0:
			return true
	return false

# --- free modes ----------------------------------------------------------------

func _start_free(bots: int) -> void:
	game.net.party.mode = free_mode
	game.net.bot_fill = bots
	game.net.bind_ip = "127.0.0.1"
	root.add_child(game)
	await process_frame
	game.net.round.round_time = 60.0
	game.net.round.left = 60.0
	game.net.round.end_time = 2.0
	if game.net.host("Watcher", 17890) != OK:
		print("could not host")
		quit(1)
		return
	started = Time.get_ticks_msec() / 1000.0
	physics_frame.connect(_watch_free)

func _watch_free() -> void:
	if game == null or not game.is_inside_tree():
		return
	var net := game.net
	game.player.global_position = Vector3(0, 0.1, 900) # the watcher is far away (still in the roster)
	game.player.velocity = Vector3.ZERO
	var delta := 1.0 / Engine.physics_ticks_per_second
	if net.round.phase == Round.RUNNING:
		if net.party.mode == Party.TAG and net.party.it != last_it:
			if last_it != 0:
				tags += 1
			last_it = net.party.it
		var spots := game.hill_spots()
		if net.party.mode == Party.HILL and Engine.get_physics_frames() % 60 == 0 and OS.has_environment("HILL_DEBUG"):
			var c: Vector3 = spots[net.party.hill_index % spots.size()]
			var inside := []
			for id in net.bots:
				var b: Bot = net.bots[id]
				var d := Vector2(b.body.global_position.x - c.x, b.body.global_position.z - c.z).length()
				inside.append("%s%.0f%s%s" % [net.names[id].substr(4, 1), d, "*" if b.target != 0 else "", "s" if not b.body.can_shoot() else ""])
			print("  ring: ", " ".join(inside))
		for id in net.bots:
			var body: Player = net.bots[id].body
			live_ticks += 1
			if net.party.mode == Party.HILL and not spots.is_empty():
				var c: Vector3 = spots[net.party.hill_index % spots.size()]
				if Vector2(body.global_position.x - c.x, body.global_position.z - c.z).length() <= Party.HILL_RADIUS:
					hill_ticks += 1
			var entry: Array = still.get(id, [body.global_position, 0.0])
			if body.global_position.distance_to(entry[0]) > 1.5:
				entry = [body.global_position, 0.0]
			else:
				entry[1] += delta
			still[id] = entry
			var idle_ok: bool = (net.party.mode == Party.TAG and net.party.it != id) or net.bots[id].target != 0 # runners wait while "it" is far; duels stand
			if entry[1] > 12.0 and entry[1] - delta <= 12.0 and not idle_ok:
				stuck_reports += 1
				var hill_at: Vector3 = spots[net.party.hill_index % spots.size()] if not spots.is_empty() else Vector3.ZERO
				report.append("  stuck? %s at %s (hill %s)" % [net.names.get(id, id), str(body.global_position.snapped(Vector3.ONE)), str(hill_at.snapped(Vector3.ONE))])
	elif net.round.phase == Round.ENDED and last_phase != Round.ENDED:
		var scores: Array = []
		for id in net.bots:
			scores.append("%s %d" % [net.names[id], net.scores.get(id, 0)])
		report.append("round %d (%s): %s%s  (%.0f s)" % [net.round.number, Party.NAMES[net.party.mode], ", ".join(scores), "  tags %d" % tags if net.party.mode == Party.TAG else "", Time.get_ticks_msec() / 1000.0 - started])
		print(report[report.size() - 1])
		tags = 0
		still.clear()
		started = Time.get_ticks_msec() / 1000.0
		if report.filter(func(l: String): return l.begins_with("round")).size() >= rounds:
			for line in report:
				print(line)
			print("stuck reports: %d" % stuck_reports)
			if net.party.mode == Party.HILL:
				print("bot time in the ring: %d%%" % (100 * hill_ticks / maxi(live_ticks, 1)))
			quit(0)
	last_phase = net.round.phase

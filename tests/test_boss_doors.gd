extends RefCounted

const PORT := 17808

# Every zombie kind, brute and boss included, gets in a door and up the stairs to bite you at a top-floor window.
func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.net.zombie_mode = true
	host.net.bot_fill = 0
	assert(host.net.host("Host", PORT) == OK)
	var st := host.net.strike
	var zombies: Array = host.net.bots.keys()
	st.phase = Strike.LIVE
	st.left = 90.0
	host.net.broadcast_strike(false)
	var hunter: Bot = host.net.bots[zombies[0]]
	for z in zombies.slice(1):
		st.hp[z] = 1
		host.net.bots[z].teleport(Vector3(0, 0.1, 900) + Vector3(z % 7, 0, 0))
	var museum: Dictionary = {}
	for p in host.world.interiors:
		if p.id == 20168831:
			museum = p
	var perch: Vector3 = Interior.perches(museum)[0][0]
	var door: Dictionary = museum.doors[0]
	var outside: Vector2 = door.pos + door.out * (10.0 if door.stair.is_empty() else door.stair.length + 5.0)
	for kind in [Strike.BRUTE, Strike.BOSS]:
		var size: float = Strike.ZOMBIE_SIZE[kind]
		st.hp[1] = Strike.HP
		hunter.body.set_size(size)
		hunter.teleport(Vector3(outside.x, World.height(outside.x, outside.y) + 0.5, outside.y))
		var bitten := false
		var inside := false
		var fits := true
		await t.frames(2)
		var full := is_equal_approx(hunter.body.height, Player.HEIGHT * size)
		for i in 60 * 50:
			await t.physics_frame
			st.left = 90.0
			hunter.body.set_size(size)
			host.player.global_position = perch + Vector3.UP * 0.1
			host.player.velocity = Vector3.ZERO
			if Interior.locate(host.world.interiors, hunter.body.global_position)[0] != -1:
				inside = true
				fits = fits and hunter.body.height <= Player.HEIGHT * Player.FIT_SIZE + 0.01
			if st.hp[1] < Strike.HP:
				bitten = true
				break
		t.check(full, "a size %.1f zombie is full size away from doors" % size)
		t.check(fits, "indoors it stoops to fit")
		t.check(inside, "a size %.1f zombie gets in the door (at %s)" % [size, hunter.body.global_position])
		t.check(bitten, "a size %.1f zombie climbs to bite you upstairs (at %s, you at %s)" % [size, hunter.body.global_position, perch])
	h.close_all()

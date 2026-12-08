extends RefCounted

const PORT := 17803

func run(t) -> void:
	# Pure rules.
	t.check(Party.parse("magic") == Party.MAGIC and Party.NAMES[Party.MAGIC] == "Magic", "the mode has a name")
	var land := Magic.landing(Magic.FIREBALL, Vector3.ZERO, Vector3(0, 0, -1), {})
	t.check(land[0].is_equal_approx(Vector3(0, 0, -Magic.REACH[Magic.FIREBALL])) and is_equal_approx(land[1], Magic.REACH[Magic.FIREBALL] / Magic.SPEED[Magic.FIREBALL]), "a fireball that hits nothing flies its full reach")
	land = Magic.landing(Magic.BLAST, Vector3.ZERO, Vector3(0, 0, -1), {"position": Vector3(0, 0, -100)})
	t.check(land[0].z > -Magic.REACH[Magic.BLAST] - 0.01 and is_equal_approx(land[1], Magic.DELAY[Magic.BLAST]), "a blast lands within reach, after its delay")
	var caught := Magic.caught(Magic.BLAST, Vector3.ZERO, {1: Vector3(3, 0, 0), 2: Vector3(9, 0, 0), 3: Vector3(0, 20, 0)})
	t.check(caught == [1], "a burst catches the near, not the far or high")
	var push := Magic.push(Magic.BLAST, Vector3.ZERO, Vector3(2, 0, 0))
	t.check(push.x > 0.0 and push.y > 0.0 and is_zero_approx(push.z), "and throws them away and up")
	t.check(Weapon.get_def(Weapon.STAFF).name == "Staff" and not Weapon.valid(Weapon.STAFF), "the staff is never bought")

	# A real game: a fireball and a blast catch someone, score, and throw them.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.party.mode = Party.MAGIC
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return host.net.ready_peers.size() == 1 and a.net.names.size() == 2, 400)
	var a_id := a.multiplayer.get_unique_id()
	host.net.round.phase = Round.RUNNING
	host.net.round.left = 120.0
	host.net.broadcast_round(false)
	await h.wait_until(func(): return a.net.party.mode == Party.MAGIC, 200)
	t.check(a.net.party.mode == Party.MAGIC and a.net.weapon_of(a_id) == Weapon.STAFF, "clients play magic with a staff")
	var spot := Vector3(0, 0.1, 30)
	host.player.global_position = spot
	a.player.global_position = spot + Vector3(0, 0, -12)
	await h.wait_until(func(): return host.remotes.has(a_id) and host.remotes[a_id].global_position.distance_to(spot + Vector3(0, 0, -12)) < 0.5, 300)
	var eye := spot + Vector3.UP * 1.4
	var target: Vector3 = a.player.global_position
	t.check(host.net.magic.host_spell(1, Magic.FIREBALL, eye, target + Vector3.UP * 1.0 - eye), "the host casts a fireball")
	t.check(not host.net.magic.host_spell(1, Magic.FIREBALL, eye, target - eye), "not again straight away")
	var y0: float = a.player.global_position.y
	var thrown := false
	for i in 120:
		await t.physics_frame
		if a.player.global_position.y > y0 + 0.5 or a.player.knock.length() > 1.0:
			thrown = true
			break
	await t.frames(5)
	t.check(host.net.scores.get(1, 0) == 1, "the fireball caught A: a point (%d)" % host.net.scores.get(1, 0))
	t.check(thrown, "and threw A")
	t.check(a.net.scores.get(1, 0) == 1, "A sees the score")
	# A blast from A at the host, after the gate lets the host be scored again.
	await h.wait_until(func(): return false, 70)
	var a_eye := a.player.global_position + Vector3.UP * 1.4
	a.net.magic.request_spell(Magic.BLAST, a_eye, host.player.global_position + Vector3.UP * 1.0 - a_eye)
	await h.wait_until(func(): return host.net.scores.get(a_id, 0) == 1, int((Magic.DELAY[Magic.BLAST] + 1.0) * 60))
	t.check(host.net.scores.get(a_id, 0) == 1, "a client's blast scores after its delay")
	t.check(not host.net.magic.host_spell(a_id, Magic.FIREBALL, Vector3(500, 0, 500), Vector3(0, 0, -1)), "a cast from far from the caster is refused")
	# Runes: walk onto one and it is yours.
	host.net.magic.host_tick_runes(0.0)
	t.check(host.net.magic.runes.size() == host.pack_spots.size() and not host.net.magic.runes.has(0), "every pack spot has a rune")
	await h.wait_until(func(): return a.net.magic.runes == host.net.magic.runes, 100)
	t.check(a.net.magic.runes == host.net.magic.runes, "clients see the runes (%s vs %s)" % [a.net.magic.runes, host.net.magic.runes])
	host.net.magic.runes[0] = Magic.HASTE
	host.player.global_position = host.pack_spots[0]
	host.net.magic.host_tick_runes(0.0)
	t.check(host.net.magic.hasted(1) and host.net.magic.runes[0] == 0, "taking a haste rune")
	var w0 := Magic.wait_of(Magic.BLAST, true)
	t.check(w0 < Magic.WAIT[Magic.BLAST] * 0.5, "haste cuts the wait")
	host.player.global_position = spot
	await t.frames(3)
	host.net.magic.spell_ready.clear()
	var t0 := NetSession.now()
	t.check(host.net.magic.host_spell(1, Magic.BLAST, eye, Vector3(0, -0.2, -1), t0), "cast while hasted")
	t.check(host.net.magic.host_spell(1, Magic.BLAST, eye, Vector3(0, -0.2, -1), t0 + w0 + 0.01), "and again after the short wait")
	host.net.magic.spells.clear()
	# Shield: soaks one burst.
	host.net.magic.buffs[a_id] = [Magic.SHIELD, 0.0]
	t.check(host.net.magic.take_shield(a_id) and not host.net.magic.take_shield(a_id), "a shield is used once")
	# Power: the next spell is bigger.
	host.net.magic.buffs[1] = [Magic.POWER, 0.0]
	host.net.magic.spell_ready.clear()
	host.net.magic.host_spell(1, Magic.FIREBALL, eye, Vector3(0, -0.2, -1), t0 + 50.0)
	t.check(host.net.magic.spells.size() == 1 and host.net.magic.spells[0][4] > 1.0 and not host.net.magic.buffs.has(1), "power makes one spell bigger")
	t.check(Magic.caught(Magic.FIREBALL, Vector3.ZERO, {5: Vector3(5, 0, 0)}, Magic.POWER_SIZE) == [5] and Magic.caught(Magic.FIREBALL, Vector3.ZERO, {5: Vector3(5, 0, 0)}).is_empty(), "a bigger burst reaches further")
	h.close_all()

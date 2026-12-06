extends RefCounted
# Outside Strike: switch weapons freely; the host and everyone else know what you hold.

const PORT := 17800

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	t.check(host.net.weapon_of(a_id) == Weapon.PISTOL, "everyone starts with the pistol")
	a.net.request_buy(Weapon.SNIPER)
	t.check(await h.wait_until(func(): return host.net.weapon_of(a_id) == Weapon.SNIPER and a.net.weapon_of(a_id) == Weapon.SNIPER), "switching is free and synced")
	t.check(a._my_weapon() == Weapon.SNIPER and a.hopper.weapon == Weapon.SNIPER, "the local hopper follows")
	t.check(not host.net.host_buy(a_id, 42), "no made-up weapons")
	t.check(not host.net.host_buy(a_id, Strike.BUY_SMOKE), "no smoke outside Strike")
	var late := h.join("Late", PORT)
	t.check(await h.wait_until(func(): return late.net.weapon_of(a_id) == Weapon.SNIPER), "a late joiner sees it")
	a.net.leave()
	t.check(await h.wait_until(func(): return not host.net.free_weapons.has(a_id), 400), "forgotten when they leave")
	h.close_all()

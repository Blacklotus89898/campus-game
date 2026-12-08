extends RefCounted

const PORT := 17792

func run(t) -> void:
	# Cleaning and limits.
	t.check(Chat.clean("  hi  ") == "hi", "trimmed")
	t.check(Chat.clean("a\nb\tc\u0007d") == "abcd", "control characters removed")
	t.check(Chat.clean("x\u202Eevil\u2066y\u200B") == "xevily", "direction tricks removed")
	t.check(Chat.clean("a     b") == "a b", "runs of spaces collapse")
	t.check(Chat.clean("é ünïcode 😀") == "é ünïcode 😀", "normal unicode kept")
	t.check(Chat.clean("x".repeat(500)).length() == Chat.MAX_LENGTH, "long messages cut")
	t.check(Chat.clean("   \n  ") == "", "blank is empty")
	var gate := Chat.Gate.new()
	var sent := 0
	for i in 10:
		if gate.try_send(5, 100.0 + i * 0.01):
			sent += 1
	t.check(sent == Chat.BURST, "a burst of %d, then flood stops (%d)" % [Chat.BURST, sent])
	t.check(gate.try_send(5, 101.2) and not gate.try_send(5, 101.25), "one more after the refill")
	t.check(gate.try_send(6, 100.0), "limits are per player")

	# Network: everyone, team only, flood, strangers.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	var b := h.join("B", PORT)
	b.local_team = Strike.BLUE
	await h.wait_until(func(): return a.remotes.size() == 2 and b.remotes.size() == 2 and host.remotes.size() == 2)
	await t.frames(10)
	a.net.chat.request_chat("hello all")
	t.check(await h.wait_until(func(): return _has(host, "A: hello all") and _has(b, "A: hello all") and _has(a, "A: hello all")), "a message reaches everyone, with the sender's name")
	b.net.chat.request_chat("rush B", true)
	t.check(await h.wait_until(func(): return _has(host, "[TEAM] B: rush B") and _has(b, "[TEAM] B: rush B")), "team chat reaches the team")
	await t.frames(20)
	t.check(not _has(a, "rush B"), "the other team does not see team chat")
	a.net.chat.request_chat("orange only", true)
	t.check(await h.wait_until(func(): return _has(a, "[TEAM] A: orange only")), "a lone player sees their own team message")
	await t.frames(20)
	t.check(not _has(host, "orange only") and not _has(b, "orange only"), "and nobody else does")
	for i in 8:
		a.net.chat.request_chat("spam %d" % i)
	await t.frames(30)
	var spam := 0
	for entry in host.chat_lines:
		if str(entry[1]).contains("spam"):
			spam += 1
	t.check(spam > 0 and spam < 8, "flooding is limited (%d of 8 got through)" % spam)
	t.check(not host.net.chat.host_chat(424242, "hi"), "strangers cannot chat")
	t.check(not host.net.chat.host_chat(1, "  \n "), "empty messages are dropped")
	host.net.chat.request_chat("x".repeat(400))
	t.check(await h.wait_until(func(): return _has(b, "Host: " + "x".repeat(Chat.MAX_LENGTH))), "long messages arrive cut")
	t.check(host.chat_lines.size() <= Chat.MAX_LINES, "chat keeps the last lines only")

	# Radio sends a canned line to the team.
	b.send_radio(0)
	t.check(await h.wait_until(func(): return _has(host, "[TEAM] B: " + Chat.RADIO[0])), "radio line goes to the team")
	t.check(not b.radio_open and b._radio_block > 0.0, "radio closes and does not trigger a buy")

	# Typing freezes the player and the keys.
	a.open_chat(false)
	t.check(Chat.typing and a.chat_edit.visible, "chat box opens")
	var before := a.player.global_position
	Input.action_press("forward")
	await t.frames(10)
	Input.action_release("forward")
	t.check(a.player.global_position.distance_to(before) < 0.05, "typing does not walk")
	a.send_chat("typed")
	t.check(not Chat.typing and not a.chat_edit.visible, "sending closes the box")
	t.check(await h.wait_until(func(): return _has(host, "A: typed")), "typed message sent")
	a.open_chat(true)
	a.close_chat()
	t.check(not Chat.typing, "Esc closes without sending")

	# Site distances on the HUD.
	var text := host.hud.site_distances_text(host.sites[0])
	t.check(text.begins_with("A 0 m  B ") and text.ends_with(" m"), "site distances: " + text)
	h.close_all()
	Chat.typing = false

static func _has(g: Game, text: String) -> bool:
	for entry in g.chat_lines:
		if str(entry[1]).contains(text):
			return true
	return false

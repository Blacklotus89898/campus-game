extends RefCounted

func run(t) -> void:
	var main := Main.new()
	t.root.add_child(main)
	t.check(main.game == null and main.menu.visible, "starts at the menu")
	main.start_host("Tester", 17781)
	t.check(main.game != null and main.game.net.is_online() and not main.menu.visible, "hosting")
	main.leave("")
	await t.frames(2)
	t.check(main.game == null and main.menu.visible, "back to the menu")
	main.start_join("Tester", "  ")
	t.check(main.game == null and main.message.text.contains("address"), "empty address refused")
	main.start_solo()
	t.check(main.game != null and not main.game.net.is_online(), "solo works")
	main.leave("Host left")
	t.check(main.message.text == "Host left", "message shown")

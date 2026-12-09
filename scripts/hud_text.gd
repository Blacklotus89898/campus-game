class_name HudText
extends RefCounted
## Text for the HUD: status lines, banners, scoreboards, the key line. Split out of Game; holds the game it belongs to.

var game: Game

func _init(owner: Game) -> void:
	game = owner

func magic_status_text() -> String:
	var parts: Array[String] = ["MAGIC: click lightning"]
	for kind in [Magic.FIREBALL, Magic.BLAST]:
		var left: float = game.spellbook.spell_ready.get(kind, 0.0) - NetSession.now()
		parts.append("%s %s %s" % ["G" if kind == Magic.FIREBALL else "F", Magic.NAMES[kind], "ready" if left <= 0.0 else "%.1f s" % left])
	parts.append("Q stone wall   C dash (+Space: up)")
	var b: Array = game.net.magic.buffs.get(game.multiplayer.get_unique_id(), [0, 0.0])
	if b[0] == Magic.HASTE:
		parts.append("HASTE %d s" % ceili(b[1] - NetSession.now()))
	elif b[0] != 0:
		parts.append("%s ready" % Magic.RUNE_NAMES[b[0]].to_upper())
	return "   ".join(parts)

# Everyone, best first: "1. Name  3".
func scoreboard_text() -> String:
	var ids: Array = game.net.names.keys()
	if ids.is_empty():
		ids = [game.multiplayer.get_unique_id()]
	ids.sort_custom(func(a, b): return game.net.scores.get(a, 0) > game.net.scores.get(b, 0) or (game.net.scores.get(a, 0) == game.net.scores.get(b, 0) and a < b))
	var lines := []
	for i in ids.size():
		lines.append("%d. %s  %d" % [i + 1, game.net.names.get(ids[i], "You"), game.net.scores.get(ids[i], 0)])
	return "\n".join(lines)

func strike_banner_text() -> String:
	var s := game.net.strike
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
	for i in game.sites.size():
		parts.append("%s %d m" % ["ABCDEFGH"[i], roundi(Vector2(from.x, from.z).distance_to(Vector2(game.sites[i].x, game.sites[i].z)))])
	return "  ".join(parts)

# The key line at the top: Strike keys only in Strike.
static func help_text(strike: bool, guns := false, magic := false) -> String:
	var keys := "WASD move    Shift run/drift    Click shoot    Right click aim    E car    Space jump/brake    C dash    "
	if strike:
		keys += "Q wall    F plant/defuse    G throw    1-8 buy    V radio    X knife    B ping    Ctrl crouch    "
	else:
		keys += "hits change your gun    " if guns else ("G fireball    F blast    Q wall    " if magic else "1-5 weapon    ")
	return keys + "Tab scores    N map    Enter chat    Esc settings + keys"

func party_status_text() -> String:
	var p := game.net.party
	var me := game.multiplayer.get_unique_id()
	match p.mode:
		Party.HILL:
			var spots := game.hill_spots()
			if spots.is_empty():
				return ""
			var center: Vector3 = spots[p.hill_index % spots.size()]
			var d := roundi(Vector2(game.player.global_position.x, game.player.global_position.z).distance_to(Vector2(center.x, center.z)))
			var here := d <= Party.HILL_RADIUS
			return "KING OF THE HILL: stand nearest the middle of the green ring (alone: double points; hits shove) (%d m)%s   moves in %d s" % [d, "  - you are in it!" if here else "", ceili(p.hill_left)]
		Party.TAG:
			if p.it == me:
				return "YOU ARE IT: shoot someone to pass it on. Everyone else is scoring!"
			if p.it != 0:
				return "TAG: %s is it (green cone). Run! A point a second while you are not it" % game.net.names.get(p.it, "Someone")
		Party.MAGIC:
			return magic_status_text()
		Party.GUNS:
			var score: int = game.net.scores.get(me, 0)
			var step := mini(score / Party.HITS_PER_GUN, Party.LADDER.size() - 1)
			return "GUN GAME: gun %d of %d (%s)   %d hits to win" % [step + 1, Party.LADDER.size(), Weapon.get_def(Party.gun_for(score)).name, maxi(Party.GUN_WIN - score, 0)]
	return ""

func strike_status_text() -> String:
	var s := game.net.strike
	var me := game.multiplayer.get_unique_id()
	if not s.teams.has(me):
		return ""
	if s.zombies:
		return zombie_status_text()
	var role := "ATTACK" if s.teams[me] == s.attacker_team() else "DEFEND"
	var line := "%s %s   HP %d" % [Strike.TEAM_NAMES[s.teams[me]], role, s.hp.get(me, 0)]
	if not s.is_alive(me) and s.phase != Strike.WARMUP:
		line += "   (out until next round)"
	var eye: Node3D = game.local_car if game.local_car != null else (game.camera.target if game.camera.target != null else game.player)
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
				bomb_line = "%s has the bomb: cover them to a site" % game.net.names.get(s.carrier, "A teammate")
		line += "\n" + bomb_line
	if s.progress > 0.0:
		line += "   %d%%" % int(s.progress * 100.0)
	return line

func zombie_status_text() -> String:
	var s := game.net.strike
	var me := game.multiplayer.get_unique_id()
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
		line += "\nBUY: " + "   ".join(menu)
	elif s.phase == Strike.LIVE:
		line += "\nZombies only bite up close: keep moving, stick together, and use the upstairs windows"
	return line

func strike_scoreboard_text() -> String:
	var s := game.net.strike
	var out := []
	for team in [Strike.BLUE, Strike.ORANGE]:
		out.append("%s  %d" % [s.team_name(team).to_upper(), s.wins[team]])
		var ids: Array = []
		for id in s.teams:
			if s.teams[id] == team:
				ids.append(id)
		ids.sort_custom(func(a, b): return game.net.scores.get(a, 0) > game.net.scores.get(b, 0) or (game.net.scores.get(a, 0) == game.net.scores.get(b, 0) and a < b))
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
			out.append("  %s   %d / %d%s%s" % [game.net.names.get(id, "You"), st[0], st[1], extra, "" if s.is_alive(id) or s.phase != Strike.LIVE else "  (out)"])
	out.append("(kills / deaths)")
	var top := s.top_damage()
	if top[0] != 0:
		out.append("Most damage: %s (%d)" % [game.net.names.get(top[0], "You"), top[1]])
	if s.match_over:
		var best := s.mvp()
		if best != 0:
			var st: Array = s.stats[best]
			out.push_front("MVP: %s  (%d kills, %d plants, %d defuses)\n" % [game.net.names.get(best, "You"), st[0], st[2], st[3]])
		out.push_front("MATCH OVER: %s %d - %d %s" % [Strike.TEAM_NAMES[0], s.wins[0], s.wins[1], Strike.TEAM_NAMES[1]])
	return "\n".join(out)

func banner_text() -> String:
	if game.net.strike_mode:
		return strike_banner_text()
	if game.net.round.phase != Round.ENDED:
		return ""
	var ids := Round.winners(game.net.scores)
	var who := []
	for id in ids:
		who.append(game.net.names.get(id, "You"))
	var line := "No points this round" if ids.is_empty() else ("Winner: " if ids.size() == 1 else "Tie: ") + ", ".join(who) + " (%d)" % game.net.scores[ids[0]]
	return "ROUND OVER\n%s\nNext round in %d" % [line, ceili(game.net.round.left)]

func _roster_lines() -> Array:
	var lines := []
	for id in game.net.names:
		lines.append("%s  %d" % [game.net.names[id], game.net.scores.get(id, 0)])
	return lines

class_name GameProgress
extends RefCounted
## XP banked at the end of each round, levels and hats. Split out of Game; holds the game it belongs to.

var game: Game

func _init(owner: Game) -> void:
	game = owner

var round_xp := 0 # earned this round, banked when it ends
var xp_summary := "" # shown under the round-over banner
var _awarded := "" # the round already banked

func my_hat() -> int:
	var level := Progress.level_of(Settings.xp)
	return Settings.hat if Progress.hat_unlocked(Settings.hat, level) else Progress.best_hat(level)

func on_looks() -> void:
	for id in game.net.hats.looks:
		var p := game.player_of(id)
		if p != null and p.figure != null:
			p.figure.set_hat(game.net.hats.looks[id])

# Bank the round's xp once, when it ends: played + won (+ the wave, in zombies).
func tick() -> void:
	var key := ""
	var won := false
	var bonus := 0
	var me := game.multiplayer.get_unique_id()
	if game.net.strike_mode:
		var s := game.net.strike
		if s.phase != Strike.OVER or not s.teams.has(me):
			return
		key = "s%d" % s.round_no
		won = s.last_winner == s.teams[me]
		if s.zombies and won:
			bonus = Progress.WAVE * s.round_no
	elif game.net.is_online():
		if game.net.round.phase != Round.ENDED:
			return
		key = "r%d" % game.net.round.number
		won = Round.winners(game.net.scores).has(me)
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
		game.show_announce("LEVEL %d!" % level)
		for h in Progress.unlocked_between(before, level):
			lines.append("New hat: %s (Settings > Hat)" % Progress.HATS[h].name)
		if Settings.hat < 0:
			game.net.hats.request_look(my_hat()) # wearing the best one: put the new one on
			game.player.figure.set_hat(my_hat())
	if game.streaks.best >= 3:
		lines.append("Best streak: %d" % game.streaks.best)
	return "\n".join(lines)

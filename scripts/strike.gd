class_name Strike
extends RefCounted
## Strike mode rules (CS-style, bullets, no gore): two teams, health, rounds, and a bomb the attackers plant and the defenders defuse.
## Pure state and clocks. The host owns the only real instance; clients get copies through to_dict / from_dict.

const WARMUP := 0
const LIVE := 1
const OVER := 2
const BLUE := 0
const ORANGE := 1
const NO_BOMB := 0
const PLANTED := 1
const DEFUSED := 2
const EXPLODED := 3
const HP := 100
const DAMAGE := 34
const WARMUP_TIME := 8.0
const LIVE_TIME := 100.0
const OVER_TIME := 6.0
const FUSE_TIME := 25.0
const PLANT_TIME := 3.0
const DEFUSE_TIME := 5.0
const WINS_NEEDED := 7
const HALF := 6 # rounds before the sides swap
const TEAM_NAMES: Array[String] = ["Blue", "Orange"]
const TEAM_COLORS: Array[Color] = [Color(0.2, 0.45, 0.95), Color(0.95, 0.5, 0.1)]
const SITE_RADIUS := 7.0
const DEFUSE_RANGE := 3.5
const START_MONEY := 1600
const WIN_BONUS := 3000
const LOSS_BONUS := 1900
const KILL_BONUS := 300
const MAX_MONEY := 9000
const HEAL := 50
const PICKUP_RANGE := 2.0
const NO_UTILITY := 0
const SMOKE := 1
const FLASH := 2
const FIRE := 3
const DECOY := 4
const UTILITY_NAMES: Array[String] = ["", "Smoke", "Flash", "Fire", "Decoy"]
const UTILITY_PRICES: Array[int] = [0, 300, 200, 400, 200]
const BUY_SMOKE := 5 # buy() choices after the weapons (Weapon.TABLE.size())
const BUY_FLASH := 6
const BUY_FIRE := 7
const BUY_DECOY := 8
# Zombie waves: people (Blue) against bot zombies (Orange). No bomb, no side swap. Clear a wave (or outlast
# the clock) and the next, bigger one comes after the buy time; the run ends when every person is down.
const SURVIVORS := BLUE
const ZOMBIES := ORANGE
const WAVE_MAX := 10
const ZOMBIE_HP := 60
const ZOMBIE_HP_STEP := 15 # more per wave
const ZOMBIE_HP_MAX := 180
# Kinds: walkers; fast, frail runners from wave 2; slow, tough brutes from wave 4; a boss every 5th wave.
const WALKER := 0
const RUNNER := 1
const BRUTE := 2
const BOSS := 3
const ZOMBIE_KINDS: Array[String] = ["Walker", "Runner", "Brute", "BOSS"]
const ZOMBIE_HP_MULT: Array[float] = [1.0, 0.6, 2.5, 8.0]
const ZOMBIE_PACE: Array[float] = [0.7, 0.95, 0.5, 0.55] # of a running player
const ZOMBIE_BITE: Array[int] = [40, 25, 60, 90]
const ZOMBIE_SIZE: Array[float] = [1.0, 0.9, 1.3, 1.9]
const ZOMBIE_BOUNTY: Array[int] = [0, 50, 200, 1000] # extra money for the killer

var warmup_time := WARMUP_TIME
var live_time := LIVE_TIME
var over_time := OVER_TIME
var phase := WARMUP
var left := WARMUP_TIME
var round_no := 1
var wins: Array = [0, 0]
var teams: Dictionary = {} # id -> BLUE / ORANGE
var hp: Dictionary = {} # id -> health
var money: Dictionary = {} # id -> round money
var weapon: Dictionary = {} # id -> Weapon id, kept until the match ends
var utility: Dictionary = {} # id -> SMOKE / FLASH / NO_UTILITY: one throwable at a time, kept until thrown
var small := false # play only inside the small area around the bomb sites
var bomb := NO_BOMB
var bomb_left := 0.0
var bomb_site := -1
var bomb_pos := Vector3.ZERO # before the plant: where the carrier is, or where it was dropped
var stats: Dictionary = {} # id -> [kills, deaths, plants, defuses, damage, headshot kills], for the whole match
var carrier := 0 # attacker holding the bomb; 0: on the ground (or no round)
var progress := 0.0 # plant or defuse progress, 0..1
var message := ""
var last_winner := -1
var match_over := false
var zombies := false

const ZOMBIE_COLOR := Color(0.35, 0.65, 0.25)
const ZOMBIE_NAMES: Array[String] = ["Survivors", "Zombies"]

func team_name(team: int) -> String:
	return ZOMBIE_NAMES[team] if zombies else TEAM_NAMES[team]

func team_color(team: int) -> Color:
	return ZOMBIE_COLOR if zombies and team == ZOMBIES else TEAM_COLORS[team]

# Zombies in this wave.
static func wave_size(wave: int) -> int:
	return mini(1 + wave * 2, WAVE_MAX)

static func zombie_hp(wave: int) -> int:
	return mini(ZOMBIE_HP + ZOMBIE_HP_STEP * (wave - 1), ZOMBIE_HP_MAX)

# The kind of the i-th zombie (by id order) in a wave.
static func zombie_kind(i: int, wave: int) -> int:
	if wave % 5 == 0 and i == 0:
		return BOSS
	if wave >= 4 and i % 4 == 3:
		return BRUTE
	if wave >= 2 and i % 3 == 1:
		return RUNNER
	return WALKER

# This zombie's kind (every peer works it out the same way from the teams), or -1 if not a zombie.
func kind_of(id: int) -> int:
	if not zombies or teams.get(id, -1) != ZOMBIES:
		return -1
	var ids: Array = teams.keys().filter(func(x): return teams[x] == ZOMBIES)
	ids.sort()
	return zombie_kind(ids.find(id), round_no)

# Full health at the start of a round.
func start_hp(id: int) -> int:
	var kind := kind_of(id)
	return int(zombie_hp(round_no) * ZOMBIE_HP_MULT[kind]) if kind >= 0 else HP

func attacker_team() -> int:
	if zombies:
		return ZOMBIES
	return ORANGE if ((round_no - 1) / HALF) % 2 == 0 else BLUE

func defender_team() -> int:
	return 1 - attacker_team()

# The wanted team if that keeps the teams within one player of each other, else the smaller team.
func choose_team(want: int) -> int:
	if zombies:
		return SURVIVORS # zombies are bots, put on their side by the host
	var b := team_count(BLUE)
	var o := team_count(ORANGE)
	if want == BLUE and b <= o:
		return BLUE
	if want == ORANGE and o <= b:
		return ORANGE
	return BLUE if b <= o else ORANGE

# A player who joins after the warm-up waits for the next round (hp 0).
func add_player(id: int, want := -1) -> void:
	if teams.has(id):
		return
	teams[id] = choose_team(want)
	hp[id] = start_hp(id) if phase == WARMUP else 0
	money[id] = START_MONEY
	weapon[id] = Weapon.PISTOL
	utility[id] = NO_UTILITY

# Only in the warm-up, and only if the teams stay balanced.
func switch_team(id: int, want: int) -> bool:
	if zombies or phase != WARMUP or not teams.has(id) or teams[id] == want:
		return false
	var old: int = teams[id]
	teams.erase(id)
	var result := choose_team(want)
	teams[id] = result if result == want else old
	return teams[id] == want

# Nearest spot to `target` that is not inside, or within `clearance` metres of, any building outline.
static func free_spot(target: Vector2, outlines: Array, clearance := 4.0) -> Vector2:
	for r in range(0, 150, 3):
		var steps := maxi(1, r / 2)
		for k in steps:
			var angle := TAU * k / steps
			var p := target + Vector2(cos(angle), sin(angle)) * r
			if _clear(p, outlines, clearance):
				return p
	return target

static func _clear(p: Vector2, outlines: Array, clearance: float) -> bool:
	for outline: PackedVector2Array in outlines:
		if Geometry2D.is_point_in_polygon(p, outline):
			return false
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < clearance:
				return false
	return true

func remove_player(id: int) -> void:
	stats.erase(id)
	if carrier == id:
		carrier = 0
	utility.erase(id)
	money.erase(id)
	weapon.erase(id)
	teams.erase(id)
	hp.erase(id)

func team_count(team: int) -> int:
	var n := 0
	for id in teams:
		if teams[id] == team:
			n += 1
	return n

func alive(team: int) -> int:
	var n := 0
	for id in teams:
		if teams[id] == team and hp.get(id, 0) > 0:
			n += 1
	return n

func is_alive(id: int) -> bool:
	return hp.get(id, 0) > 0

func can_start() -> bool:
	return team_count(BLUE) > 0 and team_count(ORANGE) > 0

func start_round() -> void:
	for id in teams:
		hp[id] = start_hp(id)
	bomb = NO_BOMB
	bomb_left = 0.0
	bomb_site = -1
	carrier = 0
	progress = 0.0
	phase = WARMUP
	left = warmup_time

# Throw: only live, alive, holding one. Returns the kind thrown, or NO_UTILITY.
func take_utility(id: int) -> int:
	if phase != LIVE or not is_alive(id):
		return NO_UTILITY
	var kind: int = utility.get(id, NO_UTILITY)
	utility[id] = NO_UTILITY
	return kind

# Returns true if this hit eliminated the player. No friendly fire.
func damage(shooter: int, victim: int, amount := DAMAGE, head := false) -> bool:
	if not is_alive(shooter):
		return false
	return burn(shooter, victim, amount, head)

# Like damage, but the thrower of a fire need not be alive any more.
func burn(shooter: int, victim: int, amount: int, head := false) -> bool:
	if phase != LIVE or not is_alive(victim) or teams.get(shooter, -1) == teams.get(victim, -2):
		return false
	var dealt := mini(amount, hp[victim])
	hp[victim] -= dealt
	_stat(shooter, 4, dealt)
	if hp[victim] == 0:
		_stat(shooter, 0)
		_stat(victim, 1)
		if head:
			_stat(shooter, 5)
	return hp[victim] == 0

func _stat(id: int, what: int, by := 1) -> void:
	if not stats.has(id):
		stats[id] = [0, 0, 0, 0, 0, 0]
	while stats[id].size() < 6: # older records (a rejoin) have four entries
		stats[id].append(0)
	stats[id][what] += by

# The best damage dealer of the match so far: [id, damage], or [0, 0].
func top_damage() -> Array:
	var best := [0, 0]
	var ids := stats.keys()
	ids.sort()
	for id in ids:
		var st: Array = stats[id]
		if st.size() > 4 and st[4] > best[1] and teams.has(id):
			best = [id, st[4]]
	return best

# Most valuable player: kills count 2, plants and defuses 3, deaths take 1 off. 0 if nobody did anything.
func mvp() -> int:
	var best := 0
	var best_score := 0
	var ids := stats.keys()
	ids.sort()
	for id in ids:
		if not teams.has(id):
			continue
		var st: Array = stats[id]
		var score: int = st[0] * 2 + st[2] * 3 + st[3] * 3 - st[1]
		if score > best_score:
			best = id
			best_score = score
	return best

# Buy a weapon in the warm-up. The pistol is free (switch back any time).
func buy(id: int, want: int) -> bool:
	if phase != WARMUP or not teams.has(id):
		return false
	if want >= BUY_SMOKE and want <= BUY_DECOY:
		var kind := [SMOKE, FLASH, FIRE, DECOY][want - BUY_SMOKE] as int
		if utility.get(id, NO_UTILITY) != NO_UTILITY or money.get(id, 0) < UTILITY_PRICES[kind]:
			return false
		money[id] = money[id] - UTILITY_PRICES[kind]
		utility[id] = kind
		return true
	if not Weapon.valid(want):
		return false
	var price: int = Weapon.get_def(want).price
	if weapon.get(id, 0) == want or money.get(id, 0) < price:
		return false
	money[id] = money[id] - price
	weapon[id] = want
	return true

func add_money(id: int, amount: int) -> void:
	if teams.has(id):
		money[id] = clampi(money.get(id, 0) + amount, 0, MAX_MONEY)

# A health pack: only while live, only for the living, only if hurt.
func heal(id: int, amount := HEAL) -> bool:
	if phase != LIVE or not is_alive(id) or hp[id] >= HP or (zombies and teams.get(id, -1) == ZOMBIES):
		return false
	hp[id] = mini(hp[id] + amount, HP)
	return true

# planter_site: index of the bomb site an alive attacker is holding "use" in, or -1. defuser_near: an alive defender holds "use" at the bomb.
func use(planter_site: int, defuser_near: bool, delta: float, defuser := 0) -> void:
	if phase != LIVE:
		return
	if bomb == NO_BOMB and planter_site >= 0:
		progress += delta / PLANT_TIME
		if progress >= 1.0:
			bomb = PLANTED
			bomb_left = FUSE_TIME
			bomb_site = planter_site
			progress = 0.0
			if carrier != 0:
				_stat(carrier, 2)
	elif bomb == PLANTED and defuser_near:
		progress += delta / DEFUSE_TIME
		if progress >= 1.0:
			bomb = DEFUSED
			progress = 0.0
			if defuser != 0:
				_stat(defuser, 3)
	else:
		progress = 0.0

# One attacker gets the bomb; it changes every round.
func pick_carrier() -> int:
	if zombies:
		return 0
	var ids: Array = []
	for id in teams:
		if teams[id] == attacker_team() and is_alive(id):
			ids.append(id)
	if ids.is_empty():
		return 0
	ids.sort()
	return ids[(round_no - 1) % ids.size()]

# An alive attacker walking over the dropped bomb picks it up.
func try_pick_up(id: int, at: Vector3) -> bool:
	if zombies or phase != LIVE or bomb != NO_BOMB or carrier != 0 or not is_alive(id) or teams.get(id, -1) != attacker_team():
		return false
	if Vector2(at.x - bomb_pos.x, at.z - bomb_pos.z).length() > PICKUP_RANGE or absf(at.y - bomb_pos.y) > 3.0:
		return false
	carrier = id
	return true

# Returns what just happened: "", "live", "round_over", "next_round" or "match_reset".
func tick(delta: float) -> String:
	match phase:
		WARMUP:
			if not can_start():
				left = warmup_time
				return ""
			left -= delta
			if left <= 0.0:
				phase = LIVE
				left = live_time
				carrier = pick_carrier()
				return "live"
		LIVE:
			left = maxf(left - delta, 0.0)
			if zombies:
				if alive(SURVIVORS) == 0:
					return _end_round(ZOMBIES, "")
				if alive(ZOMBIES) == 0:
					return _end_round(SURVIVORS, "Wave %d cleared" % round_no)
				if left <= 0.0:
					return _end_round(SURVIVORS, "Survived wave %d" % round_no)
				return ""
			if carrier != 0 and not is_alive(carrier):
				carrier = 0 # dropped where the carrier fell
			if bomb == PLANTED:
				bomb_left -= delta
				if bomb_left <= 0.0:
					bomb = EXPLODED
			if bomb == EXPLODED:
				return _end_round(attacker_team(), "Bomb exploded")
			if bomb == DEFUSED:
				return _end_round(defender_team(), "Bomb defused")
			if alive(defender_team()) == 0:
				return _end_round(attacker_team(), "Defenders eliminated")
			if alive(attacker_team()) == 0 and bomb != PLANTED:
				return _end_round(defender_team(), "Attackers eliminated")
			if left <= 0.0 and bomb == NO_BOMB:
				return _end_round(defender_team(), "Time ran out")
		OVER:
			left -= delta
			if left <= 0.0:
				if match_over:
					for id in teams:
						money[id] = START_MONEY
						weapon[id] = Weapon.PISTOL
						utility[id] = NO_UTILITY
					wins = [0, 0]
					stats = {}
					round_no = 1
					match_over = false
					start_round()
					return "match_reset"
				round_no += 1
				start_round()
				return "next_round"
	return ""

func _end_round(winner: int, reason: String) -> String:
	phase = OVER
	left = over_time
	last_winner = winner
	wins[winner] += 1
	for id in teams:
		add_money(id, WIN_BONUS if teams[id] == winner else LOSS_BONUS)
	message = "%s wins: %s" % [TEAM_NAMES[winner], reason]
	if zombies:
		message = reason
		if winner == ZOMBIES:
			match_over = true
			message = "Overrun on wave %d! Starting again from wave 1" % round_no
		return "round_over"
	if wins[winner] >= WINS_NEEDED:
		match_over = true
		message = "%s wins the match! (%s)" % [TEAM_NAMES[winner], reason]
	return "round_over"

func to_dict() -> Dictionary:
	return {"phase": phase, "left": left, "round_no": round_no, "wins": wins, "teams": teams, "hp": hp, "money": money, "weapon": weapon, "utility": utility, "small": small, "bomb": bomb,
		"bomb_left": bomb_left, "bomb_site": bomb_site, "bomb_pos": bomb_pos, "carrier": carrier, "stats": stats, "progress": progress, "message": message, "last_winner": last_winner, "match_over": match_over, "zombies": zombies}

func from_dict(d: Dictionary) -> void:
	phase = d.phase
	left = d.left
	round_no = d.round_no
	wins = d.wins.duplicate()
	teams = d.teams.duplicate()
	hp = d.hp.duplicate()
	money = d.money.duplicate()
	weapon = d.weapon.duplicate()
	utility = d.get("utility", {}).duplicate()
	small = d.get("small", false)
	bomb = d.bomb
	bomb_left = d.bomb_left
	carrier = d.get("carrier", 0)
	stats = d.get("stats", {}).duplicate(true)
	bomb_site = d.bomb_site
	bomb_pos = d.bomb_pos
	progress = d.progress
	message = d.message
	last_winner = d.last_winner
	match_over = d.match_over
	zombies = d.get("zombies", false)

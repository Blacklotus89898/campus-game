extends RefCounted

func run(t) -> void:
	var r := Round.new()
	r.round_time = 10.0
	r.end_time = 4.0
	r.left = 10.0
	var events := []
	for i in 1500: # 25 s at 60 fps
		var e := r.tick(1.0 / 60)
		if e >= 0:
			events.append([e, r.number])
	t.check(events.size() == 3 and events[0] == [Round.ENDED, 1] and events[1] == [Round.RUNNING, 2] and events[2] == [Round.ENDED, 2], "round cycle: %s" % str(events))
	var c := Round.new()
	c.left = 0.01
	t.check(c.tick(1.0, false) == -1 and c.phase == Round.RUNNING and c.left == 0.0, "a client never changes phase on its own")
	c.apply(Round.ENDED, 7.5, 3)
	t.check(c.phase == Round.ENDED and c.left == 7.5 and c.number == 3, "apply")
	t.check(Round.winners({1: 3, 2: 5}) == [2], "single winner")
	t.check(Round.winners({1: 5, 2: 5, 3: 1}).size() == 2, "tie")
	t.check(Round.winners({1: 0, 2: 0}).is_empty() and Round.winners({}).is_empty(), "no points, no winner")
	t.check(Round.clock_text(272.0) == "4:32" and Round.clock_text(0.2) == "0:01" and Round.clock_text(0.0) == "0:00", "clock text")

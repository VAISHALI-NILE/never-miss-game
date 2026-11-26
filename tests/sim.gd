extends Node
## Headless balance/smoke test. Plays runs with simple bots and prints how far they get.
##   Godot_console.exe --headless --path . res://tests/sim.tscn
## "never_brake" shows how far pure luck gets you; "lookahead" brakes when it predicts a hit,
## so it approximates a skilled player and proves hazards are passable with the brake.

const MainScript := preload("res://scripts/main.gd")
const RUNS_PER_BOT := 25
const DT := 1.0 / 60.0
const MAX_SECONDS := 180.0
const LOOKAHEAD_S := 0.6


func _ready() -> void:
	var main: Node2D = preload("res://scenes/main.tscn").instantiate()
	main.sim_mode = true
	add_child(main)
	main.set_process(false)
	main.set_process_input(false)
	var failures := 0
	for bot in ["never_brake", "lookahead"]:
		var dists: Array[float] = []
		var near := 0
		var causes := {}
		var types_seen := {}
		for i in RUNS_PER_BOT:
			main._start_run()
			var t := 0.0
			while main.state == MainScript.State.PLAYING and t < MAX_SECONDS:
				main.pointers = {-9: true} if bot == "lookahead" and _danger(main) else {}
				main._step(DT)
				for h in main.hazards:
					types_seen[h.type] = true
				t += DT
			dists.append(main.dist_px / MainScript.PX_PER_M)
			near += main.near_misses
			var cause: String = main.death_cause if main.state != MainScript.State.PLAYING else "survived"
			causes[cause] = int(causes.get(cause, 0)) + 1
		dists.sort()
		print("%-12s median %5.0f m | best %5.0f m | worst %4.0f m | near misses/run %.1f | types seen %d | ends %s" % [
			bot, dists[dists.size() / 2], dists[-1], dists[0], float(near) / RUNS_PER_BOT, types_seen.size(), causes])
		if bot == "lookahead" and dists[dists.size() / 2] < 300.0:
			failures += 1
			print("FAIL: lookahead bot median under 300 m; hazards may be unfair")
	print("SIM RESULT: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(failures)


## Brake when full speed leads into a hit sooner than braking does (a skilled player's choice).
func _danger(main: Node2D) -> bool:
	var t_full := _time_to_hit(main, 1.0, 1.0)
	if t_full > LOOKAHEAD_S:
		return false
	if main.meter <= 0.0:
		return false
	var t_brake := _time_to_hit(main, MainScript.BRAKE_RUNNER_SCALE, MainScript.BRAKE_HAZARD_SCALE)
	return t_brake > t_full


## Seconds until a collision if the runner keeps one policy; INF if none within the horizon.
func _time_to_hit(main: Node2D, runner_scale: float, hazard_scale: float) -> float:
	var p := Vector2(main._cx(), main._runner_y())
	var r: float = MainScript.RUNNER_RADIUS * MainScript.HITBOX_SCALE + 3.0
	var tau := 0.0
	while tau <= LOOKAHEAD_S * 3.0:
		var future_d: float = main.dist_px + main.speed * runner_scale * tau
		for h in main.hazards:
			var rel: float = future_d - h.d
			if rel < -420.0 or rel > h.extent + 420.0:
				continue
			var sy: float = main._runner_y() - (h.d - future_d)
			if h.clearance(p, r, main.hazard_t + tau * hazard_scale, sy, main._cx(), main._left(), main._right()) < 0.0:
				return tau
		tau += 1.0 / 30.0
	return INF

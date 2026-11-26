extends Node2D
## Near Miss â€” gameplay, world rendering and run flow. Menus and HUD live in GameUI (scripts/ui/).
## You can't steer: HOLD anywhere to slow down (drains the meter, costs multiplier),
## RELEASE to run at full speed and grow the multiplier. Pass hazards close for NEAR MISS bonuses.

enum State { MENU, PLAYING, PAUSED, DYING, DEAD }

# --- Tuning: starting values from the MVP blueprint; adjust during playtests ---
const PX_PER_M := 100.0
const BASE_SPEED := 600.0              # px/s at 0 m
const SPEED_GROWTH_PER_100M := 1.04
const MAX_SPEED_MULT := 3.0
const BRAKE_RUNNER_SCALE := 0.15       # your speed while holding
const BRAKE_HAZARD_SCALE := 0.75       # hazard clock while holding (the slow-mo feel)
# The ratio matters: you must slow far more than the hazards do, or you can't wait out a closed
# piston. tests/sim caught 0.25 / 0.6 as unfair (even perfect play died on the first piston).
const METER_DRAIN_S := 3.0             # seconds of continuous hold to empty the meter
const METER_REFILL_S := 4.0            # seconds at full speed to refill it
const MULT_GAIN_PER_S := 0.1
const MULT_MAX := 5.0
const HOLD_PENALTY_AFTER_S := 0.5      # a hold longer than this drops the multiplier one step...
const HOLD_PENALTY_REPEAT_S := 1.0     # ...and again every second after
const NEAR_MISS_PX := 26.0
const NEAR_MISS_BONUS := 50.0          # x multiplier
const RUNNER_RADIUS := 22.0
const HITBOX_SCALE := 0.8              # generous hitbox
const WALL_MARGIN := 60.0
const FIRST_HAZARD_PX := 1100.0
const GAP_EASY_PX := 1000.0
const GAP_HARD_PX := 560.0
const PERIOD_EASY_S := 2.6
const PERIOD_HARD_S := 1.5
const INTRO_PERIOD_S := 2.8            # a newly introduced hazard type runs slow the first time
const TIER_EVERY_M := 150.0
const MAX_TIER := 8
const BREATHER_EVERY_M := 400.0
const BREATHER_PX := 1400.0
const DEATH_SLOWMO_S := 0.55
const RESUME_S := 1.5
# Distance (m) at which each Hazard.Type starts appearing (index = type).
const UNLOCK_M := [0.0, 100.0, 200.0, 350.0, 500.0, 700.0]

const COL_RUNNER := UiTheme.CYAN
const COL_METER := UiTheme.CYAN_SOFT
const COL_METER_LOW := UiTheme.ORANGE
const COL_HAZARD := Hazard.COLOR
const COL_NEAR := UiTheme.YELLOW
const COL_WALL := Color("181a34")
const COL_EDGE := UiTheme.VIOLET
const COL_BRAKE := Color("4d7cff")

var state: State = State.MENU
var sim_mode := false   # set by tests/sim to skip saves, analytics and UI
var ui: GameUI
var rng := RandomNumberGenerator.new()
var hazards: Array[Hazard] = []
var introduced := {}
var dist_px := 0.0
var hazard_t := 0.0
var speed := BASE_SPEED
var meter := 1.0
var mult := 1.0
var peak_mult := 1.0
var score := 0.0
var hold_time := 0.0
var next_penalty_at := HOLD_PENALTY_AFTER_S
var braking := false
var brake_fx := 0.0           # smoothed 0..1 for the brake vignette
var near_misses := 0
var brake_seconds := 0.0
var run_time := 0.0
var next_spawn_d := 0.0
var next_breather_m := BREATHER_EVERY_M
var spawned := 0
var pointers := {}
var popups: Array[Dictionary] = []
var shards: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var shake := 0.0
var flash := 0.0
var flash_color := Color.WHITE
var timer := 0.0
var resume_countdown := 0.0
var new_best := false
var session_runs := 0
var runs_finished := 0
var revived := false          # this run already used its revive
var revive_offer := false     # result screen is showing "Revive?"
var revive_timer := 0.0
var waiting_for_ad := false
var death_cause := ""
var tip := ""


func _ready() -> void:
	rng.randomize()
	UiTheme.get_theme()  # builds the shared fonts used by world text too
	ui = GameUI.new()
	add_child(ui)
	ui.play_pressed.connect(_start_run)
	ui.retry_pressed.connect(_retry)
	ui.home_pressed.connect(_go_home)
	ui.pause_pressed.connect(_pause)
	ui.resume_pressed.connect(_resume)
	ui.revive_pressed.connect(_accept_revive)
	ui.revive_skipped.connect(func() -> void: _decline_revive("tap"))
	ui.show_menu(SaveData.best_score)
	Analytics.event("session_start", {"runs_lifetime": SaveData.runs})
	# Dev: `godot --path . -- --autostart` skips the menu (handy with --write-movie for captures).
	if "--autostart" in OS.get_cmdline_user_args():
		_start_run()


# ---------------------------------------------------------------- layout

func _size() -> Vector2:
	return get_viewport_rect().size


func _cx() -> float:
	return _size().x * 0.5


func _left() -> float:
	return WALL_MARGIN


func _right() -> float:
	return _size().x - WALL_MARGIN


func _runner_y() -> float:
	return _size().y * 0.75


func _hazard_sy(h: Hazard) -> float:
	return _runner_y() - (h.d - dist_px)


# ---------------------------------------------------------------- run lifecycle

func _start_run() -> void:
	hazards.clear()
	introduced.clear()
	popups.clear()
	shards.clear()
	rings.clear()
	pointers.clear()
	dist_px = 0.0
	hazard_t = 0.0
	speed = BASE_SPEED
	meter = 1.0
	mult = 1.0
	peak_mult = 1.0
	score = 0.0
	hold_time = 0.0
	next_penalty_at = HOLD_PENALTY_AFTER_S
	braking = false
	near_misses = 0
	brake_seconds = 0.0
	run_time = 0.0
	next_spawn_d = FIRST_HAZARD_PX
	next_breather_m = BREATHER_EVERY_M
	spawned = 0
	shake = 0.0
	flash = 0.0
	new_best = false
	revived = false
	revive_offer = false
	waiting_for_ad = false
	rng.randomize()  # Daily Run (week 2) seeds this with yyyymmdd instead
	session_runs += 1
	state = State.PLAYING
	_spawn()
	if not sim_mode:
		ui.show_hud()
		Analytics.event("run_start", {"run_in_session": session_runs})


func _die(h: Hazard) -> void:
	state = State.DYING
	timer = DEATH_SLOWMO_S
	braking = false
	pointers.clear()
	death_cause = String(Hazard.Type.keys()[h.type]).to_lower()
	shake = 24.0
	flash = 0.55
	flash_color = COL_HAZARD
	var p := Vector2(_cx(), _runner_y())
	for i in 32:
		var a := randf() * TAU
		shards.append({"p": p, "v": Vector2(cos(a), sin(a)) * randf_range(150.0, 750.0), "life": 1.0,
				"c": COL_RUNNER if i % 3 != 0 else Color.WHITE})
	rings.append({"p": p, "age": 0.0, "dur": 0.6, "r": 220.0, "c": COL_HAZARD})
	if not sim_mode:
		Input.vibrate_handheld(80)


func _finish_run() -> void:
	state = State.DEAD
	var dist_m := int(dist_px / PX_PER_M)
	# Debug builds only: the file user://debug_force_revive skips the distance/score rule so the
	# rewarded flow can be tested without playing to 100 m. Ignored in release builds.
	var forced := OS.is_debug_build() and not revived and FileAccess.file_exists("user://debug_force_revive")
	revive_offer = not sim_mode and Ads.is_rewarded_ready() \
			and (forced or AdPolicy.revive_allowed(dist_m, int(score), SaveData.best_score, revived))
	if revive_offer:
		revive_timer = AdPolicy.REVIVE_OFFER_S
		ui.show_revive(int(score), dist_m, revive_timer)
		Analytics.event("revive_offer", {"distance_m": dist_m, "score": int(score)})
	else:
		_commit_run()


## Records the run once it is really over (no revive taken).
func _commit_run(show_result: bool = true) -> void:
	revive_offer = false
	runs_finished += 1
	var final_score := int(score)
	var dist_m := int(dist_px / PX_PER_M)
	if not sim_mode:
		new_best = SaveData.record_run(final_score, dist_m)
	tip = _pick_tip()
	if sim_mode:
		return
	Analytics.event("run_end", {
		"revived": revived,
		"run_in_session": session_runs,
		"score": final_score,
		"distance_m": dist_m,
		"near_misses": near_misses,
		"peak_mult": snappedf(peak_mult, 0.1),
		"brake_s": snappedf(brake_seconds, 0.1),
		"duration_s": snappedf(run_time, 0.1),
		"cause": death_cause,
		"new_best": new_best,
	})
	if show_result:
		ui.show_game_over({
			"score": final_score,
			"best": SaveData.best_score,
			"new_best": new_best,
			"distance_m": dist_m,
			"near_misses": near_misses,
			"peak_mult": peak_mult,
			"tip": tip,
		})


func _accept_revive() -> void:
	if state != State.DEAD or not revive_offer or waiting_for_ad:
		return
	waiting_for_ad = true
	ui.set_revive_progress(revive_timer / AdPolicy.REVIVE_OFFER_S, revive_timer, true)
	if not Ads.show_rewarded("revive", _on_revive_ad_done):
		waiting_for_ad = false
		_commit_run()


func _on_revive_ad_done(earned: bool) -> void:
	waiting_for_ad = false
	if earned:
		_revive()
	else:
		_commit_run()


func _revive() -> void:
	revived = true
	revive_offer = false
	# Clear whatever killed you plus the next stretch, so the resume is fair.
	for i in range(hazards.size() - 1, -1, -1):
		var h := hazards[i]
		if h.d + h.extent > dist_px - 400.0 and h.d < dist_px + 900.0:
			hazards.remove_at(i)
	next_spawn_d = maxf(next_spawn_d, dist_px + 900.0)
	meter = 1.0
	shards.clear()
	pointers.clear()
	state = State.PAUSED
	resume_countdown = RESUME_S
	Analytics.event("revive", {"distance_m": int(dist_px / PX_PER_M)})


func _decline_revive(reason: String) -> void:
	if state != State.DEAD or not revive_offer or waiting_for_ad:
		return
	Analytics.event("revive_declined", {"reason": reason})
	_commit_run()


func _retry() -> void:
	if state != State.DEAD or revive_offer or waiting_for_ad:
		return
	var shown := Ads.maybe_show_interstitial(runs_finished, new_best, revived, func() -> void:
		waiting_for_ad = false
		_start_run())
	if shown:
		waiting_for_ad = true
	else:
		_start_run()


func _go_home() -> void:
	if waiting_for_ad:
		return
	if state == State.PAUSED:
		death_cause = "quit"
		_commit_run(false)
	state = State.MENU
	hazards.clear()
	shards.clear()
	rings.clear()
	popups.clear()
	pointers.clear()
	braking = false
	ui.show_menu(SaveData.best_score)


func _pick_tip() -> String:
	if brake_seconds < 0.3:
		return "Hold anywhere to slow down. Wait for the gap, then let go."
	if near_misses == 0:
		return "Skim past hazards for NEAR MISS bonuses."
	if peak_mult < 2.0:
		return "Brake late and let go early to keep your multiplier."
	return "Taken out by a %s. Watch its rhythm before you commit." % death_cause


func _pause() -> void:
	if state != State.PLAYING:
		return
	state = State.PAUSED
	resume_countdown = 0.0
	pointers.clear()
	braking = false
	ui.show_pause()
	if not sim_mode:
		Analytics.event("pause", {"distance_m": int(dist_px / PX_PER_M)})


func _resume() -> void:
	if state == State.PAUSED and resume_countdown <= 0.0:
		resume_countdown = RESUME_S


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	match state:
		State.MENU:
			dist_px += 160.0 * delta  # idle background scroll
		State.PLAYING:
			_step(delta)
		State.DYING:
			timer -= delta
			if timer <= 0.0:
				_finish_run()
		State.DEAD:
			if revive_offer and not waiting_for_ad:
				revive_timer -= delta
				ui.set_revive_progress(revive_timer / AdPolicy.REVIVE_OFFER_S, revive_timer, false)
				if revive_timer <= 0.0:
					_decline_revive("timeout")
		State.PAUSED:
			if resume_countdown > 0.0:
				resume_countdown -= delta
				ui.show_countdown(ceili(resume_countdown / (RESUME_S / 3.0)))
				if resume_countdown <= 0.0:
					state = State.PLAYING
					ui.show_hud()
	if state == State.PLAYING or state == State.PAUSED or state == State.DYING:
		ui.update_hud(int(dist_px / PX_PER_M), int(score), mult, MULT_MAX)
	ui.set_hint(_hint_text())
	brake_fx = move_toward(brake_fx, 1.0 if braking else 0.0, delta * 6.0)
	_update_fx(delta)
	queue_redraw()


func _hint_text() -> String:
	if state != State.PLAYING:
		return ""
	if not SaveData.tutorial_done:
		return "HOLD anywhere to slow down"
	if session_runs <= 2 and run_time < 6.0:
		return "Let go to grow your multiplier"
	return ""


func _step(delta: float) -> void:
	run_time += delta
	braking = not pointers.is_empty() and meter > 0.0
	if braking:
		meter = maxf(0.0, meter - delta / METER_DRAIN_S)
		brake_seconds += delta
		hold_time += delta
		if hold_time >= next_penalty_at:
			mult = maxf(1.0, mult - 1.0)
			next_penalty_at += HOLD_PENALTY_REPEAT_S
		if not SaveData.tutorial_done and not sim_mode:
			SaveData.tutorial_done = true
			SaveData.save_data()
	else:
		meter = minf(1.0, meter + delta / METER_REFILL_S)
		hold_time = 0.0
		next_penalty_at = HOLD_PENALTY_AFTER_S
		mult = minf(MULT_MAX, mult + MULT_GAIN_PER_S * delta)
	peak_mult = maxf(peak_mult, mult)

	var dist_m := dist_px / PX_PER_M
	speed = BASE_SPEED * minf(MAX_SPEED_MULT, pow(SPEED_GROWTH_PER_100M, dist_m / 100.0))
	var move := speed * (BRAKE_RUNNER_SCALE if braking else 1.0) * delta
	var hazard_dt := delta * (BRAKE_HAZARD_SCALE if braking else 1.0)
	# Sub-step so fast runs can't tunnel through thin hazards (lasers).
	var steps := maxi(1, ceili(move / 12.0))
	for i in steps:
		dist_px += move / steps
		hazard_t += hazard_dt / steps
		var hit := _collide()
		if hit != null:
			_die(hit)
			return
	score += move / PX_PER_M * mult
	_resolve_passed()
	_spawn()


func _collide() -> Hazard:
	var p := Vector2(_cx(), _runner_y())
	var r := RUNNER_RADIUS * HITBOX_SCALE
	for h in hazards:
		var rel := dist_px - h.d  # > 0 once the runner is past the hazard's base line
		if rel < -420.0 or rel > h.extent + 420.0:
			continue
		var c := h.clearance(p, r, hazard_t, _hazard_sy(h), _cx(), _left(), _right())
		if c < 0.0:
			return h
		if rel > -180.0 and rel < h.extent + 180.0:
			h.min_clear = minf(h.min_clear, c)
	return null


func _resolve_passed() -> void:
	for h in hazards:
		if h.resolved or dist_px < h.d + h.extent + 200.0:
			continue
		h.resolved = true
		if h.min_clear < NEAR_MISS_PX:
			near_misses += 1
			var bonus := NEAR_MISS_BONUS * mult
			score += bonus
			var p := Vector2(_cx(), _runner_y())
			_popup("NEAR MISS  +%d" % int(bonus), p + Vector2(0, -80.0), COL_NEAR)
			rings.append({"p": p, "age": 0.0, "dur": 0.45, "r": 110.0, "c": COL_NEAR})
			flash = 0.22
			flash_color = COL_NEAR
			shake = maxf(shake, 5.0)
			if not sim_mode:
				Input.vibrate_handheld(25)
	# Drop hazards that are well below the screen.
	for i in range(hazards.size() - 1, -1, -1):
		if dist_px - (hazards[i].d + hazards[i].extent) > _size().y:
			hazards.remove_at(i)


func _spawn() -> void:
	var horizon := dist_px + _runner_y() + 500.0
	while next_spawn_d < horizon:
		var m := next_spawn_d / PX_PER_M
		if m >= next_breather_m:
			next_breather_m += BREATHER_EVERY_M
			next_spawn_d += BREATHER_PX
			continue
		var tier := clampi(1 + int(m / TIER_EVERY_M), 1, MAX_TIER)
		var k := float(tier - 1) / float(MAX_TIER - 1)
		var h := Hazard.new()
		h.d = next_spawn_d
		h.side = 1 if rng.randf() < 0.5 else -1
		h.phase = rng.randf()
		var is_new := false
		h.type = Hazard.Type.PISTON
		if spawned == 0:
			introduced[Hazard.Type.PISTON] = true
			is_new = true
		else:
			var unlocked: Array[int] = []
			for t in UNLOCK_M.size():
				if m >= float(UNLOCK_M[t]):
					if not introduced.has(t) and not is_new:
						introduced[t] = true
						h.type = t
						is_new = true
					unlocked.append(t)
			if not is_new:
				h.type = unlocked[rng.randi_range(0, unlocked.size() - 1)]
		if is_new:
			h.period = INTRO_PERIOD_S
		else:
			h.period = lerpf(PERIOD_EASY_S, PERIOD_HARD_S, k) * rng.randf_range(0.9, 1.1)
		hazards.append(h)
		spawned += 1
		next_spawn_d += h.extent + lerpf(GAP_EASY_PX, GAP_HARD_PX, k) * rng.randf_range(0.85, 1.15)


func _update_fx(delta: float) -> void:
	shake = move_toward(shake, 0.0, 60.0 * delta)
	flash = move_toward(flash, 0.0, 2.0 * delta)
	var keep_p: Array[Dictionary] = []
	for p in popups:
		p["age"] = float(p["age"]) + delta
		if float(p["age"]) < 1.0:
			keep_p.append(p)
	popups = keep_p
	var keep_s: Array[Dictionary] = []
	for s in shards:
		var v: Vector2 = s["v"]
		s["p"] = (s["p"] as Vector2) + v * delta
		s["v"] = v * 0.95
		s["life"] = float(s["life"]) - delta * 1.1
		if float(s["life"]) > 0.0:
			keep_s.append(s)
	shards = keep_s
	var keep_r: Array[Dictionary] = []
	for r in rings:
		r["age"] = float(r["age"]) + delta
		if float(r["age"]) < float(r["dur"]):
			keep_r.append(r)
	rings = keep_r


func _popup(text: String, pos: Vector2, color: Color) -> void:
	popups.append({"text": text, "pos": pos, "age": 0.0, "color": color})


# ---------------------------------------------------------------- input
# Buttons are real Controls (GameUI); here we only handle the gameplay hold.
# Touch â†’ InputEventScreenTouch (multi-finger safe). Desktop mouse â†’ real mouse events only; the
# copies Android emulates from touches are ignored so a touch never counts twice.

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if not t.pressed:
			pointers.erase(t.index)
		elif state == State.PLAYING and not ui.is_over_pause(t.position):
			pointers[t.index] = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			pointers.erase(-1)
		elif state == State.PLAYING:
			pointers[-1] = true
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.echo:
			return
		if key.keycode == KEY_SPACE:
			if not key.pressed:
				pointers.erase(-2)
			elif state == State.PLAYING:
				pointers[-2] = true
		elif key.pressed and (key.keycode == KEY_ESCAPE or key.keycode == KEY_P):
			if state == State.PLAYING:
				_pause()
			else:
				_resume()
		elif key.pressed and key.keycode == KEY_ENTER:
			if state == State.MENU:
				_start_run()
			elif state == State.DEAD:
				_retry()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if state == State.PLAYING:
				_pause()
			pointers.clear()
		NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button / gesture
			match state:
				State.PLAYING:
					_pause()
				State.PAUSED:
					_go_home()
				State.DEAD:
					if revive_offer:
						_decline_revive("back")
					else:
						_go_home()
				State.MENU:
					get_tree().quit()


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var size := _size()
	var cx := _cx()
	var left := _left()
	var right := _right()
	var ry := _runner_y()
	var off := Vector2(randf_range(-shake, shake), randf_range(-shake, shake)) if shake > 0.0 else Vector2.ZERO
	draw_set_transform(off)
	_draw_background(size, left, right, ry)
	for h in hazards:
		var hy := _hazard_sy(h)
		if hy < -260.0 or hy - h.extent - 320.0 > size.y:
			continue
		h.draw(self, hazard_t, hy, cx, left, right)
	if state == State.MENU:
		_draw_runner(Vector2(cx, ry + 90.0 + sin(Time.get_ticks_msec() / 400.0) * 8.0))
	elif state == State.PLAYING or state == State.PAUSED:
		_draw_runner(Vector2(cx, ry))
	_draw_fx()
	if brake_fx > 0.01:
		_draw_brake_vignette(size)
	if flash > 0.0:
		draw_rect(Rect2(Vector2(-40, -40), size + Vector2(80, 80)), Color(flash_color, flash * 0.15))
	draw_set_transform(Vector2.ZERO)
	_draw_popups()


func _draw_background(size: Vector2, left: float, right: float, ry: float) -> void:
	var tl := Vector2(-40, -40)
	var br := size + Vector2(40, 40)
	draw_polygon(PackedVector2Array([tl, Vector2(br.x, tl.y), br, Vector2(tl.x, br.y)]),
			PackedColorArray([UiTheme.BG_TOP, UiTheme.BG_TOP, UiTheme.BG_BOTTOM, UiTheme.BG_BOTTOM]))
	# floor lines scroll with you (sense of speed); kept faint so hazards stay the focus
	var gap := 160.0
	var y := fposmod(ry + dist_px, gap) - gap
	while y < size.y + gap:
		draw_line(Vector2(left, y), Vector2(right, y), Color(1, 1, 1, 0.04), 2.0)
		y += gap
	# walls: flat panels with a single clean edge line and moving notches
	draw_rect(Rect2(-40, -40, left + 40, size.y + 80), COL_WALL)
	draw_rect(Rect2(right, -40, size.x - right + 40, size.y + 80), COL_WALL)
	y = fposmod(ry + dist_px, gap) - gap
	while y < size.y + gap:
		draw_line(Vector2(left - 28, y), Vector2(left - 12, y), Color(COL_EDGE, 0.6), 4.0)
		draw_line(Vector2(right + 12, y), Vector2(right + 28, y), Color(COL_EDGE, 0.6), 4.0)
		y += gap
	draw_line(Vector2(left, -40), Vector2(left, size.y + 40), COL_EDGE, 3.0)
	draw_line(Vector2(right, -40), Vector2(right, size.y + 40), COL_EDGE, 3.0)


func _draw_runner(p: Vector2) -> void:
	var spd := clampf(speed / BASE_SPEED, 1.0, 3.0) if state != State.MENU else 1.0
	var trail := 70.0 * spd * (0.3 if braking else 1.0)
	var w := RUNNER_RADIUS * 0.8
	draw_polygon(PackedVector2Array([p + Vector2(-w, 0), p + Vector2(w, 0), p + Vector2(2, trail), p + Vector2(-2, trail)]),
			PackedColorArray([Color(COL_RUNNER, 0.35), Color(COL_RUNNER, 0.35), Color(COL_RUNNER, 0.0), Color(COL_RUNNER, 0.0)]))
	draw_circle(p, RUNNER_RADIUS, COL_RUNNER, true, -1.0, true)
	draw_circle(p + Vector2(-RUNNER_RADIUS * 0.3, -RUNNER_RADIUS * 0.3), RUNNER_RADIUS * 0.32, Color(1, 1, 1, 0.7), true, -1.0, true)
	if state == State.MENU:
		return
	var ring_r := RUNNER_RADIUS + 16.0
	var col := COL_METER if meter > 0.25 else COL_METER_LOW
	draw_arc(p, ring_r, 0.0, TAU, 64, Color(1, 1, 1, 0.12), 5.0, true)
	draw_arc(p, ring_r, -PI / 2.0, -PI / 2.0 + TAU * meter, 64, col, 5.0, true)


func _draw_fx() -> void:
	for s in shards:
		var life := float(s["life"])
		var c: Color = s["c"]
		draw_circle(s["p"], 5.0 * life + 1.0, Color(c, clampf(life, 0.0, 1.0)))
	for r in rings:
		var k := float(r["age"]) / float(r["dur"])
		var c: Color = r["c"]
		draw_arc(r["p"], 20.0 + float(r["r"]) * ease(k, 0.4), 0.0, TAU, 64, Color(c, 1.0 - k), 4.0, true)


## Braking: a calm, even tint instead of a glowing vignette.
func _draw_brake_vignette(size: Vector2) -> void:
	draw_rect(Rect2(Vector2(-40, -40), size + Vector2(80, 80)), Color(COL_BRAKE, 0.10 * brake_fx))


func _draw_popups() -> void:
	var f := UiTheme.heading_font
	var w := _size().x
	for p in popups:
		var age := float(p["age"])
		var pos: Vector2 = p["pos"]
		var c: Color = p["color"]
		var y := pos.y - 110.0 * ease(age, 0.5)
		draw_string(f, Vector2(0, y), String(p["text"]), HORIZONTAL_ALIGNMENT_CENTER, w, 40, Color(c, 1.0 - age * age))

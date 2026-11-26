class_name GameUI
extends CanvasLayer
## Every menu and the HUD, built from Godot Controls with one shared Theme (UiTheme).
## Main drives it through the show_*/update_* calls and listens to its signals.

signal play_pressed
signal pause_pressed
signal resume_pressed
signal home_pressed
signal retry_pressed
signal revive_pressed
signal revive_skipped

const BUTTON_LOCK_S := 0.6    # ignore taps right after a screen appears. Game over's MENU sits where
                              # the revive card's "No thanks" was, so a double-tap must not hit it.

var _root: Control
var _screens: Array[Control] = []
var _hud: Control
var _menu: Control
var _pause: Control
var _count: Control
var _over: Control
var _revive: Control

var _dist: Label
var _score: Label
var _mult_chip: PanelContainer
var _mult: Label
var _pause_btn: IconButton
var _hint: Label
var _menu_card: Control
var _menu_best_chip: PanelContainer
var _menu_best: Label
var _pause_card: Control
var _count_label: Label
var _over_card: Control
var _over_title: Label
var _over_score: Label
var _over_best: Label
var _over_dist: Label
var _over_near: Label
var _over_peak: Label
var _over_tip: Label
var _over_buttons: Array[Button] = []
var _revive_card: Control
var _revive_score: Label
var _revive_dist: Label
var _revive_ring: RingTimer
var _revive_btn: IconButton
var _revive_skip: Button
var _last_mult := 1.0
var _mult_flash := 0.0


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_hud()
	_build_menu()
	_build_pause()
	_build_countdown()
	_build_game_over()
	_build_revive()
	_only([])


func _process(delta: float) -> void:
	if _mult_flash > 0.0:
		_mult_flash = move_toward(_mult_flash, 0.0, delta * 3.0)


# ---------------------------------------------------------------- public API

func show_menu(best: int) -> void:
	_only([_menu])
	_menu_best_chip.visible = best > 0
	_menu_best.text = "BEST  " + UiTheme.fmt(best)
	_pop(_menu_card)


func show_hud() -> void:
	_only([_hud])


func show_pause() -> void:
	_only([_hud, _pause])
	_pop(_pause_card)


func show_countdown(n: int) -> void:
	if not _count.visible:
		_only([_hud, _count])
	var txt := str(n)
	if _count_label.text != txt:
		_count_label.text = txt
		_count_label.pivot_offset = _count_label.size * 0.5
		_count_label.scale = Vector2(1.4, 1.4)
		create_tween().tween_property(_count_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## data: score, best, new_best, distance_m, near_misses, peak_mult, tip
func show_game_over(data: Dictionary) -> void:
	_only([_hud, _over])
	var new_best: bool = data.get("new_best", false)
	_over_title.text = "NEW BEST!" if new_best else "GAME OVER"
	_over_title.add_theme_color_override("font_color", UiTheme.YELLOW if new_best else UiTheme.PINK)
	_over_best.text = "Best  " + UiTheme.fmt(int(data.get("best", 0)))
	_over_dist.text = "%d m" % int(data.get("distance_m", 0))
	_over_near.text = str(int(data.get("near_misses", 0)))
	_over_peak.text = "x%.1f" % float(data.get("peak_mult", 1.0))
	_over_tip.text = String(data.get("tip", ""))
	_over_tip.visible = not _over_tip.text.is_empty()
	var target := float(data.get("score", 0))
	create_tween().tween_method(func(v: float) -> void: _over_score.text = UiTheme.fmt(int(v)), 0.0, target, 0.6) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_pop(_over_card)
	_lock(_over_buttons)


func show_revive(score: int, distance_m: int, seconds: float) -> void:
	_only([_hud, _revive])
	_revive_score.text = UiTheme.fmt(score)
	_revive_dist.text = "%d m" % distance_m
	set_revive_progress(1.0, seconds, false)
	_pop(_revive_card)
	_lock([_revive_btn, _revive_skip])


func set_revive_progress(fraction: float, seconds_left: float, loading: bool) -> void:
	_revive_ring.fraction = fraction
	_revive_ring.seconds = ceili(seconds_left)
	_revive_ring.loading = loading
	_revive_btn.disabled = loading
	_revive_btn.text = "LOADING" if loading else "REVIVE"
	_revive_skip.visible = not loading


func update_hud(distance_m: int, score: int, mult: float, mult_max: float) -> void:
	_dist.text = "%d m" % distance_m
	_score.text = UiTheme.fmt(score)
	_mult.text = "x%.1f" % mult
	if mult < _last_mult - 0.5:
		_mult_flash = 1.0
	_last_mult = mult
	var k := clampf((mult - 1.0) / (mult_max - 1.0), 0.0, 1.0)
	var col := UiTheme.TEXT.lerp(UiTheme.YELLOW, clampf(k * 2.0, 0.0, 1.0)).lerp(UiTheme.PINK, clampf(k * 2.0 - 1.0, 0.0, 1.0))
	if _mult_flash > 0.0:
		col = col.lerp(Color("ff4d4d"), _mult_flash)
	_mult.add_theme_color_override("font_color", col)


func set_hint(text: String) -> void:
	if _hint.text != text:
		_hint.text = text
	_hint.modulate.a = 0.55 + 0.45 * sin(Time.get_ticks_msec() / 260.0) if not text.is_empty() else 1.0


## True if a viewport position is over the HUD pause button (so touches there don't brake).
func is_over_pause(pos: Vector2) -> bool:
	return _hud.visible and _pause_btn.get_global_rect().grow(12.0).has_point(pos)


# ---------------------------------------------------------------- building

func _build_hud() -> void:
	_hud = _screen(false)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 28)
	m.add_theme_constant_override("margin_right", 28)
	m.add_theme_constant_override("margin_top", 28 + int(_top_inset()))
	m.add_theme_constant_override("margin_bottom", 56)
	_hud.add_child(m)
	var v := _vbox(m, 0)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)

	var left := _hbox(row)
	_pause_btn = _button("", "IconRoundButton", "pause", left, Vector2(92, 92))
	_pause_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_pause_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_pause_btn.pressed.connect(func() -> void: pause_pressed.emit())

	var mid := _vbox(row, -10)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dist = _label("0 m", "HudNumber", mid)
	_score = _label("0", "Caption", mid)

	var right := _hbox(row)
	right.alignment = BoxContainer.ALIGNMENT_END
	_mult_chip = PanelContainer.new()
	_mult_chip.theme_type_variation = "Chip"
	_mult_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mult_chip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right.add_child(_mult_chip)
	_mult = _label("x1.0", "MultLabel", _mult_chip)

	_spacer(v, 1.0)
	_hint = _label("", "Hint", v)


func _build_menu() -> void:
	_menu = _screen(false)
	var v := _vbox(_menu, 18)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_card = v
	_spacer(v, 1.1)
	var title := _vbox(v, -44)
	_label("NEAR", "Title", title)
	_label("MISS", "Title", title).add_theme_color_override("font_color", UiTheme.CYAN)
	_label("You can't steer. You can only slow down.", "Caption", v)
	_spacer(v, 0.9)
	var play := _button("PLAY", "PrimaryButton", "play", v, Vector2(440, 124))
	play.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	play.pressed.connect(func() -> void: play_pressed.emit())
	_menu_best_chip = PanelContainer.new()
	_menu_best_chip.theme_type_variation = "Chip"
	_menu_best_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_menu_best_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_menu_best_chip)
	_menu_best = _label("BEST 0", "Body", _menu_best_chip)
	_spacer(v, 1.7)
	_label("HOLD to slow down  ·  RELEASE to score more", "Caption", v)
	_spacer(v, 0.12)


func _build_pause() -> void:
	_pause = _screen(true)
	var v := _card(_pause, 540)
	_pause_card = v.get_parent()
	_label("PAUSED", "Heading", v)
	_gap(v, 8)
	var resume := _button("RESUME", "PrimaryButton", "play", v, Vector2(400, 112))
	resume.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume.pressed.connect(func() -> void: resume_pressed.emit())
	var home := _button("MENU", "GhostButton", "home", v, Vector2(300, 84))
	home.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	home.pressed.connect(func() -> void: home_pressed.emit())


func _build_countdown() -> void:
	_count = _screen(false)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.01, 0.04, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count.add_child(center)
	_count_label = _label("3", "Countdown", center)


func _build_game_over() -> void:
	_over = _screen(true)
	var v := _card(_over, 600)
	_over_card = v.get_parent()
	_over_title = _label("GAME OVER", "Heading", v)
	_over_score = _label("0", "BigNumber", v)
	_over_best = _label("Best 0", "Caption", v)
	v.add_child(HSeparator.new())
	var stats := HBoxContainer.new()
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(stats)
	_over_dist = _stat(stats, "DISTANCE")
	_over_near = _stat(stats, "NEAR MISSES")
	_over_peak = _stat(stats, "PEAK")
	_over_tip = _label("", "Tip", v)
	_over_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_over_tip.custom_minimum_size = Vector2(500, 0)
	_gap(v, 6)
	var retry := _button("RETRY", "PrimaryButton", "retry", v, Vector2(440, 116))
	retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	retry.pressed.connect(func() -> void: retry_pressed.emit())
	var home := _button("MENU", "GhostButton", "home", v, Vector2(300, 80))
	home.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	home.pressed.connect(func() -> void: home_pressed.emit())
	_over_buttons = [retry, home]


func _build_revive() -> void:
	_revive = _screen(true)
	var v := _card(_revive, 600)
	_revive_card = v.get_parent()
	var t := _label("SO CLOSE!", "Heading", v)
	t.add_theme_color_override("font_color", UiTheme.YELLOW)
	_revive_score = _label("0", "BigNumber", v)
	_revive_dist = _label("0 m", "Caption", v)
	_revive_ring = RingTimer.new()
	_revive_ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_revive_ring)
	_revive_btn = _button("REVIVE", "PrimaryButton", "ad", v, Vector2(460, 116))
	_revive_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_revive_btn.pressed.connect(func() -> void: revive_pressed.emit())
	_label("Watch a short ad to keep running", "Caption", v)
	_revive_skip = _button("No thanks", "GhostButton", "none", v, Vector2(300, 76))
	_revive_skip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_revive_skip.pressed.connect(func() -> void: revive_skipped.emit())


# ---------------------------------------------------------------- helpers

func _screen(dim: bool) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dim:
		var bg := ColorRect.new()
		bg.color = Color(0.01, 0.01, 0.04, 0.66)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_STOP  # blocks taps reaching the game
		c.add_child(bg)
	_root.add_child(c)
	_screens.append(c)
	return c


func _card(parent: Control, width: float) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var v := _vbox(panel, 14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	return v


func _vbox(parent: Control, separation: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", separation)
	parent.add_child(v)
	return v


func _hbox(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(h)
	return h


func _label(text: String, variation: String, parent: Control) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _button(text: String, variation: String, icon: String, parent: Control, min_size: Vector2) -> IconButton:
	var b := IconButton.new()
	b.text = text
	b.theme_type_variation = variation
	b.icon_kind = icon
	b.custom_minimum_size = min_size
	parent.add_child(b)
	return b


func _stat(parent: Control, caption: String) -> Label:
	var col := _vbox(parent, 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := _label("0", "StatValue", col)
	_label(caption, "Caption", col)
	return value


func _spacer(parent: Control, ratio: float) -> void:
	var s := Control.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_stretch_ratio = ratio
	parent.add_child(s)


func _gap(parent: Control, h: float) -> void:
	var s := Control.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.custom_minimum_size = Vector2(0, h)
	parent.add_child(s)


func _only(visible_screens: Array) -> void:
	for s in _screens:
		s.visible = s in visible_screens


func _pop(c: Control) -> void:
	c.modulate.a = 0.0
	await get_tree().process_frame
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(0.9, 0.9)
	var tw := create_tween().set_parallel()
	tw.tween_property(c, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.18)


func _lock(buttons: Array) -> void:
	for b in buttons:
		(b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	await get_tree().create_timer(BUTTON_LOCK_S).timeout
	for b in buttons:
		(b as Control).mouse_filter = Control.MOUSE_FILTER_STOP


## Height of the status bar / notch in viewport units (phones only).
func _top_inset() -> float:
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		return 0.0
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	if win.y <= 0:
		return 0.0
	return safe.position.y * get_viewport().get_visible_rect().size.y / float(win.y)

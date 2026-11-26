class_name RingTimer
extends Control
## Circular countdown with the seconds left in the middle (used by the revive offer).

var fraction := 1.0:
	set(v):
		fraction = clampf(v, 0.0, 1.0)
		queue_redraw()
var seconds := 4:
	set(v):
		if v != seconds:
			seconds = v
			queue_redraw()
var loading := false:
	set(v):
		loading = v
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(150, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if loading:
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 10.0
	draw_circle(c, r, Color(1, 1, 1, 0.04))
	draw_arc(c, r, 0.0, TAU, 64, Color(1, 1, 1, 0.12), 10.0, true)
	if loading:
		var a := Time.get_ticks_msec() / 180.0
		draw_arc(c, r, a, a + PI * 0.6, 24, UiTheme.CYAN, 10.0, true)
		return
	var col := UiTheme.YELLOW.lerp(UiTheme.PINK, 1.0 - fraction)
	draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * fraction, 64, col, 10.0, true)
	var f := UiTheme.heading_font
	var fs := 64
	var txt := str(seconds)
	var tsz := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(f, Vector2(c.x - tsz.x * 0.5, c.y + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)

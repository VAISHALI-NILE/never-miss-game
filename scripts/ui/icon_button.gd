class_name IconButton
extends Button
## Button that draws a vector icon (no image assets) left of its text, or centred if it has no text.

@export_enum("none", "pause", "play", "home", "retry", "ad") var icon_kind := "none"
@export var icon_size := 34.0


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	button_down.connect(func() -> void: _squash(0.94))
	button_up.connect(func() -> void: _squash(1.0))


func _squash(target: float) -> void:
	pivot_offset = size * 0.5
	create_tween().tween_property(self, "scale", Vector2(target, target), 0.08)


func _draw() -> void:
	if icon_kind == "none":
		return
	var col := get_theme_color("font_color")
	if disabled:
		col = Color(col, 0.5)
	var c := size * 0.5
	if not text.is_empty():
		var f := get_theme_font("font")
		var fs := get_theme_font_size("font_size")
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		c.x = size.x * 0.5 - tw * 0.5 - icon_size * 0.85
	_draw_icon(icon_kind, c, icon_size, col)


func _draw_icon(kind: String, c: Vector2, s: float, col: Color) -> void:
	match kind:
		"pause":
			var w := s * 0.26
			draw_rect(Rect2(c.x - s * 0.34, c.y - s * 0.42, w, s * 0.84), col)
			draw_rect(Rect2(c.x + s * 0.08, c.y - s * 0.42, w, s * 0.84), col)
		"play":
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-s * 0.32, -s * 0.42), c + Vector2(s * 0.42, 0), c + Vector2(-s * 0.32, s * 0.42)]), col)
		"home":
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -s * 0.48), c + Vector2(s * 0.48, -s * 0.02), c + Vector2(s * 0.34, -s * 0.02),
				c + Vector2(s * 0.34, s * 0.44), c + Vector2(-s * 0.34, s * 0.44), c + Vector2(-s * 0.34, -s * 0.02),
				c + Vector2(-s * 0.48, -s * 0.02)]), col)
		"retry":
			draw_arc(c, s * 0.36, -PI * 0.15, PI * 1.55, 32, col, s * 0.13, true)
			var tip := c + Vector2(cos(-PI * 0.15), sin(-PI * 0.15)) * s * 0.36
			draw_colored_polygon(PackedVector2Array([
				tip + Vector2(-s * 0.2, -s * 0.12), tip + Vector2(s * 0.16, -s * 0.16), tip + Vector2(s * 0.02, s * 0.2)]), col)
		"ad":
			var r := Rect2(c - Vector2(s * 0.5, s * 0.36), Vector2(s, s * 0.72))
			draw_rect(r, col, false, s * 0.1)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-s * 0.12, -s * 0.18), c + Vector2(s * 0.2, 0), c + Vector2(-s * 0.12, s * 0.18)]), col)

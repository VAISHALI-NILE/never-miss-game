class_name UiTheme
extends RefCounted
## Colours, fonts and Control styles shared by every screen and by the world renderer.
## Change the look here, not in individual screens.

const BG_TOP := Color("1e2142")
const BG_BOTTOM := Color("14162d")
const CYAN := Color("5ce1e6")      # main accent: runner, primary buttons
const CYAN_SOFT := Color("a8eef0")
const PINK := Color("ff6b6b")      # danger / hazards
const YELLOW := Color("ffd166")
const ORANGE := Color("f4a261")
const VIOLET := Color("6f73b8")    # walls and lines
const TEXT := Color("f5f6fa")
const TEXT_DIM := Color(0.96, 0.96, 0.98, 0.6)
const PANEL := Color("272a52")
const PANEL_BORDER := Color(1, 1, 1, 0.08)
const INK := Color("14162d")  # text on bright buttons

static var heading_font: FontVariation
static var body_font: Font
static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func _build() -> Theme:
	body_font = ThemeDB.fallback_font
	heading_font = FontVariation.new()
	heading_font.base_font = body_font
	heading_font.variation_embolden = 0.7
	heading_font.spacing_glyph = 1

	var t := Theme.new()
	t.default_font = body_font
	t.default_font_size = 30
	t.set_color("font_color", "Label", TEXT)

	_label(t, "Title", heading_font, 128, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "Heading", heading_font, 54, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "BigNumber", heading_font, 104, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "HudNumber", heading_font, 64, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "StatValue", heading_font, 42, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "MultLabel", heading_font, 40, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "Body", body_font, 30, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "Caption", body_font, 24, TEXT_DIM, Color(0, 0, 0, 0), 0)
	_label(t, "Hint", body_font, 30, TEXT, Color(0, 0, 0, 0), 0)
	_label(t, "Tip", body_font, 27, CYAN_SOFT, Color(0, 0, 0, 0), 0)
	_label(t, "Countdown", heading_font, 200, TEXT, Color(0, 0, 0, 0), 0)

	t.set_stylebox("panel", "PanelContainer",
			_box(PANEL, 32, PANEL_BORDER, 2, Color(0, 0, 0, 0), 0, Vector2(44, 40)))
	t.set_type_variation("Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip",
			_box(Color(1, 1, 1, 0.08), 40, Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, Vector2(26, 6)))

	var line := StyleBoxLine.new()
	line.color = Color(1, 1, 1, 0.1)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 26)

	_button(t, "PrimaryButton", CYAN, INK, Color(0, 0, 0, 0), Color(0, 0, 0, 0), 44)
	_button(t, "SecondaryButton", Color(1, 1, 1, 0.08), TEXT, Color(0, 0, 0, 0), Color(0, 0, 0, 0), 36)
	_button(t, "GhostButton", Color(0, 0, 0, 0), TEXT_DIM, Color(0, 0, 0, 0), Color(0, 0, 0, 0), 30)
	_button(t, "IconRoundButton", Color(1, 1, 1, 0.08), TEXT, Color(0, 0, 0, 0), Color(0, 0, 0, 0), 30)
	return t


static func _label(t: Theme, name: String, font: Font, size: int, color: Color, outline: Color, outline_size: int) -> void:
	t.set_type_variation(name, "Label")
	t.set_font("font", name, font)
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)
	t.set_color("font_outline_color", name, outline)
	t.set_constant("outline_size", name, outline_size)


static func _box(bg: Color, radius: int, border: Color, border_w: int, shadow: Color, shadow_size: int,
		margin: Vector2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.shadow_color = shadow
	s.shadow_size = shadow_size
	s.content_margin_left = margin.x
	s.content_margin_right = margin.x
	s.content_margin_top = margin.y
	s.content_margin_bottom = margin.y
	s.anti_aliasing = true
	return s


static func _button(t: Theme, name: String, bg: Color, fg: Color, glow: Color, border: Color, font_size: int) -> void:
	t.set_type_variation(name, "Button")
	var normal := _box(bg, 999, border, 2 if border.a > 0.0 else 0, glow, 22 if glow.a > 0.0 else 0, Vector2(36, 18))
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.12) if bg.a > 0.0 else Color(1, 1, 1, 0.05)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.18) if bg.a > 0.0 else Color(1, 1, 1, 0.08)
	pressed.shadow_size = int(normal.shadow_size * 0.5)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(bg, bg.a * 0.4)
	t.set_stylebox("normal", name, normal)
	t.set_stylebox("hover", name, hover)
	t.set_stylebox("pressed", name, pressed)
	t.set_stylebox("hover_pressed", name, pressed)
	t.set_stylebox("disabled", name, disabled)
	t.set_stylebox("focus", name, StyleBoxEmpty.new())
	t.set_font("font", name, heading_font)
	t.set_font_size("font_size", name, font_size)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, name, fg)
	t.set_color("font_disabled_color", name, Color(fg, 0.5))


## "12345" -> "12,345"
static func fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out

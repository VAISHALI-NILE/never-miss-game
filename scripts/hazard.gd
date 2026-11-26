class_name Hazard
extends RefCounted
## One obstacle on the track: pure data + geometry.
## Main owns the clock (hazard time) and converts track position `d` into a screen y (`sy`).
## Every hazard is a timing puzzle on the runner's fixed centre line.

enum Type { PISTON, LASER, SWEEPER, ROTOR, PENDULUM, DOORS }

const COLOR := Color("ff6b6b")
const ACCENT := Color("ffd166")
const LASER_COLOR := Color("ff5c7a")

const PISTON_THICK := 60.0
const PISTON_GAP_MAX := 230.0
const LASER_THICK := 10.0
const LASER_ON_FRACTION := 0.4
const LASER_WARN_FROM := 0.82        # cycle point where the "about to fire" line appears
const LASER_NEAR_PX_PER_S := 120.0   # converts a timing margin into a clearance in px
const SWEEP_W := 160.0
const SWEEP_H := 50.0
const ROTOR_ARM := 240.0
const ROTOR_THICK := 18.0
const PEND_LEN := 220.0
const PEND_AMP := 1.1
const PEND_RADIUS := 38.0
const DOOR_THICK := 44.0
const DOOR_SPACING := 150.0
const DOOR_PHASE_OFFSET := 0.35
const FAR := 9999.0

var type: int = Type.PISTON
var d := 0.0          # track position of the hazard's base line (px)
var period := 2.0     # seconds of hazard time per cycle
var phase := 0.0      # 0..1
var side := 1         # mirrors asymmetric hazards
var min_clear := FAR  # closest the runner got while passing (px); < 0 means hit
var resolved := false

## How far the hazard extends ahead of its base line (px).
var extent: float:
	get:
		return DOOR_SPACING if type == Type.DOORS else 0.0


func cycle(t: float, offset: float = 0.0) -> float:
	return fposmod(t / period + phase + offset, 1.0)


func laser_on(t: float) -> bool:
	return cycle(t) < LASER_ON_FRACTION


## 0 = closed, 1 = fully open; spends longer fully open/closed than in between.
func _open(t: float, offset: float = 0.0) -> float:
	return clampf(0.5 + 0.8 * sin(TAU * cycle(t, offset)), 0.0, 1.0)


## Solid parts at hazard time t. Entries: {k:"rect", r}, {k:"circle", c, r}, {k:"seg", a, b, h}.
func shapes(t: float, sy: float, cx: float, left: float, right: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match type:
		Type.PISTON:
			var g := _open(t) * PISTON_GAP_MAX
			out.append({"k": "rect", "r": Rect2(left, sy - PISTON_THICK * 0.5, cx - g - left, PISTON_THICK)})
			out.append({"k": "rect", "r": Rect2(cx + g, sy - PISTON_THICK * 0.5, right - cx - g, PISTON_THICK)})
		Type.LASER:
			if laser_on(t):
				out.append({"k": "rect", "r": Rect2(left, sy - LASER_THICK * 0.5, right - left, LASER_THICK)})
		Type.SWEEPER:
			var amp := (right - left) * 0.5 - SWEEP_W * 0.5
			var x := cx + side * amp * sin(TAU * cycle(t))
			out.append({"k": "rect", "r": Rect2(x - SWEEP_W * 0.5, sy - SWEEP_H * 0.5, SWEEP_W, SWEEP_H)})
		Type.ROTOR:
			var pivot := Vector2(cx - side * (right - left) * 0.3, sy)
			var a := TAU * cycle(t) * side
			out.append({"k": "seg", "a": pivot, "b": pivot + Vector2(cos(a), sin(a)) * ROTOR_ARM, "h": ROTOR_THICK * 0.5})
		Type.PENDULUM:
			var pivot := Vector2(cx, sy - PEND_LEN)
			var a := PEND_AMP * sin(TAU * cycle(t))
			out.append({"k": "circle", "c": pivot + Vector2(sin(a), cos(a)) * PEND_LEN, "r": PEND_RADIUS})
		Type.DOORS:
			for i in 2:
				var y := sy - i * DOOR_SPACING
				var edge := lerpf(cx + 60.0, cx - 200.0, _open(t, i * DOOR_PHASE_OFFSET))
				var from_left := (i == 0) == (side > 0)
				if from_left:
					out.append({"k": "rect", "r": Rect2(left, y - DOOR_THICK * 0.5, edge - left, DOOR_THICK)})
				else:
					var x0 := 2.0 * cx - edge
					out.append({"k": "rect", "r": Rect2(x0, y - DOOR_THICK * 0.5, right - x0, DOOR_THICK)})
	return out


## Gap between a circle (p, r) and the hazard in px. Negative = collision.
func clearance(p: Vector2, r: float, t: float, sy: float, cx: float, left: float, right: float) -> float:
	if type == Type.LASER:
		if absf(p.y - sy) > r + LASER_THICK * 0.5:
			return FAR
		if laser_on(t):
			return -1.0
		var c := cycle(t)
		var to_on := (1.0 - c) * period
		var since_off := (c - LASER_ON_FRACTION) * period
		return minf(to_on, since_off) * LASER_NEAR_PX_PER_S
	var best := FAR
	for s in shapes(t, sy, cx, left, right):
		var dd := FAR
		match s["k"]:
			"rect":
				var rr: Rect2 = s["r"]
				var q := Vector2(clampf(p.x, rr.position.x, rr.end.x), clampf(p.y, rr.position.y, rr.end.y))
				dd = p.distance_to(q) - r
			"circle":
				var c: Vector2 = s["c"]
				dd = p.distance_to(c) - float(s["r"]) - r
			"seg":
				var a: Vector2 = s["a"]
				var b: Vector2 = s["b"]
				dd = p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) - float(s["h"]) - r
		best = minf(best, dd)
	return best


# ---------------------------------------------------------------- drawing
# Flat look: solid rounded shapes, no glow. The white strip on a slab's inner edge marks the gap.

const SLAB_FILL := Color("ff6b6b")
const SLAB_DARK := Color("d95454")
const EDGE_LIGHT := Color("fff4f0")
const METAL := Color("3a3e6e")

static var _slab_style: StyleBoxFlat
static var _pill_style: StyleBoxFlat
static var _emitter_style: StyleBoxFlat


static func _ensure_styles() -> void:
	if _slab_style != null:
		return
	_slab_style = StyleBoxFlat.new()
	_slab_style.bg_color = SLAB_FILL
	_slab_style.set_corner_radius_all(10)
	_slab_style.anti_aliasing = true
	_pill_style = _slab_style.duplicate() as StyleBoxFlat
	_pill_style.set_corner_radius_all(25)
	_emitter_style = StyleBoxFlat.new()
	_emitter_style.bg_color = METAL
	_emitter_style.set_corner_radius_all(8)
	_emitter_style.anti_aliasing = true


func draw(ci: CanvasItem, t: float, sy: float, cx: float, left: float, right: float) -> void:
	_ensure_styles()
	var rid := ci.get_canvas_item()
	match type:
		Type.LASER:
			_draw_laser(ci, rid, t, sy, left, right)
			return
		Type.PENDULUM:
			_draw_pendulum(ci, t, sy, cx)
			return
		Type.ROTOR:
			_draw_rotor(ci, t, sy, cx, left, right)
			return
	for s in shapes(t, sy, cx, left, right):
		var r: Rect2 = s["r"]
		if r.size.x < 2.0:
			continue
		var touches_left := r.position.x <= left + 1.0
		var touches_right := r.end.x >= right - 1.0
		if touches_left == touches_right:  # free-floating (sweeper)
			_pill_style.draw(rid, r)
			continue
		_slab_style.draw(rid, r)
		# darker lower half gives the slab a little depth without any glow
		ci.draw_rect(Rect2(r.position.x + 4.0, r.get_center().y + 4.0, r.size.x - 8.0, r.size.y * 0.5 - 8.0), Color(SLAB_DARK, 0.5))
		var ex := r.end.x - 8.0 if touches_left else r.position.x + 2.0
		ci.draw_rect(Rect2(ex, r.position.y + 8.0, 6.0, r.size.y - 16.0), EDGE_LIGHT)


func _draw_laser(ci: CanvasItem, rid: RID, t: float, sy: float, left: float, right: float) -> void:
	var c := cycle(t)
	var on := laser_on(t)
	if on:
		ci.draw_rect(Rect2(left, sy - LASER_THICK * 0.5, right - left, LASER_THICK), LASER_COLOR)
		ci.draw_rect(Rect2(left, sy - 1.5, right - left, 3.0), EDGE_LIGHT)
	elif c > LASER_WARN_FROM:
		var charge := (c - LASER_WARN_FROM) / (1.0 - LASER_WARN_FROM)
		var x := left
		while x < right:
			ci.draw_line(Vector2(x, sy), Vector2(minf(x + 14.0, right), sy), Color(LASER_COLOR, 0.3 + 0.5 * charge), 3.0)
			x += 28.0
	for ex in [left - 20.0, right - 4.0]:
		var er := Rect2(float(ex), sy - 18.0, 24.0, 36.0)
		_emitter_style.draw(rid, er)
		ci.draw_circle(er.get_center(), 6.0, LASER_COLOR if on else Color(1, 1, 1, 0.25))


func _draw_pendulum(ci: CanvasItem, t: float, sy: float, cx: float) -> void:
	var pivot := Vector2(cx, sy - PEND_LEN)
	var a := PEND_AMP * sin(TAU * cycle(t))
	var blade := pivot + Vector2(sin(a), cos(a)) * PEND_LEN
	ci.draw_line(pivot, blade, METAL, 6.0, true)
	ci.draw_circle(pivot, 12.0, METAL)
	var pts := PackedVector2Array()
	var spin := t * 9.0
	for i in 16:
		var ang := spin + TAU * i / 16.0
		var rad := PEND_RADIUS + 6.0 if i % 2 == 0 else PEND_RADIUS - 4.0
		pts.append(blade + Vector2(cos(ang), sin(ang)) * rad)
	ci.draw_colored_polygon(pts, SLAB_FILL)
	ci.draw_circle(blade, 10.0, EDGE_LIGHT)


func _draw_rotor(ci: CanvasItem, t: float, sy: float, cx: float, left: float, right: float) -> void:
	var s: Dictionary = shapes(t, sy, cx, left, right)[0]
	var a: Vector2 = s["a"]
	var b: Vector2 = s["b"]
	var w := float(s["h"]) * 2.0
	ci.draw_line(a, b, SLAB_FILL, w, true)
	ci.draw_circle(b, w * 0.5, SLAB_FILL)
	ci.draw_circle(a, 20.0, METAL)
	ci.draw_circle(a, 7.0, EDGE_LIGHT)

# Timeline.gd
tool
extends Control

signal seek_requested(time_seconds)
signal tap_selected(index)
signal tap_delete_requested(index)
signal hold_resize_requested(index, length_seconds)   # a hold note's tail node was dragged

# Marker shapes (same shapes as the in-game markers):
#   either  filled diamond, direction colour
#   parry   ringed diamond (dark centre)
#   dodge   red X
#   feint   hollow diamond (a bluff)
#   delay   a bar to the LEFT of the marker: the enemy waits that long at the wind-up
#   hold    a bar to the RIGHT with a round tail node: the attack lasts that long and the player
#           holds the key throughout. DRAG THE TAIL NODE to make it longer or shorter.
# Lane (vertical position) and colour show the direction: up / side / down.

export var pixels_per_second: float = 240.0
const MIN_PPS: float = 60.0
const MAX_PPS: float = 2000.0       # ~0.5 ms per pixel: zoom right in to place things precisely

# Mouse wheel: scrolls through the song (Shift = fine). Ctrl + wheel zooms.
# Set WHEEL_SCROLLS = false to get the old behaviour (wheel zooms).
const WHEEL_SCROLLS = true
const WHEEL_STEP = 0.25             # seconds per notch
const WHEEL_STEP_FINE = 0.02

# Overview strip along the top: the whole song at a glance. Click or drag to jump anywhere.
const OV_H = 12.0
const MIN_HOLD = 0.25               # shortest hold note you can drag a tail down to
var song_length: float = 0.0 setget set_song_length
var _drag_overview: bool = false

var current_time: float = 0.0 setget set_current_time
var taps: Array = [] setget set_taps
var selected_index: int = -1 setget set_selected_index

const COLOR_BG = Color("141619")
const COLOR_TRACK = Color("23272e")
const COLOR_TICK = Color("3b4048")
const COLOR_TICK_TEXT = Color("68707d")
const COLOR_SELECTION = Color("ffd43b") # Bright yellow for selected tap
const COLOR_DODGE = Color("ff3b3b")     # dodge-only attacks, whatever their direction

const DIR_COLORS = {
	"up": Color("4da6ff"),
	"down": Color("ff6b6b"),
	"side": Color("51cf66")
}

const DIR_LANES = {
	"up": 0.25,
	"side": 0.50,
	"down": 0.75
}

var _font: Font
var _is_dragging_scrub: bool = false
var _drag_tail: int = -1            # index of the hold note whose tail is being dragged


func _ready():
	_font = get_font("font", "Label")


func set_song_length(val: float):
	song_length = val
	update()


func set_current_time(val: float):
	current_time = max(0.0, val)
	update()


func set_taps(val: Array):
	taps = val
	update()


func set_selected_index(val: int):
	selected_index = val
	update()


func _gui_input(event: InputEvent):
	# Zoom with Mouse Wheel
	if event is InputEventMouseButton:
		if (event.button_index == BUTTON_WHEEL_UP or event.button_index == BUTTON_WHEEL_DOWN) and event.pressed:
			var up = (event.button_index == BUTTON_WHEEL_UP)
			if event.control or not WHEEL_SCROLLS:
				pixels_per_second = clamp(pixels_per_second * (1.15 if up else 0.85), MIN_PPS, MAX_PPS)
				update()
			else:
				var step = WHEEL_STEP_FINE if event.shift else WHEEL_STEP
				emit_signal("seek_requested", max(0.0, current_time + (-step if up else step)))
			accept_event()
			return

		# Left click or Middle click to select marker or scrub
		if event.button_index == BUTTON_LEFT:
			if event.pressed:
				if event.position.y <= OV_H and song_length > 0.0:
					_drag_overview = true
					_seek_overview(event.position.x)
					accept_event()
					return
				var tail_idx = _pick_tail_at_pos(event.position)
				if tail_idx != -1:
					emit_signal("tap_selected", tail_idx)
					_drag_tail = tail_idx
					accept_event()
					return
				var clicked_idx = _pick_tap_at_pos(event.position)
				if clicked_idx != -1:
					emit_signal("tap_selected", clicked_idx)
				else:
					emit_signal("tap_selected", -1)
					_is_dragging_scrub = true
					_scrub_to_mouse_x(event.position.x)
			else:
				_is_dragging_scrub = false
				_drag_overview = false
				_drag_tail = -1
			accept_event()
			return

		if event.button_index == BUTTON_MIDDLE:
			_is_dragging_scrub = event.pressed
			if event.pressed:
				_scrub_to_mouse_x(event.position.x)
			accept_event()
			return

	elif event is InputEventMouseMotion:
		if _drag_tail != -1:
			_resize_tail(event.position.x)
			accept_event()
			return
		if _drag_overview:
			_seek_overview(event.position.x)
			accept_event()
			return
		if _is_dragging_scrub:
			_scrub_to_mouse_x(event.position.x)
			accept_event()
			return


# the hold note whose tail node is under the mouse, or -1
func _pick_tail_at_pos(pos: Vector2) -> int:
	var center_x = rect_size.x * 0.5
	var h = rect_size.y
	for i in range(taps.size() - 1, -1, -1):
		var tap = taps[i]
		var hold = 0.0 if tap.get("fake", false) else float(tap.get("hold", 0.0))
		if hold * pixels_per_second < 14.0:
			continue                                    # the tail would sit on top of the head
		var tail_x = center_x + (tap.t + hold - current_time) * pixels_per_second
		var tail_y = h * DIR_LANES.get(tap.dir, 0.5)
		if pos.distance_to(Vector2(tail_x, tail_y)) <= 10.0:
			return i
	return -1


# dragging a tail node: the new length is however far the mouse is from the note's start
func _resize_tail(mouse_x: float):
	if _drag_tail < 0 or _drag_tail >= taps.size():
		return
	var time_at_mouse = current_time + (mouse_x - rect_size.x * 0.5) / pixels_per_second
	emit_signal("hold_resize_requested", _drag_tail, max(MIN_HOLD, time_at_mouse - taps[_drag_tail].t))


func _seek_overview(mouse_x: float):
	emit_signal("seek_requested", clamp(mouse_x / rect_size.x, 0.0, 1.0) * song_length)


func _scrub_to_mouse_x(mouse_x: float):
	var center_x = rect_size.x * 0.5
	var target_time = current_time + (mouse_x - center_x) / pixels_per_second
	target_time = max(0.0, target_time)
	emit_signal("seek_requested", target_time)


func _pick_tap_at_pos(pos: Vector2) -> int:
	var center_x = rect_size.x * 0.5
	var h = rect_size.y
	var hit_radius = 12.0 # Click tolerance

	# Search in reverse so on-top markers are picked first
	for i in range(taps.size() - 1, -1, -1):
		var tap = taps[i]
		var marker_x = center_x + (tap.t - current_time) * pixels_per_second
		var marker_y = h * DIR_LANES.get(tap.dir, 0.5)
		if pos.distance_to(Vector2(marker_x, marker_y)) <= hit_radius:
			return i
	return -1


func _draw():
	var w = rect_size.x
	var h = rect_size.y
	var center_x = w * 0.5

	# 1. Background & Lanes
	draw_rect(Rect2(Vector2.ZERO, rect_size), COLOR_BG)
	for lane in DIR_LANES.values():
		var y = h * lane
		draw_line(Vector2(0, y), Vector2(w, y), COLOR_TRACK, 1.0)

	# 2. Time Ruler
	var start_time = max(0.0, current_time - (center_x / pixels_per_second))
	var end_time = current_time + (center_x / pixels_per_second)
	var first_sec = int(floor(start_time))
	var last_sec = int(ceil(end_time))

	for s in range(first_sec, last_sec + 1):
		var x = center_x + (s - current_time) * pixels_per_second
		draw_line(Vector2(x, 0), Vector2(x, h), COLOR_TICK, 1.0)

		var half_x = x + (0.5 * pixels_per_second)
		draw_line(Vector2(half_x, h * 0.7), Vector2(half_x, h), COLOR_TICK * 0.7, 1.0)

		if _font:
			var txt = "%02d:%02d" % [s / 60, s % 60]
			draw_string(_font, Vector2(x + 4, OV_H + 14), txt, COLOR_TICK_TEXT)

	# 3. Tap Markers
	for i in range(taps.size()):
		var tap = taps[i]
		var t = tap.t
		var delay = float(tap.get("delay", 0.0))
		var hold = 0.0 if tap.get("fake", false) else float(tap.get("hold", 0.0))
		# a delay bar extends to the left and a hold bar to the right: keep what is still on screen
		if t + hold < start_time - 0.5 or t - delay > end_time + 0.5:
			continue

		var marker_x = center_x + (t - current_time) * pixels_per_second
		var dir = tap.dir
		var marker_y = h * DIR_LANES.get(dir, 0.5)
		var kind = tap.get("kind", "either")
		var fake = tap.get("fake", false)
		var is_selected = (i == selected_index)

		var color = DIR_COLORS.get(dir, Color.white)
		if kind == "dodge" and not fake:
			color = COLOR_DODGE
		if is_selected:
			color = COLOR_SELECTION

		# delayed strike: a bar to the LEFT showing how long the enemy waits before this lands
		if delay > 0.0:
			var bar_w = delay * pixels_per_second
			var bar_color = Color(color.r, color.g, color.b, 0.35)
			draw_rect(Rect2(marker_x - bar_w, marker_y - 3.0, bar_w, 6.0), bar_color)
			draw_line(Vector2(marker_x - bar_w, marker_y - 7.0),
				Vector2(marker_x - bar_w, marker_y + 7.0), bar_color, 2.0)

		# hold note: a bar to the RIGHT ending in a tail node (drag it to change the length)
		if hold > 0.0:
			var tail_x = marker_x + hold * pixels_per_second
			draw_rect(Rect2(marker_x, marker_y - 5.0, tail_x - marker_x, 10.0),
				Color(color.r, color.g, color.b, 0.5))
			draw_line(Vector2(marker_x, marker_y - 5.0), Vector2(tail_x, marker_y - 5.0), color, 1.5)
			draw_line(Vector2(marker_x, marker_y + 5.0), Vector2(tail_x, marker_y + 5.0), color, 1.5)
			var tail_r = 7.0 if is_selected else 5.5
			draw_circle(Vector2(tail_x, marker_y), tail_r, color)
			draw_arc(Vector2(tail_x, marker_y), tail_r, 0.0, TAU, 16,
				Color.white if is_selected else color.lightened(0.3), 1.5, true)

		var r = 8.0 if is_selected else 6.0
		_draw_marker(Vector2(marker_x, marker_y), r, kind, fake, color, is_selected)
		if is_selected:
			draw_arc(Vector2(marker_x, marker_y), r + 5.0, 0.0, TAU, 24, COLOR_SELECTION, 1.5, true)

	# 4. Legend
	_draw_legend(w, h)

	# 5. Overview strip
	_draw_overview(w)


# The whole song in a thin strip: tap ticks, the part you can currently see, and the playhead.
func _draw_overview(w: float):
	draw_rect(Rect2(0, 0, w, OV_H), Color("0b0c0e"))
	if song_length <= 0.0:
		return
	for tap in taps:
		var x = clamp(tap.t / song_length, 0.0, 1.0) * w
		draw_line(Vector2(x, 2), Vector2(x, OV_H - 2), DIR_COLORS.get(tap.dir, Color.white), 1.0)
	var view = (rect_size.x * 0.5) / pixels_per_second
	var x0 = clamp((current_time - view) / song_length, 0.0, 1.0) * w
	var x1 = clamp((current_time + view) / song_length, 0.0, 1.0) * w
	draw_rect(Rect2(x0, 0, max(2.0, x1 - x0), OV_H), Color(1, 1, 1, 0.14))
	var px = clamp(current_time / song_length, 0.0, 1.0) * w
	draw_line(Vector2(px, 0), Vector2(px, OV_H), COLOR_SELECTION, 2.0)


# One marker. Shapes mirror the in-game markers so the chart reads like the fight does.
func _draw_marker(c: Vector2, r: float, kind: String, fake: bool, color: Color, selected: bool):
	if kind == "dodge" and not fake:
		var k = r * 0.9
		draw_line(c + Vector2(-k, -k), c + Vector2(k, k), color, 3.0, true)
		draw_line(c + Vector2(-k, k), c + Vector2(k, -k), color, 3.0, true)
		return

	var pts = _diamond(c, r)
	if fake:
		draw_polyline(_closed(pts), color, 2.0, true)       # hollow: it's a bluff
		return

	draw_colored_polygon(pts, color)
	if kind == "parry":
		draw_colored_polygon(_diamond(c, r * 0.45), COLOR_BG)   # ringed, like the in-game marker
	var outline = Color.white if selected else color.lightened(0.3)
	draw_polyline(_closed(pts), outline, 1.5, true)


func _draw_legend(w: float, h: float):
	if not _font:
		return
	var names = ["either", "parry", "dodge", "feint", "delay", "hold"]
	var step = 74.0
	var x0 = w - step * names.size() - 8.0
	var y = h - 14.0
	draw_rect(Rect2(x0 - 8.0, y - 14.0, step * names.size() + 12.0, 24.0), Color(0.08, 0.09, 0.10, 0.85))
	var col = Color("9aa3b0")
	for i in range(names.size()):
		var c = Vector2(x0 + i * step + 6.0, y)
		match names[i]:
			"either":
				_draw_marker(c, 5.0, "either", false, col, false)
			"parry":
				_draw_marker(c, 5.0, "parry", false, col, false)
			"dodge":
				_draw_marker(c, 5.0, "dodge", false, COLOR_DODGE, false)
			"feint":
				_draw_marker(c, 5.0, "either", true, col, false)
			"delay":
				draw_rect(Rect2(c.x - 9.0, c.y - 2.0, 14.0, 4.0), Color(col.r, col.g, col.b, 0.5))
			"hold":
				draw_rect(Rect2(c.x - 9.0, c.y - 3.0, 14.0, 6.0), Color(col.r, col.g, col.b, 0.5))
				draw_circle(Vector2(c.x + 5.0, c.y), 4.0, col)
		draw_string(_font, Vector2(c.x + 12.0, c.y + 4.0), names[i], COLOR_TICK_TEXT)


func _diamond(c: Vector2, r: float) -> PoolVector2Array:
	return PoolVector2Array([
		Vector2(c.x, c.y - r),
		Vector2(c.x + r, c.y),
		Vector2(c.x, c.y + r),
		Vector2(c.x - r, c.y)
	])


# draw_polyline doesn't close the loop by itself (the original outline left one edge open)
func _closed(pts: PoolVector2Array) -> PoolVector2Array:
	var out = PoolVector2Array(pts)
	out.append(pts[0])
	return out

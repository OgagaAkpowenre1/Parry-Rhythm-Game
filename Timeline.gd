# Timeline.gd
tool
extends Control

signal seek_requested(time_seconds)
signal tap_selected(index)
signal tap_delete_requested(index)
signal hold_resize_requested(index, length_seconds)   # a hold note's tail node was dragged
signal taps_selected(indices, add)                    # a box was dragged over these notes (add: Shift or Ctrl was held, so they join the selection)
signal tap_toggled(index)                             # Ctrl or Shift + click on a note: it joins or leaves the selection
signal phrase_boundary_dragged(index, time_seconds, final)   # the start of phrase `index` is being dragged (final: the mouse was released)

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
const COLOR_RULER = Color("191c21")
const RULER_H = 22.0                    # time ruler between the overview strip and the lanes
const LANE_LABELS = {"up": "UP", "side": "SIDE", "down": "DOWN"}

const DIR_COLORS = {
	"up": Color("4da6ff"),
	"down": Color("ff6b6b"),
	"side": Color("51cf66")
}

const DIR_LANES = {
	"up": 0.35,
	"side": 0.60,
	"down": 0.85
}

var _font: Font
var _is_dragging_scrub: bool = false
var _drag_tail: int = -1            # index of the hold note whose tail is being dragged

# selecting several notes: drag a box over them (like the desktop). The recorder keeps the real selection; this is only to draw it.
var selected_set = []               # indices of every selected note (selected_index is the main one)
var _marquee_pending = false        # the mouse went down on empty space: a click scrubs, a drag selects
var _marquee_active = false
var _marquee_start = Vector2.ZERO
var _marquee_add = false
var _drag_phrase = -1               # the phrase whose start is being dragged
const MARQUEE_MIN = 4.0

# look only: hover feedback and drawing helpers (none of this changes what a click does)
export(Font) var ui_font            # optional: a font for the ruler, labels and legend
var phrases = []                    # PhraseKit phrases ({"from", "to", "style"}), drawn as a band under the ruler; the recorder sets them
var phrase_colors = {}              # style name -> Color (the recorder sets them from PhraseKit)
var legend_lift = 0.0                # room the recorder needs between the timeline and the marker key (its event lane)
export var show_legend = true       # the marker key, in a strip just above the timeline
var _mouse: Vector2 = Vector2(-1, -1)
var _hover_index: int = -1
var _hover_tail: int = -1
var _pill = null


func _ready():
	_font = get_font("font", "Label")
	connect("mouse_exited", self, "_on_mouse_exited")
	# the timeline now draws its own playhead exactly on the "now" line; the old white ColorRect is redundant
	var ph = get_node_or_null("Playhead")
	if ph != null and not Engine.editor_hint:
		ph.visible = false
	if show_legend and not Engine.editor_hint:
		call_deferred("_make_legend")      # deferred: the parent is still setting up its children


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
				var ph = _pick_phrase_boundary(event.position)
				if ph != -1:
					_drag_phrase = ph                                  # the edge of a phrase: drag it to change the phrase's length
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
					if event.control or event.shift:
						emit_signal("tap_toggled", clicked_idx)       # add it to / take it out of the selection
					else:
						emit_signal("tap_selected", clicked_idx)
				elif event.position.y <= OV_H + RULER_H:
					emit_signal("tap_selected", -1)                    # the ruler strip: drag to scrub
					_is_dragging_scrub = true
					_scrub_to_mouse_x(event.position.x)
				else:
					# empty space: a drag draws a box that selects the notes in it; a plain click just moves the playhead there
					_marquee_pending = true
					_marquee_active = false
					_marquee_start = event.position
					_marquee_add = event.control or event.shift
			else:
				if _marquee_active:
					emit_signal("taps_selected", _notes_in_rect(_marquee_rect(event.position)), _marquee_add)
				elif _marquee_pending:
					if not _marquee_add:
						emit_signal("tap_selected", -1)
					_scrub_to_mouse_x(_marquee_start.x)
				if _drag_phrase != -1:
					emit_signal("phrase_boundary_dragged", _drag_phrase, _time_at_x(event.position.x), true)
				_marquee_pending = false
				_marquee_active = false
				_drag_phrase = -1
				update()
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
		_mouse = event.position
		if _drag_phrase != -1:
			emit_signal("phrase_boundary_dragged", _drag_phrase, _time_at_x(event.position.x), false)
			accept_event()
			return
		if _marquee_pending:
			if not _marquee_active and event.position.distance_to(_marquee_start) > MARQUEE_MIN:
				_marquee_active = true
			if _marquee_active:
				update()
				accept_event()
				return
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
		_update_hover(event.position)


func _time_at_x(x: float) -> float:
	return max(0.0, current_time + (x - rect_size.x * 0.5) / pixels_per_second)


func _marquee_rect(to: Vector2) -> Rect2:
	var a = Vector2(min(_marquee_start.x, to.x), min(_marquee_start.y, to.y))
	var b = Vector2(max(_marquee_start.x, to.x), max(_marquee_start.y, to.y))
	return Rect2(a, b - a)


# the notes whose marker (the head) is inside the rectangle
func _notes_in_rect(r: Rect2) -> Array:
	var out = []
	var center_x = rect_size.x * 0.5
	var h = rect_size.y
	for i in range(taps.size()):
		var tap = taps[i]
		var x = center_x + (tap.t - current_time) * pixels_per_second
		var y = h * DIR_LANES.get(tap.dir, 0.5)
		if r.has_point(Vector2(x, y)):
			out.append(i)
	return out


# the start of a phrase (its boundary with the one before) under the mouse, or -1: a handle on the coloured band under the ruler
func _pick_phrase_boundary(pos: Vector2) -> int:
	var rb = OV_H + RULER_H
	if pos.y < rb - 2.0 or pos.y > rb + 9.0:
		return -1
	var center_x = rect_size.x * 0.5
	for i in range(1, phrases.size()):
		var x = center_x + (float(phrases[i]["from"]) - current_time) * pixels_per_second
		if abs(pos.x - x) <= 5.0:
			return i
	return -1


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


func _f() -> Font:
	return ui_font if ui_font != null else _font


# a small rounded label (cursor time, selected note, hints). pos is its top-left, or its top-centre if centered
func _text_pill(pos: Vector2, text: String, fg: Color, centered: bool = false, bg: Color = Color(0.05, 0.06, 0.08, 0.92)):
	var f = _f()
	if f == null:
		return
	var sz = f.get_string_size(text)
	var rect = Rect2(pos.x, pos.y, sz.x + 12.0, sz.y + 4.0)
	if centered:
		rect.position.x -= rect.size.x * 0.5
	rect.position.x = clamp(rect.position.x, 2.0, max(2.0, rect_size.x - rect.size.x - 2.0))
	if _pill == null:
		_pill = StyleBoxFlat.new()
		_pill.set_corner_radius_all(5)
		_pill.anti_aliasing = true
		_pill.border_color = Color(1, 1, 1, 0.10)
		_pill.set_border_width_all(1)
	_pill.bg_color = bg
	draw_style_box(_pill, rect)
	draw_string(f, Vector2(rect.position.x + 6.0, rect.position.y + 2.0 + f.get_ascent()), text, fg)


func _update_hover(pos: Vector2):
	var tail = -1
	var idx = -1
	if pos.y > OV_H:
		tail = _pick_tail_at_pos(pos)
		if tail == -1:
			idx = _pick_tap_at_pos(pos)
	var cursor = CURSOR_ARROW
	if _pick_phrase_boundary(pos) != -1:
		cursor = CURSOR_HSIZE
	elif tail != -1:
		cursor = CURSOR_HSIZE
	elif idx != -1 or pos.y <= OV_H:
		cursor = CURSOR_POINTING_HAND
	if mouse_default_cursor_shape != cursor:
		mouse_default_cursor_shape = cursor
	_hover_index = idx
	_hover_tail = tail
	update()


func _on_mouse_exited():
	_mouse = Vector2(-1, -1)
	_hover_index = -1
	_hover_tail = -1
	update()


func _draw():
	var w = rect_size.x
	var h = rect_size.y
	var center_x = w * 0.5
	var top = OV_H + RULER_H            # the lanes start under the ruler
	var f = _f()

	# 1. Background, lanes (tinted by direction) and their names
	draw_rect(Rect2(Vector2.ZERO, rect_size), COLOR_BG)
	for dir in DIR_LANES.keys():
		var y = h * DIR_LANES[dir]
		var dc = DIR_COLORS.get(dir, Color.white)
		draw_rect(Rect2(0, y - h * 0.125, w, h * 0.25), Color(dc.r, dc.g, dc.b, 0.035))
		draw_line(Vector2(0, y), Vector2(w, y), Color(dc.r, dc.g, dc.b, 0.20), 1.0)
		if f:
			draw_string(f, Vector2(8, y - 6), LANE_LABELS.get(dir, ""), Color(dc.r, dc.g, dc.b, 0.55))

	# 2. Dim what lies before the start and after the end of the song
	var x_start = center_x - current_time * pixels_per_second
	if x_start > 0.0:
		draw_rect(Rect2(0, OV_H, min(x_start, w), h - OV_H), Color(0, 0, 0, 0.35))
	if x_start >= 0.0 and x_start <= w:
		draw_line(Vector2(x_start, top), Vector2(x_start, h), COLOR_TICK_TEXT, 2.0)
	if song_length > 0.0:
		var x_end = center_x + (song_length - current_time) * pixels_per_second
		if x_end < w:
			var xe = max(0.0, x_end)
			draw_rect(Rect2(xe, OV_H, w - xe, h - OV_H), Color(0, 0, 0, 0.35))
			if x_end >= 0.0:
				draw_line(Vector2(x_end, top), Vector2(x_end, h), COLOR_TICK_TEXT, 2.0)

	# 3. Time grid and ruler
	var start_time = max(0.0, current_time - (center_x / pixels_per_second))
	var end_time = current_time + (center_x / pixels_per_second)
	var first_sec = int(floor(start_time))
	var last_sec = int(ceil(end_time))
	for s in range(first_sec, last_sec + 1):
		var x = center_x + (s - current_time) * pixels_per_second
		draw_line(Vector2(x, top), Vector2(x, h), COLOR_TICK, 1.0)
		var half_x = x + (0.5 * pixels_per_second)
		draw_line(Vector2(half_x, h * 0.78), Vector2(half_x, h), COLOR_TICK * 0.7, 1.0)

	var rb = OV_H + RULER_H
	draw_rect(Rect2(0, OV_H, w, RULER_H), COLOR_RULER)
	draw_line(Vector2(0, rb), Vector2(w, rb), COLOR_TICK, 1.0)
	var fine = pixels_per_second >= 400.0        # zoomed in: also tick every 0.1 s
	for s in range(first_sec, last_sec + 1):
		var x = center_x + (s - current_time) * pixels_per_second
		draw_line(Vector2(x, rb - 9.0), Vector2(x, rb), COLOR_TICK_TEXT, 1.0)
		var half_x = x + (0.5 * pixels_per_second)
		draw_line(Vector2(half_x, rb - 5.0), Vector2(half_x, rb), COLOR_TICK, 1.0)
		if fine:
			for k in range(1, 10):
				if k != 5:
					var tx = x + k * 0.1 * pixels_per_second
					draw_line(Vector2(tx, rb - 3.0), Vector2(tx, rb), COLOR_TICK, 1.0)
		if f:
			draw_string(f, Vector2(x + 4, OV_H + 15), "%02d:%02d" % [s / 60, s % 60], COLOR_TICK_TEXT)

	# 3b. Phrases: a coloured band under the ruler with the style's name, and a faint line where a phrase starts
	for p in phrases:
		var px0 = center_x + (float(p["from"]) - current_time) * pixels_per_second
		var px1 = center_x + (min(float(p["to"]), 1.0e6) - current_time) * pixels_per_second
		if px1 < 0.0 or px0 > w:
			continue
		var pcol = phrase_colors.get(str(p.get("style", "duel")), Color("9aa3b0"))
		draw_rect(Rect2(max(px0, 0.0) + 1.0, rb + 1.0, max(min(px1, w) - max(px0, 0.0) - 2.0, 1.0), 4.0), Color(pcol.r, pcol.g, pcol.b, 0.85))
		if px0 >= 0.0 and px0 <= w and float(p["from"]) > 0.0:
			draw_line(Vector2(px0, rb), Vector2(px0, h), Color(pcol.r, pcol.g, pcol.b, 0.22), 1.0)
			# a grip on the edge: drag it to change where this phrase starts
			draw_rect(Rect2(px0 - 2.0, rb, 4.0, 8.0), Color(pcol.r, pcol.g, pcol.b, 1.0 if _drag_phrase != -1 else 0.9))
		if f and str(p.get("style", "duel")) != "duel":
			draw_string(f, Vector2(max(px0, 0.0) + 6.0, rb + 17.0), str(p.get("style", "")).to_upper(), Color(pcol.r, pcol.g, pcol.b, 0.75))

	# 4. The selected note's guide line, then the playhead (under the markers, so they pass over it)
	var sel_x = -1.0
	if selected_index >= 0 and selected_index < taps.size():
		sel_x = center_x + (taps[selected_index].t - current_time) * pixels_per_second
		draw_line(Vector2(sel_x, top), Vector2(sel_x, h),
			Color(COLOR_SELECTION.r, COLOR_SELECTION.g, COLOR_SELECTION.b, 0.22), 1.0)
	draw_line(Vector2(center_x, top), Vector2(center_x, h), Color(1, 1, 1, 0.16), 5.0)
	draw_line(Vector2(center_x, top), Vector2(center_x, h), Color(1, 1, 1, 0.85), 1.0)

	# 5. Tap Markers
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
		var is_selected = (i == selected_index) or selected_set.has(i)

		var color = DIR_COLORS.get(dir, Color.white)
		if kind == "dodge" and not fake:
			color = COLOR_DODGE
		if is_selected:
			color = COLOR_SELECTION
		elif t + hold < current_time - 0.001:
			color.a = 0.5                    # already played

		# delayed strike: a bar to the LEFT showing how long the enemy waits before this lands
		if delay > 0.0:
			var bar_w = delay * pixels_per_second
			var bar_color = Color(color.r, color.g, color.b, 0.35 * color.a)
			draw_rect(Rect2(marker_x - bar_w, marker_y - 3.0, bar_w, 6.0), bar_color)
			draw_line(Vector2(marker_x - bar_w, marker_y - 7.0),
				Vector2(marker_x - bar_w, marker_y + 7.0), bar_color, 2.0)

		# hold note: a bar to the RIGHT ending in a tail node (drag it to change the length)
		if hold > 0.0:
			var tail_x = marker_x + hold * pixels_per_second
			draw_rect(Rect2(marker_x, marker_y - 5.0, tail_x - marker_x, 10.0),
				Color(color.r, color.g, color.b, 0.5 * color.a))
			if t <= current_time and current_time <= t + hold:      # being held right now
				draw_rect(Rect2(marker_x, marker_y - 5.0, center_x - marker_x, 10.0),
					Color(color.r, color.g, color.b, 0.9))
			draw_line(Vector2(marker_x, marker_y - 5.0), Vector2(tail_x, marker_y - 5.0), color, 1.5)
			draw_line(Vector2(marker_x, marker_y + 5.0), Vector2(tail_x, marker_y + 5.0), color, 1.5)
			var tail_r = 7.0 if (is_selected or i == _hover_tail) else 5.5
			draw_circle(Vector2(tail_x, marker_y), tail_r, color)
			draw_arc(Vector2(tail_x, marker_y), tail_r, 0.0, TAU, 16,
				Color.white if (is_selected or i == _hover_tail) else color.lightened(0.3), 1.5, true)

		var r = 8.0 if is_selected else 6.0
		draw_circle(Vector2(marker_x, marker_y), r + 3.0, Color(0, 0, 0, 0.35 * color.a))   # backing, for contrast
		_draw_marker(Vector2(marker_x, marker_y), r, kind, fake, color, is_selected)
		if is_selected:
			draw_arc(Vector2(marker_x, marker_y), r + 5.0, 0.0, TAU, 24, COLOR_SELECTION, 1.5, true)
		elif i == _hover_index:
			draw_arc(Vector2(marker_x, marker_y), r + 4.0, 0.0, TAU, 24, Color(1, 1, 1, 0.6), 1.5, true)

	# 5b. Chains: a bracket under the notes of a chain (the enemy stays in range from the first to the last)
	var ci = 0
	while ci < taps.size():
		var chid = str(taps[ci].get("chain", ""))
		if chid == "":
			ci += 1
			continue
		var cj = ci
		while cj + 1 < taps.size() and str(taps[cj + 1].get("chain", "")) == chid:
			cj += 1
		if cj > ci:
			var xa = center_x + (taps[ci].t - current_time) * pixels_per_second
			var xb = center_x + (taps[cj].t - current_time) * pixels_per_second
			if xb >= -20.0 and xa <= w + 20.0:
				var cc = Color(0.5, 0.9, 1.0, 0.8)
				draw_line(Vector2(xa, h - 8.0), Vector2(xb, h - 8.0), cc, 2.0)
				draw_line(Vector2(xa, h - 13.0), Vector2(xa, h - 8.0), cc, 2.0)
				draw_line(Vector2(xb, h - 13.0), Vector2(xb, h - 8.0), cc, 2.0)
		ci = cj + 1

	# 6. Cursor hairline
	var mouse_on_lanes = _mouse.x >= 0.0 and _mouse.y > OV_H
	if mouse_on_lanes:
		draw_line(Vector2(_mouse.x, rb), Vector2(_mouse.x, h), Color(1, 1, 1, 0.14), 1.0)

	# 7. A hint while the chart is empty
	if taps.empty() and f:
		_text_pill(Vector2(center_x, h * (DIR_LANES["up"] + DIR_LANES["side"]) * 0.5 - 10.0),
			"No notes yet. Press an arrow key while the song plays, or pause, scrub and press one to drop it.",
			COLOR_TICK_TEXT, true)

	# 8. Overview strip, playhead cap, and the labels that ride on top
	_draw_overview(w)
	draw_colored_polygon(PoolVector2Array([
		Vector2(center_x - 6.0, OV_H + 1.0), Vector2(center_x + 6.0, OV_H + 1.0), Vector2(center_x, OV_H + 10.0)]),
		Color(1, 1, 1, 0.95))
	if mouse_on_lanes and not _drag_overview and f:
		var mt = max(0.0, current_time + (_mouse.x - center_x) / pixels_per_second)
		_text_pill(Vector2(_mouse.x + 8.0, OV_H + 2.0), "%.3f s" % mt, Color.white)
	if sel_x >= 0.0 and f:
		_text_pill(Vector2(sel_x + 8.0, OV_H + 2.0), "#%d   %.3f s" % [selected_index, taps[selected_index].t], COLOR_SELECTION)

	# 8b. The selection box
	if _marquee_active:
		var mr = _marquee_rect(_mouse)
		draw_rect(mr, Color(COLOR_SELECTION.r, COLOR_SELECTION.g, COLOR_SELECTION.b, 0.12))
		draw_rect(mr, Color(COLOR_SELECTION.r, COLOR_SELECTION.g, COLOR_SELECTION.b, 0.8), false, 1.0)
	if selected_set.size() > 1 and f:
		_text_pill(Vector2(8.0, h - 22.0), "%d notes selected" % selected_set.size(), COLOR_SELECTION)

	# 9. A thin frame, so you can see where the timeline ends
	draw_polyline(PoolVector2Array([Vector2(0.5, 0.5), Vector2(w - 0.5, 0.5), Vector2(w - 0.5, h - 0.5),
		Vector2(0.5, h - 0.5), Vector2(0.5, 0.5)]), Color(1, 1, 1, 0.14), 1.0)


# The whole song in a thin strip: a tick per tap (one row per lane), the part you can currently see, and the playhead.
func _draw_overview(w: float):
	draw_rect(Rect2(0, 0, w, OV_H), Color("0b0c0e"))
	draw_line(Vector2(0, OV_H), Vector2(w, OV_H), COLOR_TICK, 1.0)
	if song_length <= 0.0:
		return
	for p in phrases:
		var ox0 = clamp(float(p["from"]) / song_length, 0.0, 1.0) * w
		var ox1 = clamp(min(float(p["to"]), song_length) / song_length, 0.0, 1.0) * w
		var oc = phrase_colors.get(str(p.get("style", "duel")), Color("9aa3b0"))
		if ox1 > ox0:
			draw_rect(Rect2(ox0, OV_H - 2.0, ox1 - ox0, 2.0), Color(oc.r, oc.g, oc.b, 0.9))
	var rows = {"up": 2.0, "side": 5.0, "down": 8.0}
	for i in range(taps.size()):
		var tap = taps[i]
		var x = clamp(tap.t / song_length, 0.0, 1.0) * w
		if i == selected_index:
			draw_line(Vector2(x, 0), Vector2(x, OV_H), COLOR_SELECTION, 2.0)
		else:
			draw_rect(Rect2(x - 0.5, rows.get(tap.dir, 5.0), 1.5, 3.0), DIR_COLORS.get(tap.dir, Color.white))
	var view = (rect_size.x * 0.5) / pixels_per_second
	var x0 = clamp((current_time - view) / song_length, 0.0, 1.0) * w
	var x1 = clamp((current_time + view) / song_length, 0.0, 1.0) * w
	draw_rect(Rect2(x0, 0, max(2.0, x1 - x0), OV_H), Color(1, 1, 1, 0.14))
	draw_line(Vector2(x0, 0), Vector2(x0, OV_H), Color(1, 1, 1, 0.45), 1.0)
	draw_line(Vector2(max(x0 + 1.0, x1), 0), Vector2(max(x0 + 1.0, x1), OV_H), Color(1, 1, 1, 0.45), 1.0)
	var px = clamp(current_time / song_length, 0.0, 1.0) * w
	draw_line(Vector2(px, 0), Vector2(px, OV_H), Color.white, 2.0)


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


func _make_legend():
	var p = get_parent()
	if p == null or p.get_node_or_null("TimelineLegend") != null:
		return
	var bar = LegendBar.new()
	bar.name = "TimelineLegend"
	p.add_child(bar)
	bar.attach(self)


# The marker key, in its own strip just above the timeline. It is a separate control (not drawn by the
# timeline), so it can never cover the ruler or the lanes. Timeline.gd adds it next to the timeline.
class LegendBar extends Control:
	const W = 456.0
	const H = 24.0
	const GAP = 4.0
	const NAMES = ["either", "parry", "dodge", "feint", "delay", "hold"]
	const STEP = 74.0
	const COL_SHAPE = Color("9aa3b0")
	const COL_TEXT = Color("68707d")
	const COL_DODGE = Color("ff3b3b")
	const COL_BG = Color("141619")
	var target = null
	var box = null

	func attach(tl):
		target = tl
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		tl.connect("item_rect_changed", self, "_follow")
		tl.connect("visibility_changed", self, "_follow")
		_follow()

	# sit just above the timeline's top-right corner
	func _follow():
		if target == null:
			return
		rect_size = Vector2(W, H)
		rect_position = Vector2(target.rect_position.x + target.rect_size.x - W, target.rect_position.y - H - GAP - target.legend_lift)
		visible = target.is_visible_in_tree()
		update()

	func _draw():
		var f = target._f() if target != null else null
		if f == null:
			return
		if box == null:
			box = StyleBoxFlat.new()
			box.bg_color = Color(0.08, 0.09, 0.10, 0.88)
			box.border_color = Color(1, 1, 1, 0.08)
			box.set_border_width_all(1)
			box.set_corner_radius_all(6)
			box.anti_aliasing = true
		draw_style_box(box, Rect2(Vector2.ZERO, rect_size))
		for i in range(NAMES.size()):
			var c = Vector2(14.0 + i * STEP, H * 0.5)
			match NAMES[i]:
				"either":
					_marker(c, 5.0, "either", false, COL_SHAPE)
				"parry":
					_marker(c, 5.0, "parry", false, COL_SHAPE)
				"dodge":
					_marker(c, 5.0, "dodge", false, COL_DODGE)
				"feint":
					_marker(c, 5.0, "either", true, COL_SHAPE)
				"delay":
					draw_rect(Rect2(c.x - 9.0, c.y - 2.0, 14.0, 4.0), Color(COL_SHAPE.r, COL_SHAPE.g, COL_SHAPE.b, 0.5))
				"hold":
					draw_rect(Rect2(c.x - 9.0, c.y - 3.0, 14.0, 6.0), Color(COL_SHAPE.r, COL_SHAPE.g, COL_SHAPE.b, 0.5))
					draw_circle(Vector2(c.x + 5.0, c.y), 4.0, COL_SHAPE)
			draw_string(f, Vector2(c.x + 12.0, c.y + 4.0), NAMES[i], COL_TEXT)

	# the same shapes the timeline draws its notes with
	func _marker(c: Vector2, r: float, kind: String, fake: bool, color: Color):
		if kind == "dodge" and not fake:
			var k = r * 0.9
			draw_line(c + Vector2(-k, -k), c + Vector2(k, k), color, 3.0, true)
			draw_line(c + Vector2(-k, k), c + Vector2(k, -k), color, 3.0, true)
			return
		var pts = PoolVector2Array([Vector2(c.x, c.y - r), Vector2(c.x + r, c.y), Vector2(c.x, c.y + r), Vector2(c.x - r, c.y)])
		var closed = PoolVector2Array(pts)
		closed.append(pts[0])
		if fake:
			draw_polyline(closed, color, 2.0, true)
			return
		draw_colored_polygon(pts, color)
		if kind == "parry":
			var s = r * 0.45
			draw_colored_polygon(PoolVector2Array([Vector2(c.x, c.y - s), Vector2(c.x + s, c.y), Vector2(c.x, c.y + s), Vector2(c.x - s, c.y)]), COL_BG)
		draw_polyline(closed, color.lightened(0.3), 1.5, true)

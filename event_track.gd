extends Control
# The song events as their own lane just above the tap recorder's timeline, so they never fight the notes for a click.
# A circle marks when an event starts, its tail how long it lasts. Click: select. Drag the circle: move. Drag the tail's end:
# resize. Delete: remove. Double click: edit (the E window). Events from osu! kiai sections show faded and locked.

const SongFx = preload("res://song_fx.gd")
const H = 58.0
const ROW = 18.0
const ROWS = 3
const COLORS = {"flash": "ffffff", "background": "7a6cff", "bars": "9aa3b0", "lines": "6ee7ff", "shake": "ff8a5c",
	"zoom": "ffd43b", "text": "8ce99a", "aura": "ff7ad9"}

var target = null          # the Timeline
var recorder = null
var doc = {"events": [], "auto_kiai": true}
var locked = []            # automatic events (kiai)
var selected = null        # the selected event (the dictionary itself)
var _drag = ""             # "move" | "tail"
var _grab = 0.0


func attach(tl, owner_recorder):
	target = tl
	recorder = owner_recorder
	name = "EventTrack"
	focus_mode = Control.FOCUS_CLICK
	rect_clip_content = true
	reload()


func reload():
	var keep = null if selected == null else [float(selected.t), selected.type]
	doc = SongFx.load_file(recorder._path())
	locked = SongFx.kiai_events(recorder._path()) if doc.auto_kiai else []
	selected = null
	for e in doc.events:
		if keep != null and abs(float(e.t) - keep[0]) < 0.005 and e.type == keep[1]:
			selected = e
	update()


func _process(_delta):
	if target == null:
		return
	rect_size = Vector2(target.rect_size.x, H)
	rect_position = target.rect_position - Vector2(0, H + 2.0)
	visible = target.is_visible_in_tree()
	update()


func _x(t):
	return rect_size.x * 0.5 + (t - target.current_time) * target.pixels_per_second


func _t(x):
	return max(0.0, target.current_time + (x - rect_size.x * 0.5) / target.pixels_per_second)


static func length_of(e):
	return float(e.get("dur", SongFx.DEFAULT_DUR[e.type]))


# [[event, row, locked]]: events that overlap stack in rows
func layout():
	var all = []
	for e in doc.events:
		all.append([float(e.t), e, false])
	for e in locked:
		all.append([float(e.t), e, true])
	all.sort_custom(self, "_by_time")
	var ends = []
	for i in range(ROWS):
		ends.append(-1.0e9)
	var out = []
	var narrow = 18.0 / target.pixels_per_second
	for item in all:
		var row = 0
		for r in range(ROWS):
			if ends[r] <= item[0]:
				row = r
				break
			if ends[r] < ends[row]:
				row = r                                   # all busy: the one that frees up first
		ends[row] = item[0] + max(length_of(item[1]), narrow)
		out.append([item[1], row, item[2]])
	return out


func _by_time(a, b):
	return a[0] < b[0]


func _draw():
	if target == null:
		return
	draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.07, 0.08, 0.1, 0.94))
	var f = get_font("font", "Label")
	for item in layout():
		var e = item[0]
		var y = 9.0 + item[1] * ROW
		var x0 = _x(float(e.t))
		var x1 = _x(float(e.t) + length_of(e))
		if x1 < -10.0 or x0 > rect_size.x + 10.0:
			continue
		var col = Color(COLORS[e.type])
		col.a = 0.3 if item[2] else 1.0
		draw_line(Vector2(x0, y), Vector2(x1, y), Color(col.r, col.g, col.b, col.a * 0.55), 4.0)
		draw_line(Vector2(x1, y - 6), Vector2(x1, y + 6), col, 2.0)
		draw_circle(Vector2(x0, y), 7.0, col)
		if e == selected and not item[2]:
			draw_arc(Vector2(x0, y), 9.5, 0.0, TAU, 20, Color(1, 1, 1), 2.0, true)
		draw_string(f, Vector2(x0 + 12.0, y + 4.0), str(e.get("text", "")) if e.type == "text" else e.type, Color(1, 1, 1, col.a * 0.8))
	draw_string(f, Vector2(rect_size.x - 56.0, 12.0), "EVENTS", Color(1, 1, 1, 0.35))


# [event, "move" | "tail"] under the mouse, or []
func pick(pos):
	var found = []
	for item in layout():
		if item[2]:
			continue
		var y = 9.0 + item[1] * ROW
		if abs(pos.y - y) > ROW * 0.5:
			continue
		var x0 = _x(float(item[0].t))
		var x1 = _x(float(item[0].t) + length_of(item[0]))
		if abs(pos.x - x0) <= 9.0:
			found = [item[0], "move"]
		elif abs(pos.x - x1) <= 6.0:
			found = [item[0], "tail"]
		elif pos.x > x0 and pos.x < x1:
			found = [item[0], "move"]
	return found


func _input(event):
	# a click anywhere else hands Delete back to the notes
	if event is InputEventMouseButton and event.pressed and has_focus() and not get_global_rect().has_point(event.position):
		release_focus()
		selected = null


func _gui_input(event):
	if event is InputEventMouseButton:
		if event.button_index == BUTTON_WHEEL_UP or event.button_index == BUTTON_WHEEL_DOWN:
			target._gui_input(event)                       # scroll and zoom exactly as on the timeline
		elif event.button_index == BUTTON_LEFT:
			if event.pressed:
				press(event.position)
				if event.doubleclick and selected != null:
					_drag = ""
					recorder.edit_event(selected)
			else:
				release()
		accept_event()
	elif event is InputEventMouseMotion and _drag != "":
		drag_to(event.position)
		accept_event()
	elif event is InputEventKey and event.pressed and event.scancode in [KEY_DELETE, KEY_BACKSPACE] and selected != null:
		delete_selected()
		accept_event()


func press(pos):
	var hit = pick(pos)
	_drag = ""
	if hit.empty():
		selected = null
		target.emit_signal("seek_requested", _t(pos.x))
	else:
		selected = hit[0]
		_drag = hit[1]
		_grab = _t(pos.x) - float(selected.t)
	update()


func drag_to(pos):
	if _drag == "move":
		selected.t = stepify(max(0.0, _t(pos.x) - _grab), 0.01)
	elif _drag == "tail":
		selected["dur"] = stepify(max(0.05, _t(pos.x) - float(selected.t)), 0.01)
	update()


func release():
	if _drag != "":
		_drag = ""
		_save()


func delete_selected():
	doc.events.erase(selected)
	selected = null
	_save()


func _save():
	if not SongFx.save_file(recorder._path(), doc):
		push_warning("Events NOT saved: " + SongFx.path_for(recorder._path()))
	recorder.events_edited_on_track()

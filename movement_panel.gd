extends PanelContainer
# The recorder's movement settings (key K): change them and watch the preview. See move_director.gd.

const Director = preload("res://move_director.gd")
const SLIDERS = [["energy", "Energy (left end = follow the song)", -0.05, 1.0, 0.05], ["speed", "Speed", 0.25, 3.0, 0.05],
	["busyness", "Busyness", 0.0, 3.0, 0.1], ["distance", "Distance travelled", 0.0, 2.5, 0.05], ["height", "Jump height", 0.0, 2.5, 0.05],
	["jumps", "Jumps", 0.0, 3.0, 0.1], ["taunts", "Taunts", 0.0, 3.0, 0.1], ["settle", "Big moves end before a hit (s)", 0.15, 1.5, 0.05]]

signal changed(settings)

var settings = {}
var chart_path = ""
var controls = {}
var values = {}
var checks = {}
var note
var _loading = false


func setup(path):
	chart_path = path
	var box = VBoxContainer.new()
	var scroll = ScrollContainer.new()
	scroll.rect_min_size = Vector2(330, 0)
	add_child(scroll)
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(box)
	_label(box, "Movement between attacks  (K closes)")
	controls["enabled"] = _check(box, "Moves on", "_on_enabled")
	for s in SLIDERS:
		values[s[0]] = _label(box, s[1])
		var h = HSlider.new()
		h.min_value = s[2]
		h.max_value = s[3]
		h.step = s[4]
		h.focus_mode = Control.FOCUS_NONE            # the arrow keys belong to the recorder
		h.connect("value_changed", self, "_on_slider", [s[0]])
		box.add_child(h)
		controls[s[0]] = h
	_label(box, "Which moves may happen:")
	for n in Director.all_moves(Director.load_settings(chart_path)):
		checks[n] = _check(box, str(n).replace("_", " "), "_on_move", [n])
	_button(box, "Save for this song", "_save_song")
	_button(box, "Save as my default for all songs", "_save_default")
	_button(box, "Back to the built-in settings (not saved)", "_reset")
	note = _label(box, "")
	load_from(Director.load_settings(chart_path))


func _label(box, text):
	var l = Label.new()
	l.text = text
	box.add_child(l)
	return l


func _check(box, text, method, args = []):
	var c = CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.connect("toggled", self, method, args)
	box.add_child(c)
	return c


func _button(box, text, method):
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.connect("pressed", self, method)
	box.add_child(b)


func load_from(s):
	settings = s
	_loading = true
	controls.enabled.pressed = s.enabled
	for row in SLIDERS:
		controls[row[0]].value = float(s[row[0]])
		_caption(row[0])
	for n in checks:
		checks[n].pressed = float(s.moves.get(n, 1.0)) > 0.0
	_loading = false
	emit_signal("changed", settings)


func _caption(key):
	for row in SLIDERS:
		if row[0] == key:
			var v = float(settings[key])
			values[key].text = "%s: %s" % [row[1], "from the song" if key == "energy" and v < 0.0 else "%.2f" % v]


func _emit():
	if not _loading:
		emit_signal("changed", settings)


func _on_enabled(on):
	settings["enabled"] = on
	_emit()


func _on_slider(v, key):
	settings[key] = -1.0 if key == "energy" and v < 0.0 else v
	_caption(key)
	_emit()


func _on_move(on, name):
	if not _loading:
		if on:
			settings.moves.erase(name)
		else:
			settings.moves[name] = 0.0
		_emit()


func _save_song():
	var p = Director.path_for(chart_path)
	note.text = ("Saved %s" % p.get_file()) if Director.save_settings(p, settings) else "Could not write the file"


func _save_default():
	note.text = "Saved as your default" if Director.save_settings(Director.USER_FILE, settings) else "Could not write the file"


func _reset():
	load_from(Director.DEFAULTS.duplicate(true))

extends WindowDialog
# Rebind the fight's four actions, for the keyboard and for a controller. Saved as soon as changed.

const NAMES = {"fight_up": "Parry up", "fight_side": "Parry side", "fight_down": "Parry down", "fight_dodge": "Dodge"}

var buttons = {}             # [action, "key" | "joy"] as text -> Button
var waiting = []             # [action, kind] while listening
var note


func _init():
	window_title = "Controls"
	rect_min_size = Vector2(620, 310)
	var box = VBoxContainer.new()
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.margin_left = 14
	box.margin_top = 14
	box.margin_right = -14
	box.margin_bottom = -14
	add_child(box)
	var grid = GridContainer.new()
	grid.columns = 3
	box.add_child(grid)
	for head in ["", "Keyboard", "Controller"]:
		var h = Label.new()
		h.text = head
		grid.add_child(h)
	for action in GameSettings.ACTIONS:
		var l = Label.new()
		l.text = NAMES[action]
		l.rect_min_size = Vector2(120, 0)
		grid.add_child(l)
		for kind in ["key", "joy"]:
			var cell = HBoxContainer.new()
			grid.add_child(cell)
			var b = Button.new()
			b.rect_min_size = Vector2(190, 30)
			b.clip_text = true
			b.connect("pressed", self, "_listen", [action, kind])
			cell.add_child(b)
			var x = Button.new()
			x.text = "X"
			x.hint_tooltip = "Remove all of these"
			x.connect("pressed", self, "_on_clear", [action, kind])
			cell.add_child(x)
			buttons[action + kind] = b
	note = Label.new()
	note.autowrap = true
	box.add_child(note)
	var reset = Button.new()
	reset.text = "Reset to defaults"
	reset.connect("pressed", self, "_on_reset")
	box.add_child(reset)
	connect("about_to_show", self, "_refresh")


func _refresh():
	waiting = []
	note.text = "Click a box, then press a key or controller button to ADD it. X empties a box. Esc cancels."
	var binds = GameSettings.get_binds()
	for action in GameSettings.ACTIONS:
		buttons[action + "key"].text = GameSettings.bind_name(binds[action], "key")
		buttons[action + "joy"].text = GameSettings.bind_name(binds[action], "joy")


func _listen(action, kind):
	_refresh()
	waiting = [action, kind]
	buttons[action + kind].text = "press..."
	buttons[action + kind].release_focus()


func _input(event):
	if waiting.empty() or not visible:
		return
	var value = -1
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode == KEY_ESCAPE:
			get_tree().set_input_as_handled()
			_refresh()
			return
		if waiting[1] == "key":
			if event.scancode >= KEY_F1 and event.scancode <= KEY_F12:
				note.text = "F keys are used by the game."
				get_tree().set_input_as_handled()
				return
			value = event.scancode
	elif event is InputEventJoypadButton and event.pressed and waiting[1] == "joy":
		value = event.button_index
	if value < 0:
		return
	get_tree().set_input_as_handled()
	GameSettings.add_bind(waiting[0], waiting[1], value)
	_refresh()


func _on_clear(action, kind):
	GameSettings.clear_binds(action, kind)
	_refresh()


func _on_reset():
	for action in GameSettings.ACTIONS:
		GameSettings.set_value("keys", action, GameSettings.DEFAULT_BINDS[action])
	GameSettings.apply_binds()
	_refresh()

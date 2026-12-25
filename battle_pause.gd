class_name BattlePause
extends Node
# The pause menu of a fight. Esc (or the window losing focus) opens it:
#   Resume    counts 3, 2, 1 and only then lets the song go on, so you are never caught off guard
#   Restart   plays the same fight again
#   Calibrate opens the calibration scene
#   Quit      back to the select screen
# Everything is Controls anchored to the screen, so it fits any window size.
#
# Added to the battle by battle.gd:   pauser = BattlePause.new(); pauser.setup(self); add_child(pauser)
# While the menu is open the whole tree is paused and so are the song and the cue track (the song clock follows
# the music, so the fight stops with it). This node keeps running because its pause_mode is PROCESS.

const COUNTDOWN = 3.0
const LAYER = 30

var battle = null
var ui = null                    # the root Control of the overlay
var menu_box = null
var count_label = null
var resume_btn = null
var is_open = false
var counting = false
var count_left = 0.0


func setup(b):
	battle = b
	pause_mode = Node.PAUSE_MODE_PROCESS
	_build()


func _font(size):
	if ResourceLoader.exists("res://Orbitron.ttf"):
		var f = DynamicFont.new()
		f.font_data = load("res://Orbitron.ttf")
		f.size = size
		return f
	return null


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.rect_min_size = Vector2(320, 48)
	var f = _font(20)
	if f != null:
		b.add_font_override("font", f)
	b.connect("pressed", self, method)
	menu_box.add_child(b)
	return b


func _build():
	var layer = CanvasLayer.new()
	layer.layer = LAYER
	add_child(layer)
	ui = Control.new()
	ui.anchor_right = 1.0
	ui.anchor_bottom = 1.0
	ui.visible = false
	layer.add_child(ui)
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	ui.add_child(dim)
	var center = CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	ui.add_child(center)
	menu_box = VBoxContainer.new()
	menu_box.add_constant_override("separation", 12)
	center.add_child(menu_box)
	var title = Label.new()
	title.text = "PAUSED"
	title.align = Label.ALIGN_CENTER
	var tf = _font(40)
	if tf != null:
		title.add_font_override("font", tf)
	menu_box.add_child(title)
	resume_btn = _button("Resume", "_on_resume")
	_button("Restart", "_on_restart")
	_button("Calibrate", "_on_calibrate")
	_button("Quit to menu", "_on_quit")
	count_label = Label.new()
	count_label.align = Label.ALIGN_CENTER
	count_label.visible = false
	var cf = _font(120)
	if cf != null:
		count_label.add_font_override("font", cf)
	center.add_child(count_label)


# true while the menu or the 3-2-1 is on screen
func is_paused():
	return is_open


func open_menu():
	if battle == null or battle.ended or is_open:
		return
	is_open = true
	counting = false
	get_tree().paused = true
	_set_audio(true)
	ui.visible = true
	menu_box.visible = true
	count_label.visible = false
	resume_btn.grab_focus()


func _set_audio(paused):
	if battle.music != null:
		battle.music.stream_paused = paused
	if battle.cue_player != null:
		battle.cue_player.stream_paused = paused


func _on_resume():
	if not is_open or counting:
		return
	counting = true
	count_left = COUNTDOWN
	menu_box.visible = false
	count_label.visible = true
	count_label.text = str(int(COUNTDOWN))


func _process(delta):
	if not counting:
		return
	count_left -= delta
	if count_left <= 0.0:
		_finish()
	else:
		count_label.text = str(int(ceil(count_left)))


func _finish():
	counting = false
	is_open = false
	ui.visible = false
	_set_audio(false)
	get_tree().paused = false


# leaves the pause state before the scene changes, so the next scene does not start paused
func _release():
	counting = false
	is_open = false
	_set_audio(false)
	get_tree().paused = false


func _on_restart():
	_release()
	get_tree().reload_current_scene()


func _on_calibrate():
	_release()
	get_tree().change_scene(battle.CALIBRATION_SCENE)


func _on_quit():
	_release()
	get_tree().change_scene(battle.MENU_SCENE)


func _unhandled_input(event):
	if battle == null or battle.ended:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_ESCAPE:
		get_tree().set_input_as_handled()
		if counting:
			counting = false                     # Esc during the countdown goes back to the menu
			menu_box.visible = true
			count_label.visible = false
			resume_btn.grab_focus()
		elif is_open:
			_on_resume()
		else:
			open_menu()


func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_FOCUS_OUT:
		open_menu()                              # switching to another window pauses the fight

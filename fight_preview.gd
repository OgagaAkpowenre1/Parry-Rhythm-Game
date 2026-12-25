class_name FightPreview
extends WindowDialog
# A small window that plays a sample chart with a fighter, as a perfect player would, so you can see a mapped
# fighter fight without setting any picks. Used by the mapper's "Build and preview fight".
#
#   var p = FightPreview.new(); add_child(p)
#   p.open_with(enemy_pack, player_pack)       two loaded CharacterPacks
#   p.popup_centered()
#
# The sample chart has every direction, dodges, a delayed strike, a hold note and a feint; it loops.

const AREA = Vector2(900, 470)

var stage = null
var area = null
var t = 0.0
var end_t = 1.0
var autoplay_check = null
var time_label = null


func _init():
	window_title = "Preview fight"
	rect_min_size = Vector2(AREA.x + 24, AREA.y + 70)
	resizable = false
	var box = VBoxContainer.new()
	box.margin_left = 10
	box.margin_top = 8
	box.margin_right = AREA.x + 14
	box.margin_bottom = AREA.y + 60
	add_child(box)
	var row = HBoxContainer.new()
	box.add_child(row)
	autoplay_check = CheckBox.new()
	autoplay_check.text = "Autoplay (a perfect player)"
	autoplay_check.pressed = true
	autoplay_check.connect("toggled", self, "_on_autoplay")
	row.add_child(autoplay_check)
	var restart = Button.new()
	restart.text = "Restart"
	restart.connect("pressed", self, "_on_restart")
	row.add_child(restart)
	time_label = Label.new()
	row.add_child(time_label)
	area = Control.new()
	area.rect_min_size = AREA
	area.rect_clip_content = true
	box.add_child(area)


# a chart that shows off a fighter: [time, direction, kind, delay, hold, fake]
static func sample_chart():
	var plan = [
		["up", "either", 0.0, 0.0, false], ["side", "either", 0.0, 0.0, false], ["down", "either", 0.0, 0.0, false],
		["up", "dodge", 0.0, 0.0, false], ["side", "either", 0.5, 0.0, false], ["down", "either", 0.0, 1.4, false],
		["side", "either", 0.0, 0.0, true], ["up", "either", 0.0, 0.0, false], ["down", "dodge", 0.0, 0.0, false],
		["side", "either", 0.0, 1.0, false]]
	var taps = []
	var t = 1.6
	for p in plan:
		taps.append({"t": t, "dir": p[0], "kind": p[1], "fake": p[4], "delay": p[2], "hold": p[3]})
		t += 3.0 if p[3] > 0.0 else 2.0
	return taps


func open_with(enemy_pack, player_pack):
	if stage != null:
		stage.queue_free()
	stage = load("res://fight_stage.gd").new()
	area.add_child(stage)
	stage.setup(Rect2(Vector2.ZERO, AREA), enemy_pack, player_pack)
	stage.z_index = 20                 # the stage asks to sit behind the UI (for the tap recorder); in a window that hides it
	stage.autoplay = autoplay_check.pressed
	var taps = sample_chart()
	stage.set_chart(taps)
	end_t = float(taps[taps.size() - 1]["t"]) + 3.0
	t = 0.0
	stage.show_time(t)


func _on_autoplay(on):
	if stage != null:
		stage.autoplay = on


func _on_restart():
	t = 0.0


func _process(delta):
	if stage == null or not visible:
		return
	t += delta
	if t > end_t:
		t = 0.0
	stage.show_time(t)
	time_label.text = "   %.1f / %.1f s" % [t, end_t]

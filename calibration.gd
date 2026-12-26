extends Node2D
# Audio calibration screen.
#
# Setup: a new scene whose root is a Node2D with this script. Nothing else is needed;
# the label, audio player and flashing circle are all created in code.
# In the Inspector, set "Next Scene" to your battle scene (e.g. res://battle.tscn) so
# the game opens straight into the fight after saving. Leave it empty to just save.
#
# How it works: a click track plays through the SAME audio clock the game uses. The
# player taps SPACE on each click. For every tap we measure
#       expected click time - tap time
# and take the median. That number goes into GameSettings and is added to song_time(),
# so a press that is 50 ms late (audio + input + display lag) is treated as on time.
#
# It can correct delays up to about +/-300 ms (half the click interval). Beyond that a tap
# lines up with the wrong click. It measures audio + input lag, not the screen's lag.
#
# Controls: SPACE start / tap    ENTER save    R retry    ESC leave without saving

export(String, FILE, "*.tscn") var next_scene = ""

const TRACK = "res://sfx/calibration.wav"
const FIRST_CLICK = 2.0     # these three MUST match make_sfx.py
const INTERVAL = 0.6
const CLICKS = 20
const WARMUP = 4            # taps on the first few clicks are ignored
const MIN_TAPS = 8

var music
var label
var state = "intro"        # intro | running | done | failed | saved
var by_click = {}          # click index -> (expected - tap), seconds
var result = 0.0
var spread = 0.0


func _ready():
	if Engine.has_meta("calibration_return"):          # opened from the title: go back there
		next_scene = Engine.get_meta("calibration_return")
		Engine.remove_meta("calibration_return")
	var size = get_viewport_rect().size
	music = AudioStreamPlayer.new()
	music.stream = load(TRACK)
	add_child(music)

	var layer = CanvasLayer.new()                # a Control root: anchors only work under a Control, not under this Node2D
	add_child(layer)
	var ui = Control.new()
	ui.anchor_right = 1.0
	ui.anchor_bottom = 1.0
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	label = Label.new()
	ui.add_child(label)
	label.anchor_left = 0.1                      # anchored, so it follows the window if it is resized
	label.anchor_right = 0.9
	label.anchor_top = 0.55
	label.anchor_bottom = 0.95
	label.align = Label.ALIGN_CENTER
	label.autowrap = true
	_show_intro()


# same formula as the game's song_time(), minus the offset we are trying to find
func raw_time():
	return music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency()


func _show_intro():
	state = "intro"
	label.text = "AUDIO CALIBRATION\n\nTap SPACE exactly on each click. Ignore the first few (warm-up).\n" \
		+ "Current offset: %d ms\n\nPress SPACE to start" % int(round(GameSettings.get_offset() * 1000.0))


func _start():
	by_click.clear()
	state = "running"
	music.play()
	_update_running_label()


func _tap():
	var tap = raw_time()
	var k = int(round((tap - FIRST_CLICK) / INTERVAL))      # nearest click
	if k < WARMUP or k >= CLICKS or by_click.has(k):
		return
	by_click[k] = (FIRST_CLICK + k * INTERVAL) - tap
	_update_running_label()


func _update_running_label():
	label.text = "Tap SPACE on every click\n\n%d / %d taps counted" % [by_click.size(), CLICKS - WARMUP]


func _process(_delta):
	update()                                                # redraw the flash circle
	if state == "running" and not music.playing:
		_finish()


func _finish():
	var ds = by_click.values()
	if ds.size() < MIN_TAPS:
		state = "failed"
		label.text = "Only %d usable taps. Tap SPACE on every click.\n\nR = retry" % ds.size()
		return
	ds.sort()
	result = _median(ds)
	var devs = []
	for d in ds:
		devs.append(abs(d - result))
	devs.sort()
	spread = _median(devs) * 1.4826                         # robust estimate of tap jitter

	var ms = int(round(result * 1000.0))
	var how = "late" if ms < 0 else "early"
	var quality = "inconsistent, consider retrying"
	if spread < 0.02:
		quality = "very consistent"
	elif spread < 0.04:
		quality = "good"
	state = "done"
	label.text = "Your taps were on average %d ms %s.\nOffset to apply: %d ms\n" % [abs(ms), how, ms] \
		+ "Consistency: +/-%d ms (%s)\n\nENTER = save    R = retry" % [int(round(spread * 1000.0)), quality]


func _median(sorted_values):
	var n = sorted_values.size()
	if n == 0:
		return 0.0
	if n % 2 == 1:
		return sorted_values[n / 2]
	return (sorted_values[n / 2 - 1] + sorted_values[n / 2]) / 2.0


func _accept():
	GameSettings.set_offset(result)
	state = "saved"
	label.text = "Saved: %d ms" % int(round(result * 1000.0))
	if next_scene != "":
		get_tree().change_scene(next_scene)


func _leave():
	music.stop()
	if next_scene != "":
		get_tree().change_scene(next_scene)


func _unhandled_input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.scancode:
		KEY_SPACE:
			if state == "intro":
				_start()
			elif state == "running":
				_tap()
		KEY_ENTER, KEY_KP_ENTER:
			if state == "done":
				_accept()
		KEY_R:
			music.stop()
			_show_intro()
		KEY_ESCAPE:
			_leave()


# a circle that flashes on every click (blue = warm-up, gold = counted)
func _draw():
	var size = get_viewport_rect().size
	var c = Vector2(size.x * 0.5, size.y * 0.32)
	var alpha = 0.12
	var col = Color(0.4, 0.8, 1.0)
	if state == "running":
		var t = raw_time()
		var k = int(floor((t - FIRST_CLICK) / INTERVAL))
		if k >= 0 and k < CLICKS:
			var since = t - (FIRST_CLICK + k * INTERVAL)
			if since < 0.15:
				alpha = 1.0 - (since / 0.15) * 0.85
			if k >= WARMUP:
				col = Color(1.0, 0.82, 0.25)
	draw_circle(c, 60.0, Color(col.r, col.g, col.b, alpha))
	draw_arc(c, 64.0, 0.0, TAU, 48, Color(1, 1, 1, 0.5), 2.0)

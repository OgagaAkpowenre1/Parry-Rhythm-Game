extends Node
# Tap recorder + chart editor.
#
# Scene: Node (this script) with children
#   Music (AudioStreamPlayer)
#   UI/InfoLabel (Label)        optional
#   UI/Timeline                 optional; needs signals seek_requested(time) and tap_selected(index)
#                               and properties taps, current_time, selected_index
# Assign your audio to "Song" in the Inspector.
#
# RECORDING (while the song plays; arrows are matched by key code, so modifiers work)
#   Up / Down / Right arrow : record an up / down / side attack ("either": parry or dodge)
#   Shift + arrow           : parry-only attack
#   Ctrl + arrow            : dodge-only attack (direction only sets the pose)
#   Alt + arrow             : feint (winds up, then pulls back; pressing on it gets you hit)
#
# EDITING (select a tap by clicking it on the timeline)
#   Delete          remove the selected tap
#   1 / 2 / 3 / 4   make the selected tap: either / parry-only / dodge-only / feint
#   H               cycle the selected tap's delayed-strike hold: 0, 0.3, 0.45, 0.6 s
#   [  and  ]       nudge the selected tap earlier / later by 10 ms (hold Shift: 1 ms)
#   Backspace       remove the selected tap, or undo the most recently recorded one
#
# TRANSPORT
#   Space play/pause    R restart    Enter save now (also autosaves after every change)
#   Taps can also be placed while PAUSED: scrub, then press an arrow to drop one right there.

export(AudioStream) var song
export var latency_offset = 0.0         # extra seconds on top of the saved calibration
export var use_saved_calibration = true # use the same offset the game uses (see calibration.gd)
export var chart_file = "chart.json"    # saved in user://  (Project > Open User Data Folder)
export var load_existing = true         # continue editing the saved chart if there is one
export var autosave = true              # save after every change (a .bak of the old file is kept)
export(AudioStream) var tick_sound      # optional click when a tap is recorded

const NUDGE = 0.010
const HOLD_STEPS = [0.0, 0.3, 0.45, 0.6]

var keys = {KEY_UP: "up", KEY_DOWN: "down", KEY_RIGHT: "side"}

var taps: Array = []            # {"t", "dir", "kind", "fake", "hold"}, kept sorted by t
var undo_stack: Array = []      # taps in the order they were recorded, newest last
var selected_tap_index: int = -1
var is_playing: bool = false
var paused_time: float = 0.0
var calibration: float = 0.0
var backed_up: bool = false
var counts_text: String = ""
var tick = null

onready var music = $Music
onready var label: Label = get_node_or_null("UI/InfoLabel")
onready var timeline = get_node_or_null("UI/Timeline")


func _ready():
	# 1. Sanity check: ensure a stream is assigned
	if song == null:
		push_error("NO SONG ASSIGNED! Please drag an audio file into the 'Song' export property.")
		if label:
			label.text = "ERROR: No audio stream assigned to 'Song' in Inspector!"
		return

	music.stream = song
	music.bus = "Master"

	# If using AudioStreamPlayer2D, disable attenuation
	if music is AudioStreamPlayer2D:
		music.position = get_viewport().size * 0.5
		music.max_distance = 1000000.0
		music.attenuation = 0.0

	music.connect("finished", self, "_on_song_finished")

	if timeline:
		timeline.connect("seek_requested", self, "_on_seek_requested")
		timeline.connect("tap_selected", self, "_on_tap_selected")

	# Stamp taps with the same clock the game uses, so a chart recorded here lines up in play.
	calibration = GameSettings.get_offset() if use_saved_calibration else 0.0

	if tick_sound:
		tick = AudioStreamPlayer.new()
		tick.stream = tick_sound
		add_child(tick)

	if load_existing:
		_load()

	_seek_to(0.0)
	_sync_timeline()
	_recount()
	_update_ui()


func _process(_delta):
	if is_playing:
		if not music.playing:
			# Stream ended or failed to start
			is_playing = false
			_update_ui()
			return

		# Keep paused_time locked to the actual hardware playback position
		paused_time = music.get_playback_position()
		if timeline:
			timeline.current_time = song_time()
		_update_ui()


# Use this for timestamping taps (compensates for hardware/mixing delay + saved calibration)
func song_time() -> float:
	if not is_playing:
		return paused_time
	var pos = music.get_playback_position()
	var latency = AudioServer.get_output_latency()
	var mix = AudioServer.get_time_since_last_mix()
	return max(0.0, pos + mix - latency + calibration + latency_offset)


# ---- transport -----------------------------------------------------------------

func _toggle_play_pause():
	if song == null:
		return

	if is_playing:
		# Save the exact track position, NOT the latency-offset song_time()
		paused_time = music.get_playback_position()
		music.stop()
		is_playing = false
	else:
		music.play(max(0.0, paused_time))
		is_playing = true
	_update_ui()


func _restart():
	is_playing = false
	music.stop()
	_seek_to(0.0)


func _seek_to(target_time: float):
	paused_time = max(0.0, target_time)
	if is_playing:
		music.play(paused_time)
	if timeline:
		timeline.current_time = paused_time
	_update_ui()


func _on_seek_requested(target_time: float):
	_seek_to(target_time)


func _on_tap_selected(index: int):
	selected_tap_index = index
	if timeline:
		timeline.selected_index = index
	_update_ui()


func _on_song_finished():
	is_playing = false
	_seek_to(0.0)


# ---- input ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent):
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	var handled = true
	match event.scancode:
		KEY_SPACE:
			_toggle_play_pause()
		KEY_R:
			_restart()
		KEY_DELETE:
			_delete_selected()
		KEY_BACKSPACE:
			if selected_tap_index >= 0:
				_delete_selected()
			else:
				_undo_last()
		KEY_ENTER, KEY_KP_ENTER:
			_save(false)
		KEY_1:
			_set_selected_kind("either", false)
		KEY_2:
			_set_selected_kind("parry", false)
		KEY_3:
			_set_selected_kind("dodge", false)
		KEY_4:
			_set_selected_kind("either", true)
		KEY_H:
			_cycle_hold()
		KEY_BRACKETLEFT:
			_nudge(-(0.001 if event.shift else NUDGE))
		KEY_BRACKETRIGHT:
			_nudge(0.001 if event.shift else NUDGE)
		_:
			if keys.has(event.scancode):
				var kind = "either"
				var fake = false
				if event.shift:
					kind = "parry"
				elif event.control:
					kind = "dodge"
				elif event.alt:
					fake = true
				_record_tap(keys[event.scancode], kind, fake)
			else:
				handled = false
	if handled:
		get_tree().set_input_as_handled()


# ---- editing --------------------------------------------------------------------

func _record_tap(dir: String, kind: String, fake: bool):
	var current_t = stepify(song_time(), 0.001)
	var new_tap = {"t": current_t, "dir": dir, "kind": kind, "fake": fake, "hold": 0.0}

	var inserted = false
	for i in range(taps.size()):
		if taps[i].t > current_t:
			taps.insert(i, new_tap)
			inserted = true
			break
	if not inserted:
		taps.append(new_tap)
	undo_stack.append(new_tap)

	if tick:
		tick.play()
	_changed()


func _delete_selected():
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	taps.remove(selected_tap_index)
	selected_tap_index = -1
	_changed()


# Removes the most recently RECORDED tap, wherever it sits in time (even after scrubbing).
func _undo_last():
	while undo_stack.size() > 0:
		var tap = undo_stack.pop_back()
		var idx = _index_of(tap)
		if idx != -1:
			taps.remove(idx)
			_changed()
			return


func _set_selected_kind(kind: String, fake: bool):
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	tap.kind = kind
	tap.fake = fake
	if fake:
		tap.hold = 0.0          # a feint can't also be a delayed strike
	_changed()


func _cycle_hold():
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	var step = 0
	for i in range(HOLD_STEPS.size()):
		if abs(HOLD_STEPS[i] - tap.hold) < 0.001:
			step = i
	tap.hold = HOLD_STEPS[(step + 1) % HOLD_STEPS.size()]
	if tap.hold > 0.0:
		tap.fake = false
	_changed()


func _nudge(delta: float):
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	tap.t = max(0.0, stepify(tap.t + delta, 0.001))
	taps.sort_custom(self, "_cmp_tap")
	selected_tap_index = _index_of(tap)
	_changed()


func _cmp_tap(a, b):
	return a.t < b.t


# index of this exact tap (matched on every field), or -1
func _index_of(tap) -> int:
	for i in range(taps.size()):
		var o = taps[i]
		if o.t == tap.t and o.dir == tap.dir and o.kind == tap.kind \
				and o.fake == tap.fake and o.hold == tap.hold:
			return i
	return -1


func _changed():
	_sync_timeline()
	_recount()
	_update_ui()
	if autosave:
		_save(true)


func _sync_timeline():
	if timeline:
		timeline.taps = taps
		timeline.selected_index = selected_tap_index


# ---- UI ---------------------------------------------------------------------------

func _recount():
	var either = 0
	var parry = 0
	var dodge = 0
	var feints = 0
	var holds = 0
	for t in taps:
		if t.fake:
			feints += 1
		elif t.kind == "parry":
			parry += 1
		elif t.kind == "dodge":
			dodge += 1
		else:
			either += 1
		if t.hold > 0.0:
			holds += 1
	counts_text = "either %d / parry %d / dodge %d / feint %d / delayed %d" % [either, parry, dodge, feints, holds]


func _update_ui():
	if not label:
		return
	var status = "PLAYING" if is_playing else "PAUSED"
	var t = song_time()
	var mins = int(t) / 60
	var secs = int(t) % 60
	var ms = int((t - int(t)) * 1000)

	var sel_info = ""
	if selected_tap_index != -1 and selected_tap_index < taps.size():
		var sel = taps[selected_tap_index]
		var what = "feint" if sel.fake else sel.kind
		sel_info = "\nSelected #%d: %.3fs, %s, %s, hold %.2f" % [selected_tap_index, sel.t, sel.dir, what, sel.hold]

	label.text = ("[%s] %02d:%02d.%03d | %d taps (%s)%s\n"
		+ "[Space] play/pause  [R] restart  [Enter] save  [Scroll] zoom  [Click/Drag] scrub/select\n"
		+ "Arrows record: Shift = parry-only, Ctrl = dodge-only, Alt = feint\n"
		+ "Selected: [Del] remove  [1-4] either/parry/dodge/feint  [H] hold  [ [ / ] ] nudge  |  [Backspace] undo") % [
		status, mins, secs, ms, taps.size(), counts_text, sel_info
	]


# ---- saving / loading ------------------------------------------------------------

func _path() -> String:
	return "user://" + chart_file


func _load():
	var f = File.new()
	if not f.file_exists(_path()):
		return
	taps = []
	for a in ChartLoader.load_json(_path()):
		taps.append({
			"t": float(a.get("t", 0.0)),
			"dir": a.get("dir", "side"),
			"kind": a.get("kind", "either"),
			"fake": a.get("fake", false),
			"hold": float(a.get("hold", 0.0)),
		})
	taps.sort_custom(self, "_cmp_tap")
	print("Loaded %d taps from %s" % [taps.size(), ProjectSettings.globalize_path(_path())])


func _save(quiet: bool = false):
	var d = Directory.new()
	if not backed_up and d.file_exists(_path()):
		d.copy(_path(), _path() + ".bak")      # keep the previous version once per session
	backed_up = true

	var f = File.new()
	if f.open(_path(), File.WRITE) != OK:
		push_error("Could not write " + _path())
		return
	f.store_string(JSON.print({"attacks": taps}, "\t"))
	f.close()
	if quiet:
		return
	print("Saved %d taps to %s" % [taps.size(), ProjectSettings.globalize_path(_path())])
	print("Paste into battle.gd if you prefer:")
	for a in taps:
		print('\t{"t": %.3f, "dir": "%s", "kind": "%s", "fake": %s, "hold": %.2f},' % [
			a.t, a.dir, a.kind, str(a.fake).to_lower(), a.hold])

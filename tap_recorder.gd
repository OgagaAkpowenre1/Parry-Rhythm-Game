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
#   Up / Down / Right   with a tap selected and the song PAUSED (or looping with L): turn it
#                   into an up / down / side attack. Shift / Ctrl / Alt also make it parry-only /
#                   dodge-only / a feint, exactly as they do when recording. (While the song plays
#                   normally the arrows still record new taps, so selecting something never gets
#                   in the way of recording.)
#   Esc             deselect (clicking empty timeline space does too)
#   Delete          remove the selected tap
#   1 / 2 / 3 / 4   make the selected tap: either / parry-only / dodge-only / feint
#   D               cycle the selected tap's DELAY (a delayed strike): 0, 0.3, 0.45, 0.6 s
#   H               turn the selected tap into a HOLD NOTE, or back into a normal tap
#   -  and  =       shorten / lengthen the selected hold note by 50 ms (Shift 10 ms, Ctrl 250 ms)
#   Drag a hold note's round TAIL NODE on the timeline to set its length with the mouse.
#   Recording: HOLD an arrow key to record a hold note directly. Its length is how long you
#   hold it (anything under about a third of a second is just a normal tap).
#   [  and  ]       nudge the selected tap earlier / later by 10 ms (hold Shift: 1 ms)
#   Backspace       remove the selected tap, or undo the most recently recorded one
#
# LIVE PREVIEW (a small stage above the timeline shows the fight playing out as you chart)
#   A     toggle autoplay: a perfect player parries / dodges every attack, so you also see the
#         enemy's reactions. Off: you see the attacks coming at an idle player.
#   V     show / hide the preview
#   L     loop around the selected tap while playing, to tune one moment over and over
#   The label warns when a wind-up was squeezed, a delay trimmed, or a hold runs too close to
#   the next attack.
#
# CUE SOUNDS (audio_cues.gd): while you play, you hear what the game's player will hear: two
# lead-in ticks then the contact sound, pitch = direction, sound = kind, a sustained tone for a
# hold note. C turns them on / off. They are rebuilt whenever the chart changes (while paused, or
# the next time you press play / seek), so you hear your edits from the next playback on.
#
# MOVING AROUND (everything stays in sync with the preview)
#   Click / drag empty timeline   scrub          Middle-drag anywhere   scrub
#   Overview bar (top strip)      click / drag to jump anywhere in the song
#   Mouse wheel                   scroll the timeline (Shift = fine). Ctrl + wheel = zoom
#   ,  and  .                     step back / forward 0.1 s   (Shift 0.01 s, Ctrl 1 s)
#   PageUp / PageDown             jump to the previous / next tap and select it
#   Home / End                    start / end of the song
#   Zoom in all the way for ~0.5 ms per pixel when placing something precisely.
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

# live fight preview (needs fight_kit.gd, fight_stage.gd and silhouette_tint.shader)
export var preview_enabled = true
# the characters' data packages (character.json), the same ones the game uses
export(String, FILE, "*.json") var enemy_pack_path = "res://characters/gunman/character.json"
export(String, FILE, "*.json") var player_pack_path = "res://characters/swordsman/character.json"
export var preview_pos = Vector2(0, 100)              # top-left of the preview area, in pixels
export var preview_size = Vector2(0, 0)               # (0, 0) = full width, down to half the screen

const NUDGE = 0.010
const LOOP_BEFORE = 2.5       # seconds before the selected tap that looping restarts at
const LOOP_AFTER = 1.5        # seconds after it that looping wraps around
const CUE_VOLUME_DB = -6.0
const CUE_REBAKE_IDLE_MS = 400   # while paused, rebuild the cue track this long after the last edit
const SEEK_THROTTLE_MS = 60   # while playing, restart the audio at most this often when dragging
const DELAY_STEPS = [0.0, 0.3, 0.45, 0.6]
const DEFAULT_HOLD = 1.0      # length a tap gets when you turn it into a hold note
const MIN_HOLD = 0.25
const HOLD_FROM_KEY = 0.35    # holding an arrow key at least this long records a hold note
const HOLD_ADJUST = 0.05      # step for the - and = keys
const HOLD_WARN_GAP = 0.6     # warn when a hold ends less than this long before the next attack

var keys = {KEY_UP: "up", KEY_DOWN: "down", KEY_RIGHT: "side"}

var taps: Array = []            # {"t", "dir", "kind", "fake", "delay", "hold"}, kept sorted by t
var held_taps = {}              # arrow key code -> the tap it recorded, while still held down
var undo_stack: Array = []      # taps in the order they were recorded, newest last
var selected_tap_index: int = -1
var is_playing: bool = false
var paused_time: float = 0.0
var calibration: float = 0.0
var backed_up: bool = false
var counts_text: String = ""
var tick = null
var stage = null
var enemy_pack = null          # CharacterPack: the enemy's moves (the preview and the cues use it)
var player_pack = null
var cue_player = null
var cue_baker = null           # keeps the synthesized sounds between rebuilds, so rebuilding is fast
var cues_on = true
var cue_dirty = true           # the chart changed since the cue track was last built
var cue_dirty_at = 0
var _pending_play = -1.0      # audio position waiting to be played (rate-limited seeks while playing)
var _last_play_ms = 0
var loop_on = false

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
		timeline.connect("hold_resize_requested", self, "_on_hold_resize")
		timeline.song_length = song.get_length()

	# Stamp taps with the same clock the game uses, so a chart recorded here lines up in play.
	calibration = GameSettings.get_offset() if use_saved_calibration else 0.0

	if tick_sound:
		tick = AudioStreamPlayer.new()
		tick.stream = tick_sound
		add_child(tick)

	if load_existing:
		_load()

	enemy_pack = CharacterPack.new()
	player_pack = CharacterPack.new()
	if not enemy_pack.load_from(enemy_pack_path):
		push_error("Enemy character: " + enemy_pack.error)
		enemy_pack = null
	if not player_pack.load_from(player_pack_path):
		push_error("Player character: " + player_pack.error)
		player_pack = null

	if preview_enabled and enemy_pack != null and player_pack != null:
		var vs = get_viewport().size
		var area = preview_size
		if area.x <= 0.0 or area.y <= 0.0:
			area = Vector2(vs.x - preview_pos.x, max(150.0, vs.y * 0.5 - preview_pos.y))
		stage = load("res://fight_stage.gd").new()
		add_child(stage)
		stage.setup(Rect2(preview_pos, area), enemy_pack, player_pack)

	cues_on = GameSettings.get_cues()
	cue_baker = AudioCues.new()
	cue_player = AudioStreamPlayer.new()
	cue_player.volume_db = CUE_VOLUME_DB
	add_child(cue_player)

	_seek_to(0.0)
	_sync_timeline()
	_recount()
	_update_ui()


func _process(_delta):
	if cue_dirty and cues_on and cue_player and not is_playing \
			and OS.get_ticks_msec() - cue_dirty_at > CUE_REBAKE_IDLE_MS:
		_rebake_cues()

	if stage:
		stage.show_time(song_time())       # also while paused / scrubbing

	if loop_on and is_playing and selected_tap_index >= 0 and selected_tap_index < taps.size():
		var sel_t = taps[selected_tap_index].t
		if song_time() > sel_t + LOOP_AFTER:
			_seek_to(max(0.0, sel_t - LOOP_BEFORE))

	# Dragging the timeline while playing would restart the audio on every mouse movement,
	# which stutters. Restart it at most every SEEK_THROTTLE_MS, always landing on the latest spot.
	if _pending_play >= 0.0 and OS.get_ticks_msec() - _last_play_ms >= SEEK_THROTTLE_MS:
		_audio_play(_pending_play)
		_pending_play = -1.0
		_last_play_ms = OS.get_ticks_msec()

	if is_playing:
		if not music.playing:
			# Stream ended or failed to start
			is_playing = false
			_update_ui()
			return

		# Keep paused_time locked to the actual hardware playback position
		if _pending_play < 0.0:
			paused_time = music.get_playback_position()
			if timeline:
				timeline.current_time = song_time()
		_update_ui()


# Use this for timestamping taps (compensates for hardware/mixing delay + saved calibration)
# paused_time is a position in the AUDIO. song_time() is chart time = audio + calibration, which is
# what the game compares attacks against. They differ by _offset(), so convert in both directions;
# otherwise the playhead jumps by that amount whenever you pause, and taps placed while paused
# land that much off.
func _offset() -> float:
	return calibration + latency_offset


func song_time() -> float:
	if not is_playing or _pending_play >= 0.0:
		return max(0.0, paused_time + _offset())
	var pos = music.get_playback_position()
	var latency = AudioServer.get_output_latency()
	var mix = AudioServer.get_time_since_last_mix()
	return max(0.0, pos + mix - latency + calibration + latency_offset)


# ---- transport -----------------------------------------------------------------

func _toggle_play_pause():
	if song == null:
		return

	if is_playing:
		# Save the audio position you were actually hearing (position + time since the last mix
		# - output latency), so resuming continues from exactly where you paused.
		if _pending_play < 0.0:
			paused_time = max(0.0, music.get_playback_position() \
				+ AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
		_pending_play = -1.0
		_audio_stop()
		is_playing = false
	else:
		_audio_play(max(0.0, paused_time))
		_last_play_ms = OS.get_ticks_msec()
		is_playing = true
	_update_ui()


func _restart():
	is_playing = false
	_pending_play = -1.0
	_audio_stop()
	_seek_to(0.0)


# target_time is chart time (what the timeline and the taps use)
func _seek_to(target_time: float):
	var length = song.get_length() if song else 0.0
	if length > 0.0:
		target_time = min(target_time, length + _offset() - 0.05)
	paused_time = max(0.0, target_time - _offset())
	if is_playing:
		_pending_play = paused_time          # applied, rate-limited, in _process
	if timeline:
		timeline.current_time = max(0.0, target_time)
	_update_ui()


func _on_seek_requested(target_time: float):
	_seek_to(target_time)


func _on_tap_selected(index: int):
	selected_tap_index = index
	if timeline:
		timeline.selected_index = index
	_update_ui()


# In Godot 3 an AudioStreamPlayer also emits "finished" when stop() is called, so pausing used
# to land here and reset the song to 0. Only treat it as the end of the song if we really were
# at the end.
func _on_song_finished():
	var length = song.get_length() if song else 0.0
	if length > 0.0 and paused_time < length - 0.3:
		return
	is_playing = false
	_pending_play = -1.0
	if cue_player:
		cue_player.stop()
	_seek_to(0.0)


# ---- input ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent):
	if event is InputEventKey and not event.pressed:
		_on_key_released(event)
		return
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
		KEY_ESCAPE:
			_deselect()
		KEY_1:
			_set_selected_kind("either", false)
		KEY_2:
			_set_selected_kind("parry", false)
		KEY_3:
			_set_selected_kind("dodge", false)
		KEY_4:
			_set_selected_kind("either", true)
		KEY_D:
			_cycle_delay()
		KEY_H:
			_toggle_hold()
		KEY_MINUS, KEY_KP_SUBTRACT:
			_adjust_hold(-HOLD_ADJUST * _hold_step_mult(event))
		KEY_EQUAL, KEY_KP_ADD:
			_adjust_hold(HOLD_ADJUST * _hold_step_mult(event))
		KEY_COMMA:
			_step(-_step_size(event))
		KEY_PERIOD:
			_step(_step_size(event))
		KEY_PAGEUP:
			_jump_tap(-1)
		KEY_PAGEDOWN:
			_jump_tap(1)
		KEY_HOME:
			_seek_to(0.0)
		KEY_END:
			_seek_to(song.get_length() + _offset())
		KEY_A:
			if stage:
				stage.autoplay = not stage.autoplay
			_update_ui()
		KEY_V:
			if stage:
				stage.visible = not stage.visible
		KEY_L:
			loop_on = not loop_on
			_update_ui()
		KEY_C:
			cues_on = not cues_on
			GameSettings.set_cues(cues_on)
			if cue_player and is_playing:
				if cues_on:
					if cue_dirty:
						_rebake_cues()
					cue_player.play(max(0.0, music.get_playback_position()))
				else:
					cue_player.stop()
			_update_ui()
		KEY_BRACKETLEFT:
			_nudge(-(0.001 if event.shift else NUDGE))
		KEY_BRACKETRIGHT:
			_nudge(0.001 if event.shift else NUDGE)
		_:
			if keys.has(event.scancode):
				if _arrows_edit_selection():
					_set_selected_direction(keys[event.scancode], event)
				else:
					var kind = "either"
					var fake = false
					if event.shift:
						kind = "parry"
					elif event.control:
						kind = "dodge"
					elif event.alt:
						fake = true
					held_taps[event.scancode] = _record_tap(keys[event.scancode], kind, fake)
			else:
				handled = false
	if handled:
		get_tree().set_input_as_handled()


# ---- audio: the song and its cue track always start and stop together ---------------------

# Builds the cue track from the chart as it is now. Needs the laid-out chart (MoveKit.prepare),
# which the preview stage already keeps; without a preview it is laid out here.
func _rebake_cues():
	cue_dirty = false
	if cue_player == null or song == null or enemy_pack == null:
		return
	var cfg = stage.cfg if stage else MoveKit.default_cfg(enemy_pack, 0.0)
	var entries = stage.entries if stage else MoveKit.prepare(taps, enemy_pack, cfg)
	cue_player.stream = cue_baker.bake(entries, cfg, song.get_length())


func _audio_play(pos: float):
	if cues_on and cue_player:
		if cue_dirty:
			_rebake_cues()                     # pick up edits made since the last playback
		cue_player.play(pos)
	music.play(pos)


func _audio_stop():
	music.stop()
	if cue_player:
		cue_player.stop()


# ---- moving around --------------------------------------------------------------

func _step_size(event) -> float:
	if event.control:
		return 1.0
	if event.shift:
		return 0.01
	return 0.1


func _step(delta: float):
	_seek_to(song_time() + delta)


# select and jump to the previous (-1) / next (+1) tap, relative to the playhead
func _jump_tap(direction: int):
	if taps.empty():
		return
	var now = song_time()
	var idx = -1
	if direction < 0:
		for i in range(taps.size() - 1, -1, -1):
			if taps[i].t < now - 0.002:
				idx = i
				break
	else:
		for i in range(taps.size()):
			if taps[i].t > now + 0.002:
				idx = i
				break
	if idx == -1:
		return
	selected_tap_index = idx
	if timeline:
		timeline.selected_index = idx
	_seek_to(taps[idx].t)


# ---- editing --------------------------------------------------------------------

func _record_tap(dir: String, kind: String, fake: bool):
	var current_t = stepify(song_time(), 0.001)
	var new_tap = {"t": current_t, "dir": dir, "kind": kind, "fake": fake, "delay": 0.0, "hold": 0.0}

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
	return new_tap


# Releasing an arrow key that recorded a tap: if it was held long enough, the tap becomes a hold
# note as long as you held it.
func _on_key_released(event):
	if not held_taps.has(event.scancode):
		return
	var tap = held_taps[event.scancode]
	held_taps.erase(event.scancode)
	if not is_playing or tap.fake or _index_of(tap) == -1:
		return
	var length = song_time() - tap.t
	if length >= HOLD_FROM_KEY:
		tap.hold = max(MIN_HOLD, stepify(length, 0.01))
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


# With a tap selected, the arrow keys EDIT it instead of recording: while the song is paused, or
# while looping around the selection (L). While it plays normally they record, as always.
func _arrows_edit_selection() -> bool:
	return selected_tap_index >= 0 and selected_tap_index < taps.size() and (not is_playing or loop_on)


# turn the selected tap into an attack in another direction (keeping its timing, delay and hold)
func _set_selected_direction(dir: String, event):
	var tap = taps[selected_tap_index]
	tap.dir = dir
	if event.shift:
		tap.kind = "parry"
		tap.fake = false
	elif event.control:
		tap.kind = "dodge"
		tap.fake = false
	elif event.alt:
		tap.fake = true
		tap.delay = 0.0
		tap.hold = 0.0
	_changed()


func _deselect():
	selected_tap_index = -1
	if timeline:
		timeline.selected_index = -1
	_update_ui()


func _set_selected_kind(kind: String, fake: bool):
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	tap.kind = kind
	tap.fake = fake
	if fake:
		tap.delay = 0.0         # a feint can't also be a delayed strike or a hold note
		tap.hold = 0.0
	_changed()


func _cycle_delay():
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	var step = 0
	for i in range(DELAY_STEPS.size()):
		if abs(DELAY_STEPS[i] - tap.delay) < 0.001:
			step = i
	tap.delay = DELAY_STEPS[(step + 1) % DELAY_STEPS.size()]
	if tap.delay > 0.0:
		tap.fake = false
	_changed()


# normal tap <-> hold note
func _toggle_hold():
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	if tap.hold > 0.0:
		tap.hold = 0.0
	else:
		tap.hold = DEFAULT_HOLD
		tap.fake = false
	_changed()


func _hold_step_mult(event) -> float:
	if event.control:
		return 5.0
	if event.shift:
		return 0.2
	return 1.0


# shorten / lengthen the selected hold note (it must already be one)
func _adjust_hold(delta: float):
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var tap = taps[selected_tap_index]
	if tap.hold <= 0.0:
		return
	tap.hold = max(MIN_HOLD, stepify(tap.hold + delta, 0.01))
	_changed()


# the timeline's tail node was dragged
func _on_hold_resize(index: int, length: float):
	if index < 0 or index >= taps.size() or taps[index].hold <= 0.0:
		return
	selected_tap_index = index
	taps[index].hold = max(MIN_HOLD, stepify(length, 0.01))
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
				and o.fake == tap.fake and o.delay == tap.delay and o.hold == tap.hold:
			return i
	return -1


func _changed():
	_sync_timeline()
	_recount()
	_update_ui()
	if autosave:
		_save(true)


func _sync_timeline():
	cue_dirty = true
	cue_dirty_at = OS.get_ticks_msec()
	if timeline:
		timeline.taps = taps
	if stage:
		stage.set_chart(taps)
	if timeline:
		timeline.selected_index = selected_tap_index


# ---- UI ---------------------------------------------------------------------------

func _recount():
	var either = 0
	var parry = 0
	var dodge = 0
	var feints = 0
	var delays = 0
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
		if t.delay > 0.0:
			delays += 1
		if t.hold > 0.0:
			holds += 1
	counts_text = "either %d / parry %d / dodge %d / feint %d / delay %d / hold %d" % [
		either, parry, dodge, feints, delays, holds]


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
		sel_info = "\nSelected #%d: %.3fs, %s, %s, delay %.2f, hold %.2f" % [
			selected_tap_index, sel.t, sel.dir, what, sel.delay, sel.hold]
		if stage and selected_tap_index < stage.entries.size():
			var en = stage.entries[selected_tap_index]
			if en.tele < stage.cfg.telegraph - 0.001:
				sel_info += "   [wind-up squeezed to %.2fs: too close to the previous attack]" % en.tele
			if en.delay < en.delay_chart - 0.001:
				sel_info += "   [delay trimmed to %.2fs: not enough room]" % en.delay
		if sel.hold > 0.0 and selected_tap_index + 1 < taps.size():
			var room = taps[selected_tap_index + 1].t - (sel.t + sel.hold)
			if room < HOLD_WARN_GAP:
				sel_info += "   [hold ends only %.2fs before the next attack: too tight]" % room
		if _arrows_edit_selection():
			sel_info += "   [arrow keys change its direction]"
		else:
			sel_info += "   [pause or press L, then the arrow keys change its direction]"

	label.text = ("[%s] %02d:%02d.%03d | %d taps (%s)%s\n"
		+ "[Space] play/pause  [R] restart  [Enter] save  [Click/Drag] scrub/select\n"
		+ "Arrows record (HOLD one down for a hold note): Shift = parry-only, Ctrl = dodge-only, Alt = feint\n"
		+ "Selected: [Del] remove  [1-4] either/parry/dodge/feint  [D] delay  [H] hold  [-/=] hold length  [ [ / ] ] nudge  [Arrows] direction (paused/loop)  [Esc] deselect  |  [Backspace] undo\n"
		+ "Move: [, .] step 0.1s (Shift 0.01, Ctrl 1)  [PgUp/PgDn] prev/next tap  [Home/End]  [Wheel] scroll, Ctrl+wheel zoom  [top strip] jump") % [
		status, mins, secs, ms, taps.size(), counts_text, sel_info
	]
	label.text += "\nCues: [C] cue sounds %s  (ticks count in, pitch = direction, sound = kind, tone = hold)" % (
		"on" if cues_on else "off")
	if stage:
		label.text += "\nPreview: [A] autoplay %s   [V] show/hide   [L] loop around selected %s" % [
			"on" if stage.autoplay else "off", "on" if loop_on else "off"]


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
			"delay": float(a.get("delay", 0.0)),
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
	f.store_string(JSON.print({"version": 2, "attacks": taps}, "\t"))
	f.close()
	if quiet:
		return
	print("Saved %d taps to %s" % [taps.size(), ProjectSettings.globalize_path(_path())])
	print("Paste into battle.gd if you prefer:")
	for a in taps:
		print('\t{"t": %.3f, "dir": "%s", "kind": "%s", "fake": %s, "delay": %.2f, "hold": %.2f},' % [
			a.t, a.dir, a.kind, str(a.fake).to_lower(), a.delay, a.hold])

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
#   M               cycle the selected tap's MOVE: which of the enemy's attacks in that direction it uses (the first is the default)
#   N               cycle the selected tap's RESPONSE: which animation the player answers it with (the first is the default)
#   I               show / hide the NOTE WINDOW: pick the move and the response from lists, and spread variety over the whole chart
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
export var modern_ui = true             # the styled HUD + F1 shortcut sheet; false = the original text readout
export(Font) var ui_font                # optional: a font (e.g. a DynamicFont) for the HUD and the shortcut sheet

# live fight preview (needs fight_kit.gd, fight_stage.gd and silhouette_tint.shader)
export var preview_enabled = true
# the characters' data packages (character.json), the same ones the game uses
export(String, FILE, "*.json") var enemy_pack_path = "res://characters/aoko/character.json"
export(String, FILE, "*.json") var player_pack_path = "res://characters/miyako/character.json"
export var preview_pos = Vector2(0, 100)              # top-left of the preview area, in pixels
export var preview_size = Vector2(0, 0)               # (0, 0) = full width, down to just above the timeline
export var preview_bottom_gap = 36.0                  # space left between the preview and the timeline (room for the marker key); only when preview_size is 0, 0
export var timeline_bottom_margin = 16.0              # lifts the timeline off the bottom edge of the window so you can see where it ends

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

# combos the enemy carries (the mapper's Combos): J stamps one at the playhead, as notes or as a CHAIN. Y chains, Shift+Y unchains.
var combo_menu = null
const EventsPanel = preload("res://events_panel.gd")
const EventTrack = preload("res://event_track.gd")
var event_track = null            # the events' own lane above the timeline
var events_panel = null           # E: song events

var keys = {KEY_UP: "up", KEY_DOWN: "down", KEY_RIGHT: "side"}

var taps: Array = []            # {"t", "dir", "kind", "fake", "delay", "hold"}, kept sorted by t
var held_taps = {}              # arrow key code -> the tap it recorded, while still held down
var undo_stack: Array = []      # taps in the order they were recorded, newest last
var selected_tap_index: int = -1
var is_playing: bool = false
var paused_time: float = 0.0
var calibration: float = 0.0
var backed_up: bool = false
var direction_backed_up: bool = false

# phrases (phrase_kit.gd): runs of notes that share a staging style. Detected automatically until you edit them (P / ; / '), then they are
# yours and saved next to the chart as <chart>.direction.json.
var pcfg = {}
var phrases = []
var phrases_auto = true

# several notes can be selected at once (drag a box over them; Ctrl+click adds or removes one; Ctrl+A takes them all). selected_tap_index stays the
# "main" one (what the single-note panel and the note window show); selected_set holds the indices of all of them.
var selected_set = []
var counts_text: String = ""
var tick = null
var stage = null
var movement_panel = null
var inspector_was_open = true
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
var inspector = null            # the note window (recorder_inspector.gd), once the scene is up
var flash_text = ""             # a short message under the help text (e.g. why M did nothing)
var flash_until = 0
var _variety_undo = null         # VarietyKit.snapshot taken before the last mix / clear

onready var music = $Music
onready var label: Label = get_node_or_null("UI/InfoLabel")
onready var timeline = get_node_or_null("UI/Timeline")


var chart_override = ""     # set by the song picker: the chart file inside a song folder


func _ready():
	pcfg = PhraseKit.load_config()
	if Engine.has_meta("recorder_chart"):
		chart_override = Engine.get_meta("recorder_chart")
		song = SongLibrary.load_audio(SongLibrary.audio_for(chart_override))
	var fin = get_node_or_null("Nav/Row/Finished")
	if fin:
		fin.visible = chart_override != ""
		fin.set_pressed_no_signal(chart_override != "" and SongLibrary.is_finished(chart_override))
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
		timeline.connect("taps_selected", self, "_on_taps_selected")
		timeline.connect("tap_toggled", self, "_on_tap_toggled")
		timeline.connect("phrase_boundary_dragged", self, "_on_phrase_boundary")
		timeline.connect("hold_resize_requested", self, "_on_hold_resize")
		timeline.song_length = song.get_length()
		if timeline_bottom_margin != 0.0:
			timeline.margin_top -= timeline_bottom_margin
			timeline.margin_bottom -= timeline_bottom_margin
		if ui_font != null:
			timeline.set("ui_font", ui_font)      # the timeline's labels use the same font

	# Stamp taps with the same clock the game uses, so a chart recorded here lines up in play.
	calibration = GameSettings.get_offset() if use_saved_calibration else 0.0

	if tick_sound:
		tick = AudioStreamPlayer.new()
		tick.stream = tick_sound
		add_child(tick)

	if load_existing:
		_load()
		_load_phrases()

	# the fighters chosen on the song picker (else the last fight's, else the exported paths)
	enemy_pack_path = GameSettings.get_pick("rec_enemy", GameSettings.get_pick("enemy", enemy_pack_path))
	player_pack_path = GameSettings.get_pick("rec_player", GameSettings.get_pick("player", player_pack_path))
	enemy_pack = CharacterPack.new()
	player_pack = CharacterPack.new()
	if not enemy_pack.load_from(enemy_pack_path):
		push_error("Enemy character: " + enemy_pack.error)
		enemy_pack = null
	if not player_pack.load_from(player_pack_path):
		push_error("Player character: " + player_pack.error)
		player_pack = null

	if preview_enabled and enemy_pack != null and player_pack != null:
		var vs = get_viewport().get_visible_rect().size      # canvas size: what the UI is laid out in (the window size can differ when the window is stretched)
		var area = preview_size
		if area.x <= 0.0 or area.y <= 0.0:
			# fill everything between the HUD and the timeline
			var floor_y = vs.y - 168.0 - (EventTrack.H + 2.0)
			if timeline != null and timeline.get_global_rect().position.y > preview_pos.y + 150.0:
				floor_y = timeline.get_global_rect().position.y - (EventTrack.H + 2.0)
			area = Vector2(vs.x - preview_pos.x, max(150.0, floor_y - preview_bottom_gap - preview_pos.y))
		stage = load("res://fight_stage.gd").new()
		add_child(stage)
		stage.setup(Rect2(preview_pos, area), enemy_pack, player_pack)

	var ui_host = get_node_or_null("UI")
	if modern_ui:
		_build_hud(ui_host if ui_host != null else self)
	inspector = load("res://recorder_inspector.gd").new()
	(ui_host if ui_host != null else self).add_child(inspector)
	inspector.setup(self)

	cues_on = GameSettings.get_cues()
	cue_baker = AudioCues.new()
	cue_player = AudioStreamPlayer.new()
	cue_player.volume_db = CUE_VOLUME_DB
	add_child(cue_player)

	if stage:
		movement_panel = load("res://movement_panel.gd").new()
		(ui_host if ui_host != null else self).add_child(movement_panel)
		movement_panel.connect("changed", self, "_on_movement")
		movement_panel.setup(_path())
		stage.set_events(_path())
		var vs2 = get_viewport().get_visible_rect().size
		movement_panel.rect_position = Vector2(vs2.x - 370, 60)
		movement_panel.rect_size = Vector2(360, max(300.0, vs2.y - 240))
		movement_panel.visible = false

	if timeline:
		event_track = EventTrack.new()
		timeline.get_parent().add_child(event_track)
		event_track.attach(timeline, self)
		timeline.legend_lift = EventTrack.H + 2.0

	_seek_to(0.0)
	_sync_timeline()
	_recount()
	_update_ui()


func _process(_delta):
	_hud_tick()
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
	selected_set = [index] if index >= 0 else []
	_push_selection()
	_update_ui()


# a box was dragged over these notes (add: Shift / Ctrl was held, so they join what is selected)
func _on_taps_selected(indices, add):
	var set = selected_set.duplicate() if add else []
	for i in indices:
		if i >= 0 and i < taps.size() and not set.has(i):
			set.append(i)
	set.sort()
	selected_set = set
	selected_tap_index = set[set.size() - 1] if not set.empty() else -1
	_push_selection()
	_update_ui()


# Ctrl / Shift + click on a note
func _on_tap_toggled(index: int):
	if index < 0 or index >= taps.size():
		return
	if selected_set.has(index):
		selected_set.erase(index)
	else:
		selected_set.append(index)
	selected_set.sort()
	selected_tap_index = index if selected_set.has(index) else (selected_set[selected_set.size() - 1] if not selected_set.empty() else -1)
	_push_selection()
	_update_ui()


func _select_all():
	selected_set = []
	for i in range(taps.size()):
		selected_set.append(i)
	selected_tap_index = taps.size() - 1 if not taps.empty() else -1
	_push_selection()
	_flash("%d NOTES SELECTED" % taps.size())
	_update_ui()


func _push_selection():
	if timeline:
		timeline.selected_index = selected_tap_index
		timeline.selected_set = selected_set


# the notes an edit applies to: every selected note (just the main one when only one is selected), as indices in time order
func _targets() -> Array:
	var out = []
	for i in selected_set:
		if i >= 0 and i < taps.size() and not out.has(i):
			out.append(i)
	if out.empty() and _valid_selection():
		out.append(selected_tap_index)
	out.sort()
	return out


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
	if events_panel != null and events_panel.visible:          # its keys are its own: Delete must not remove notes
		return

	var handled = true
	match event.scancode:
		KEY_SPACE:
			_toggle_play_pause()
		KEY_R:
			_restart()
		KEY_K:
			if movement_panel:
				movement_panel.visible = not movement_panel.visible
				if movement_panel.visible:                       # it takes the note window's place
					inspector_was_open = inspector.visible
					inspector.visible = false
					movement_panel.raise()
				else:
					inspector.visible = inspector_was_open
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
			if help_panel != null and help_panel.visible:
				help_panel.visible = false
			else:
				_deselect()
		KEY_F1:
			_toggle_help()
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
		KEY_I:
			if inspector:
				inspector.visible = not inspector.visible
		KEY_M:
			_cycle_move()
		KEY_N:
			_cycle_response()
		KEY_H:
			_toggle_hold()
		KEY_P:
			if event.shift:
				_redetect_phrases()
			else:
				_cycle_phrase()
		KEY_SEMICOLON:
			_split_phrase()
		KEY_APOSTROPHE:
			_join_phrase()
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
			if event.control:
				_select_all()
			else:
				if stage:
					stage.autoplay = not stage.autoplay
				_update_ui()
		KEY_V:
			if stage:
				stage.visible = not stage.visible
		KEY_L:
			loop_on = not loop_on
			_update_ui()
		KEY_J:
			_open_combo_menu()
		KEY_E:
			_open_events()
		KEY_Y:
			if event.shift:
				_unchain_selected()
			else:
				_chain_selected()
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
var cue_thread = Thread.new()


# Building the cue track takes a while on long, busy charts, so it happens on a thread. Edits made
# meanwhile set cue_dirty again and are picked up by the next rebuild.
func _rebake_cues():
	if cue_player == null or song == null or enemy_pack == null or cue_thread.is_active():
		return
	cue_dirty = false
	var cfg = stage.cfg if stage else MoveKit.default_cfg(enemy_pack, 0.0)
	var entries = stage.entries if stage else MoveKit.prepare(taps, enemy_pack, cfg)
	cue_thread.start(self, "_bake_job", [entries.duplicate(true), cfg.duplicate(true), song.get_length()])


func _bake_job(args):
	var stream = cue_baker.bake(args[0], args[1], args[2])
	call_deferred("_bake_done")
	return stream


func _bake_done():
	if not cue_thread.is_active():
		return
	cue_player.stream = cue_thread.wait_to_finish()
	if is_playing and cues_on:
		cue_player.play(max(0.0, music.get_playback_position()))


func _exit_tree():
	if cue_thread.is_active():
		cue_thread.wait_to_finish()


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
	var idx = _targets()
	if idx.empty():
		return
	idx.invert()                                  # from the last, so the indices stay right as they go
	for i in idx:
		taps.remove(i)
	selected_tap_index = -1
	selected_set = []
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
	for i in _targets():
		var tap = taps[i]
		tap.dir = dir
		tap.erase("move")        # a move belongs to a direction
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
	selected_set = []
	_push_selection()
	_update_ui()


func _set_selected_kind(kind: String, fake: bool):
	var idx = _targets()
	if idx.empty():
		return
	for i in idx:
		var tap = taps[i]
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
	var next = DELAY_STEPS[(step + 1) % DELAY_STEPS.size()]
	for i in _targets():                          # the main note's next value, given to every selected note
		taps[i].delay = next
		if next > 0.0:
			taps[i].fake = false
	_changed()


# Which move the selected tap uses: steps through the enemy's attacks in its direction. The first is the default,
# and it is stored as "no move" so that a chart stays valid when the default changes.
func _cycle_move():
	if selected_tap_index < 0 or selected_tap_index >= taps.size() or enemy_pack == null:
		return
	var tap = taps[selected_tap_index]
	var ids = enemy_pack.moves_by_dir.get(tap.dir, [])
	if ids.size() < 2:
		_flash("M: the enemy has only %d %s attack mapped, so there is nothing to choose. Map more in the mapper." % [ids.size(), tap.dir])
		return                                          # nothing to choose between
	var at = ids.find(str(tap.get("move", "")))
	var next = ids[(max(at, 0) + 1) % ids.size()]
	if next == ids[0]:
		tap.erase("move")
	else:
		tap["move"] = next
	_changed()


# Which animation the player answers the selected tap with: steps through the variants of the pose it triggers.
func _cycle_response():
	if selected_tap_index < 0 or selected_tap_index >= taps.size() or player_pack == null:
		return
	var tap = taps[selected_tap_index]
	var slot = ("dodge_" if tap.kind == "dodge" else "strike_") + tap.dir
	var names = [""] + player_pack.variant_names.get(slot, [])
	if names.size() < 2:
		_flash("N: the player has one answer for %s. Add variants of that pose in the mapper." % slot)
		return
	var at = names.find(str(tap.get("response", "")))
	var next = names[(max(at, 0) + 1) % names.size()]
	if next == "":
		tap.erase("response")
	else:
		tap["response"] = next
	_changed()


# ---- choosing a note's move / response directly (the note window and the keys share these) ----------------------

# a short message shown under the help text for a few seconds
func _flash(msg):
	flash_text = msg
	flash_until = OS.get_ticks_msec() + 5000
	_update_ui()


# the enemy's attacks for a direction, the default first ([] without a character)
func move_options(dir):
	if enemy_pack == null:
		return []
	return enemy_pack.moves_by_dir.get(dir, [])


# the player's answers to this note: "" (the default) then the variant names of the pose it triggers
func response_options(tap):
	if player_pack == null:
		return [""]
	return [""] + player_pack.variant_names.get(VarietyKit.group_of(tap, "response"), [])


func _valid_selection():
	return selected_tap_index >= 0 and selected_tap_index < taps.size()


func set_selected_move(id):
	if not _valid_selection():
		return
	var tap = taps[selected_tap_index]
	var ids = move_options(tap.dir)
	if ids.empty() or not (id in ids):
		return
	if id == ids[0]:
		tap.erase("move")
	else:
		tap["move"] = id
	_changed()


func set_selected_response(name):
	if not _valid_selection():
		return
	var tap = taps[selected_tap_index]
	var names = response_options(tap)
	if not (name in names):
		return
	if name == "":
		tap.erase("response")
	else:
		tap["response"] = name
	_changed()


func set_selected_kind(kind):
	if kind == "feint":
		_set_selected_kind("either", true)
	else:
		_set_selected_kind(kind, false)


func set_selected_delay(v):
	if not _valid_selection():
		return
	var tap = taps[selected_tap_index]
	tap.delay = float(v)
	if tap.delay > 0.0:
		tap.fake = false
	_changed()


# {group: [choices]} for VarietyKit: the enemy's attacks per direction, or the player's answers per pose slot
func _variety_options(key):
	var out = {}
	if key == "move":
		for dir in ["up", "down", "side"]:
			out[dir] = move_options(dir)
	elif player_pack != null:
		for slot in ["up", "down", "side"]:
			for prefix in ["strike_", "dodge_"]:
				out[prefix + slot] = [""] + player_pack.variant_names.get(prefix + slot, [])
	return out


# Spread attacks ("move") or answers ("response") over the chart, "cycle" or "shuffle". Returns how many notes were set.
func mix_variety(key, mode, overwrite = false):
	var snap = VarietyKit.snapshot(taps)
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	var n = VarietyKit.assign(taps, key, _variety_options(key), mode, overwrite, rng)
	if n > 0:
		_variety_undo = snap
		_changed()
	return n


func clear_variety(key):
	var snap = VarietyKit.snapshot(taps)
	var n = VarietyKit.clear(taps, key)
	if n > 0:
		_variety_undo = snap
		_changed()
	return n


func undo_variety():
	if _variety_undo == null or not VarietyKit.restore(taps, _variety_undo):
		return false
	_variety_undo = null
	_changed()
	return true


# one line per kind of choice: what exists and how the chart uses it (shown in the note window)
func variety_summary():
	var lines = []
	for key in ["move", "response"]:
		var opts = _variety_options(key)
		var sp = VarietyKit.spread(taps, key, opts)
		var names = sp.keys()
		names.sort()
		var parts = []
		for nm in names:
			parts.append("%s x%d" % [nm, sp[nm]])
		lines.append(("Enemy attacks in the chart: " if key == "move" else "Player answers in the chart: ") + (PoolStringArray(parts).join(", ") if not parts.empty() else "nothing to choose between yet"))
	return PoolStringArray(lines).join("\n")


# normal tap <-> hold note
func _toggle_hold():
	if selected_tap_index < 0 or selected_tap_index >= taps.size():
		return
	var make = taps[selected_tap_index].hold <= 0.0      # the main note decides: all become hold notes, or all become taps
	for i in _targets():
		if make:
			taps[i].hold = DEFAULT_HOLD
			taps[i].fake = false
		else:
			taps[i].hold = 0.0
	_changed()


func _hold_step_mult(event) -> float:
	if event.control:
		return 5.0
	if event.shift:
		return 0.2
	return 1.0


# shorten / lengthen the selected hold note (it must already be one)
func _adjust_hold(delta: float):
	var any = false
	for i in _targets():
		if taps[i].hold > 0.0:
			taps[i].hold = max(MIN_HOLD, stepify(taps[i].hold + delta, 0.01))
			any = true
	if any:
		_changed()


# the timeline's tail node was dragged
func _on_hold_resize(index: int, length: float):
	if index < 0 or index >= taps.size() or taps[index].hold <= 0.0:
		return
	selected_tap_index = index
	taps[index].hold = max(MIN_HOLD, stepify(length, 0.01))
	_changed()


func _nudge(delta: float):
	var idx = _targets()
	if idx.empty():
		return
	var chosen = []
	for i in idx:
		chosen.append(taps[i])
	var main = taps[selected_tap_index] if _valid_selection() else chosen[chosen.size() - 1]
	for tap in chosen:
		tap.t = max(0.0, stepify(tap.t + delta, 0.001))
	taps.sort_custom(self, "_cmp_tap")
	selected_set = []
	for tap in chosen:
		var k = _index_of(tap)
		if k != -1 and not selected_set.has(k):
			selected_set.append(k)
	selected_set.sort()
	selected_tap_index = _index_of(main)
	_changed()


func _cmp_tap(a, b):
	return a.t < b.t


# index of this exact tap (matched on every field), or -1
func _index_of(tap) -> int:
	for i in range(taps.size()):
		var o = taps[i]
		if o.t == tap.t and o.dir == tap.dir and o.kind == tap.kind \
				and o.fake == tap.fake and o.delay == tap.delay and o.hold == tap.hold \
				and o.get("move", "") == tap.get("move", "") and o.get("response", "") == tap.get("response", ""):
			return i
	return -1


func _on_movement(settings):
	if stage:
		stage.set_movement(settings)


func _changed():
	_sync_timeline()
	_recount()
	_update_ui()
	if autosave:
		_save(true)


func _sync_timeline():
	cue_dirty = true
	cue_dirty_at = OS.get_ticks_msec()
	if phrases_auto or phrases.empty():
		phrases = PhraseKit.detect(taps, pcfg) if pcfg.enabled else [{"from": 0.0, "to": PhraseKit.END, "style": "duel"}]
	if timeline:
		timeline.taps = taps
		timeline.phrases = phrases
		timeline.phrase_colors = _phrase_colors()
	if stage:
		stage.set_chart(PhraseKit.tagged(taps, phrases) if pcfg.enabled else taps)
	var kept = []
	for i in selected_set:
		if i >= 0 and i < taps.size():
			kept.append(i)
	selected_set = kept
	if selected_tap_index >= 0 and not selected_set.has(selected_tap_index) and selected_tap_index < taps.size():
		selected_set.append(selected_tap_index)
		selected_set.sort()
	_push_selection()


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
	counts = {"either": either, "parry": parry, "dodge": dodge, "feint": feints, "delay": delays, "hold": holds}
	counts_text = "either %d / parry %d / dodge %d / feint %d / delay %d / hold %d" % [
		either, parry, dodge, feints, delays, holds]


func _update_ui():
	if inspector:
		inspector.refresh()
	if hud != null:
		_update_hud()
		return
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
		var mids = move_options(sel.dir)
		if mids.size() > 1:
			sel_info += ", move %s%s" % [sel.get("move", mids[0]), "" if sel.has("move") else " (default)"]
		if response_options(sel).size() > 1:
			sel_info += ", answer %s" % sel.get("response", "default")
		if stage and selected_tap_index < stage.entries.size():
			var en = stage.entries[selected_tap_index]
			if en.tele < en.get("tele_want", stage.cfg.telegraph) - 0.001:
				sel_info += "   [wind-up squeezed to %.2fs: too close to the previous attack]" % en.tele
			if not stage.cfg.get("instant", false) and en.delay < en.delay_chart - 0.001:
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
		+ "Selected: [Del] remove  [1-4] either/parry/dodge/feint  [D] delay  [M] move  [N] response  [H] hold  [-/=] hold length  [ [ / ] ] nudge  [Arrows] direction (paused/loop)  [Esc] deselect  |  [Backspace] undo\n"
		+ "Move: [, .] step 0.1s (Shift 0.01, Ctrl 1)  [PgUp/PgDn] prev/next tap  [Home/End]  [Wheel] scroll, Ctrl+wheel zoom  [top strip] jump") % [
		status, mins, secs, ms, taps.size(), counts_text, sel_info
	]
	label.text += "\n[I] note window: choose a note's attack and answer from lists, spread variety over the chart"
	if flash_text != "" and OS.get_ticks_msec() < flash_until:
		label.text += "\n>> " + flash_text
	label.text += "\nCues: [C] cue sounds %s  (ticks count in, pitch = direction, sound = kind, tone = hold)" % (
		"on" if cues_on else "off")
	if stage:
		label.text += "\nPreview: [A] autoplay %s   [V] show/hide   [L] loop around selected %s" % [
			"on" if stage.autoplay else "off", "on" if loop_on else "off"]


# ---- styled HUD (modern_ui) --------------------------------------------------------
# Everything below is presentation only. It reads the recorder's state and draws it; it never
# changes a tap. Set modern_ui = false to get the original text readout back.

const HUD_HEIGHT = 92.0
const UI_BG = Color(0.07, 0.085, 0.115, 0.93)
const UI_EDGE = Color(1, 1, 1, 0.10)
const UI_TEXT = Color(0.90, 0.93, 0.98)
const UI_DIM = Color(0.55, 0.60, 0.70)
const UI_FAINT = Color(1, 1, 1, 0.05)
const UI_ACCENT = Color(0.40, 0.80, 1.0)
const UI_GOOD = Color(0.40, 0.88, 0.58)
const UI_WARN = Color(1.0, 0.78, 0.32)
const UI_PILL = Color(0.24, 0.28, 0.37)
# one colour per kind of note (change these to match your timeline's colours)
const COL_EITHER = Color(0.62, 0.75, 0.96)
const COL_PARRY = Color(1.0, 0.62, 0.26)
const COL_DODGE = Color(1.0, 0.23, 0.23)          # same red as the timeline's dodge X
# the timeline colours a note by its direction (the kind is its shape), so the HUD does too
const DIR_COL = {"up": Color(0.30, 0.65, 1.0), "down": Color(1.0, 0.42, 0.42), "side": Color(0.32, 0.81, 0.40)}
const COL_FEINT = Color(0.80, 0.52, 0.95)
const COL_DELAY = Color(1.0, 0.85, 0.36)
const COL_HOLD = Color(0.46, 0.90, 0.52)

var hud = null
var hud_time = null
var hud_total = null
var hud_sel = null
var help_panel = null
var toast = null
var toast_label = null
var counts = {}
var last_saved_at = 0
var _hud_host = null
var _hud_items = {}
var _hud_cache = {}
var _hud_saved_shown = false


func _box(bg: Color, radius: int) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb


func _add_chip(parent, key: String, text: String, fg: Color, bg: Color):
	var pc = PanelContainer.new()
	var sb = _box(bg, 10)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_stylebox_override("panel", sb)
	var l = Label.new()
	l.text = text
	l.add_color_override("font_color", fg)
	pc.add_child(l)
	parent.add_child(pc)
	_hud_items[key] = {"panel": pc, "label": l, "sb": sb}


func _chip_set(key: String, text: String, fg: Color, bg: Color):
	if not _hud_items.has(key):
		return
	var sig = text + fg.to_html() + bg.to_html()
	if _hud_cache.get(key, "") == sig:
		return
	_hud_cache[key] = sig
	var it = _hud_items[key]
	it.label.text = text
	it.label.add_color_override("font_color", fg)
	it.sb.bg_color = bg


func _toggle_chip(key: String, title: String, on: bool):
	if on:
		_chip_set(key, title + " on", Color(0.04, 0.12, 0.17), UI_ACCENT)
	else:
		_chip_set(key, title + " off", UI_DIM, UI_FAINT)


func _count_chip(key: String, text: String, col: Color, lit: bool):
	if lit:
		_chip_set(key, text, col.lightened(0.1), Color(col.r * 0.28, col.g * 0.28, col.b * 0.28, 1.0))
	else:
		_chip_set(key, text, UI_DIM, UI_FAINT)


func _set_text(lbl, s: String):
	if lbl.text != s:
		lbl.text = s


func _fmt_time(t: float) -> String:
	return "%02d:%02d.%03d" % [int(t) / 60, int(t) % 60, int((t - int(t)) * 1000)]


func _ignore_mouse(n):
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse(c)


func _spacer(parent):
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(sp)


func _build_hud(host):
	_hud_host = host
	hud = PanelContainer.new()
	hud.name = "HUD"
	hud.anchor_right = 1.0
	hud.margin_left = 8
	hud.margin_top = 8
	hud.margin_right = -8
	hud.margin_bottom = 8 + HUD_HEIGHT
	var sb = _box(UI_BG, 10)
	sb.border_color = UI_EDGE
	sb.set_border_width_all(1)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_size = 6
	sb.shadow_color = Color(0, 0, 0, 0.35)
	hud.add_stylebox_override("panel", sb)
	if ui_font != null:
		var th = Theme.new()
		th.default_font = ui_font
		hud.theme = th

	var row = HBoxContainer.new()
	row.add_constant_override("separation", 14)
	hud.add_child(row)

	# left: transport + counts
	var left = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	left.alignment = BoxContainer.ALIGN_CENTER
	left.add_constant_override("separation", 8)
	row.add_child(left)

	var r1 = HBoxContainer.new()
	r1.add_constant_override("separation", 8)
	left.add_child(r1)
	_add_chip(r1, "state", "PAUSED", UI_TEXT, UI_PILL)
	hud_time = Label.new()
	hud_time.text = "00:00.000"
	hud_time.rect_min_size = Vector2(80, 0)
	hud_time.add_color_override("font_color", UI_TEXT)
	r1.add_child(hud_time)
	hud_total = Label.new()
	hud_total.text = "/ 00:00.000"
	hud_total.add_color_override("font_color", UI_DIM)
	r1.add_child(hud_total)
	_spacer(r1)
	_add_chip(r1, "cues", "CUES on", UI_DIM, UI_FAINT)
	_add_chip(r1, "auto", "AUTOPLAY off", UI_DIM, UI_FAINT)
	_add_chip(r1, "loop", "LOOP off", UI_DIM, UI_FAINT)
	_add_chip(r1, "save", "AUTOSAVE", UI_DIM, UI_FAINT)
	if stage == null:
		_hud_items["auto"].panel.visible = false

	var r2 = HBoxContainer.new()
	r2.add_constant_override("separation", 6)
	left.add_child(r2)
	_add_chip(r2, "total", "0 notes", UI_TEXT, UI_PILL)
	for k in ["either", "parry", "dodge", "feint", "delay", "hold"]:
		_add_chip(r2, k, k + " 0", UI_DIM, UI_FAINT)

	# divider
	var div = ColorRect.new()
	div.color = UI_EDGE
	div.rect_min_size = Vector2(1, 0)
	row.add_child(div)

	# right: the selected note
	hud_sel = RichTextLabel.new()
	hud_sel.bbcode_enabled = true
	hud_sel.scroll_active = false
	hud_sel.rect_clip_content = true
	hud_sel.add_color_override("default_color", UI_TEXT)
	hud_sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_sel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hud_sel.rect_min_size = Vector2(260, 0)
	row.add_child(hud_sel)

	host.add_child(hud)

	# a short message under the bar (why M did nothing, etc.)
	toast = PanelContainer.new()
	toast.name = "Toast"
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.margin_left = -260
	toast.margin_right = 260
	toast.margin_top = 8 + HUD_HEIGHT + 8
	toast.margin_bottom = toast.margin_top + 36
	var tsb = _box(Color(0.16, 0.12, 0.05, 0.96), 8)
	tsb.border_color = UI_WARN
	tsb.set_border_width_all(1)
	tsb.content_margin_left = 12
	tsb.content_margin_right = 12
	tsb.content_margin_top = 6
	tsb.content_margin_bottom = 6
	toast.add_stylebox_override("panel", tsb)
	toast_label = Label.new()
	toast_label.autowrap = true
	toast_label.rect_min_size = Vector2(480, 0)
	toast_label.add_color_override("font_color", UI_WARN)
	toast.add_child(toast_label)
	toast.visible = false
	if ui_font != null:
		toast.theme = hud.theme
	host.add_child(toast)

	_ignore_mouse(hud)
	_ignore_mouse(toast)
	if label:
		label.visible = false          # the old text readout is replaced by the HUD


# the one-line-per-fact readout of the selected note, as BBCode for hud_sel
func _selection_bbcode() -> String:
	var accent = UI_ACCENT.to_html(false)
	var txt = UI_TEXT.to_html(false)
	var dim = UI_DIM.to_html(false)
	var warn = UI_WARN.to_html(false)
	if not _valid_selection():
		return ("[color=#%s]No note selected[/color]\n"
			+ "[color=#%s]Click one on the timeline, or jump with PgUp / PgDn.[/color]\n"
			+ "[color=#%s]Arrow keys record new notes while the song plays.[/color]\n"
			+ "[color=#%s]F1 shortcuts  |  I note window[/color]") % [txt, dim, dim, dim]

	if selected_set.size() > 1:
		return _multi_bbcode()
	var sel = taps[selected_tap_index]
	var kind_col = COL_EITHER
	var kind_name = "EITHER"
	if sel.fake:
		kind_col = COL_FEINT
		kind_name = "FEINT"
	elif sel.kind == "parry":
		kind_col = COL_PARRY
		kind_name = "PARRY-ONLY"
	elif sel.kind == "dodge":
		kind_col = COL_DODGE
		kind_name = "DODGE-ONLY"

	var l1 = "[color=#%s]NOTE #%d[/color]  [color=#%s]%.3f s[/color]  [color=#%s]%s[/color]  [color=#%s]%s[/color]" % [
		accent, selected_tap_index, txt, sel.t, DIR_COL.get(sel.dir, UI_TEXT).to_html(false), str(sel.dir).to_upper(), kind_col.to_html(false), kind_name]
	if sel.delay > 0.0:
		l1 += "  [color=#%s]delay %.2f s[/color]" % [COL_DELAY.to_html(false), sel.delay]
	if sel.hold > 0.0:
		l1 += "  [color=#%s]hold %.2f s[/color]" % [COL_HOLD.to_html(false), sel.hold]
	var lines = [l1]

	var picks = []
	var mids = move_options(sel.dir)
	if mids.size() > 1:
		picks.append("move %s%s" % [sel.get("move", mids[0]), "" if sel.has("move") else " (default)"])
	if response_options(sel).size() > 1:
		picks.append("answer %s" % sel.get("response", "default"))
	if not picks.empty():
		lines.append("[color=#%s]%s[/color]" % [dim, PoolStringArray(picks).join("   ")])

	var warns = []
	if stage and selected_tap_index < stage.entries.size():
		var en = stage.entries[selected_tap_index]
		if en.tele < en.get("tele_want", stage.cfg.telegraph) - 0.001:
			warns.append("wind-up squeezed to %.2f s (too close to the previous attack)" % en.tele)
		if not stage.cfg.get("instant", false) and en.delay < en.delay_chart - 0.001:
			warns.append("delay trimmed to %.2f s (not enough room)" % en.delay)
	if sel.hold > 0.0 and selected_tap_index + 1 < taps.size():
		var room = taps[selected_tap_index + 1].t - (sel.t + sel.hold)
		if room < HOLD_WARN_GAP:
			warns.append("hold ends only %.2f s before the next attack (too tight)" % room)
	if not warns.empty():
		lines.append("[color=#%s]! %s[/color]" % [warn, PoolStringArray(warns).join("  ! ")])

	var chain_id = str(sel.get("chain", ""))
	if chain_id != "":
		var n_ch = 0
		var k_ch = 0
		for tp in taps:
			if str(tp.get("chain", "")) == chain_id:
				n_ch += 1
				if tp.t <= sel.t:
					k_ch += 1
		lines.append("[color=#%s]chain[/color] [color=#%s]%s[/color] [color=#%s](note %d of %d, the enemy stays in range)  Shift+Y unchains[/color]" % [dim, accent, chain_id, dim, k_ch, n_ch])

	var pi = PhraseKit.index_at(phrases, float(sel.t))
	if pi >= 0:
		var pst = str(phrases[pi].get("style", "duel"))
		var pinfo = PhraseKit.style_info(pst, pcfg)
		lines.append("[color=#%s]phrase[/color] [color=#%s]%s[/color] [color=#%s](%d notes%s)  P changes it[/color]" % [dim,
			PhraseKit.style_color(pst, pcfg).to_html(false), str(pinfo.get("label", pst)).to_upper(), dim,
			PhraseKit.notes_in(phrases, taps, pi), ", detected" if phrases_auto else ""])
	if _arrows_edit_selection():
		lines.append("[color=#%s]Arrow keys change its direction[/color]" % dim)
	else:
		lines.append("[color=#%s]Pause or press L, then arrows change its direction[/color]" % dim)
	return PoolStringArray(lines).join("\n")


# the right-hand panel while several notes are selected
func _multi_bbcode() -> String:
	var accent = UI_ACCENT.to_html(false)
	var txt = UI_TEXT.to_html(false)
	var dim = UI_DIM.to_html(false)
	var idx = _targets()
	var dirs = {"up": 0, "side": 0, "down": 0}
	var kinds = {"parry": 0, "dodge": 0, "feint": 0, "hold": 0}
	for i in idx:
		var tp = taps[i]
		dirs[tp.dir] = dirs.get(tp.dir, 0) + 1
		if tp.fake:
			kinds.feint += 1
		elif tp.kind == "parry":
			kinds.parry += 1
		elif tp.kind == "dodge":
			kinds.dodge += 1
		if tp.hold > 0.0:
			kinds.hold += 1
		if str(tp.get("chain", "")) != "":
			kinds["chained"] = kinds.get("chained", 0) + 1
	var parts = []
	for d in ["up", "side", "down"]:
		if dirs[d] > 0:
			parts.append("%d %s" % [dirs[d], d])
	for k in ["parry", "dodge", "feint", "hold", "chained"]:
		if kinds.get(k, 0) > 0:
			parts.append("%d %s" % [kinds[k], k])
	var touched = PhraseKit.phrases_of(phrases, taps, idx)
	var styles = []
	for k in touched:
		styles.append(str(PhraseKit.style_info(str(phrases[k].get("style", "duel")), pcfg).get("label", "duel")))
	return ("[color=#%s]%d NOTES SELECTED[/color]  [color=#%s]%.2f s to %.2f s[/color]\n"
		+ "[color=#%s]%s[/color]\n"
		+ "[color=#%s]in %d phrase%s: %s[/color]\n"
		+ "[color=#%s]Del removes   [ ] move   arrows / 1-4 / D / H change all   ; makes them a phrase   Esc[/color]") % [
		accent, idx.size(), txt, taps[idx[0]].t, taps[idx[idx.size() - 1]].t,
		dim, PoolStringArray(parts).join(", "),
		dim, touched.size(), "" if touched.size() == 1 else "s", PoolStringArray(styles).join(", "),
		dim]


func _update_hud():
	var now = OS.get_ticks_msec()
	var length = song.get_length() if song else 0.0

	if is_playing:
		_chip_set("state", "PLAYING", Color(0.04, 0.12, 0.07), UI_GOOD)
	else:
		_chip_set("state", "PAUSED", UI_TEXT, UI_PILL)
	_set_text(hud_time, _fmt_time(song_time()))
	_set_text(hud_total, "/ " + _fmt_time(length))

	_toggle_chip("cues", "CUES", cues_on)
	if stage:
		_toggle_chip("auto", "AUTOPLAY", stage.autoplay)
	_toggle_chip("loop", "LOOP", loop_on)

	var saved_recent = last_saved_at > 0 and now - last_saved_at < 2500
	_hud_saved_shown = saved_recent
	if saved_recent:
		_chip_set("save", "SAVED", Color(0.04, 0.12, 0.07), UI_GOOD)
	elif autosave:
		_chip_set("save", "AUTOSAVE", UI_DIM, UI_FAINT)
	else:
		_chip_set("save", "MANUAL SAVE  [Enter]", UI_WARN, Color(UI_WARN.r * 0.25, UI_WARN.g * 0.25, UI_WARN.b * 0.25, 1.0))

	_chip_set("total", "%d note%s" % [taps.size(), "" if taps.size() == 1 else "s"], UI_TEXT, UI_PILL)
	var defs = [["either", COL_EITHER], ["parry", COL_PARRY], ["dodge", COL_DODGE],
		["feint", COL_FEINT], ["delay", COL_DELAY], ["hold", COL_HOLD]]
	for d in defs:
		var n = int(counts.get(d[0], 0))
		_count_chip(d[0], "%s %d" % [d[0], n], d[1], n > 0)

	var bb = _selection_bbcode()
	if _hud_cache.get("sel", "") != bb:
		_hud_cache["sel"] = bb
		hud_sel.bbcode_text = bb

	var show_toast = flash_text != "" and now < flash_until
	if show_toast:
		_set_text(toast_label, flash_text)
	toast.visible = show_toast


# runs every frame: only the things that change with the clock rather than with an edit
func _hud_tick():
	if hud == null:
		return
	var now = OS.get_ticks_msec()
	if toast.visible and now >= flash_until:
		toast.visible = false
	var saved_recent = last_saved_at > 0 and now - last_saved_at < 2500
	if saved_recent != _hud_saved_shown:
		_update_hud()


# ---- shortcut sheet (F1) ----------------------------------------------------------

func _toggle_help():
	if hud == null:
		return
	if help_panel == null:
		_build_help()
	help_panel.visible = not help_panel.visible


func _keycap(text: String):
	var pc = PanelContainer.new()
	var sb = _box(Color(0.19, 0.22, 0.29), 4)
	sb.border_color = Color(0.07, 0.08, 0.11)
	sb.border_width_bottom = 2
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	pc.add_stylebox_override("panel", sb)
	var l = Label.new()
	l.text = text
	l.add_color_override("font_color", UI_TEXT)
	pc.add_child(l)
	return pc


# spec: keys separated by spaces; "+" means together, "/" means or. e.g. "Shift + Arrow", "1 / 2 / 3 / 4"
func _help_row(parent, spec: String, desc: String):
	var r = HBoxContainer.new()
	r.add_constant_override("separation", 10)
	var keys = HBoxContainer.new()
	keys.add_constant_override("separation", 4)
	keys.rect_min_size = Vector2(158, 0)
	for tok in spec.split(" "):
		if tok == "+" or tok == "/":
			var s = Label.new()
			s.text = tok
			s.add_color_override("font_color", UI_DIM)
			keys.add_child(s)
		else:
			keys.add_child(_keycap(tok))
	r.add_child(keys)
	var d = Label.new()
	d.text = desc
	d.autowrap = true
	d.rect_min_size = Vector2(200, 0)
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.add_color_override("font_color", UI_TEXT)
	r.add_child(d)
	parent.add_child(r)


func _help_head(parent, text: String, first: bool = false):
	if not first:
		var gap = Control.new()
		gap.rect_min_size = Vector2(0, 6)
		parent.add_child(gap)
	var l = Label.new()
	l.text = text
	l.add_color_override("font_color", UI_ACCENT)
	parent.add_child(l)


func _build_help():
	var vs = get_viewport().get_visible_rect().size
	var w = min(960.0, vs.x - 24.0)
	var h = min(700.0, vs.y - 24.0)
	help_panel = PanelContainer.new()
	help_panel.name = "Help"
	help_panel.anchor_left = 0.5
	help_panel.anchor_right = 0.5
	help_panel.anchor_top = 0.5
	help_panel.anchor_bottom = 0.5
	help_panel.margin_left = -w * 0.5
	help_panel.margin_right = w * 0.5
	help_panel.margin_top = -h * 0.5
	help_panel.margin_bottom = h * 0.5
	var sb = _box(Color(0.06, 0.075, 0.10, 0.97), 12)
	sb.border_color = UI_EDGE
	sb.set_border_width_all(1)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.shadow_size = 14
	sb.shadow_color = Color(0, 0, 0, 0.5)
	help_panel.add_stylebox_override("panel", sb)
	if ui_font != null:
		help_panel.theme = hud.theme

	var outer = VBoxContainer.new()
	outer.add_constant_override("separation", 10)
	help_panel.add_child(outer)
	var root = VBoxContainer.new()
	root.add_constant_override("separation", 10)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var top = HBoxContainer.new()
	outer.add_child(top)
	var title = Label.new()
	title.text = "KEYBOARD SHORTCUTS"
	title.add_color_override("font_color", UI_TEXT)
	top.add_child(title)
	_spacer(top)
	var close = Label.new()
	close.text = "F1 or Esc to close"
	close.add_color_override("font_color", UI_DIM)
	top.add_child(close)

	var cols = HBoxContainer.new()
	cols.add_constant_override("separation", 28)
	root.add_child(cols)
	var c1 = VBoxContainer.new()
	var c2 = VBoxContainer.new()
	for c in [c1, c2]:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_constant_override("separation", 2)
		cols.add_child(c)

	_help_head(c1, "RECORD  (while playing, or paused to drop one at the playhead)", true)
	_help_row(c1, "Up / Down / Right", "Record an up / down / side attack")
	_help_row(c1, "Shift + Arrow", "Parry-only attack")
	_help_row(c1, "Ctrl + Arrow", "Dodge-only attack")
	_help_row(c1, "Alt + Arrow", "Feint (wind-up, then pull back)")
	_help_row(c1, "Arrow", "Hold 0.35 s or more to record a hold note")
	_help_head(c1, "TRANSPORT")
	_help_row(c1, "Space", "Play / pause")
	_help_row(c1, "R", "Restart")
	_help_row(c1, "Enter", "Save now (it also autosaves)")
	_help_row(c1, ", / .", "Step 0.1 s (Shift 0.01, Ctrl 1)")
	_help_row(c1, "PgUp / PgDn", "Previous / next note, and select it")
	_help_row(c1, "Home / End", "Start / end of the song")
	_help_head(c1, "SCRUB AND ZOOM")
	_help_row(c1, "Click", "Select a note, or move the playhead")
	_help_row(c1, "Ruler", "Drag the ruler strip to scrub")
	_help_row(c1, "Middle-drag", "Scrub from anywhere")
	_help_row(c1, "Overview", "Click / drag the top strip to jump")
	_help_row(c1, "Wheel", "Scroll (Shift = fine)")
	_help_row(c1, "Ctrl + Wheel", "Zoom (down to 0.5 ms per pixel)")
	_help_head(c1, "PHRASES  (runs of notes with a staging style)")
	_help_row(c1, "P", "Next style for this note's phrase")
	_help_row(c1, "Shift + P", "Detect the phrases again")
	_help_row(c1, ";", "A new phrase starts here (several selected: they ARE a phrase)")
	_help_row(c1, "Drag edge", "Drag a phrase's edge on its coloured band to resize it")
	_help_row(c1, "'", "Join this phrase to the previous one")

	_help_head(c1, "COMBOS  (from the mapper's Combos)")
	_help_row(c1, "E", "Song events (their lane sits above the timeline; drag, resize, Delete)")
	_help_row(c1, "J", "Stamp a combo at the playhead: as notes, or as a chain")
	_help_row(c1, "Y", "Chain the selected notes: the enemy stays in range")
	_help_row(c1, "Shift + Y", "Take the selected notes out of their chains")

	_help_head(c2, "SELECTED NOTE  (click one on the timeline first)", true)
	_help_row(c2, "Arrow", "Change direction (paused, or looping)")
	_help_row(c2, "1 / 2 / 3 / 4", "Either / parry / dodge / feint")
	_help_row(c2, "D", "Cycle delay: 0, 0.3, 0.45, 0.6 s")
	_help_row(c2, "M", "Cycle the enemy's move")
	_help_row(c2, "N", "Cycle the player's answer")
	_help_row(c2, "H", "Hold note / normal tap")
	_help_row(c2, "- / =", "Hold length 50 ms (Shift 10, Ctrl 250)")
	_help_row(c2, "[ / ]", "Nudge 10 ms (Shift 1 ms)")
	_help_row(c2, "Drag", "Pull a hold note's tail to resize it")
	_help_row(c2, "Del", "Remove the note")
	_help_row(c2, "Backspace", "Remove it, or undo the last recorded")
	_help_row(c2, "Esc", "Deselect")
	_help_head(c2, "SEVERAL NOTES  (edits then apply to all of them)")
	_help_row(c2, "Drag", "Draw a box over notes to select them")
	_help_row(c2, "Shift / Ctrl + Drag", "Add the boxed notes to the selection")
	_help_row(c2, "Ctrl + Click", "Add / remove one note")
	_help_row(c2, "Ctrl + A", "Select every note")
	_help_head(c2, "PREVIEW AND AUDIO")
	_help_row(c2, "A", "Autoplay: a perfect player answers")
	_help_row(c2, "V", "Show / hide the preview")
	_help_row(c2, "L", "Loop around the selected note")
	_help_row(c2, "C", "Cue sounds on / off")
	_help_row(c2, "I", "Note window: pick move and answer")
	_help_row(c2, "F1", "This sheet")

	var sc = ScrollContainer.new()
	sc.scroll_horizontal_enabled = false
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.rect_min_size = Vector2(0, max(h - 96.0, 120.0))
	sc.add_child(root)
	outer.add_child(sc)

	help_panel.visible = false
	_hud_host.add_child(help_panel)
	_ignore_mouse(top)
	_ignore_mouse(root)


# ---- phrases ---------------------------------------------------------------------------------------------------

func _phrase_colors():
	var out = {}
	for s in PhraseKit.style_names(pcfg):
		out[s] = PhraseKit.style_color(s, pcfg)
	return out


# read the author's phrases next to the chart; without a file they are detected (and follow the notes as they change)
func _load_phrases():
	var saved = PhraseKit.load_direction(_path(), pcfg) if pcfg.enabled else null
	if saved != null:
		phrases = saved
		phrases_auto = false
	else:
		phrases = PhraseKit.detect(taps, pcfg)
		phrases_auto = true


# the first edit freezes the detected phrases: from then on they are the author's (and saved)
func _own_phrases():
	if phrases_auto:
		phrases_auto = false


func _phrase_time():
	return taps[selected_tap_index].t if _valid_selection() else song_time()


# P: the next style for the phrase of the selected note (or of the playhead). With several notes selected, every phrase they touch gets it.
func _cycle_phrase():
	if not pcfg.enabled:
		_flash("PHRASES ARE OFF (phrases.json: enabled)")
		return
	var idx = _targets()
	var touched = PhraseKit.phrases_of(phrases, taps, idx) if not idx.empty() else [PhraseKit.index_at(phrases, song_time())]
	if touched.empty() or touched[0] < 0:
		return
	_own_phrases()
	var style = PhraseKit.next_style(str(phrases[touched[0]].get("style", "duel")), pcfg)
	for k in touched:
		phrases[k]["style"] = style
	var info = PhraseKit.style_info(style, pcfg)
	if touched.size() > 1:
		_flash("%d PHRASES: %s" % [touched.size(), info.get("label", style)])
	else:
		_flash("PHRASE: %s (%d notes): %s" % [info.get("label", style), PhraseKit.notes_in(phrases, taps, touched[0]), info.get("about", "")])
	_changed()


# ;: a new phrase starts at the selected note. With several notes selected, they become a phrase of their own (that is how you set its length).
func _split_phrase():
	if not _valid_selection() or not pcfg.enabled:
		return
	var idx = _targets()
	if idx.size() > 1:
		_own_phrases()
		if PhraseKit.isolate(phrases, taps, idx[0], idx[idx.size() - 1]):
			_flash("THE %d NOTES ARE NOW A PHRASE (P CHANGES ITS STYLE)" % idx.size())
			_changed()
		else:
			_flash("THEY ARE ALREADY A PHRASE OF THEIR OWN")
		return
	_own_phrases()
	if PhraseKit.split_before(phrases, taps, selected_tap_index):
		_flash("NEW PHRASE STARTS AT THIS NOTE")
		_changed()
	else:
		_flash("THIS NOTE ALREADY STARTS A PHRASE")


# ': the selected note's phrase joins the one before it
func _join_phrase():
	if not _valid_selection() or not pcfg.enabled:
		return
	var idx = _targets()
	if idx.size() > 1:
		_own_phrases()
		if PhraseKit.join_touched(phrases, taps, idx):
			_flash("THE PHRASES THEY TOUCH ARE JOINED INTO ONE")
			_changed()
		else:
			_flash("THEY ARE ALL IN ONE PHRASE ALREADY")
		return
	_own_phrases()
	if PhraseKit.join_with_previous(phrases, taps, selected_tap_index):
		_flash("PHRASE JOINED TO THE PREVIOUS ONE")
		_changed()
	else:
		_flash("THERE IS NO PHRASE BEFORE THIS ONE")


# the start of a phrase was dragged on the timeline's coloured band: only the picture moves while the mouse is down, the chart follows on release
func _on_phrase_boundary(i, t, final):
	if not pcfg.enabled or i <= 0 or i >= phrases.size():
		return
	_own_phrases()
	PhraseKit.set_boundary(phrases, i, t)
	if timeline:
		timeline.update()
	if final:
		var n = PhraseKit.notes_in(phrases, taps, i)
		_flash("PHRASE %d STARTS AT %.2f S: %d NOTES (the one before has %d)" % [i + 1, float(phrases[i]["from"]), n, PhraseKit.notes_in(phrases, taps, i - 1)])
		_changed()


# Shift+P: forget the edits and detect the phrases again
func _redetect_phrases():
	if not pcfg.enabled:
		return
	phrases = PhraseKit.detect(taps, pcfg)
	phrases_auto = false
	_flash("PHRASES DETECTED AGAIN (%d)" % phrases.size())
	_changed()


# ---- saving / loading ------------------------------------------------------------


func _path() -> String:
	return chart_override if chart_override != "" else "user://" + chart_file


func _on_back():
	if autosave and not taps.empty():
		_save(true)
	if Engine.has_meta("recorder_chart"):
		Engine.remove_meta("recorder_chart")
	get_tree().change_scene("res://SongPicker.tscn")


func _on_finished_toggled(on):
	if on:
		_save(true)       # the file has to exist to be listed
	SongLibrary.set_finished(_path(), on)
	_flash("Marked finished" if on else "Back to draft")


func _load():
	var f = File.new()
	if not f.file_exists(_path()):
		return
	taps = []
	for a in ChartLoader.load_json(_path()):
		var tap = a.duplicate()      # keeps the chosen move / response too
		var defaults = {"t": 0.0, "dir": "side", "kind": "either", "fake": false, "delay": 0.0, "hold": 0.0}
		for k in defaults:
			if not tap.has(k):
				tap[k] = defaults[k]
		taps.append(tap)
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
	if not phrases_auto and pcfg.enabled:
		var dpath = PhraseKit.path_for(_path())
		if not direction_backed_up and d.file_exists(dpath):
			d.copy(dpath, dpath + ".bak")
		direction_backed_up = true
		PhraseKit.save_direction(_path(), phrases)
	last_saved_at = OS.get_ticks_msec()
	if quiet:
		return
	print("Saved %d taps to %s" % [taps.size(), ProjectSettings.globalize_path(_path())])
	print("Paste into battle.gd if you prefer:")
	for a in taps:
		print('\t{"t": %.3f, "dir": "%s", "kind": "%s", "fake": %s, "delay": %.2f, "hold": %.2f},' % [
			a.t, a.dir, a.kind, str(a.fake).to_lower(), a.delay, a.hold])


# ---- combos ----------------------------------------------------------------------------------------------------

func _open_combo_menu():
	if enemy_pack == null:
		return
	if combo_menu == null:
		combo_menu = PopupMenu.new()
		add_child(combo_menu)
		combo_menu.connect("id_pressed", self, "_on_combo_menu")
	combo_menu.clear()
	var names = enemy_pack.combo_names()
	if names.empty():
		combo_menu.add_item("This fighter has no combos yet (make them in the mapper: Combos, then build)", 1000)
		combo_menu.set_item_disabled(0, true)
	else:
		for i in range(names.size()):
			var cb = enemy_pack.combos[names[i]]
			var info = "%s   (%d hits, %.2f s)" % [names[i], cb["moves"].size(), float(cb["span"])]
			combo_menu.add_item("Stamp as notes:   " + info, i * 2)
			combo_menu.add_item("Stamp as a CHAIN:   " + info, i * 2 + 1)
	combo_menu.popup_centered()


func _on_combo_menu(id):
	if id >= 1000:
		return
	var names = enemy_pack.combo_names()
	var idx = id / 2
	if idx < names.size():
		_insert_combo(names[idx], id % 2 == 1)


# the next unused chain id with this prefix ("name#1", "name#2" ...)
func _new_chain_id(prefix: String) -> String:
	var top = 0
	for tap in taps:
		var ch = str(tap.get("chain", ""))
		if ch.begins_with(prefix + "#"):
			top = max(top, int(ch.substr(prefix.length() + 1)))
	return "%s#%d" % [prefix, top + 1]


# Puts a combo's notes on the timeline starting at the playhead, with the moves and the gaps the combo has. As a chain the notes also share a
# "chain" id, which the choreography reads as one unit (the enemy stays in range from the first to the last).
func _insert_combo(cname: String, as_chain: bool) -> int:
	var cb = enemy_pack.combos.get(cname, null)
	if cb == null:
		return 0
	var base = max(song_time(), 0.0)
	var cid = _new_chain_id(cname) if as_chain else ""
	var added = []
	for mv in cb["moves"]:
		var tap = {"t": stepify(base + float(mv["at"]), 0.001), "dir": str(mv["dir"]), "kind": "either", "delay": 0.0, "hold": 0.0, "fake": false, "move": str(mv["move"])}
		if as_chain:
			tap["chain"] = cid
		taps.append(tap)
		added.append(tap)
	taps.sort_custom(self, "_cmp_tap")
	selected_set = []
	for tap in added:
		var k = _index_of(tap)
		if k != -1 and not selected_set.has(k):
			selected_set.append(k)
	selected_set.sort()
	selected_tap_index = selected_set[selected_set.size() - 1] if not selected_set.empty() else -1
	_changed()
	_flash("%s: %d NOTES %s" % [cname.to_upper(), added.size(), "AS A CHAIN" if as_chain else "STAMPED"])
	return added.size()


# Y: the selected notes become a chain
func _chain_selected():
	var idx = _targets()
	if idx.size() < 2:
		_flash("SELECT TWO OR MORE NOTES TO CHAIN (DRAG A BOX OVER THEM)")
		return
	var cid = _new_chain_id("chain")
	for i in idx:
		taps[i]["chain"] = cid
	_flash("%d NOTES CHAINED: THE ENEMY STAYS IN RANGE THROUGH THEM" % idx.size())
	_changed()


# Shift+Y: take the selected notes out of their chains
func _unchain_selected():
	var n = 0
	for i in _targets():
		if taps[i].has("chain"):
			taps[i].erase("chain")
			n += 1
	if n > 0:
		_flash("%d NOTES UNCHAINED" % n)
		_changed()


# ---- song events --------------------------------------------------------------------------------------

func _open_events():
	if events_panel == null:
		events_panel = EventsPanel.new()
		(_hud_host if _hud_host != null else self).add_child(events_panel)
	events_panel.open_for(self)


func refresh_events():
	if event_track != null:
		event_track.reload()
	if stage != null:
		stage.set_events(_path())


func events_edited_on_track():
	refresh_events()
	if events_panel != null and events_panel.visible:
		events_panel.open_for(self)


# double click on the lane: the editor window, on that event
func edit_event(e):
	_open_events()
	for i in range(events_panel.doc.events.size()):
		var other = events_panel.doc.events[i]
		if abs(float(other.t) - float(e.t)) < 0.005 and other.type == e.type:
			events_panel.list.select(i)
			events_panel._on_select(i)

class_name GameSettings
# Tiny persistent settings store (user://settings.cfg).
#   GameSettings.get_offset()      seconds to add to the song clock; 0.0 if never calibrated
#   GameSettings.set_offset(0.045) save it
#   GameSettings.has_calibrated()
#   GameSettings.get_cues() / set_cues(true)   audio cue sounds on or off (default on)
# Find the file with Project > Open User Data Folder.

const PATH = "user://settings.cfg"


static func get_offset():
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return 0.0
	return float(cfg.get_value("timing", "offset", 0.0))


static func has_calibrated():
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return false
	return cfg.has_section_key("timing", "offset")


static func set_offset(seconds):
	var cfg = ConfigFile.new()
	cfg.load(PATH)          # keep any other saved settings; a missing file is fine
	cfg.set_value("timing", "offset", seconds)
	cfg.save(PATH)


static func get_cues():
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return true
	return bool(cfg.get_value("audio", "cues", true))


static func set_cues(on):
	var cfg = ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("audio", "cues", on)
	cfg.save(PATH)


# What the select screen picked ("song", "enemy", "player"): a file path, remembered between sessions.
# Returns `default` if nothing was picked yet or the picked file no longer exists.
static func get_pick(key, default):
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return default
	var v = str(cfg.get_value("pick", key, default))
	if not File.new().file_exists(v):
		return default
	return v


static func set_pick(key, value):
	var cfg = ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("pick", key, value)
	cfg.save(PATH)


# ---- assist and sound (the Settings window, settings_dialog.gd) --------------------------------------

const RING_MODES = ["full", "fade_hit", "fade_streak", "off", "none"]


static func get_value(section, key, default):
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return default
	return cfg.get_value(section, key, default)


static func set_value(section, key, value):
	var cfg = ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value(section, key, value)
	cfg.save(PATH)


static func get_ring():
	var v = str(get_value("assist", "ring", "full"))
	return v if v in RING_MODES else "full"


static func get_count_in():
	return bool(get_value("audio", "count_in", true))


static func get_beat_sounds():
	return bool(get_value("audio", "beat_sounds", true))


# 0 - 1
static func get_cue_volume():
	return clamp(float(get_value("audio", "cue_volume", 1.0)), 0.0, 1.0)


# the direction arrows and attack-kind markers (ring, over the enemy's head, on shots)
static func get_markers():
	return bool(get_value("assist", "markers", true))


static func get_song_fx():
	return bool(get_value("fx", "events", true))


# flashes and screen shake, separately: some players cannot have them
static func get_flashes():
	return bool(get_value("fx", "flashes", true))


# on: the enemy only shows hit frames during your counters (and when defeated); a plain parry does not stop it
static func get_counter_hits_only():
	return bool(get_value("fight", "counter_hits_only", true))


# on: a cornered enemy stays pinned, and you give ground back by your timing
static func get_pinning():
	return bool(get_value("fight", "pinning", true))


# ---- controls ---------------------------------------------------------------------------------------
const ACTIONS = ["fight_up", "fight_side", "fight_down", "fight_dodge"]
# [kind, code]: keyboard scancodes and controller buttons (0 = A, 1 = B, 2 = X, 3 = Y, 12-15 = d-pad up, down, left, right)
const DEFAULT_BINDS = {
	"fight_up": [["key", KEY_UP], ["joy", 12], ["joy", 3]],
	"fight_side": [["key", KEY_RIGHT], ["joy", 15], ["joy", 1]],
	"fight_down": [["key", KEY_DOWN], ["joy", 13], ["joy", 2]],
	"fight_dodge": [["key", KEY_SPACE], ["key", KEY_ENTER], ["joy", 0]],
}


static func get_binds():
	var out = {}
	for action in ACTIONS:
		out[action] = get_value("keys", action, DEFAULT_BINDS[action]).duplicate(true)
	return out


static func apply_binds():
	var binds = get_binds()
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for b in binds[action]:
			var e
			if b[0] == "key":
				e = InputEventKey.new()
				e.scancode = int(b[1])
			else:
				e = InputEventJoypadButton.new()
				e.button_index = int(b[1])
				e.device = -1
			InputMap.action_add_event(action, e)


# `action` gets this key (or controller button) in place of its others of that kind; no other action keeps it
static func bind(action, kind, code):
	var binds = get_binds()
	for other in ACTIONS:
		var kept = []
		for b in binds[other]:
			if b[0] != kind or (other != action and int(b[1]) != code):
				kept.append(b)
		if other == action:
			kept.append([kind, code])
		set_value("keys", other, kept)
	apply_binds()


static func bind_name(list, kind):
	var names = []
	for b in list:
		if b[0] != kind:
			continue
		if kind == "key":
			names.append(OS.get_scancode_string(int(b[1])))
		else:
			var pad = {0: "A", 1: "B", 2: "X", 3: "Y", 12: "D-up", 13: "D-down", 14: "D-left", 15: "D-right"}
			names.append(pad.get(int(b[1]), "Button %d" % int(b[1])))
	return "(none)" if names.empty() else PoolStringArray(names).join(", ")


# off: the enemy's rhythm is never drained, and the song is always played to its end
static func get_drain():
	return bool(get_value("fight", "drain", true))


# the ghost copies: "full" (the whole preview), "strike" (only where to press), "off"
const TRAIL_MODES = ["full", "strike", "off"]


static func get_trail_mode():
	var v = str(get_value("trail", "mode", "full"))
	return v if v in TRAIL_MODES else "full"


# full mode: how visible the wind-up and recovery copies are, 0 - 1 (the strike copy is always bright)
static func get_trail_other():
	return clamp(float(get_value("trail", "other", 0.35)), 0.0, 1.0)


static func get_spacing():
	return bool(get_value("trail", "spacing", true))


# the stage's width in screens
static func get_stage_width():
	return clamp(float(get_value("fight", "stage_width", 2.0)), 1.0, 3.0)


static func get_warn_follow():
	return bool(get_value("trail", "warn_follow", true))


# how hard counters drive the enemy back, as a share of the PUSH TUNING values (battle_actors.gd)
static func get_push_scale():
	return clamp(float(get_value("fight", "push_scale", 0.7)), 0.0, 1.5)


# 0 = each attack keeps its own wind-up length; else every attack winds up this many seconds (where there is room)
static func get_windup():
	if not bool(get_value("fight", "windup_on", false)):
		return 0.0
	return clamp(float(get_value("fight", "windup", 0.35)), 0.2, 0.6)


# 0 = the score multiplier follows the assist settings; else the player's own
static func get_custom_bonus():
	if not bool(get_value("score", "custom_on", false)):
		return 0.0
	return clamp(float(get_value("score", "custom", 1.0)), 0.5, 3.0)


# `action` gets this key or controller button AS WELL AS those it has; no other action keeps it
static func add_bind(action, kind, code):
	var binds = get_binds()
	for other in ACTIONS:
		var kept = []
		for b in binds[other]:
			if b[0] != kind or int(b[1]) != code:
				kept.append(b)
		if other == action:
			kept.append([kind, code])
		set_value("keys", other, kept)
	apply_binds()


static func clear_binds(action, kind):
	var kept = []
	for b in get_binds()[action]:
		if b[0] != kind:
			kept.append(b)
	set_value("keys", action, kept)
	apply_binds()


# on: a counter lasts until you slip (a full counter run is possible); off: it ends with its phrase
static func get_endless_counter():
	return bool(get_value("fight", "endless_counter", true))


# the ghost copies stay up while you counter (they are your timing cue then too)
static func get_counter_ghosts():
	return bool(get_value("trail", "during_counters", true))


# on: the last few fighters' pictures stay in memory, so retries and rematches load at once
static func get_keep_loaded():
	return bool(get_value("fight", "keep_loaded", true))


static func forget_loaded():
	if _holder().has_meta("fighter_textures"):
		_holder().remove_meta("fighter_textures")


# the window: it is freed (and the pictures with it) before the renderer shuts down, which the Engine singleton is not
static func _holder():
	return Engine.get_main_loop().root


# how much of the choreography's stepping in and out you copy (0 = you stand your ground and the enemy does the moving)
static func get_footwork():
	return clamp(float(get_value("fight", "footwork", 0.4)), 0.0, 1.0)


static func get_dodge_share():
	return clamp(float(get_value("fight", "dodge_share", 0.7)), 0.3, 1.0)

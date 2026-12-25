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

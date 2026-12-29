extends Reference
# Song events: timed cues that dress a song up (flash, background, black bars, speed lines, shake, zoom, words, auras).
# They live in events.json in the SONG'S FOLDER, so every chart of the song shares them:
#   {"auto_kiai": true, "events": [{"t", "type", "dur", "strength", "color": "rrggbb", "target", "art", "text"}]}
# state_at() is a pure function of the moment: the fight and the recorder's preview show the same thing.
# osu! maps mark their big sections ("kiai time"): unless auto_kiai is off these get auras, a tint and an opening flash.

const TYPES = ["flash", "background", "bars", "lines", "shake", "zoom", "text", "aura"]
const TARGETS = ["both", "enemy", "player"]
const DEFAULT_DUR = {"flash": 0.3, "background": 4.0, "bars": 4.0, "lines": 1.0, "shake": 0.4, "zoom": 1.5, "text": 2.0, "aura": 4.0}
const KIAI_COLOR = "ff9a2a"
const LINE_STYLES = ["impact", "speed", "falling", "diagonal", "burst", "slashes"]


static func path_for(chart_path):
	return str(chart_path).get_base_dir().plus_file("events.json")


static func load_file(chart_path):
	var doc = {"auto_kiai": true, "events": []}
	var f = File.new()
	if f.open(path_for(chart_path), File.READ) != OK:
		return doc
	var parsed = parse_json(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SongFx: %s is not valid JSON and was ignored" % path_for(chart_path))
		doc["broken"] = true
		return doc
	doc.auto_kiai = bool(parsed.get("auto_kiai", true))
	for e in parsed.get("events", []):
		if typeof(e) == TYPE_DICTIONARY and e.has("t") and str(e.get("type", "")) in TYPES:
			doc.events.append(e)
	doc.events.sort_custom(Sorter, "by_time")
	return doc


class Sorter:
	static func by_time(a, b):
		return float(a.t) < float(b.t)


static func save_file(chart_path, doc):
	var f = File.new()
	if doc.get("broken", false) or f.open(path_for(chart_path), File.WRITE) != OK:
		return false                                  # never write over a file that could not be read
	doc.events.sort_custom(Sorter, "by_time")
	f.store_string(JSON.print({"auto_kiai": doc.auto_kiai, "events": doc.events}, "\t"))
	f.close()
	return true


# [[start, end]] seconds of the kiai sections of the .osu next to the chart
static func kiai_sections(chart_path):
	var path = str(chart_path)
	if path.get_extension() != "osu":
		path = path.get_base_dir().plus_file("map.osu")
	var f = File.new()
	var out = []
	if f.open(path, File.READ) != OK:
		return out
	var inside = false
	var start = -1.0
	var last = 0.0
	while not f.eof_reached():
		var line = f.get_line().strip_edges()
		if line.begins_with("["):
			inside = line == "[TimingPoints]"
		elif inside:
			var p = line.split(",")
			if p.size() < 8:
				continue
			last = float(p[0]) / 1000.0
			var on = (int(p[7]) & 1) == 1
			if on and start < 0.0:
				start = last
			elif not on and start >= 0.0:
				out.append([start, last])
				start = -1.0
	if start >= 0.0:
		out.append([start, start + 30.0])
	f.close()
	return out


# what the kiai sections of the song's .osu bring
static func kiai_events(chart_path):
	var out = []
	for s in kiai_sections(chart_path):
		var length = s[1] - s[0]
		out.append({"t": s[0], "type": "flash", "dur": 0.35, "strength": 0.6, "color": "ffffff"})
		out.append({"t": s[0], "type": "lines", "dur": 0.9, "strength": 0.6, "color": "ffffff"})
		out.append({"t": s[0], "type": "aura", "dur": length, "strength": 0.6, "color": KIAI_COLOR, "target": "both"})
		out.append({"t": s[0], "type": "background", "dur": length, "strength": 0.25, "color": KIAI_COLOR})
	return out


# the events to play: the song's own, plus what its kiai sections bring
static func events_for(chart_path):
	var doc = load_file(chart_path)
	var out = doc.events.duplicate()
	if doc.auto_kiai:
		out += kiai_events(chart_path)
		out.sort_custom(Sorter, "by_time")
	return out


static func _fade(age, dur):
	return clamp(min(age / 0.15, (dur - age) / 0.3), 0.0, 1.0)


# everything showing at time t
static func state_at(events, t):
	var s = {"flash": Color(1, 1, 1, 0), "background": Color(0, 0, 0, 0), "bars": 0.0, "lines": Color(1, 1, 1, 0),
		"shake": 0.0, "zoom": 1.0, "texts": [], "auras": {}}
	for e in events:
		var age = t - float(e.t)
		if age < 0.0:
			break                                     # sorted by time
		var type = str(e.type)
		var dur = max(float(e.get("dur", DEFAULT_DUR[type])), 0.05)
		if age >= dur:
			continue
		var power = clamp(float(e.get("strength", 0.6)), 0.0, 1.0)
		var col = Color(str(e.get("color", "ffffff")))
		var fade = _fade(age, dur)
		match type:
			"flash":
				col.a = power * (1.0 - age / dur)
				if col.a > s.flash.a:
					s.flash = col
			"background":
				col.a = power * fade
				s.background = s.background.blend(col)
			"bars":
				s.bars = max(s.bars, fade * (0.4 + 0.6 * power))
			"lines":
				col.a = power * fade
				if col.a > s.lines.a:
					s.lines = col
					s["lines_style"] = str(e.get("style", "impact"))
			"shake":
				s.shake = max(s.shake, power * (1.0 - age / dur))
			"zoom":
				s.zoom = max(s.zoom, 1.0 + 0.35 * power * clamp(min(age / 0.25, (dur - age) / 0.4), 0.0, 1.0))
			"text":
				s.texts.append([str(e.get("text", "")), fade, col])
			"aura":
				var target = str(e.get("target", "both"))
				for who in (["enemy", "player"] if target == "both" else [target]):
					add_aura(s.auras, who, col, power * fade, str(e.get("art", "")))
	return s


# the stronger aura wins
static func add_aura(auras, who, col, power, art = ""):
	if power > 0.0 and (not auras.has(who) or power > auras[who].power):
		auras[who] = {"color": col, "power": power, "art": art}

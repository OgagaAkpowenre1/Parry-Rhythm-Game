class_name PhraseKit
extends Reference
# Phrases: the chart's "paragraphs", each with a STYLE that says how the fight is staged while it lasts.
#
# A phrase is a run of notes that belong together musically (a verse's riff, a chorus, a fill). You do not direct every movement: you
# label each phrase once ("this part is Pressure", "this one is the Finisher") and the choreography (ChoreoKit) and the camera (CameraKit)
# change how they behave inside it. Notes with no phrase are a Duel, which is the staging the game always had.
#
#   style      what it means                                           what it changes
#   duel       trade blows at close range (the default)                nothing
#   pressure   the enemy never lets go                                 short retreats, stays close, camera tighter
#   zoning     keeps its distance, takes its time between blows        backs off further, longer pauses, camera wide
#   flurry     very dense: stay in range, no retreats, no breathers    never leaves, harder shake, camera tight
#   finisher   the climax                                              big push, big punch, slow release
#
# A style is only a bundle of the existing tunables ("choreo": ChoreoKit's, "camera": CameraKit's); the table is STYLES below and can be
# changed or extended in user://phrases.json.
#
# Where phrases come from:
#   - detect(): automatically. A new phrase starts at every silence of `phrase_gap` seconds or more; its style is suggested from how dense
#     it is, and the last phrase of a chart with enough notes is the Finisher.
#   - direction.json: next to the chart (map.osu -> map.direction.json, chart.json -> chart.direction.json): the phrases as the author
#     set them in the recorder (P cycles a phrase's style, ; starts a new phrase at the selected note, ' joins it to the previous one).
#
# Everything here is a pure function of the chart. The styles reach the planners by TAGGING the chart (tagged() gives each note a
# "style"); ChoreoKit and CameraKit read it from the entry they are working on. This file must not call ChoreoKit or CameraKit (they
# call this one, and Godot 3 cannot load two static classes that refer to each other).

const CONFIG_FILE = "user://phrases.json"
const DEFAULT_STYLE = "duel"
const ORDER = ["duel", "pressure", "zoning", "flurry", "finisher"]
const END = 1.0e9                   # "to the end of the song"

const STYLES = {
	"duel": {"label": "Duel", "about": "trade blows at close range", "color": "#9aa3b0", "choreo": {}, "camera": {}},
	"pressure": {"label": "Pressure", "about": "never lets go: short retreats, stays close, tighter camera", "color": "#ff9a3c",
		"choreo": {"dense_gap": 0.9, "retreat_time": 0.18, "windup_travel": 0.25, "gap_chain": 0.6, "gap_short": 1.3, "gap_mid": 2.8},
		"camera": {"push": 0.14, "tension": 0.08, "keep_gap": 1.0, "release": 0.35}},
	"zoning": {"label": "Zoning", "about": "keeps its distance and takes its time: backs off further, wide camera", "color": "#4cc9f0",
		"choreo": {"dense_gap": 0.3, "retreat_time": 0.45, "windup_travel": 0.55, "gap_short": 0.6, "gap_mid": 1.6, "reset_depth": 1.0},
		"camera": {"push": 0.06, "punch": 0.04, "tension": 0.02, "focus_bias": 0.1}},
	"flurry": {"label": "Flurry", "about": "very dense: never leaves, no breathers, hard shake", "color": "#f25c8a",
		"choreo": {"dense_gap": 1.4, "retreat_time": 0.12, "windup_travel": 0.2, "gap_chain": 1.0, "gap_short": 1.6, "gap_mid": 3.0},
		"camera": {"push": 0.12, "punch": 0.04, "shake_px": 9.0, "tension": 0.10, "keep_gap": 1.5, "release": 0.25}},
	"finisher": {"label": "Finisher", "about": "the climax: big push, big punch, slow release", "color": "#ffd23f",
		"choreo": {"dense_gap": 0.7, "windup_travel": 0.3, "retreat_time": 0.25},
		"camera": {"push": 0.18, "punch": 0.12, "shake_px": 11.0, "punch_decay": 0.22, "release": 0.8, "max_zoom": 1.7}},
}


# ---- configuration -----------------------------------------------------------------------------------------------------

static func default_config():
	return {
		"enabled": true,           # false: the chart is staged as a Duel throughout (direction.json is ignored too)
		"phrase_gap": 1.6,         # a silence this long (seconds) starts a new phrase
		"pressure_density": 2.2,   # notes per second that make a phrase Pressure
		"flurry_density": 3.6,     # ... a Flurry
		"flurry_min_notes": 6,
		"pressure_min_notes": 4,
		"finisher_min_notes": 6,   # the last phrase is the Finisher if it has at least this many notes (0 = never)
		"styles": STYLES.duplicate(true),
	}


static func load_config():
	var f = File.new()
	if not f.file_exists(CONFIG_FILE):
		return default_config()
	if f.open(CONFIG_FILE, File.READ) != OK:
		push_warning("PhraseKit: cannot read %s: using the defaults" % CONFIG_FILE)
		return default_config()
	var text = f.get_as_text()
	f.close()
	return parse_config(text)


# `text` is JSON: {"phrase_gap": 2, "styles": {"pressure": {"choreo": {"retreat_time": 0.1}}, "mystyle": {"label": "Mine", "choreo": {...}}}}.
# A style may change some keys of an existing style or add a new one. Bad JSON or a wrong type gives the defaults for that part. Never fails.
static func parse_config(text):
	var cfg = default_config()
	var r = JSON.parse(text)
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("PhraseKit: the config is not a JSON object: using the defaults")
		return cfg
	var u = r.result
	if typeof(u.get("enabled", null)) == TYPE_BOOL:
		cfg["enabled"] = u["enabled"]
	for k in ["phrase_gap", "pressure_density", "flurry_density"]:
		if typeof(u.get(k, null)) == TYPE_REAL or typeof(u.get(k, null)) == TYPE_INT:
			cfg[k] = clamp(float(u[k]), 0.05, 100.0)
	for k in ["flurry_min_notes", "pressure_min_notes", "finisher_min_notes"]:
		if typeof(u.get(k, null)) == TYPE_REAL or typeof(u.get(k, null)) == TYPE_INT:
			cfg[k] = int(clamp(float(u[k]), 0.0, 1000.0))
	if typeof(u.get("styles", null)) == TYPE_DICTIONARY:
		for name in u["styles"]:
			var s = u["styles"][name]
			var key = str(name).strip_edges().to_lower()
			if key == "" or typeof(s) != TYPE_DICTIONARY:
				continue
			if not cfg["styles"].has(key):
				cfg["styles"][key] = {"label": key.capitalize(), "about": "", "color": "#9aa3b0", "choreo": {}, "camera": {}}
			var dst = cfg["styles"][key]
			for k in ["label", "about", "color"]:
				if typeof(s.get(k, null)) == TYPE_STRING:
					dst[k] = s[k]
			for part in ["choreo", "camera"]:
				if typeof(s.get(part, null)) == TYPE_DICTIONARY:
					for tk in s[part]:
						if typeof(s[part][tk]) == TYPE_REAL or typeof(s[part][tk]) == TYPE_INT or typeof(s[part][tk]) == TYPE_BOOL:
							dst[part][tk] = s[part][tk]
	return cfg


static func _table(cfg):
	if typeof(cfg) == TYPE_DICTIONARY and cfg.has("styles"):
		return cfg["styles"]
	return STYLES


static func style_names(cfg = {}):
	var out = []
	var t = _table(cfg)
	for k in ORDER:
		if t.has(k):
			out.append(k)
	for k in t:
		if not out.has(k):
			out.append(k)
	return out


# the style after `style` in the cycle (duel, pressure, zoning, ...), wrapping round
static func next_style(style, cfg = {}):
	var names = style_names(cfg)
	var i = names.find(style)
	return names[(i + 1) % names.size()]


static func style_info(style, cfg = {}):
	var t = _table(cfg)
	var s = t.get(style, t.get(DEFAULT_STYLE, STYLES[DEFAULT_STYLE]))
	return s


static func style_color(style, cfg = {}):
	return Color(str(style_info(style, cfg).get("color", "#9aa3b0")))


# ---- applying a style to a tunables dictionary --------------------------------------------------------------------------

# `tune` with the style's "choreo" (or "camera") overrides on top. Only keys `tune` already has are overridden. The result remembers the
# dictionary it came from ("_base"), so a tune that is already styled can be styled again from the original (it never stacks). A Duel,
# or a style that changes nothing, returns the original itself, so the default costs nothing.
static func tune_for(tune, style, cfg = {}, part = "choreo"):
	var base = tune.get("_base", tune)
	if style == DEFAULT_STYLE or style == "":
		return base
	var over = _table(cfg).get(style, {}).get(part, {})
	if over.empty():
		return base
	var m = base.duplicate()
	for k in over:
		if m.has(k):
			m[k] = over[k]
	m["_base"] = base
	m["_style"] = style
	return m


static func camera_for(tune, style, cfg = {}):
	return tune_for(tune, style, cfg, "camera")


# ---- phrases: a sorted list of {"from", "to", "style"} covering the song ------------------------------------------------

static func style_at(phrases, t):
	var i = index_at(phrases, t)
	if i < 0:
		return DEFAULT_STYLE
	return str(phrases[i].get("style", DEFAULT_STYLE))


static func index_at(phrases, t):
	for i in range(phrases.size()):
		if t >= float(phrases[i]["from"]) and t < float(phrases[i]["to"]):
			return i
	return -1


# a copy of the chart with a "style" on every note that is not a Duel (the originals are not touched)
static func tagged(taps, phrases):
	var out = []
	for tap in taps:
		var c = tap.duplicate()
		var s = style_at(phrases, float(tap.get("t", 0.0)))
		if s != DEFAULT_STYLE:
			c["style"] = s
		else:
			c.erase("style")
		out.append(c)
	return out


static func any_style(entries):
	for a in entries:
		if a.has("style"):
			return true
	return false


# Automatic phrases. A silence of cfg.phrase_gap starts a new one; its style comes from how dense it is; the last one is the Finisher.
# The phrases cover the whole song (the first starts at 0, the last runs to END); boundaries sit in the middle of the silences.
static func detect(taps, cfg = {}):
	var c = cfg if cfg.has("phrase_gap") else default_config()
	var n = taps.size()
	if n == 0:
		return [{"from": 0.0, "to": END, "style": DEFAULT_STYLE}]
	var groups = []                                    # [first index, last index]
	var start = 0
	for i in range(1, n):
		if float(taps[i].t) - float(taps[i - 1].t) >= c.phrase_gap:
			groups.append([start, i - 1])
			start = i
	groups.append([start, n - 1])
	var out = []
	for gi in range(groups.size()):
		var g = groups[gi]
		var k = g[1] - g[0] + 1
		var span = float(taps[g[1]].t) - float(taps[g[0]].t)
		var d = float(k - 1) / max(span, 0.001) if k >= 3 else 0.0
		var style = DEFAULT_STYLE
		if d >= c.flurry_density and k >= c.flurry_min_notes:
			style = "flurry"
		elif d >= c.pressure_density and k >= c.pressure_min_notes:
			style = "pressure"
		if gi == groups.size() - 1 and c.finisher_min_notes > 0 and k >= c.finisher_min_notes and groups.size() > 1:
			style = "finisher"
		var from_t = 0.0
		var to_t = END
		if gi > 0:
			from_t = (float(taps[groups[gi - 1][1]].t) + float(taps[g[0]].t)) * 0.5
		if gi < groups.size() - 1:
			to_t = (float(taps[g[1]].t) + float(taps[groups[gi + 1][0]].t)) * 0.5
		out.append({"from": from_t, "to": to_t, "style": style})
	return out


# ---- editing (all return true when something changed) -------------------------------------------------------------------

static func set_style(phrases, t, style):
	var i = index_at(phrases, t)
	if i < 0 or phrases[i].get("style", DEFAULT_STYLE) == style:
		return false
	phrases[i]["style"] = style
	return true


# start a new phrase at note `idx` (the boundary goes in the middle of the silence before it)
static func split_before(phrases, taps, idx):
	if idx < 0 or idx >= taps.size():
		return false
	var t = float(taps[idx].t)
	var i = index_at(phrases, t)
	if i < 0:
		return false
	var p = phrases[i]
	var b = t - 0.001
	if idx > 0:
		b = (float(taps[idx - 1].t) + t) * 0.5
	if b <= float(p["from"]) + 0.0005 or b >= float(p["to"]) - 0.0005:
		return false                                   # the note already starts its phrase
	var second = {"from": b, "to": p["to"], "style": p.get("style", DEFAULT_STYLE)}
	p["to"] = b
	phrases.insert(i + 1, second)
	return true


# join the phrase of note `idx` to the one before it (the earlier phrase's style wins)
static func join_with_previous(phrases, taps, idx):
	if idx < 0 or idx >= taps.size():
		return false
	var i = index_at(phrases, float(taps[idx].t))
	if i <= 0:
		return false
	phrases[i - 1]["to"] = phrases[i]["to"]
	phrases.remove(i)
	return true


# make notes first..last (indices, inclusive) a phrase of their own: it starts in the silence before the first and ends in the silence after the last.
# Returns true when anything changed. The new phrase keeps the style it was cut from.
static func isolate(phrases, taps, first, last):
	if first < 0 or last >= taps.size() or last < first:
		return false
	var a = split_before(phrases, taps, first)
	var b = false
	if last + 1 < taps.size():
		b = split_before(phrases, taps, last + 1)
	return a or b


# every phrase that any of the notes (indices) belongs to, as indices into `phrases`, ascending and without repeats
static func phrases_of(phrases, taps, indices):
	var out = []
	for i in indices:
		if i < 0 or i >= taps.size():
			continue
		var k = index_at(phrases, float(taps[i].t))
		if k >= 0 and not out.has(k):
			out.append(k)
	out.sort()
	return out


# join all the phrases the notes touch into one (the first one's style wins); true when anything changed
static func join_touched(phrases, taps, indices):
	var touched = phrases_of(phrases, taps, indices)
	if touched.size() < 2:
		return false
	var first = touched[0]
	var last = touched[touched.size() - 1]
	phrases[first]["to"] = phrases[last]["to"]
	for k in range(last - first):
		phrases.remove(first + 1)
	return true


# move the start of phrase i (and so the end of the one before it) to time t. The boundary can not cross its neighbours (min_len keeps
# every phrase at least that long). Phrase 0 starts the song and cannot move. True when it moved.
static func set_boundary(phrases, i, t, min_len = 0.05):
	if i <= 0 or i >= phrases.size():
		return false
	var lo = float(phrases[i - 1]["from"]) + min_len
	var hi = min(float(phrases[i]["to"]), END) - min_len
	var nt = clamp(t, lo, max(lo, hi))
	if abs(nt - float(phrases[i]["from"])) < 1e-9:
		return false
	phrases[i]["from"] = nt
	phrases[i - 1]["to"] = nt
	return true


# how many notes are in phrase i (for the HUD)
static func notes_in(phrases, taps, i):
	var n = 0
	for tap in taps:
		var t = float(tap.t)
		if t >= float(phrases[i]["from"]) and t < float(phrases[i]["to"]):
			n += 1
	return n


# ---- the sidecar file --------------------------------------------------------------------------------------------------

# map.osu -> map.direction.json, chart.json -> chart.direction.json
static func path_for(chart_path):
	return str(chart_path).get_basename() + ".direction.json"


# cleans a phrase list from a file: sorted, from < to, no overlaps, no gaps (a hole becomes a Duel), unknown styles become a Duel
static func sanitize_phrases(arr, cfg = {}):
	var out = []
	if typeof(arr) != TYPE_ARRAY:
		return out
	var table = _table(cfg)
	for p in arr:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		if typeof(p.get("from", null)) == TYPE_NIL or typeof(p.get("to", null)) == TYPE_NIL:
			continue
		var f = float(p["from"])
		var t = float(p["to"])
		if t <= f:
			continue
		var s = str(p.get("style", DEFAULT_STYLE))
		out.append({"from": f, "to": min(t, END), "style": s if table.has(s) else DEFAULT_STYLE})
	out.sort_custom(PhraseSort, "by_from")
	var clean = []
	var cursor = 0.0
	for p in out:
		if p["from"] < cursor:
			p["from"] = cursor
			if p["to"] <= p["from"]:
				continue
		if p["from"] > cursor + 0.0005:
			clean.append({"from": cursor, "to": p["from"], "style": DEFAULT_STYLE})
		clean.append(p)
		cursor = p["to"]
	if not clean.empty() and cursor < END:
		clean.append({"from": cursor, "to": END, "style": DEFAULT_STYLE})
	return clean


class PhraseSort:
	static func by_from(a, b):
		return a["from"] < b["from"]


# the phrases saved for this chart, or null when there is no (readable) file
static func load_direction(chart_path, cfg = {}):
	var path = path_for(chart_path)
	var f = File.new()
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		return null
	var text = f.get_as_text()
	f.close()
	var r = JSON.parse(text)
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("PhraseKit: %s is not valid JSON: ignored" % path)
		return null
	var phrases = sanitize_phrases(r.result.get("phrases", null), cfg)
	if phrases.empty():
		return null
	return phrases


static func save_direction(chart_path, phrases):
	var f = File.new()
	var path = path_for(chart_path)
	if f.open(path, File.WRITE) != OK:
		push_error("PhraseKit: could not write " + path)
		return false
	var rounded = []
	for p in phrases:
		rounded.append({"from": stepify(float(p["from"]), 0.001), "to": stepify(min(float(p["to"]), END), 0.001), "style": p.get("style", DEFAULT_STYLE)})
	f.store_string(JSON.print({"version": 1, "phrases": rounded}, "\t"))
	f.close()
	return true


# What the game uses for a chart: the author's phrases if there is a direction file, else the detected ones; all Duels when disabled.
static func for_chart(chart_path, taps, cfg = {}):
	var c = cfg if cfg.has("phrase_gap") else default_config()
	if not c.enabled:
		return [{"from": 0.0, "to": END, "style": DEFAULT_STYLE}]
	var saved = load_direction(chart_path, c)
	if saved != null:
		return saved
	return detect(taps, c)

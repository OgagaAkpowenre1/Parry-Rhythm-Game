class_name ChartLoader
# Loads attack charts for the battle script.
#
#   var chart = ChartLoader.load_osu("res://songs/test/map.osu")
#   attacks = chart.attacks
#   music.stream = load("res://songs/test/" + chart.audio)
#
#   attacks = ChartLoader.load_json("user://chart.json")   # from the tap recorder
#
# Each attack is {"t": seconds, "dir": "up" | "down" | "side", "kind": "either" | "parry" | "dodge"}.
#   either : parry OR dodge works (the default)
#   parry  : must be parried; dodging it fails
#   dodge  : must be dodged; parrying it fails  (shown in red, direction doesn't matter)
# Charts without a "kind" (e.g. older tap-recorder files) are treated as "either".
#
# Rhythm variety, also per attack:
#   "delay": seconds (default 0) the enemy waits, trembling, at the wind-up before striking
#            (a DELAYED STRIKE; this used to be called "hold" in chart version 1)
#   "hold" : seconds (default 0) the attack LASTS (a HOLD NOTE). A ranged enemy fires a beam
#            for that long, a melee enemy keeps up a barrage; the player holds the answer key
#            the whole time.
#   "fake" : true for a feint: it winds up, then pulls back. Pressing anything on it gets you hit.
#   doubles: two attacks 0.28 - 0.45 s apart (nothing special in the data; the game notices)
# `variety = false` in load_osu turns all of this off.
#
# CHART VERSIONS: json charts carry "version": 2. Files without it are version 1, where "hold"
# meant what "delay" means now; load_json converts them automatically.

# How kinds are chosen for osu! maps (kind_mode):
#   "random"   : a fixed-seed shuffle using the shares below (same map -> same chart)
#   "hitsound" : you choose in the osu! editor: FINISH hitsound = dodge, CLAP = parry,
#                WHISTLE = feint, and every SLIDER (osu!standard) or HOLD NOTE (osu!mania)
#                becomes a hold note with its real length
#   "none"     : everything is "either"
# The first EASY_START attacks are always "either", so players can learn the basics.
const DODGE_SHARE = 0.25
const PARRY_SHARE = 0.25
const EASY_START = 4
const KIND_SEED = 12345

# Rhythm variety (random mode). Same fixed-seed idea: same map -> same chart.
const DOUBLE_SHARE = 0.15       # chance a close-following note is kept as the 2nd half of a double
const DOUBLE_MIN_GAP = 0.28     # must exceed twice the parry window so the windows don't overlap
const DOUBLE_MAX_GAP = 0.45
const DELAY_SHARE = 0.2
const DELAY_MIN_GAP = 1.6       # a delayed strike needs a long run-up (wind-up 0.8 + delay)
const DELAY_CHOICES = [0.3, 0.45, 0.6]
const HOLD_SHARE = 0.15
const HOLD_CHOICES = [0.8, 1.2, 1.6]    # seconds a hold note lasts (random mode)
const HOLD_MIN_GAP = 1.2        # a hold note needs this much run-up after the previous attack
const HOLD_CLEARANCE = 1.3      # and this much quiet after it ends, before the next attack
const HOLD_MIN_LEN = 0.4        # shorter than this isn't worth holding: it stays a normal attack
const FAKE_SHARE = 0.12
const FAKE_MIN_GAP = 1.0
const VARIETY_SEED = 777


# Direction assignment (v2):
#   Directions are split by the map's OWN spread of note positions, so each direction
#   gets roughly a third of the notes no matter how the mapper laid things out.
#     1. standard maps: vertical position (top third = up, bottom third = down)
#     2. if every note is on the same row (mania/taiko): horizontal position instead
#     3. if both are flat: a fixed repeating pattern
#
#   min_gap     : drop notes closer together than this many seconds
#   start_after : skip notes before this time, so the song has an intro
static func load_osu(path, min_gap = 0.9, start_after = 1.5, kind_mode = "random", variety = true):
	var result = {"audio": "", "mode": 0, "attacks": []}
	var f = File.new()
	if f.open(path, File.READ) != OK:
		push_error("ChartLoader: cannot open " + str(path))
		return result

	var notes = []
	var section = ""
	var last_t = -999.0
	var last_was_pair = false
	var pair_rng = RandomNumberGenerator.new()
	pair_rng.seed = VARIETY_SEED
	var slider_mult = 1.4
	var timing = []                # [{"time", "beat", "uninherited"}], needed for slider lengths
	while not f.eof_reached():
		var line = f.get_line().strip_edges()
		if line == "" or line.begins_with("//"):
			continue
		if line.begins_with("["):
			section = line
			continue

		if section == "[General]":
			if line.begins_with("AudioFilename:"):
				result.audio = line.split(":", true, 1)[1].strip_edges()
			elif line.begins_with("Mode:"):
				result.mode = int(line.split(":", true, 1)[1])

		elif section == "[Difficulty]":
			if line.begins_with("SliderMultiplier:"):
				slider_mult = float(line.split(":", true, 1)[1])

		elif section == "[TimingPoints]":
			# time,beatLength,meter,sampleSet,sampleIndex,volume,uninherited,effects
			var tp = line.split(",")
			if tp.size() >= 2:
				var beat = float(tp[1])
				var red = (beat > 0.0)
				if tp.size() >= 7:
					red = int(tp[6]) == 1
				timing.append({"time": float(tp[0]), "beat": beat, "uninherited": red})

		elif section == "[HitObjects]":
			# x,y,time,type,hitSound,...
			var p = line.split(",")
			if p.size() < 5:
				continue
			if int(p[3]) & 8:      # spinner: no single hit moment
				continue
			var t = float(int(p[2])) / 1000.0
			if t < start_after:
				continue
			var gap = t - last_t
			var keep = gap >= min_gap
			if not keep and variety and not last_was_pair and notes.size() >= EASY_START \
					and gap >= DOUBLE_MIN_GAP and gap <= DOUBLE_MAX_GAP \
					and pair_rng.randf() < DOUBLE_SHARE:
				keep = true                    # the second half of a double
				last_was_pair = true
			elif keep:
				last_was_pair = false
			if not keep:
				continue

			# how long this object lasts in the map (a slider or a mania hold note)
			var natural = 0.0
			var type = int(p[3])
			if (type & 128) and p.size() > 5:                  # mania hold: ...,endTime:hitSample
				natural = max(0.0, (float(int(p[5].split(":")[0])) - float(int(p[2]))) / 1000.0)
			elif (type & 2) and p.size() > 7:                  # slider: ...,slides,length,...
				natural = _slider_seconds(float(int(p[2])), int(p[6]), float(p[7]), timing, slider_mult)

			notes.append({"t": t, "x": int(p[0]), "y": int(p[1]), "dir": "side",
				"sound": int(p[4]), "type": type, "kind": "either", "variant": _sample_variant(p, type),
				"natural": natural, "delay": 0.0, "hold": 0.0, "fake": false})
			last_t = t
	f.close()

	if result.mode != 0:
		push_warning("ChartLoader: map is Mode %d (0 = osu!standard). Directions fall back to column/pattern." % result.mode)

	_assign_dirs(notes)
	_assign_kinds(notes, kind_mode)
	if variety:
		_assign_variety(notes, kind_mode)

	var counts = {"up": 0, "down": 0, "side": 0}
	var kinds = {"either": 0, "parry": 0, "dodge": 0}
	var delays = 0
	var holds = 0
	var fakes = 0
	var doubles = 0
	for i in range(notes.size()):
		var n = notes[i]
		counts[n.dir] += 1
		kinds[n.kind] += 1
		if n.delay > 0.0:
			delays += 1
		if n.hold > 0.0:
			holds += 1
		if n.fake:
			fakes += 1
		if i > 0 and n.t - notes[i - 1].t < min_gap:
			doubles += 1
		var entry = {"t": n.t, "dir": n.dir, "kind": n.kind, "delay": n.delay, "hold": n.hold, "fake": n.fake}
		if n.variant > 0:
			entry["variant"] = n.variant          # which variant of the move (and of the player's response) this note asks for
		result.attacks.append(entry)
	print("ChartLoader: %d notes -> up %d / down %d / side %d  |  either %d / parry-only %d / dodge-only %d" %
		[notes.size(), counts.up, counts.down, counts.side,
		kinds.either, kinds.parry, kinds.dodge])
	print("ChartLoader: doubles %d / delayed %d / holds %d / feints %d" % [doubles, delays, holds, fakes])
	return result


# Seconds a slider lasts: length / velocity * slides. Velocity depends on the map's base speed
# (SliderMultiplier), the current beat length (red timing line) and any slider-velocity change
# (green timing line) in force at that moment.
static func _slider_seconds(time_ms, slides, length, timing, slider_mult):
	var beat = 500.0
	var sv = 1.0
	for tp in timing:
		if tp.time > time_ms:
			break
		if tp.uninherited:
			beat = tp.beat
			sv = 1.0
		elif tp.beat < 0.0:
			sv = clamp(100.0 / -tp.beat, 0.1, 10.0)
	return length / (slider_mult * 100.0 * sv) * beat * max(1, slides) / 1000.0


# Delayed strikes ("delay"), hold notes ("hold") and feints ("fake").
#   random   : fixed-seed rolls using the shares above
#   hitsound : you choose in the osu! editor: WHISTLE = feint; every SLIDER / mania HOLD NOTE
#              becomes a hold note with its real length. (Delays are set in the tap recorder.)
# A hold note is only kept if there is room for it: a run-up before it and quiet after it. Its
# length is trimmed to fit, and dropped if that leaves less than HOLD_MIN_LEN.
static func _assign_variety(notes, mode):
	var rng = RandomNumberGenerator.new()
	rng.seed = VARIETY_SEED + 1
	var prev_fake = false
	for i in range(notes.size()):
		var n = notes[i]
		var roll_d = rng.randf()                   # always consumed, so earlier notes stay stable
		var roll_f = rng.randf()
		var roll_c = rng.randf()
		var roll_h = rng.randf()
		var roll_l = rng.randf()
		if i < EASY_START + 2 or mode == "none":
			prev_fake = false
			continue
		var gap = n.t - notes[i - 1].t
		var next_gap = 1000.0
		if i + 1 < notes.size():
			next_gap = notes[i + 1].t - n.t

		var want_delay = false
		var want_fake = false
		var want_hold = false
		var length = 0.0
		if mode == "hitsound":
			want_fake = (n.sound & 2) != 0
			want_hold = n.natural > 0.0
			length = n.natural
		else:
			want_delay = roll_d < DELAY_SHARE
			want_fake = roll_f < FAKE_SHARE
			want_hold = roll_h < HOLD_SHARE
			length = HOLD_CHOICES[int(roll_l * HOLD_CHOICES.size()) % HOLD_CHOICES.size()]

		prev_fake = false
		if want_hold and gap >= HOLD_MIN_GAP:
			length = min(length, next_gap - HOLD_CLEARANCE)
			if length >= HOLD_MIN_LEN:
				n.hold = stepify(length, 0.01)
				continue
		if want_delay and gap >= DELAY_MIN_GAP:
			n.delay = DELAY_CHOICES[int(roll_c * DELAY_CHOICES.size()) % DELAY_CHOICES.size()]
		elif want_fake and gap >= FAKE_MIN_GAP and not (i > 0 and notes[i - 1].fake):
			n.fake = true
			prev_fake = true


static func _assign_kinds(notes, mode):
	if mode == "none":
		return
	var rng = RandomNumberGenerator.new()
	rng.seed = KIND_SEED
	for i in range(notes.size()):
		var n = notes[i]
		var roll = rng.randf()                 # always consumed, so earlier notes stay stable
		if i < EASY_START:
			continue
		if mode == "hitsound":
			if n.sound & 4:                    # finish
				n.kind = "dodge"
			elif n.sound & 8:                  # clap
				n.kind = "parry"
		else:
			if roll < DODGE_SHARE:
				n.kind = "dodge"
			elif roll < DODGE_SHARE + PARRY_SHARE:
				n.kind = "parry"


static func _spread(notes, key):
	var lo = 1000000.0
	var hi = -1000000.0
	for n in notes:
		lo = min(lo, n[key])
		hi = max(hi, n[key])
	return hi - lo


static func _assign_dirs(notes):
	var count = notes.size()
	if count == 0:
		return

	var key = "y"
	if _spread(notes, "y") < 24:
		key = "x"
		if _spread(notes, "x") < 24:
			key = ""

	if key == "":
		var cycle = ["side", "up", "side", "down"]
		for i in range(count):
			notes[i].dir = cycle[i % 4]
		return

	var vals = []
	for n in notes:
		vals.append(n[key])
	vals.sort()
	var lo = vals[int(count / 3.0)]
	var hi = vals[int(count * 2.0 / 3.0)]
	for n in notes:
		if n[key] < lo:
			n.dir = "up"      # osu y grows downward, so small = top
		elif n[key] >= hi:
			n.dir = "down"
		else:
			n.dir = "side"


# Which variant a hit object asks for, from its SAMPLE SET (the osu! editor lets you set it per object: normal, soft
# or drum). Normal, or nothing set, is the default (0); soft is the second variant (1); drum the third (2). The hit
# sound bits (whistle / finish / clap) are not used: the "hitsound" kind mode already gives them a meaning.
static func _sample_set(p, type):
	var extras = ""
	if type & 128:                                        # mania hold: ...,endTime:normalSet:additionSet:...
		var rest = str(p[5]) if p.size() > 5 else ""
		var cut = rest.find(":")
		extras = rest.substr(cut + 1) if cut >= 0 else ""
	elif type & 2:                                        # slider: hitSample is the 11th field
		extras = str(p[10]) if p.size() > 10 else ""
	else:                                                 # circle: the 6th
		extras = str(p[5]) if p.size() > 5 else ""
	var first = extras.split(":")[0].strip_edges()
	return int(first) if first.is_valid_integer() else 0


static func _sample_variant(p, type):
	var set = _sample_set(p, type)
	return set - 1 if set >= 2 else 0


# Loads a chart saved by tap_recorder.gd (returns the list of attacks directly).
# Version 1 files (no "version" key) used "hold" for what is now "delay"; they are converted.
static func load_json(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		push_error("ChartLoader: cannot open " + str(path))
		return []
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		push_error("ChartLoader: bad JSON in " + str(path))
		return []
	var attacks = parsed.result.get("attacks", [])
	if int(parsed.result.get("version", 1)) < 2:
		for a in attacks:
			a["delay"] = float(a.get("hold", 0.0))
			a["hold"] = 0.0
	return attacks

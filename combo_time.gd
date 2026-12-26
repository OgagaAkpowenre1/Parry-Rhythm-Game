extends Reference
# The TIMING of a combo, on its own: how long each clip lasts, where each starts, and the moment each attack makes contact.
#
# Split out of combo_kit.gd because two things need it: the combo preview (to play it) and the builder (to write each combo's contact times into
# character.json). The builder must not depend on the preview's code, and this file depends on nothing but the imported source, so both can use it.
#
# A clip is a dictionary (see combo_kit.gd): kind, action, from, to, speed, dur, end, dx, parts, move, dir ...

const WAIT_DEFAULT = 0.4


static func frames_of(src, clip):
	var a = src.action(clip["action"])
	if a == null or a.frames.empty():
		return null
	return a


# the first and last frame of the clip (clamped into the action)
static func range_of(a, clip):
	var n = a.frames.size()
	var lo = int(clamp(int(clip["from"]), 0, n - 1))
	var hi = int(clamp(int(clip["to"]) if int(clip["to"]) >= 0 else n - 1, lo, n - 1))
	return [lo, hi]


# seconds the clip's frames take at its speed, before dur stretches or squeezes them
static func natural_seconds(src, clip, hold_seconds = 0.2):
	if clip["kind"] == "wait":
		return 0.0
	var a = frames_of(src, clip)
	if a == null:
		return 0.05
	var r = range_of(a, clip)
	var t = 0.0
	for i in range(r[0], r[1] + 1):
		t += src.frame_seconds(a.frames[i], hold_seconds)
	return max(t / max(float(clip["speed"]), 0.05), 0.04)


static func clip_seconds(src, clip, hold_seconds = 0.2):
	if float(clip["dur"]) > 0.0:
		return float(clip["dur"])
	if clip["kind"] == "wait":
		return WAIT_DEFAULT
	return natural_seconds(src, clip, hold_seconds)


# The clips laid end to end. {"segments": [{"i", "t0", "t1", "x0", "x1", "nat", "dur"}], "total", "end_x", "hold_seconds"}
static func build(src, clips, hold_seconds = 0.2):
	var segs = []
	var t = 0.0
	var x = 0.0
	for i in range(clips.size()):
		var c = clips[i]
		var nat = natural_seconds(src, c, hold_seconds)
		var dur = clip_seconds(src, c, hold_seconds)
		segs.append({"i": i, "t0": t, "t1": t + dur, "x0": x, "x1": x + float(c["dx"]), "nat": nat, "dur": dur})
		t += dur
		x += float(c["dx"])
	return {"segments": segs, "total": t, "end_x": x, "hold_seconds": hold_seconds}


static func segment_at(tl, t):
	var segs = tl["segments"]
	for s in segs:
		if t >= s["t0"] and t < s["t1"]:
			return s
	return segs[segs.size() - 1] if not segs.empty() else null


# the position inside the clip's frame range (2.5 = halfway through the third frame) for a time `local` seconds into the NATURAL playing
static func frame_pos(src, clip, a, local, hold_seconds):
	var r = range_of(a, clip)
	var sp = max(float(clip["speed"]), 0.05)
	var acc = 0.0
	for i in range(r[0], r[1] + 1):
		var d = src.frame_seconds(a.frames[i], hold_seconds) / sp
		if local < acc + d or i == r[1]:
			return float(i - r[0]) + clamp((local - acc) / max(d, 0.0001), 0.0, 0.9999)
		acc += d
	return 0.0


# The moment an attack clip's strike lands: when its startup frames have played. -1.0 for a clip that is not an attack with known phases.
static func contact_time(src, clip, seg, hold_seconds = 0.2):
	var parts = clip.get("parts", {})
	if clip["kind"] != "attack" or typeof(parts) != TYPE_DICTIONARY or parts.empty():
		return -1.0
	var a = frames_of(src, clip)
	if a == null:
		return -1.0
	var r = range_of(a, clip)
	var n_up = int(min(int(parts.get("startup", 0)), r[1] - r[0] + 1))
	var sp = max(float(clip["speed"]), 0.05)
	var local = 0.0
	for i in range(r[0], r[0] + n_up):
		local += src.frame_seconds(a.frames[i], hold_seconds) / sp
	if seg["dur"] < seg["nat"]:
		local *= seg["dur"] / max(seg["nat"], 0.0001)                  # a clip squeezed into less time plays faster
	return seg["t0"] + local


# The attacks of a combo and when each one lands: [{"move", "dir", "at"}], "at" in seconds after the FIRST contact. `names` (a dictionary of the
# attack names that exist) drops clips whose attack has since been removed. This is what a built character carries.
static func moves_of(src, clips, hold_seconds = 0.2, names = null):
	var tl = build(src, clips, hold_seconds)
	var out = []
	var first = -1.0
	for s in tl["segments"]:
		var c = clips[s["i"]]
		if c["kind"] != "attack" or str(c.get("move", "")) == "":
			continue
		if names != null and not names.has(str(c["move"])):
			continue
		var tc = contact_time(src, c, s, hold_seconds)
		if tc < 0.0:
			continue
		if first < 0.0:
			first = tc
		out.append({"move": str(c["move"]), "dir": str(c.get("dir", "")), "at": stepify(tc - first, 0.001)})
	return out

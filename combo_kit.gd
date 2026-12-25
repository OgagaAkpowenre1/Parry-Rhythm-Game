class_name ComboKit
extends Reference
# The combo preview's brain: a list of CLIPS played one after the other, as a pure function of time.
#
# A combo is how you check that a fighter's moves FLOW: a run into an up strike into a low into a dash back or a dodge. Each clip is a stretch of
# frames of one action (an attack you mapped, a movement or pose role you assigned, or any frames at all) plus how it moves the fighter and how
# long it lasts. The preview draws the SOURCE frames (the art as imported), so it works before anything is built.
#
# A clip:
#   kind     "attack" (a mapped attack) | "role" (a mapped movement or pose) | "frames" (any frames of any action) | "wait" (standing in the idle loop)
#   label    what the list shows
#   action   the source action (a sequence's id works too) and from / to (frame numbers, inclusive)
#   speed    1.0 = as drawn; 2.0 = twice as fast
#   dur      seconds the clip lasts; 0 = its natural length. Longer than natural: the frames loop ("end": "loop") or the last one is held ("hold").
#            Shorter: the frames play faster to fit.
#   dx       sprite px the fighter moves FORWARD over the clip (negative = back). A run, a dash, a dodge sliding away ...
#   air      {"peak", "land", optional "takeoff", "apex", "descend"}: the fighter is lifted like an aerial attack (see ChoreoKit.air_height_at_frame)
#   parts    for an attack: {"startup", "contact", "recovery"} frame counts (the phases, and what the leap's rise and landing follow)
#   anti     for an attack: the anticipation frame (where a leap's rise is highest by default)
#
# Pure: build() and pose_at() never touch the scene. ComboKit -> ChoreoKit, MugenBuilder. Nothing calls ComboKit but the combo window.

const MAX_CLIPS = 60
const WAIT_DEFAULT = 0.4
const LOOP_DEFAULT = 0.8          # how long a looping movement (a walk, a run, the stance) plays when added


static func new_clip(kind = "frames"):
	return {"kind": kind, "label": "", "role": "", "action": 0, "from": 0, "to": 0, "speed": 1.0, "dur": 0.0, "end": "hold", "dx": 0.0,
			"air": {}, "parts": {}, "anti": 0}


static func new_combo():
	return {"clips": [], "opponent": 140.0}


static func _frames_of(src, clip):
	var a = src.action(clip["action"])
	if a == null or a.frames.empty():
		return null
	return a


# the first and last frame (clamped into the action)
static func _range(a, clip):
	var n = a.frames.size()
	var lo = int(clamp(int(clip["from"]), 0, n - 1))
	var hi = int(clamp(int(clip["to"]) if int(clip["to"]) >= 0 else n - 1, lo, n - 1))
	return [lo, hi]


# seconds the clip's frames take at its speed, before dur stretches or squeezes them
static func natural_seconds(src, clip, hold_seconds = 0.2):
	if clip["kind"] == "wait":
		return 0.0
	var a = _frames_of(src, clip)
	if a == null:
		return 0.05
	var r = _range(a, clip)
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
static func _frame_pos(src, clip, a, local, hold_seconds):
	var r = _range(a, clip)
	var sp = max(float(clip["speed"]), 0.05)
	var acc = 0.0
	for i in range(r[0], r[1] + 1):
		var d = src.frame_seconds(a.frames[i], hold_seconds) / sp
		if local < acc + d or i == r[1]:
			return float(i - r[0]) + clamp((local - acc) / max(d, 0.0001), 0.0, 0.9999)
		acc += d
	return 0.0


# what the fighter shows, where it stands and how high it is at time t:
#   {"frame": the source frame (a dictionary), "index": its frame number in its action, "pos": position in the clip's range (float),
#    "clip": clip number, "x": sprite px forward of where the combo began, "y": sprite px up, "phase": "startup" / "contact" / "recovery" / "", "end": true at the very end}
static func pose_at(src, tl, clips, t, idle = null):
	var seg = segment_at(tl, t)
	if seg == null:
		return {}
	var c = clips[seg["i"]]
	var u = clamp(t - seg["t0"], 0.0, seg["dur"])
	var k = u / max(seg["dur"], 0.0001)
	var out = {"clip": seg["i"], "x": lerp(seg["x0"], seg["x1"], k), "y": 0.0, "phase": "", "end": t >= tl["total"]}
	var hs = tl["hold_seconds"]
	if c["kind"] == "wait":
		var f = _idle_frame(src, idle, t, hs)
		out["frame"] = f["frame"]
		out["index"] = f["index"]
		out["pos"] = 0.0
		return out
	var a = _frames_of(src, c)
	if a == null:
		return {}
	var nat = seg["nat"]
	var local = u
	if seg["dur"] < nat:
		local = u * nat / max(seg["dur"], 0.0001)                       # shorter than natural: the frames play faster to fit
	elif local >= nat:
		if c["end"] == "loop":
			local = fposmod(local, nat)
		else:
			local = nat - 0.0001                                           # held on the last frame
	var pos = _frame_pos(src, c, a, local, hs)
	var r = _range(a, c)
	out["pos"] = pos
	out["index"] = r[0] + int(pos)
	out["frame"] = a.frames[out["index"]]
	var parts = c["parts"]
	if typeof(parts) == TYPE_DICTIONARY and not parts.empty():
		var n_up = int(parts.get("startup", 0))
		var n_con = int(parts.get("contact", 0))
		if pos < n_up:
			out["phase"] = "startup"
		elif pos < n_up + n_con:
			out["phase"] = "contact"
		else:
			out["phase"] = "recovery"
	out["y"] = lift_at(c, pos, r[1] - r[0] + 1)
	return out


# how far off the ground the clip's leap puts the fighter at position `pos` of its `n` frames
static func lift_at(clip, pos, n):
	var air = clip["air"]
	if typeof(air) != TYPE_DICTIONARY or air.empty():
		return 0.0
	var peak = float(air.get("peak", 0.0))
	var land = float(air.get("land", 0.0))
	if peak <= 0.0 and land <= 0.0:
		return 0.0
	var parts = clip["parts"]
	var n_up = n
	var n_con = 0
	var n_rec = 0
	if typeof(parts) == TYPE_DICTIONARY and not parts.empty():
		n_up = int(parts.get("startup", 0))
		n_con = int(parts.get("contact", 0))
		n_rec = int(parts.get("recovery", 0))
	if pos < n_up:
		if ChoreoKit.air_uses_frames(air):
			return ChoreoKit.air_height_at_frame(air, pos, n_up, int(clip.get("anti", max(n_up - 1, 0))))
		return ChoreoKit.air_height_q(air, pos / max(float(n_up), 1.0))
	if pos < n_up + n_con:
		return land
	if air.get("descend", false) and n_rec > 0:
		return ChoreoKit.air_descent(air, (pos - n_up - n_con) / float(n_rec))
	return land


# the standing loop (the idle role) at time t
static func _idle_frame(src, idle, t, hold_seconds):
	var aid = 0
	var lo = 0
	var hi = -1
	if typeof(idle) == TYPE_DICTIONARY:
		aid = idle.get("action", 0)
		lo = int(idle.get("from", 0))
		hi = int(idle.get("to", -1))
	var a = src.action(aid)
	if a == null or a.frames.empty():
		a = src.action(0)
	if a == null or a.frames.empty():
		return {"frame": null, "index": 0}
	var n = a.frames.size()
	lo = int(clamp(lo, 0, n - 1))
	hi = int(clamp(hi if hi >= 0 else n - 1, lo, n - 1))
	var total = 0.0
	for i in range(lo, hi + 1):
		total += src.frame_seconds(a.frames[i], hold_seconds)
	var local = fposmod(t, max(total, 0.05))
	var acc = 0.0
	for i in range(lo, hi + 1):
		acc += src.frame_seconds(a.frames[i], hold_seconds)
		if local < acc:
			return {"frame": a.frames[i], "index": i}
	return {"frame": a.frames[hi], "index": hi}


# ---- making clips from the mapping -------------------------------------------------------------------------------------

# an attack the player mapped: all of its frames, its leap, and the phases
static func clip_for_attack(src, mapping, entry):
	var c = new_clip("attack")
	var aid = entry["action"]
	var a = src.action(aid)
	c["action"] = aid
	c["label"] = str(entry.get("name", "action %s" % str(aid))) + " (" + str(entry.get("dir", "")) + ")"
	c["from"] = 0
	c["to"] = a.frames.size() - 1 if a != null else 0
	c["end"] = "hold"
	if a != null:
		var parts = MugenBuilder.attack_parts(src, a, entry)
		c["parts"] = {"startup": parts["startup"].size(), "contact": parts["contact"].size(), "recovery": parts["recovery"].size()}
		c["anti"] = int(entry.get("anticipation", max(parts["startup"].size() - 1, 0)))
	if typeof(entry.get("air", null)) == TYPE_DICTIONARY:
		c["air"] = entry["air"].duplicate()
	return c


# a role the player assigned (a movement, a stance, a dodge, a hit ...). Movement gets the fighter's real speed from its constants.
static func clip_for_role(src, mapping, role):
	var r = MugenBuilder.role_of(mapping, role)
	if r == null:
		return null
	var use_role = role
	var dodge = mapping.get("dodge", {})
	if role.begins_with("dodge_") and typeof(dodge) == TYPE_DICTIONARY and str(dodge.get("mode", "move_anim")) == "move":
		var st = MugenBuilder.role_of(mapping, "neutral")         # "only move away": it stays in its stance and slides
		if st == null:
			st = MugenBuilder.role_of(mapping, "idle")
		if st != null:
			r = st
	var a = src.action(r["action"])
	var c = new_clip("role")
	c["role"] = role
	c["label"] = role
	c["action"] = r["action"]
	c["from"] = int(r.get("from", 0))
	c["to"] = int(r.get("to", -1)) if int(r.get("to", -1)) >= 0 else (a.frames.size() - 1 if a != null else 0)
	c["speed"] = float(r.get("speed", 1.0))
	c["end"] = str(r.get("end", "hold"))
	var looping = role in ["neutral", "walk_fwd", "walk_back", "run", "run_back"]
	if looping:
		c["end"] = "loop"
		c["dur"] = LOOP_DEFAULT
	var dur = clip_seconds(src, c, float(mapping.get("hold_seconds", 0.2)))
	var mo = src.motion()
	var tps = MugenSource.TICKS_PER_SEC
	var sp = 0.0
	match role:
		"walk_fwd":
			sp = abs(float(mo.get("walk_fwd", 0.0))) * tps
		"walk_back":
			sp = -abs(float(mo.get("walk_back", 0.0))) * tps
		"run":
			sp = abs(float(mo.get("run_fwd", 0.0))) * tps
		"run_back":
			var rb = mo.get("run_back", [0.0])
			sp = -abs(float(rb[0] if typeof(rb) == TYPE_ARRAY else rb)) * tps
		"hop_back":
			var rb2 = mo.get("run_back", [0.0])
			sp = -max(abs(float(rb2[0] if typeof(rb2) == TYPE_ARRAY else rb2)) * tps, 250.0)
		"dash_in":
			sp = max(abs(float(mo.get("run_fwd", 0.0))) * tps * 1.15, 300.0)
	if sp != 0.0:
		c["dx"] = sp * dur
	if role.begins_with("dodge_"):
		var dist = float(dodge.get("distance", 0.0)) if typeof(dodge) == TYPE_DICTIONARY else 0.0
		if dist <= 0.0:
			dist = 0.4 * max(MugenBuilder.measure_height(src, mapping), 60.0)
		c["dx"] = -dist                                              # a dodge always moves AWAY from the enemy
		if role == "dodge_down" and typeof(dodge) == TYPE_DICTIONARY and float(dodge.get("hop", 0.0)) > 0.0:
			c["air"] = {"peak": int(dodge["hop"]), "land": 0}      # a low attack is jumped
	return c


# any frames of any action
static func clip_for_frames(src, aid, from_i, to_i):
	var a = src.action(aid)
	var c = new_clip("frames")
	c["action"] = aid
	c["from"] = from_i
	c["to"] = to_i if to_i >= 0 else (a.frames.size() - 1 if a != null else 0)
	c["label"] = "action %s, frames %d-%d" % [str(aid), c["from"], c["to"]]
	return c


static func clip_wait(seconds = WAIT_DEFAULT):
	var c = new_clip("wait")
	c["label"] = "pause"
	c["dur"] = seconds
	return c


# the text for one row of the clip list
static func describe(src, clip, hold_seconds = 0.2):
	var s = "%s   %.2f s" % [str(clip["label"]), clip_seconds(src, clip, hold_seconds)]
	if abs(float(clip["dx"])) > 0.5:
		s += "   %+d px" % int(round(float(clip["dx"])))
	if typeof(clip["air"]) == TYPE_DICTIONARY and not clip["air"].empty():
		s += "   up %d" % int(max(float(clip["air"].get("peak", 0)), float(clip["air"].get("land", 0))))
	return s

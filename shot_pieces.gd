extends Reference
# A projectile is a list of PIECES. Each piece is one animation plus the options in FIELDS. Exactly one piece "hits":
# it is timed to reach (or peak on) the note's beat. Everything here is a pure function of the moment, so the fight and
# the preview draw the same thing. To add an option: a line in FIELDS, then use it in draws().

const ANCHORS = ["muzzle", "feet", "front", "target", "target_feet", "above_target", "above_front"]
# [key, label, choices (or null for a number / yes-no), default]
const FIELDS = [
	["at", "Starts at", ANCHORS, "muzzle"],
	["move", "Movement", ["stay", "travel", "arc", "stretch", "follow"], "stay"],
	["dest", "Goes to (travel, arc, stretch)", ANCHORS, "target"],
	["when", "Appears (other than the hit piece)", ["before", "fire", "impact"], "fire"],
	["play", "Plays", ["once", "loop"], "once"],
	["offset", "Delay or head start (seconds)", null, 0.0],
	["beat", "Frame on the beat (staying hit piece)", null, 0],
	["dist", "Distance in front (px)", null, 200],
	["x", "Nudge forward (px)", null, 0],
	["y", "Nudge down (px, - is up)", null, 0],
	["count", "Copies", null, 1],
	["spacing", "Space between copies (px)", null, 0],
	["delay", "Time between copies (s)", null, 0.0],
	["face", "Turn to face its path", null, false],
	["layer", "Drawn", ["front", "behind"], "front"],
	["hits", "This one hits", null, false],
	["hold_mode", "During a hold note", ["keep firing", "one shot, stays"], "keep firing"],
	["hold_frame", "Frame it stays on (0 = keeps playing)", null, 0],
	["speed", "Playback speed (1 = as drawn)", null, 1.0],
	["hold_loop_to", "Hold: loop up to frame (0 = freeze)", null, 0],
	["size", "Size (1 = as drawn)", null, 1.0],
	["opacity", "Opacity (1 = solid)", null, 1.0],
	["angle", "Rotate (degrees)", null, 0.0],
	["spin", "Spin (degrees per second)", null, 0.0],
	["center", "Place by the drawing's middle", null, false],
]
const SKY = 420.0             # how high "above" is
const ARC_H = 160.0
const STREAM = 0.12           # a held note: a travelling hit piece is fired again this often
const LINGER = 0.2            # an unanswered shot stays on the player this long
const FLY_ON = 0.5            # a dodged shot keeps going this long

const PRESETS = ["Bullet", "Beam", "Ground burst", "Rain", "Grenade", "Whole beam (drawn full length)"]


static func opt(p, key):
	if p.has(key):
		return p[key]
	for f in FIELDS:
		if f[0] == key:
			return f[3]
	return null


# the pieces a preset is made of; "part" says which of an older projectile's animations suits each
static func preset(name):
	var flash = {"part": "spawn", "at": "muzzle", "when": "fire", "face": true}
	var blast = {"part": "impact", "at": "target", "when": "impact"}
	match name:
		"Bullet":
			return [{"part": "fly", "move": "travel", "play": "loop", "face": true, "hits": true}, flash, blast]
		"Beam":
			return [{"part": "fly", "move": "stretch", "play": "loop", "face": true, "hits": true},
					{"part": "spawn", "play": "loop", "face": true}, {"part": "impact", "move": "follow", "play": "loop", "face": true}]
		"Whole beam (drawn full length)":
			return [{"part": "fly", "at": "muzzle", "move": "stay", "hits": true, "hold_mode": "one shot, stays"}]
		"Ground burst":
			return [{"part": "fly", "at": "front", "hits": true}]
		"Rain":
			return [{"part": "fly", "at": "above_target", "dest": "target_feet", "move": "travel", "play": "loop", "hits": true,
					"count": 4, "spacing": 70, "delay": 0.08}]
		"Grenade":
			return [{"part": "fly", "dest": "target_feet", "move": "arc", "play": "loop", "hits": true},
					{"part": "impact", "at": "target_feet", "when": "impact"}]
	return []


# the pieces of a built projectile; one built before pieces existed is read as a bullet or a beam
static func pieces_of(proj):
	if not proj.get("pieces", []).empty():
		return proj.pieces
	var out = []
	for p in preset("Beam" if proj.kind == "beam" else "Bullet"):
		if proj.get(p.part, "") != "":
			var q = p.duplicate()
			q["anim"] = proj[p.part]
			out.append(q)
	return out


static func hit_piece(pieces):
	for p in pieces:
		if opt(p, "hits"):
			return p
	return pieces[0] if not pieces.empty() else null


static func has_art(pack, proj):
	if proj == null:
		return false
	var h = hit_piece(pieces_of(proj))
	return h != null and pack.has_anim(h.get("anim", ""))


static func anchor(name, p, c):
	var v = c.from
	match str(name):
		"feet":
			v = c.feet
		"front":
			v = c.feet + Vector2(-float(opt(p, "dist")), 0)
		"target":
			v = c.target
		"target_feet":
			v = c.target_feet
		"above_target":
			v = c.target_feet + Vector2(0, -SKY)
		"above_front":
			v = c.feet + Vector2(-float(opt(p, "dist")), -SKY)
	return v + Vector2(-float(opt(p, "x")), float(opt(p, "y")))


static func _beat_time(pack, p):
	var frames = pack.animations[p.anim].frames
	var s = 0.0
	for i in range(int(min(float(opt(p, "beat")), frames.size() - 1))):
		s += float(frames[i].d)
	return s


static func speed_of(p):
	return max(float(opt(p, "speed")), 0.05)


# seconds before the hit that a shot of `proj` is released. A piece that stays put (burst, whole beam) needs no flight time:
# it starts on the attack's release frame and its "frame on the beat" lands on the note.
static func travel_for(pack, proj, usual):
	var h = hit_piece(pieces_of(proj))
	if h == null or not pack.has_anim(h.get("anim", "")) or str(opt(h, "move")) != "stay":
		return usual
	return clamp(_beat_time(pack, h) / speed_of(h) - float(opt(h, "offset")), 0.02, 2.0)


# the clock of a piece that stays put, on screen from `start` for `length` real seconds: the animation time to show, and when
# it ends; [] when not showing. On a hold note a "frame it stays on" is played up to, kept until you let go, then played out.
static func _stay_clock(p, c, t, start, length):
	var sp = speed_of(p)
	var e = t - start
	var end = start + length
	if c.hold > 0.0:
		if int(opt(p, "hold_frame")) > 0:
			var h = held_time(c.pack, p, 0.0) / sp
			var release = max(c.t_hit + c.hold - start, h)
			end += release - h
			if e > h:
				if e < release:
					e = held_time(c.pack, p, e * sp) / sp          # frozen, or looping its frames
				else:
					e -= release - h
		else:
			end += c.hold
			if length > 0.0:
				e = fmod(max(e, 0.0), length)
	if t < start or t >= end:
		return []
	return [e * sp, end]


# the hit piece at time t for one arrival `th`: null when it is not on screen
# the hit piece of a held note that is to arrive once and stay there
static func freezes(p, c):
	return c.hold > 0.0 and str(opt(p, "hold_mode")) == "one shot, stays"


# the animation time that shows frame `hold_frame` (1 = first), or `e` when none is set
static func held_time(pack, p, e):
	var n = int(opt(p, "hold_frame"))
	if n <= 0 or not pack.animations.has(p.anim):
		return e
	var frames = pack.animations[p.anim].frames
	var first = int(min(n - 1, frames.size() - 1))
	var start = 0.0
	for i in range(first):
		start += float(frames[i].d)
	var to = int(min(int(opt(p, "hold_loop_to")), frames.size()))
	if to <= first + 1:
		return start + 0.001                  # freeze on the one frame
	var length = 0.0
	for i in range(first, to):
		length += float(frames[i].d)
	return start + 0.001 + fposmod(max(e - start, 0.0), max(length - 0.002, 0.001))


static func size_of(p):
	return clamp(float(opt(p, "size")), 0.05, 10.0)


static func _hit_state(p, c, t, th, stream):
	var move = str(opt(p, "move"))
	var a = anchor(opt(p, "at"), p, c)
	var b = anchor(opt(p, "dest"), p, c)
	var dodged = c.outcome == "dodge"
	var answered = not dodged and c.outcome != "" and c.hold <= 0.0 and t >= c.outcome_t
	var dep = th - c.travel
	var rot = (b - a).angle() - PI if opt(p, "face") else 0.0
	if move == "travel" or move == "arc":
		var u = (t - dep) / c.travel
		var stay = c.hold if freezes(p, c) and not dodged else 0.0
		var limit = 1.0 + ((FLY_ON if dodged else LINGER) + stay) / c.travel
		if u < 0.0 or u > limit or (answered and not stream):
			return null
		if not dodged:
			if stream and u > 1.0:
				return null
			u = min(u, 1.0)
		var pos = a.linear_interpolate(b, u)
		if move == "arc":
			pos.y -= sin(min(u, 1.0) * PI) * ARC_H
		var shown = (t - dep) * speed_of(p)
		if freezes(p, c) and not dodged and t >= th:
			shown = held_time(c.pack, p, shown)
		return {"pos": pos, "e": shown, "rot": rot}
	if move == "stretch":
		var head = (t - dep) / c.travel
		var tail = (t - dep - max(c.hold, 0.15)) / c.travel
		if not dodged:
			head = min(head, 1.0)
		if head <= 0.0 or tail >= (1.0 + FLY_ON / c.travel if dodged else 1.0) or answered:
			return null
		var p0 = a.linear_interpolate(b, max(tail, 0.0))
		var shown2 = (t - dep) * speed_of(p)
		if freezes(p, c) and t >= th:
			shown2 = held_time(c.pack, p, shown2)
		return {"pos": a.linear_interpolate(b, head), "e": shown2, "rot": (b - a).angle() - PI, "p0": p0}
	var lead = _beat_time(c.pack, p) / speed_of(p)
	var length = c.pack.anim_length(p.anim) / speed_of(p)
	var start = th + float(opt(p, "offset")) - lead
	var clock = _stay_clock(p, c, t, start, length)
	if clock.empty():
		return null
	return {"pos": a, "e": clock[0], "rot": 0.0}


# everything to draw for one attack at time t.
# c: pack, from, feet, target, target_feet, travel, t_hit, hold, outcome ("", "hit", "parry", "dodge"), outcome_t
static func draws(pieces, c, t):
	var out = []
	var hit = hit_piece(pieces)
	if hit == null or not c.pack.has_anim(hit.get("anim", "")):
		return out
	var main = null                 # where the hit piece is now, for "follow"
	var streams = 1
	var move = str(opt(hit, "move"))
	if c.hold > 0.0 and (move == "travel" or move == "arc") and not freezes(hit, c):
		streams = int(c.hold / STREAM) + 1
	var n = int(max(1.0, float(opt(hit, "count"))))
	for i in range(n):
		var shift = Vector2((i - (n - 1) * 0.5) * float(opt(hit, "spacing")), 0)
		for k in range(streams):
			var st = _hit_state(hit, c, t, c.t_hit + i * float(opt(hit, "delay")) + k * STREAM, streams > 1)
			if st == null:
				continue
			st.pos += shift
			if st.has("p0"):
				st.p0 += shift
			st["anim"] = hit.anim
			st["behind"] = str(opt(hit, "layer")) == "behind"
			st["main"] = true
			st["angle"] = float(opt(hit, "angle")) + float(opt(hit, "spin")) * float(st.e) / speed_of(hit)
			st["center"] = bool(opt(hit, "center"))
			st["size"] = size_of(hit)
			st["opacity"] = float(opt(hit, "opacity"))
			out.append(st)
			if main == null:
				main = st

	# the other pieces
	var hit_end = c.t_hit + c.hold
	if move == "stretch":
		hit_end = c.t_hit + max(c.hold, 0.15)
	elif move == "stay" or move == "follow":
		hit_end = c.t_hit + (c.pack.anim_length(hit.anim) - _beat_time(c.pack, hit)) / speed_of(hit) + c.hold
	for p in pieces:
		if p == hit or not c.pack.has_anim(p.get("anim", "")):
			continue
		var when = str(opt(p, "when"))
		var how = str(opt(p, "move"))
		var at = str(opt(p, "at"))
		if when == "impact" and c.outcome == "dodge" and (at == "target" or at == "target_feet"):
			continue                # it never touched you
		var length = c.pack.anim_length(p.anim) / speed_of(p)
		var looping = str(opt(p, "play")) == "loop"
		var m = int(max(1.0, float(opt(p, "count"))))
		for i in range(m):
			var start = c.t_hit - c.travel
			if when == "before":
				start -= length
			elif when == "impact":
				start = c.t_hit
			start += float(opt(p, "offset")) + i * float(opt(p, "delay"))
			var shift = Vector2((i - (m - 1) * 0.5) * float(opt(p, "spacing")), 0)
			var item = {"anim": p.anim, "e": (t - start) * speed_of(p), "rot": 0.0, "size": size_of(p), "opacity": float(opt(p, "opacity")), "angle": float(opt(p, "angle")) + float(opt(p, "spin")) * max(t - start, 0.0), "center": bool(opt(p, "center")), "behind": str(opt(p, "layer")) == "behind"}
			if how == "follow":
				if main == null:
					continue
				item.pos = main.pos
				item.e = main.e
				item.rot = main.rot
			else:
				var a = anchor(at, p, c)
				var b = anchor(opt(p, "dest"), p, c)
				var end = start + length
				if how == "travel" or how == "arc":
					end = start + c.travel
				elif looping:
					end = max(hit_end, start + length) if when != "before" else c.t_hit - c.travel
				if how == "stay" and not looping and c.hold > 0.0 and int(opt(p, "hold_frame")) > 0:
					var clock = _stay_clock(p, c, t, start, length)          # a flash that holds its frame too
					if clock.empty():
						continue
					item.e = clock[0]
				elif t < start or t >= end:
					continue
				item.pos = a
				if how == "travel" or how == "arc" or how == "stretch":
					var u = clamp((t - start) / c.travel, 0.0, 1.0)
					item.pos = a.linear_interpolate(b, u)
					if how == "arc":
						item.pos.y -= sin(u * PI) * ARC_H
					if how == "stretch":
						item["p0"] = a
				if opt(p, "face") and (how != "stay" or at == "muzzle"):
					item.rot = (b - a).angle() - PI
			item.pos += shift
			out.append(item)
	return out


# how far back the player has to go to get clear of a burst standing on the ground (0 for anything that travels)
static func backoff(pack, proj, c, p_front):
	if float(proj.get("backoff", 0.0)) > 0.0:
		return float(proj.backoff)
	var h = hit_piece(pieces_of(proj))
	if h == null or str(opt(h, "move")) != "stay" or not ["front", "feet", "target_feet"].has(str(opt(h, "at"))):
		return 0.0
	var edge = anchor(opt(h, "at"), h, c).x - proj.canvas.x * 0.5 * size_of(h)      # the side of the burst facing the player
	return max(0.0, c.target_feet.x + p_front - edge)


# fills cfg.drawable and cfg.travels for MoveKit.prepare
static func describe(pack, cfg):
	cfg["drawable"] = {}
	cfg["travels"] = {}
	for id in pack.projectiles:
		var proj = pack.projectile(id)
		if has_art(pack, proj):
			cfg.drawable[str(id)] = true
			cfg.travels[str(id)] = travel_for(pack, proj, cfg.travel)


# moves set to ranged that have nothing to shoot
static func unarmed(pack, cfg):
	var out = []
	for id in pack.moves:
		if FightKit.move_is_ranged(pack.moves[id], cfg.ranged) and not cfg.drawable.has(str(pack.moves[id].get("projectile", ""))):
			out.append(id)
	return out

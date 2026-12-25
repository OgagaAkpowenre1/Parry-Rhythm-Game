extends Reference
# What the fighters do between blows: a pool of MOVES (below), chosen once for the whole chart and drawn ON TOP of the planner's
# spacing. Every move starts and ends at zero, so nothing here can change when or where a blow lands. The same chart and
# settings always give the same fight.
#
# Settings, later ones winning: DEFAULTS < user://movement.json < <chart>.movement.json. See DEFAULTS for every key.

const USER_FILE = "user://movement.json"

const DEFAULTS = {
	"enabled": true,
	"energy": -1.0,        # 0 calm .. 1 frantic; -1 = follow the song (how thick the notes are around each moment)
	"speed": 1.0,          # how fast moves play (0.25 .. 3)
	"busyness": 1.0,       # 0 no moves, 1 normal, 3 almost no rest between them
	"distance": 1.0,       # how far moves travel
	"height": 1.0,         # how high jumps go
	"jumps": 1.0,          # how often jumping moves are picked (0 = never)
	"taunts": 1.0,         # how often taunts are picked (0 = never)
	"settle": 0.6,         # big moves end this long before the next hit (the ring starts closing then)
	"moves": {},           # {"weave": 2.0, "shove": 0} : how often each move is picked (0 = off)
	"custom_moves": {},    # your own moves, written like the ones in MOVES
	"phrases": {           # multipliers inside a phrase style
		"pressure": {"distance": 0.8, "busyness": 1.2, "jumps": 0.6},
		"zoning": {"distance": 1.3, "jumps": 1.5, "busyness": 0.9},
		"flurry": {"distance": 0.6, "speed": 1.2, "jumps": 0.4},
		"finisher": {"distance": 1.2, "speed": 1.1},
	},
}

# e = the enemy, p = the player. A key is [when 0..1, toward the opponent, up, animation]; distances are in fighter heights and
# the animation plays from that key on. "" keeps whatever the fighter was doing.
const MOVES = {
	"weave": {"dur": 0.6, "energy": 0.6, "big": false,
		"e": [[0, 0, 0, "crouch"], [0.3, -0.15, 0, "walk_fwd"], [0.6, 0.12, 0, "crouch"], [1, 0, 0, ""]], "p": []},
	"feint": {"dur": 0.5, "energy": 0.7, "big": false,
		"e": [[0, 0, 0, "dash_in"], [0.4, 0.45, 0, "hop_back"], [1, 0, 0, ""]], "p": [[0, 0, 0, ""], [0.3, 0, 0, "walk_back"], [0.55, -0.2, 0, "walk_fwd"], [1, 0, 0, ""]]},
	"hop": {"dur": 0.5, "energy": 0.6, "big": false,
		"e": [[0, 0, 0, "hop_back"], [0.5, -0.25, 0.18, "hop_back"], [1, 0, 0, ""]], "p": []},
	"shove": {"dur": 0.7, "energy": 0.5, "big": false,
		"e": [[0, 0, 0, "walk_fwd"], [0.5, 0.4, 0, "walk_back"], [1, 0, 0, ""]], "p": [[0, 0, 0, "walk_back"], [0.5, -0.4, 0, "walk_fwd"], [1, 0, 0, ""]]},
	"give_ground": {"dur": 0.7, "energy": 0.4, "big": false,
		"e": [[0, 0, 0, "walk_back"], [0.5, -0.4, 0, "walk_fwd"], [1, 0, 0, ""]], "p": [[0, 0, 0, "walk_fwd"], [0.5, 0.4, 0, "walk_back"], [1, 0, 0, ""]]},
	"duck_jump": {"dur": 0.8, "energy": 0.8, "big": true, "jump": true,
		"e": [[0, 0, 0, "jump"], [0.5, 0.25, 0.8, "jump"], [1, 0, 0, ""]], "p": [[0, 0, 0, "crouch"], [0.8, -0.15, 0, "crouch"], [1, 0, 0, ""]]},
	"leap_back_dash": {"dur": 1.2, "energy": 0.7, "big": true, "jump": true,
		"e": [[0, 0, 0, "jump"], [0.2, -0.45, 0.6, "jump"], [0.4, -0.9, 0, "neutral"], [0.7, -0.9, 0, "dash_in"], [1, 0, 0, ""]], "p": []},
	"jump_in": {"dur": 1.1, "energy": 0.8, "big": true, "jump": true,
		"e": [[0, 0, 0, "jump"], [0.25, 0.35, 0.75, "jump"], [0.5, 0.65, 0, "crouch"], [0.65, 0.65, 0, "hop_back"], [0.82, 0.3, 0.2, "hop_back"], [1, 0, 0, ""]],
		"p": [[0, 0, 0, ""], [0.45, 0, 0, "walk_back"], [0.65, -0.3, 0, "walk_fwd"], [1, 0, 0, ""]]},
	"both_leap_apart": {"dur": 1.3, "energy": 0.6, "big": true, "jump": true,
		"e": [[0, 0, 0, "jump"], [0.2, -0.35, 0.55, "jump"], [0.4, -0.7, 0, "neutral"], [0.65, -0.7, 0, "run"], [1, 0, 0, ""]],
		"p": [[0, 0, 0, "jump"], [0.2, -0.35, 0.55, "jump"], [0.4, -0.7, 0, "neutral"], [0.65, -0.7, 0, "run"], [1, 0, 0, ""]]},
	"chase": {"dur": 1.6, "energy": 0.9, "big": true,
		"e": [[0, 0, 0, "run_back"], [0.45, -1.0, 0, "run"], [1, 0, 0, ""]], "p": [[0, 0, 0, ""], [0.15, 0, 0, "run"], [0.55, 0.85, 0, "run_back"], [1, 0, 0, ""]]},
	"bait": {"dur": 1.4, "energy": 0.4, "big": true,
		"e": [[0, 0, 0, "walk_fwd"], [0.35, 0.4, 0, "neutral"], [0.5, 0.4, 0, "hop_back"], [0.65, -0.35, 0, "neutral"], [0.75, -0.35, 0, "walk_fwd"], [1, 0, 0, ""]], "p": []},
	"creep": {"dur": 2.0, "energy": 0.15, "big": true,
		"e": [[0, 0, 0, "walk_back"], [0.3, -0.35, 0, "neutral"], [0.45, -0.35, 0, "crouch"], [0.75, 0.05, 0, "neutral"], [1, 0, 0, ""]], "p": []},
	"face_off": {"dur": 1.8, "energy": 0.05, "big": true,
		"e": [[0, 0, 0, "walk_back"], [0.3, -0.35, 0, "neutral"], [0.75, -0.35, 0, "walk_fwd"], [1, 0, 0, ""]],
		"p": [[0, 0, 0, "walk_back"], [0.3, -0.35, 0, "neutral"], [0.75, -0.35, 0, "walk_fwd"], [1, 0, 0, ""]]},
	"taunt": {"dur": 1.2, "energy": 0.3, "big": true, "taunt": true,
		"e": [[0, 0, 0, "taunt"], [1, 0, 0, ""]], "p": []},
}

# what stands in when a fighter has no such animation
const FALLBACK = {"jump": ["hop_back", "neutral"], "crouch": ["neutral"], "hop_back": ["run_back", "walk_back", "neutral"],
	"dash_in": ["run", "walk_fwd", "neutral"], "run": ["walk_fwd", "neutral"], "run_back": ["walk_back", "neutral"],
	"walk_fwd": ["neutral"], "walk_back": ["neutral"], "taunt": ["neutral"], "neutral": []}

# a character's temperament multiplies how often it picks these
const TEMPERS = {
	"aggressive": {"shove": 2.0, "feint": 1.8, "jump_in": 1.6, "chase": 0.6, "face_off": 0.4, "creep": 0.4},
	"jumpy": {"hop": 2.0, "duck_jump": 2.0, "leap_back_dash": 2.0, "jump_in": 1.8, "both_leap_apart": 1.6, "face_off": 0.5},
	"patient": {"face_off": 2.5, "creep": 2.5, "bait": 1.8, "shove": 0.5, "chase": 0.4, "duck_jump": 0.5},
}


# ---- settings ------------------------------------------------------------------------------------------------------------

static func path_for(chart_path):
	return str(chart_path).get_basename() + ".movement.json"


static func _read(path):
	var f = File.new()
	if path == "" or not f.file_exists(path) or f.open(path, File.READ) != OK:
		return {}
	var r = JSON.parse(f.get_as_text())
	f.close()
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("movement settings: %s is not a JSON object, ignored" % path)
		return {}
	return r.result


static func load_settings(chart_path = ""):
	var out = DEFAULTS.duplicate(true)
	for path in [USER_FILE, path_for(chart_path) if chart_path != "" else ""]:
		var u = _read(path)
		for k in u:
			if not out.has(k):
				continue
			if typeof(out[k]) == TYPE_DICTIONARY:
				if typeof(u[k]) == TYPE_DICTIONARY:
					for n in u[k]:
						out[k][n] = u[k][n]
			elif k == "enabled":
				out[k] = bool(u[k])
			else:
				out[k] = float(u[k])
	return out


static func save_settings(path, s):
	var f = File.new()
	if f.open(path, File.WRITE) != OK:
		return false
	f.store_string(JSON.print(s, "\t"))
	f.close()
	return true


static func all_moves(s):
	var out = MOVES.duplicate()
	for n in s.get("custom_moves", {}):
		var m = s.custom_moves[n]
		if typeof(m) == TYPE_DICTIONARY and float(m.get("dur", 0.0)) > 0.05 and typeof(m.get("e", null)) == TYPE_ARRAY:
			out[n] = m
	return out


# ---- choosing: the whole chart at once -----------------------------------------------------------------------------------

static func energy_at(entries, i, s):
	if float(s.energy) >= 0.0:
		return clamp(float(s.energy), 0.0, 1.0)
	var t = float(entries[i].t)
	var n = 0
	var j = i
	while j >= 0 and t - float(entries[j].t) <= 4.0:
		n += 1
		j -= 1
	j = i + 1
	while j < entries.size() and float(entries[j].t) - t <= 4.0:
		n += 1
		j += 1
	return clamp((n / 8.0 - 0.4) / 1.8, 0.0, 1.0)


static func _hash(t, k):
	var v = (int(round(t * 1000.0)) + 977 * k + 7919) * 2654435761 % 4294967296
	return int(abs(((v >> 13) ^ v) % 100000))


# [{"t0", "t1", "name", "distance", "height"}] in time order
static func book(entries, s, temperament = "", taunt_len = 0.0):
	var out = []
	if not s.enabled or float(s.busyness) <= 0.0:
		return out
	var moves = all_moves(s)
	var recent = []
	var last_taunt = -100.0
	var free_from = 1.0
	for i in range(entries.size()):
		var a = entries[i]
		var mult = s.phrases.get(str(a.get("style", "duel")), {})
		var energy = energy_at(entries, i, s)
		var speed = clamp(float(s.speed) * float(mult.get("speed", 1.0)) * lerp(0.7, 1.35, energy), 0.25, 3.0)
		var busy = float(s.busyness) * float(mult.get("busyness", 1.0))
		var jumps = float(s.jumps) * float(mult.get("jumps", 1.0))
		var big_end = float(a.t) - max(float(s.settle), 0.15)
		var small_end = float(a.t) - 0.15
		var t = free_from
		var k = 0
		while busy > 0.0 and k < 64:
			var pool = []
			var total = 0.0
			for name in moves:
				var m = moves[name]
				var dur = float(m.dur) / speed
				if m.get("taunt", false):
					dur = max(taunt_len, float(m.dur))           # a taunt plays at its own speed
				var room = (big_end if m.get("big", false) else small_end) - t
				if room < dur * 0.75:
					continue
				var w = float(s.moves.get(name, 1.0)) * (1.0 - 0.8 * abs(float(m.get("energy", 0.5)) - energy))
				w *= TEMPERS.get(temperament, {}).get(name, 1.0)
				if m.get("jump", false):
					w *= jumps
				if m.get("taunt", false):
					w *= float(s.taunts) if t - last_taunt >= 6.0 else 0.0
				if m.get("big", false):
					w *= 1.0 + dur                               # where there is room, use it
				if w > 0.0:
					pool.append([name, w, min(dur, room)])
					total += w
			if pool.empty():
				break
			var fresh = []
			var fresh_total = 0.0
			for c in pool:
				if not recent.has(c[0]):
					fresh.append(c)
					fresh_total += c[1]
			if not fresh.empty():
				pool = fresh
				total = fresh_total
			var roll = _hash(float(a.t), k) / 100000.0 * total
			var pick = pool[pool.size() - 1]
			for c in pool:
				roll -= c[1]
				if roll <= 0.0:
					pick = c
					break
			out.append({"t0": t, "t1": t + pick[2], "name": pick[0],
					"distance": float(s.distance) * float(mult.get("distance", 1.0)), "height": float(s.height)})
			recent.append(pick[0])
			if recent.size() > 2:
				recent.pop_front()
			if moves[pick[0]].get("taunt", false):
				last_taunt = t
			t += pick[2] + lerp(1.2, 0.08, energy) / busy
			k += 1
		free_from = float(a.t) + FightKit.hold_len(a) + 0.2
	return out


# ---- playing ---------------------------------------------------------------------------------------------------------------

static func _track(keys, u, dur):
	var none = [0.0, 0.0, "", 0.0]
	if keys.size() < 2:
		return none
	var i = 0
	while i < keys.size() - 2 and u >= float(keys[i + 1][0]):
		i += 1
	var a = keys[i]
	var b = keys[i + 1]
	var v = clamp((u - float(a[0])) / max(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0)
	var fwd = lerp(float(a[1]), float(b[1]), v * v * (3.0 - 2.0 * v))
	var rise = float(b[2]) - float(a[2])
	var ease_v = sin(v * PI * 0.5) if rise > 0.0 else 1.0 - cos(v * PI * 0.5)     # up fast, down faster at the end
	# the first and last keys are forced to zero so a hand-written move can never leave a fighter displaced
	if i + 1 == keys.size() - 1:
		fwd = lerp(float(a[1]), 0.0, v * v * (3.0 - 2.0 * v))
		rise = -float(a[2])
		ease_v = 1.0 - cos(v * PI * 0.5)
	return [fwd, float(a[2]) + rise * ease_v, str(a[3]), (u - float(a[0])) * dur]


# the move on at time t as {"name", "e": [forward, up, animation, seconds into it], "p": [...]}, or {} when nothing is
static func sample(list, moves, t):
	var lo = 0
	var hi = list.size() - 1
	while lo <= hi:
		var mid = (lo + hi) / 2
		var m = list[mid]
		if t < m.t0:
			hi = mid - 1
		elif t >= m.t1:
			lo = mid + 1
		else:
			var def = moves[m.name]
			var u = (t - m.t0) / (m.t1 - m.t0)
			var out = {"name": m.name}
			for side in ["e", "p"]:
				var k = _track(def.get(side, []), u, m.t1 - m.t0)
				out[side] = [k[0] * m.distance, k[1] * m.height, k[2], k[3]]
			return out
	return {}


# The offsets in game px and the texture keys for this moment. cfg carries "movement" (settings); the book is built once per chart.
static func at(entries, t, cfg, enemy_pack, player_pack):
	var s = cfg.get("movement", null)
	if s == null or not s.enabled or entries.empty():
		return {}
	if not cfg.has("movebook"):
		var taunt = 0.0
		if enemy_pack.has_role("taunt"):
			taunt = enemy_pack.anim_length(enemy_pack.role_anim("taunt"))
		var own = s.duplicate()
		if not enemy_pack.has_role("taunt"):
			own["taunts"] = 0.0
		cfg["movebook"] = book(entries, own, str(enemy_pack.data.get("temperament", "")), taunt)
		cfg["moveset"] = all_moves(s)
	var m = sample(cfg.movebook, cfg.moveset, t)
	if m.empty():
		return {}
	var eh = enemy_pack.height if enemy_pack.height > 0.0 else 160.0
	var ph = player_pack.height if player_pack.height > 0.0 else 160.0
	return {"name": m.name,
		"enemy": Vector2(-m.e[0] * eh, -m.e[1] * eh), "player": Vector2(m.p[0] * ph, -m.p[1] * ph),
		"enemy_frame": frame(enemy_pack, m.e[2], m.e[3]), "player_frame": frame(player_pack, m.p[2], m.p[3])}


# the frame of `role` (or what stands in for it) `e` seconds in; "" = keep what the fighter is showing
static func frame(pack, role, e):
	if role == "":
		return ""
	for r in [role] + FALLBACK.get(role, []):
		if pack.has_role(r):
			var id = pack.role_anim(r)
			if not ["walk_fwd", "walk_back", "run", "run_back", "neutral"].has(r):
				e = min(e, pack.anim_length(id) - 0.001)          # a jump or a crouch plays once and holds
			return pack.anim_frame(id, max(e, 0.0))
	return ""


# never let the two walk through each other: shares out whatever overlap the moves would cause
static func keep_apart(player_x, enemy_x, base_gap, min_gap):
	var short = min(min_gap, base_gap) - (enemy_x - player_x)
	return short * 0.5 if short > 0.0 else 0.0

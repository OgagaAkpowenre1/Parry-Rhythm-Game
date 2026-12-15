class_name MugenBuilder
extends Reference
# Turns a MUGEN fighter (MugenSource) plus the player's MAPPING into a normal character package
# (character.json + poses/*.png) that character_pack.gd / move_kit.gd / battle.gd already load.
#
# The mapping is a plain Dictionary, saved by the mapper as mapping.json:
#   {
#     "version": 1, "name": "kfm",
#     "use": "enemy" | "player",     enemy: faces LEFT (sprites are mirrored); player: faces right
#     "scale": 2,                    whole-number pixel scaling, nearest neighbour (keeps pixel art crisp)
#     "hold_seconds": 0.2,           how long a "-1 = hold forever" frame shows in an animation
#     "idle": "0",                   the action that loops while standing
#     "poses": { "stagger": {"action": "5000", "frame": 0}, "hit_up": {...}, ... },
#     "attacks": [ {"action": "200", "dir": "side", "anticipation": 1}, ... ]
#   }
#
# NOTHING is guessed. Every slot the game needs must be assigned, or validate() says which is not,
# and build() refuses to write anything.
#
# How an attack action becomes a move (from its hitboxes, as MUGEN defines them):
#   startup  = frames before the first frame that has an attack box (Clsn1)
#   contact  = from the first to the last frame that has an attack box
#   recovery = frames after the last attack-box frame
# `anticipation` is the startup frame the enemy holds while the player reads the attack.

const DIRS = ["up", "side", "down"]
const REC_FRAMES = 4
const IDLE_SLOTS_PER_SEC = 24.0
const RECOVERY_FALLBACK = 0.1      # seconds the last attack frame is held when an action has no frames after it
const POSE_SLOTS = ["stagger", "hit_up", "hit_side", "hit_down", "strike_up", "strike_side",
		"strike_down", "dodge_up", "dodge_side", "dodge_down"]


# ---- the mapping -----------------------------------------------------------------------------------

static func new_mapping(fighter_name):
	return {"version": 1, "name": fighter_name, "use": "enemy", "scale": 2, "hold_seconds": 0.2,
			"idle": "", "poses": {}, "attacks": []}


# the pose slots battle.gd looks up for this use
static func required_slots(use):
	if use == "player":
		return ["hit_up", "hit_side", "hit_down", "strike_up", "strike_side", "strike_down",
				"dodge_up", "dodge_side", "dodge_down"]
	return ["stagger", "hit_up", "hit_side", "hit_down"]


static func set_idle(m, aid):
	m["idle"] = str(int(aid))


static func set_pose(m, slot, aid, frame):
	m["poses"][slot] = {"action": str(int(aid)), "frame": int(frame)}


static func set_attack(m, aid, dir, anticipation):
	var key = str(int(aid))
	for e in m["attacks"]:
		if str(e["action"]) == key:
			e["dir"] = dir
			e["anticipation"] = int(anticipation)
			return
	m["attacks"].append({"action": key, "dir": dir, "anticipation": int(anticipation)})


static func attack_entry(m, aid):
	var key = str(int(aid))
	for e in m["attacks"]:
		if str(e["action"]) == key:
			return e
	return null


# remove every role this action has (idle, attack, poses)
static func clear_action(m, aid):
	var key = str(int(aid))
	if str(m["idle"]) == key:
		m["idle"] = ""
	for slot in m["poses"].keys():
		if str(m["poses"][slot]["action"]) == key:
			m["poses"].erase(slot)
	for i in range(m["attacks"].size() - 1, -1, -1):
		if str(m["attacks"][i]["action"]) == key:
			m["attacks"].remove(i)


# short labels for every role the action has, e.g. ["IDLE", "ATK side", "hit_up"]
static func roles_of(m, aid):
	var key = str(int(aid))
	var out = []
	if str(m["idle"]) == key:
		out.append("IDLE")
	var e = attack_entry(m, aid)
	if e != null:
		out.append("ATK " + str(e["dir"]))
	for slot in POSE_SLOTS:
		if m["poses"].has(slot) and str(m["poses"][slot]["action"]) == key:
			out.append(slot)
	return out


# ---- attack anatomy --------------------------------------------------------------------------------

# {"startup": [frame indexes], "contact": [...], "recovery": [...]}; empty lists if no attack boxes
static func attack_parts(src, a):
	var out = {"startup": [], "contact": [], "recovery": []}
	var af = src.attack_frames(a)
	if af.empty():
		return out
	var first = af[0]
	var last = af[af.size() - 1]
	for i in range(a.frames.size()):
		if i < first:
			out["startup"].append(i)
		elif i <= last:
			out["contact"].append(i)
		else:
			out["recovery"].append(i)
	return out


# the engine's own default: hold two thirds of the way through the startup
static func default_anticipation(src, a):
	var n = attack_parts(src, a)["startup"].size()
	return int(clamp(int(n * 2.0 / 3.0), 0, max(n - 1, 0)))


# ---- checking --------------------------------------------------------------------------------------

# every reason this mapping cannot be built yet, in plain words. Empty = ready.
static func validate(src, m):
	var problems = []
	var use = str(m.get("use", "enemy"))
	if use != "enemy" and use != "player":
		problems.append("'use' must be enemy or player")
	var scale = int(m.get("scale", 1))
	if scale < 1 or scale > 8:
		problems.append("scale must be a whole number from 1 to 8")
	if float(m.get("hold_seconds", 0.2)) <= 0.0:
		problems.append("hold_seconds must be above 0")

	if str(m["idle"]) == "":
		problems.append("Idle: no action chosen (the loop that plays while standing)")
	else:
		var ia = src.action(m["idle"])
		if ia == null:
			problems.append("Idle: action %s does not exist in this fighter" % m["idle"])
		elif ia.frames.empty():
			problems.append("Idle: action %s has no frames" % m["idle"])

	for slot in required_slots(use):
		if not m["poses"].has(slot):
			problems.append("Pose '%s' is not assigned" % slot)
	for slot in m["poses"]:
		if not POSE_SLOTS.has(slot):
			problems.append("Pose slot '%s' is not one the game uses" % slot)
			continue
		var p = m["poses"][slot]
		var a = src.action(p["action"])
		if a == null:
			problems.append("Pose '%s': action %s does not exist" % [slot, p["action"]])
		elif int(p["frame"]) < 0 or int(p["frame"]) >= a.frames.size():
			problems.append("Pose '%s': frame %d is outside action %s (it has %d frames)"
					% [slot, int(p["frame"]), p["action"], a.frames.size()])

	if use == "enemy" and m["attacks"].empty():
		problems.append("No attacks mapped: an enemy needs at least one attack action")
	var seen = {}
	for e in m["attacks"]:
		var id = str(e["action"])
		if seen.has(id):
			problems.append("Attack action %s is mapped twice" % id)
		seen[id] = true
		var a = src.action(id)
		if a == null:
			problems.append("Attack: action %s does not exist" % id)
			continue
		if not DIRS.has(str(e["dir"])):
			problems.append("Attack %s: direction must be up, side or down" % id)
		if a.attack_frames.empty():
			problems.append(("Attack %s has no attack boxes (Clsn1), so the game cannot tell when it hits. "
					+ "Use it as a Pose instead, or pick another action") % id)
			continue
		var n = attack_parts(src, a)["startup"].size()
		if int(e["anticipation"]) < 0 or int(e["anticipation"]) > max(n - 1, 0):
			problems.append("Attack %s: anticipation frame %d is outside its %d startup frames"
					% [id, int(e["anticipation"]), n])
	return problems


# things worth knowing that do not stop a build
static func notes(src, m):
	var out = []
	for e in m["attacks"]:
		var a = src.action(e["action"])
		if a == null or a.attack_frames.empty():
			continue
		var parts = attack_parts(src, a)
		if parts["startup"].empty():
			out.append("Attack %s hits on its very first frame: nothing to telegraph, the enemy will stand in idle until the hit" % e["action"])
		elif parts["startup"].size() == 1:
			out.append("Attack %s has only one startup frame" % e["action"])
		if parts["recovery"].empty():
			out.append("Attack %s ends on its last attack frame, so that frame is held for %.1fs as its recovery" % [e["action"], RECOVERY_FALLBACK])
		for fr in a.frames:
			if int(fr.ticks) < 0:
				out.append("Attack %s has a 'hold forever' frame; it will show for %.2fs" % [e["action"], float(m["hold_seconds"])])
				break
	return out


# ---- building --------------------------------------------------------------------------------------

# returns {"ok": bool, "problems": [..], "dir": out_dir, "frames": n, "files": n}
static func build(src, m, out_dir):
	var problems = validate(src, m)
	if not problems.empty():
		return {"ok": false, "problems": problems}
	var hold = float(m.get("hold_seconds", 0.2))
	var scale = int(m.get("scale", 1))
	var mirror = (str(m.get("use", "enemy")) == "enemy")

	var specs = {}      # spec key -> the MUGEN frame to draw
	var frames = {}     # frame id (what the game asks for) -> spec key

	# idle: N equal time slots, each showing whichever frame is on screen then
	var ia = src.action(m["idle"])
	var period = src.action_seconds(ia, hold)
	var n_idle = int(clamp(ceil(period * IDLE_SLOTS_PER_SEC), 8, 48))
	var idle_ids = []
	for k in range(n_idle):
		var fi = src.frame_index_at(ia, (k + 0.5) / float(n_idle) * period, hold)
		var id = "idle_%02d" % k
		frames[id] = _spec(specs, ia.frames[fi])
		idle_ids.append(id)
	frames["idle"] = frames["idle_00"]

	# single-frame poses, each with a 4-frame recovery (the frames that follow it in its action,
	# else the pose held)
	for slot in m["poses"]:
		var p = m["poses"][slot]
		var a = src.action(p["action"])
		var k = int(p["frame"])
		frames[slot] = _spec(specs, a.frames[k])
		var after = []
		for i in range(k + 1, a.frames.size()):
			after.append(i)
		for j in range(REC_FRAMES):
			var fi = k
			if not after.empty():
				fi = after[int(j * after.size() / float(REC_FRAMES))]
			frames["rec_%s_%d" % [slot, j]] = _spec(specs, a.frames[fi])

	# attack moves
	var moves = {}
	for e in m["attacks"]:
		var a = src.action(e["action"])
		var parts = attack_parts(src, a)
		var mid = "atk_" + str(int(e["action"]))
		var mv = {"dir": str(e["dir"]), "startup": [], "anticipation": int(e["anticipation"]),
				"contact": [], "recovery": []}
		for phase in ["startup", "contact", "recovery"]:
			var n = 0
			for i in parts[phase]:
				var fid = "%s_%s%02d" % [mid, phase.left(1), n]
				frames[fid] = _spec(specs, a.frames[i])
				mv[phase].append({"f": fid, "d": src.frame_seconds(a.frames[i], hold)})
				n += 1
		if mv["recovery"].empty():
			# MoveKit plays only the recovery after a hold note, and cannot cope with none
			var last = a.frames[parts["contact"][parts["contact"].size() - 1]]
			frames[mid + "_r00"] = _spec(specs, last)
			mv["recovery"].append({"f": mid + "_r00", "d": RECOVERY_FALLBACK})
		mv["channel"] = mv["contact"].duplicate(true)
		mv["ghost"] = mv["contact"][0]["f"]
		moves[mid] = mv

	# geometry: one canvas big enough for every frame, with the feet at the same spot in all of them
	var rects = {}
	var minx = 0.0
	var miny = 0.0
	var maxx = 0.0
	var maxy = 0.0
	for key in specs:
		var r = src.frame_rect(specs[key])
		if r == null:
			continue
		if mirror:
			r = Rect2(-(r.position.x + r.size.x), r.position.y, r.size.x, r.size.y)
		rects[key] = r
		minx = min(minx, r.position.x)
		miny = min(miny, r.position.y)
		maxx = max(maxx, r.position.x + r.size.x)
		maxy = max(maxy, r.position.y + r.size.y)
	var pad = 2
	var ox = pad - int(minx)
	var oy = pad - int(miny)
	var cw = int(maxx - minx) + 2 * pad
	var ch = int(maxy - miny) + 2 * pad

	var dir = Directory.new()
	if dir.make_dir_recursive(out_dir + "/poses") != OK:
		return {"ok": false, "problems": ["could not create the folder " + out_dir + "/poses"]}

	# bake: each distinct frame once
	var files = {}
	var count = 0
	for key in specs:
		var img = Image.new()
		img.create(cw * scale, ch * scale, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		if rects.has(key):
			var fr = specs[key]
			var base = src.image_of(fr.sprite, str(fr.flip))
			if base == null:
				return {"ok": false, "problems": ["could not load sprite " + str(fr.sprite) + " from " + src.dir]}
			var s = Image.new()
			s.copy_from(base)
			if mirror:
				s.flip_x()
			if scale > 1:
				s.resize(s.get_width() * scale, s.get_height() * scale, Image.INTERPOLATE_NEAREST)
			var r = rects[key]
			img.blit_rect(s, Rect2(0, 0, s.get_width(), s.get_height()),
					Vector2((ox + int(r.position.x)) * scale, (oy + int(r.position.y)) * scale))
		var rel = "poses/p%03d.png" % count
		if img.save_png(out_dir + "/" + rel) != OK:
			return {"ok": false, "problems": ["could not write " + out_dir + "/" + rel]}
		files[key] = rel
		count += 1

	var frame_files = {}
	for id in frames:
		frame_files[id] = files[frames[id]]
	var doc = {
		"format": "rhythm-character", "version": 1,
		"name": str(m["name"]), "style": "melee",
		"telegraph": float(m.get("telegraph", 0.8)),
		"facing": "left" if mirror else "right",
		"canvas": [cw * scale, ch * scale],
		"anchor": [ox * scale, oy * scale],
		"idle": {"frames": idle_ids, "period": period},
		"rec_frames": REC_FRAMES,
		"frames": frame_files,
		"moves": moves,
	}
	var f = File.new()
	if f.open(out_dir + "/character.json", File.WRITE) != OK:
		return {"ok": false, "problems": ["could not write " + out_dir + "/character.json"]}
	f.store_string(JSON.print(doc, "\t"))
	f.close()
	return {"ok": true, "problems": [], "dir": out_dir, "json": out_dir + "/character.json",
			"frames": frames.size(), "files": count, "canvas": Vector2(cw * scale, ch * scale)}


static func _spec(specs, fr):
	var key = "%s|%d|%d|%s" % [("-" if fr.sprite == null else str(fr.sprite)), int(fr.x), int(fr.y), str(fr.flip)]
	specs[key] = fr
	return key


# ---- verifying the result against the game's own code ------------------------------------------------

# Loads the built package with CharacterPack and plays it through MoveKit the way the fight does,
# and reports every frame the game would ask for that does not exist. [] = the game can use it.
static func verify(json_path):
	var problems = []
	var pack = CharacterPack.new()
	if not pack.load_from(json_path):
		return ["the game cannot load it: " + pack.error]
	if not pack.missing.empty():
		problems.append("%d frame file(s) failed to load, first: %s" % [pack.missing.size(), pack.missing[0]])
	var need = []
	for k in range(pack.idle_frames):
		need.append("idle_%02d" % k)
	for slot in POSE_SLOTS:
		if pack.textures.has(slot):
			for j in range(pack.rec_frames):
				need.append("rec_%s_%d" % [slot, j])
	for id in need:
		if not pack.textures.has(id):
			problems.append("frame '%s' is missing" % id)

	var chart = []
	var t = 2.0
	for mid in pack.moves:
		chart.append({"t": t, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid})
		chart.append({"t": t + 1.6, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid, "hold": 0.6})
		chart.append({"t": t + 3.4, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid, "fake": true})
		t += 5.0
	if chart.empty():
		return problems + ["the package has no moves"]
	var cfg = MoveKit.default_cfg(pack, 100.0)
	var entries = MoveKit.prepare(chart, pack, cfg)
	var tt = 0.0
	while tt < t + 2.0:
		var st = MoveKit.state_at(entries, tt, cfg)
		if st.frame != "idle" and not pack.textures.has(st.frame):
			problems.append("the fight would ask for frame '%s' at %.2fs, which does not exist" % [st.frame, tt])
			break
		tt += 1.0 / 60.0
	for a in entries:
		if not pack.textures.has(a.ghost):
			problems.append("ghost frame '%s' does not exist" % a.ghost)
	return problems

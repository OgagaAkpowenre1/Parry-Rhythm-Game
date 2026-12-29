class_name MugenSource
extends Reference
# A MUGEN fighter imported by mugen_import.py: fighter.json plus its sprites/ folder.
#
# This class only READS and MEASURES. It never decides what an action means (that is the mapper's
# job), and it never guesses: a missing sprite is an error, not a substitute.
#
#   var src = MugenSource.new()
#   if not src.load_from("res://fighters/kfm/fighter.json"):
#       push_error(src.error)
#   src.action(200)              the action dictionary (frames, loop_start, attack_frames ...)
#   src.texture_of("200_2", "")  the sprite as a texture (flip is "", "H", "V" or "HV")
#   src.frame_rect(frame)        where that frame's sprite sits, in px from the fighter's origin
#
# Units: MUGEN time is in ticks, 60 per second. A frame time of -1 means "hold forever"; wherever a
# duration in seconds is needed, that frame is given `hold_seconds` instead (a setting, never silent).

const TICKS_PER_SEC = 60.0

var path = ""
var dir = ""
var error = ""
var name = ""
var actions = {}        # "200" -> {"frames": [...], "loop_start", "ticks_total", "attack_frames", ...}
var sprites = {}        # "200_0" -> {"file", "axis": [x, y], "size": [w, h]}
var warnings = []
var import_report = {}   # what the importer could not do (blank frames, skipped sprites ...), as it wrote it
var _blank_cache = {}    # sprite id -> true when that sprite cannot be shown
var _images = {}        # "id|flip" -> Image
var _textures = {}      # "id|flip" -> ImageTexture
var hints = {}          # what the .cns / .st files say about projectiles (hints.json, may be empty)
var source_def = ""     # the .def it was imported from, when the importer recorded it


func load_from(json_path) -> bool:
	path = json_path
	dir = json_path.get_base_dir()
	var f = File.new()
	if f.open(json_path, File.READ) != OK:
		error = "cannot open " + json_path
		return false
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		error = "bad JSON in " + json_path
		return false
	var data = parsed.result
	if data.get("format", "") != "rhythm-mugen-source":
		error = json_path + " is not a rhythm-mugen-source file (make it with mugen_import.py)"
		return false
	name = str(data.get("name", ""))
	actions = data.get("actions", {})
	sprites = data.get("sprites", {})
	warnings = data.get("warnings", [])
	import_report = data.get("import_report", {}) if typeof(data.get("import_report", {})) == TYPE_DICTIONARY else {}
	if actions.empty():
		error = json_path + " has no actions"
		return false
	source_def = str(data.get("source", {}).get("def", ""))
	reload_hints()
	return true


# ---- sequences ----------------------------------------------------------------------------------------
# A sequence is an action made of clips of other actions: [{"action", "from", "to", "speed"}, ...] played one after another
# (a jump launch, the in-air frame, a dive strike, a landing). The mapping keeps the recipe; this turns it into an ordinary
# ACTION of this source (in memory only: fighter.json is never touched), so everything that takes an action (attacks, poses,
# movement roles, the preview, the builder) takes a sequence too. Its frames are copies of the clips' frames, so their sprites,
# offsets and attack / hurt boxes come along; a clip's "speed" shortens or stretches the frames' times.
# seqs: {name: {"id": 90001, "steps": [...], "elastic": step index or -1}}. Safe to call again: it rebuilds them all.
# The compiled action carries "virtual": true, "sequence": name, "step_ends": last frame index of every step (-1 for a step
# that could not be made) and "elastic_frame": the frame the wind-up holds on when there is spare time (-1: none chosen).
const SEQUENCE_BASE = 90000
var sequence_problems = []


# a sequence may use other sequences as steps: those are compiled first. One that leads back to itself is reported.
func _in_use_order(seqs, names):
	var by_id = {}
	for name in names:
		by_id[str(int(seqs[name].get("id", 0)))] = name
	var out = []
	var state = {}
	for name in names:
		_visit(seqs, name, by_id, state, out)
	return out


func _visit(seqs, name, by_id, state, out):
	if state.get(name, 0) == 2:
		return
	if state.get(name, 0) == 1:
		sequence_problems.append("Sequence '%s' contains itself" % name)
		return
	state[name] = 1
	for st in seqs[name].get("steps", []):
		var id = str(int(st.get("action", -1)))
		if by_id.has(id):
			_visit(seqs, by_id[id], by_id, state, out)
	state[name] = 2
	out.append(name)


func apply_sequences(seqs):
	for k in actions.keys():
		if actions[k].get("virtual", false):
			actions.erase(k)
	sequence_problems = []
	var names = seqs.keys()
	names.sort()
	for name in _in_use_order(seqs, names):
		var seq = seqs[name]
		var id = str(int(seq.get("id", 0)))
		if id == "0" or (actions.has(id) and not actions[id].get("virtual", false)):
			sequence_problems.append("Sequence '%s' has the id %s, which is the id of a real action" % [name, id])
			continue
		var steps = seq.get("steps", [])
		if steps.empty():
			sequence_problems.append("Sequence '%s' has no steps" % name)
			continue
		var frames = []
		var step_ends = []
		for si in range(steps.size()):
			var st = steps[si]
			var a = action(st.get("action", -1))
			if a == null:
				sequence_problems.append("Sequence '%s', step %d: action %s does not exist" % [name, si + 1, str(st.get("action", "?"))])
				step_ends.append(-1)
				continue
			var from_i = int(st.get("from", 0))
			var to_i = int(st.get("to", -1))
			if to_i < 0:
				to_i = a.frames.size() - 1
			if from_i < 0 or to_i >= a.frames.size() or from_i > to_i:
				sequence_problems.append("Sequence '%s', step %d: frames %d to %d are not in action %s (it has %d)" % [name, si + 1, from_i, to_i, str(st["action"]), a.frames.size()])
				step_ends.append(-1)
				continue
			var speed = clamp(float(st.get("speed", 1.0)), 0.1, 10.0)
			for i in range(from_i, to_i + 1):
				var fr = a.frames[i].duplicate(true)
				var t = int(fr.ticks)
				if t > 0:
					fr["ticks"] = max(1, int(round(float(t) / speed)))
				frames.append(fr)
			step_ends.append(frames.size() - 1)
		if frames.empty():
			continue
		for i in range(frames.size() - 1):
			if int(frames[i].ticks) < 0:
				frames[i]["ticks"] = 10                  # a frame that holds forever inside a sequence would never end
		var atk = []
		var total = 0
		for i in range(frames.size()):
			if not frames[i].clsn1.empty():
				atk.append(i)
			if int(frames[i].ticks) > 0:
				total += int(frames[i].ticks)
		var elastic = int(seq.get("elastic", -1))
		var elastic_frame = -1
		if elastic >= 0 and elastic < step_ends.size():
			elastic_frame = int(step_ends[elastic])
		actions[id] = {"virtual": true, "sequence": name, "loop_start": null, "ticks_total": total,
				"holds_last_frame": int(frames[frames.size() - 1].ticks) == -1, "attack_frames": atk, "frames": frames,
				"step_ends": step_ends, "elastic_frame": elastic_frame}


# ---- actions ---------------------------------------------------------------------------------------

func action_ids():
	var ids = []
	for k in actions:
		ids.append(int(k))
	ids.sort()
	return ids


# the action with this id (int or string), or null
func action(id):
	return actions.get(str(int(id)), null)


func frame_seconds(fr, hold_seconds = 0.2):
	var t = int(fr.ticks)
	if t < 0:
		return hold_seconds
	if t == 0:
		t = 1          # MUGEN skips a frame with time 0; here it shows for one tick, so no animation is ever zero seconds long
	return t / TICKS_PER_SEC


func action_seconds(a, hold_seconds = 0.2):
	var s = 0.0
	for fr in a.frames:
		s += frame_seconds(fr, hold_seconds)
	return s


# the index of the frame showing `t` seconds into the action. Like MUGEN, it loops back to
# LoopStart if the action has one, otherwise to the first frame.
func frame_index_at(a, t, hold_seconds = 0.2):
	var n = a.frames.size()
	if n == 0:
		return 0
	var total = action_seconds(a, hold_seconds)
	var ls = 0
	if a.loop_start != null:
		ls = int(a.loop_start)
	var pre = 0.0
	for i in range(min(ls, n)):
		pre += frame_seconds(a.frames[i], hold_seconds)
	var x = t
	if t >= total and total - pre > 0.0:
		x = pre + fposmod(t - pre, total - pre)
	var acc = 0.0
	for i in range(n):
		acc += frame_seconds(a.frames[i], hold_seconds)
		if x < acc:
			return i
	return n - 1


# ---- sprites ---------------------------------------------------------------------------------------

func _base_image(sid):
	var key = str(sid) + "|"
	if _images.has(key):
		return _images[key]
	if not sprites.has(sid):
		return null
	var p = dir + "/" + str(sprites[sid]["file"])
	var img = null
	var f = File.new()
	if f.open(p, File.READ) == OK:                 # the raw PNG: works in the editor, in user:// and anywhere on disk
		var buf = f.get_buffer(f.get_len())
		f.close()
		var raw = Image.new()
		if raw.load_png_from_buffer(buf) == OK:
			img = raw
	if img == null and ResourceLoader.exists(p):   # inside an exported game only the imported copy exists
		var t = load(p)
		if t != null:
			img = t.get_data()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	_images[key] = img
	return img


# the sprite as an Image; flip is "", "H", "V" or "HV" (mirrored about the sprite itself)
func image_of(sid, flip = ""):
	var base = _base_image(sid)
	if base == null or flip == "":
		return base
	var key = str(sid) + "|" + flip
	if _images.has(key):
		return _images[key]
	var img = Image.new()
	img.copy_from(base)
	if flip.find("H") >= 0:
		img.flip_x()
	if flip.find("V") >= 0:
		img.flip_y()
	_images[key] = img
	return img


# no filtering, so pixel art stays crisp
func texture_of(sid, flip = ""):
	var key = str(sid) + "|" + flip
	if _textures.has(key):
		return _textures[key]
	var img = image_of(sid, flip)
	if img == null:
		return null
	var tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	_textures[key] = tex
	return tex


# Where a frame's sprite sits in px relative to the fighter's ORIGIN (the point MUGEN calls x=0, y=0:
# between the feet), before any scaling or mirroring. Sprite axis and the frame's own x/y offset
# are both applied; H / V flips mirror the sprite about its axis. null for a frame with no sprite.
func frame_rect(fr):
	if fr.sprite == null or not sprites.has(fr.sprite):
		return null
	var s = sprites[fr.sprite]
	var w = int(s["size"][0])
	var h = int(s["size"][1])
	var ax = int(s["axis"][0])
	var ay = int(s["axis"][1])
	var flip = str(fr.flip)
	var left = int(fr.x) - ax
	if flip.find("H") >= 0:
		left = int(fr.x) - (w - ax)
	var top = int(fr.y) - ay
	if flip.find("V") >= 0:
		top = int(fr.y) - (h - ay)
	return Rect2(left, top, w, h)


# ---- blank frames and the import report --------------------------------------------------------------
# A frame is blank when its sprite could not be imported ("sprite": null), is not listed, or cannot be loaded.
# It shows nothing; everything else about it (time, boxes) still works.

func is_blank_frame(fr):
	if fr.sprite == null or not sprites.has(fr.sprite):
		return true
	var key = str(fr.sprite)
	if not _blank_cache.has(key):
		_blank_cache[key] = _base_image(fr.sprite) == null
	return _blank_cache[key]


func blank_count(a):
	var n = 0
	for fr in a.frames:
		if is_blank_frame(fr):
			n += 1
	return n


func is_blank_action(a):
	return not a.frames.empty() and blank_count(a) == a.frames.size()


# {"frames": blank frames in all, "actions": actions with any, "whole": actions that are blank throughout}
func blank_summary():
	var out = {"frames": 0, "actions": 0, "whole": 0}
	for id in actions:
		var a = actions[id]
		var n = blank_count(a)
		if n > 0:
			out["frames"] += n
			out["actions"] += 1
			if n == a.frames.size():
				out["whole"] += 1
	return out


# the importer's report and warnings as readable text (the report's own shape is shown as it is)
func report_text():
	var lines = []
	var bs = blank_summary()
	if bs["frames"] > 0:
		lines.append("%d blank frame(s), in %d action(s): no sprite could be shown for them (%d action(s) are blank throughout)." % [bs["frames"], bs["actions"], bs["whole"]])
	else:
		lines.append("No blank frames.")
	if not import_report.empty():
		lines.append("")
		lines.append("The importer's report:")
		_report_lines(import_report, lines, 1)
	if not warnings.empty():
		lines.append("")
		lines.append("Warnings (%d):" % warnings.size())
		for i in range(min(warnings.size(), 40)):
			lines.append("  - " + str(warnings[i]))
		if warnings.size() > 40:
			lines.append("  ... and %d more (all of them are in fighter.json)" % (warnings.size() - 40))
	return PoolStringArray(lines).join("\n")


func _report_lines(v, lines, depth):
	var pad = ""
	for i in range(depth):
		pad += "  "
	if typeof(v) == TYPE_DICTIONARY:
		for k in v:
			var item = v[k]
			if typeof(item) == TYPE_DICTIONARY or typeof(item) == TYPE_ARRAY:
				lines.append("%s%s (%d):" % [pad, str(k), item.size()])
				_report_lines(item, lines, depth + 1)
			else:
				lines.append("%s%s: %s" % [pad, str(k), str(item)])
	elif typeof(v) == TYPE_ARRAY:
		for i in range(min(v.size(), 25)):
			if typeof(v[i]) == TYPE_DICTIONARY or typeof(v[i]) == TYPE_ARRAY:
				lines.append("%s-" % pad)
				_report_lines(v[i], lines, depth + 1)
			else:
				lines.append("%s- %s" % [pad, str(v[i])])
		if v.size() > 25:
			lines.append("%s... and %d more" % [pad, v.size() - 25])


# The fighter's movement constants from its .cns (hints.json, "motion"), or {} when there are none. See MugenHints.read_motion.
func motion():
	var m = hints.get("motion", null)
	if typeof(m) == TYPE_DICTIONARY and m.get("found", false):
		return m
	return {}


# The fighter's own jump worked out from its constants: {"peak": px at the top of a neutral jump, "ticks": the time in the air}
# (the fighter's own units), or {} when the constants are missing.
func jump_stats():
	var m = motion()
	if not m.has("jump_neu") or not m.has("yaccel"):
		return {}
	var v = abs(float(m["jump_neu"][1]))
	var a = float(m["yaccel"])
	if v <= 0.0 or a <= 0.0:
		return {}
	return {"peak": v * v / (2.0 * a), "ticks": 2.0 * v / a}


# ---- projectile suggestions (hints only) -------------------------------------------------------------

# the state-file scan the importer saved next to fighter.json (hints.json); {} when there is none
func reload_hints():
	hints = {}
	var f = File.new()
	var p = dir + "/hints.json"
	if not f.file_exists(p) or f.open(p, File.READ) != OK:
		return
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
		hints = parsed.result


# the .def this fighter was imported from, if known
func def_path():
	if str(hints.get("def", "")) != "":
		return str(hints["def"])
	return source_def


# "fly": it has attack boxes (Clsn1) but no hurtbox (Clsn2) anywhere and its sprites are small, like a fireball;
# "effect": no boxes at all and small sprites (a spark, a spawn or an impact); "": neither.
# `height` is the fighter's standing height in px (see standing_height); small means under 60% of it
# (64 px when it is not known). Only a guess: the player decides.
func projectile_like(a, height = 0.0):
	if a.frames.empty():
		return ""
	var tallest = 0
	for fr in a.frames:
		if not fr.clsn2.empty():
			return ""
		if fr.sprite != null and sprites.has(fr.sprite):
			tallest = max(tallest, int(sprites[fr.sprite]["size"][1]))
	var limit = height * 0.6 if height > 0.0 else 64.0
	if tallest <= 0 or tallest > limit:
		return ""
	return "fly" if not a.attack_frames.empty() else "effect"


# what the .def says about the size of the sprites (hints.json, "size"): {"found", "localcoord": Vector2 or
# null, "xscale", "yscale"}. "found" is false when there is no hints.json or the .def had none of it.
func def_size():
	var out = {"found": false, "localcoord": null, "xscale": 1.0, "yscale": 1.0}
	var s = hints.get("size", null)
	if typeof(s) != TYPE_DICTIONARY:
		return out
	out["found"] = bool(s.get("found", false))
	var lc = s.get("localcoord", null)
	if typeof(lc) == TYPE_ARRAY and lc.size() >= 2 and float(lc[0]) > 0.0 and float(lc[1]) > 0.0:
		out["localcoord"] = Vector2(float(lc[0]), float(lc[1]))
	out["xscale"] = max(float(s.get("xscale", 1.0)), 0.0001)
	out["yscale"] = max(float(s.get("yscale", 1.0)), 0.0001)
	return out


# How much bigger or smaller than a plain MUGEN fighter (drawn for a 320-wide screen) the .def means its
# sprites to be: 320 / localcoord width, times xscale. 1.0 when the .def says nothing.
func def_scale_factor():
	var s = def_size()
	var f = float(s["xscale"])
	if s["localcoord"] != null:
		f *= 320.0 / s["localcoord"].x
	return f


# what the state files say about one action, as short phrases
func hint_notes(id):
	var out = []
	var n = int(id)
	for g in hints.get("projectiles", []):
		var where = "%s %s" % [g.get("file", "?"), g.get("state", "")]
		if g.has("fly") and int(g["fly"]) == n:
			out.append("a projectile's flying animation (projanim in %s)" % where)
		if g.has("hit") and int(g["hit"]) == n:
			out.append("a projectile's hit animation (projhitanim in %s)" % where)
		if g.has("remove") and int(g["remove"]) == n:
			out.append("a projectile's removal animation (projremanim in %s)" % where)
		if g.has("cancel") and int(g["cancel"]) == n:
			out.append("a projectile's cancel animation (projcancelanim in %s)" % where)
	for h in hints.get("helpers", []):
		if int(h["anim"]) == n:
			out.append("the animation of a helper (state %d, started in %s %s)" % [int(h["stateno"]), h.get("file", "?"), h.get("state", "")])
	return out


# which projectile parts the state files give an action: "fly", "impact" and/or "helper"
func hint_parts(id):
	var out = []
	var n = int(id)
	for g in hints.get("projectiles", []):
		if g.has("fly") and int(g["fly"]) == n and not out.has("fly"):
			out.append("fly")
		for k in ["hit", "remove", "cancel"]:
			if g.has(k) and int(g[k]) == n and not out.has("impact"):
				out.append("impact")
	for h in hints.get("helpers", []):
		if int(h["anim"]) == n and not out.has("helper"):
			out.append("helper")
	return out


# every projectile the Projectile controllers describe, as {"fly": action, "impact": action or null},
# keeping only the ones whose actions exist in this fighter
func projectile_groups():
	var out = []
	for g in hints.get("projectiles", []):
		if not g.has("fly") or action(int(g["fly"])) == null:
			continue
		var imp = null
		for k in ["hit", "remove", "cancel"]:
			if g.has(k) and action(int(g[k])) != null:
				imp = int(g[k])
				break
		out.append({"fly": int(g["fly"]), "impact": imp})
	return out


# ---- measuring attacks (used for SUGGESTIONS; the player always has the final say) -------------------

func attack_frames(a):
	var out = []
	for i in a.attack_frames:
		out.append(int(i))
	return out


# px from the feet to the top of the tallest hurtbox (Clsn2) in the action. Use the idle action.
func standing_height(a):
	var best = 0.0
	for fr in a.frames:
		for b in fr.clsn2:
			best = max(best, -min(float(b[1]), float(b[3])))
	return best


# px from the axis to the FRONT edge of the furthest attack box (Clsn1) among the frames `idx` (frame numbers), forward = positive. -1.0 when
# there is none. This is how far the blow reaches.
func attack_reach(a, idx):
	var best = -1.0
	var found = false
	for i in idx:
		if i < 0 or i >= a.frames.size():
			continue
		for b in a.frames[i].clsn1:
			var x = max(float(b[0]), float(b[2]))
			if not found or x > best:
				best = x
				found = true
	return best if found else -1.0


# px from the axis to the FRONT edge of the body (the widest hurtbox, Clsn2) over the action's frames, forward = positive. -1.0 when there is none.
func body_front(a):
	var best = -1.0
	var found = false
	for fr in a.frames:
		for b in fr.clsn2:
			var x = max(float(b[0]), float(b[2]))
			if not found or x > best:
				best = x
				found = true
	return best if found else -1.0


# how high the action's attack boxes (Clsn1) sit, as a fraction of `height` (0 = feet, 1 = head),
# weighted by box area. -1.0 when it can't be measured.
func attack_height_ratio(a, height):
	if height <= 0.0:
		return -1.0
	var total = 0.0
	var sum = 0.0
	for i in attack_frames(a):
		for b in a.frames[i].clsn1:
			var area = max(1.0, abs(float(b[2]) - float(b[0])) * abs(float(b[3]) - float(b[1])))
			total += area
			sum += -((float(b[1]) + float(b[3])) / 2.0) * area
	if total <= 0.0:
		return -1.0
	return (sum / total) / height


# head height or above -> "up"; below the hips -> "down"; anything in between -> "side"
func suggest_dir(ratio):
	if ratio >= 0.9:
		return "up"
	if ratio < 0.38:
		return "down"
	return "side"

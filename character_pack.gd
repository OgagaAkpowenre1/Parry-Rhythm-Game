class_name CharacterPack
extends Reference
# A fighter loaded from a character.json data package (see fighters.py for the format).
#
#   var pack = CharacterPack.new()
#   if not pack.load_from("res://characters/gunman/character.json"):
#       push_error(pack.error)
#   sprite.texture = pack.textures["idle"]
#   pack.moves        id -> move (startup / contact / recovery / channel frames with durations)
#   pack.style        "ranged" or "melee"
#   pack.muzzle       ranged: where shots leave, per direction, in pixels from the feet
#
# character.json v2 (additive: every v1 key still loads and still works) adds
#   pack.animations   animId -> {"frames": [{"f": frameId, "d": seconds}], "loop", "loop_start", "length"}
#   pack.roles        "idle" | "stagger" | "hit_up|side|down" | "strike_..." | "dodge_..." -> animId
#   pack.projectiles  projId -> {"fly", "spawn", "impact": animId or "", "anchor", "canvas": Vector2, "kind"}
#   pack.anim_frame(animId, t, speed)   the frame id showing t seconds into an animation
# A v1 pack gets "idle" (and "stagger" if it has one) as animations built from its old keys, so callers
# can treat idle and stagger the same way for v1 and v2. Hit / strike / dodge have no animation in v1:
# role_anim() returns "" for them and the caller uses the old single pose + rec_* frames.
# Anything in a v2 file that points at nothing is listed in pack.warnings (and push_warning'ed); the
# pack still loads.
#
# Frames are looked up by id. Textures load from res:// as imported resources (svg or png), or
# from anywhere else (user://, a mod folder) as plain PNG/JPG/WebP images. SVG packs from
# fighters.py belong in res://; players' own characters should use PNG frames.

var path = ""
var error = ""
var data = {}
var name = ""
var style = "melee"
var telegraph = 0.8            # how long a wind-up should be readable for, in seconds
var facing = "left"
var height = 0.0               # the standing height in game px (the builder writes it); 0 when the file has none
var body_front = -1.0           # px from the feet to the front of the body (the builder writes it); -1 when the file has none
var canvas = Vector2(560, 460)
var anchor = Vector2(360, 420) # where the feet are inside every frame (pixels)
var idle_frames = 8
var idle_period = 1.0
var rec_frames = 4
var moves = {}
var moves_by_dir = {}          # "up" -> [move ids]; the order of data.move_order (the first is the default), else sorted
var combos = {}                  # name -> {"moves": [{"move", "dir", "at"}], "span"}: chains set up in the mapper
var variant_names = {}         # "strike_up" -> ["kick", ...]: the extra animations of a response slot (roles holds "strike_up@kick")
var muzzle = {}
var version = 1                # 2 when the file has an "animations" section
var animations = {}            # animId -> {"frames": [{"f", "d"}], "loop": bool, "loop_start": int, "length": float}
var roles = {}                 # role name -> animId
var projectiles = {}           # projId -> {"fly", "spawn", "impact", "anchor", "canvas", "kind"}
var warnings = []              # references in the file that point at nothing
var stagger = {}               # optional animation for a broken enemy: {"frames": [{"f", "d"}], "loop": bool}
var textures = {}              # frame id -> Texture
var missing = []               # frame files that could not be loaded


func load_from(json_path) -> bool:
	path = json_path
	var f = File.new()
	if f.open(json_path, File.READ) != OK:
		error = "cannot open " + json_path
		return false
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		error = "bad JSON in " + json_path
		return false
	data = parsed.result
	if data.get("format", "") != "rhythm-character":
		error = json_path + " is not a rhythm-character package"
		return false

	base_dir = json_path.get_base_dir()
	name = data.get("name", "")
	style = data.get("style", "melee")
	telegraph = float(data.get("telegraph", 0.8))
	facing = data.get("facing", "left")
	height = float(data.get("height", 0.0))
	body_front = float(data.get("body_front", -1.0))
	stagger = data.get("stagger", {})
	var c = data.get("canvas", [560, 460])
	canvas = Vector2(c[0], c[1])
	var an = data.get("anchor", [360, 420])
	anchor = Vector2(an[0], an[1])
	var idle = data.get("idle", {})
	idle_frames = idle.get("frames", []).size()
	idle_period = float(idle.get("period", 1.0))
	rec_frames = int(data.get("rec_frames", 4))
	moves = data.get("moves", {})
	var mz = data.get("muzzle", {})
	for d in mz:
		muzzle[d] = Vector2(mz[d][0], mz[d][1])

	var ids = []
	var order = data.get("move_order", {})                   # the mapping's own order: the first of a direction is its default
	if typeof(order) == TYPE_DICTIONARY:
		for od in ["up", "down", "side"]:
			for id in order.get(od, []):
				if moves.has(id) and not ids.has(id):
					ids.append(id)
	var rest = moves.keys()
	rest.sort()
	for id in rest:
		if not ids.has(id):
			ids.append(id)
	for id in ids:
		var d = moves[id].get("dir", "side")
		if not moves_by_dir.has(d):
			moves_by_dir[d] = []
		moves_by_dir[d].append(id)
		if moves[id].get("startup", []).empty():
			push_warning("CharacterPack: move %s of %s has no startup frames" % [id, name])

	combos = {}
	var raw = data.get("combos", {})
	if typeof(raw) == TYPE_DICTIONARY:
		for cname in raw:
			var list = []
			if typeof(raw[cname]) == TYPE_DICTIONARY:
				for mv in raw[cname].get("moves", []):
					if typeof(mv) == TYPE_DICTIONARY and moves.has(str(mv.get("move", ""))):    # a move that is not in this character is skipped
						list.append({"move": str(mv["move"]), "dir": str(mv.get("dir", "")), "at": float(mv.get("at", 0.0))})
			if list.size() >= 2:
				combos[str(cname)] = {"moves": list, "span": float(list[list.size() - 1]["at"])}
	var frames = data.get("frames", {})
	var stamp = _stamp(json_path)
	var kept = _kept(json_path, stamp)
	if kept != null:
		textures = kept.duplicate()                 # the same pictures; everything else is read afresh
	else:
		for id in frames:
			var tex = _load_texture(base_dir + "/" + frames[id])
			if tex == null:
				missing.append(frames[id])
			else:
				textures[id] = tex
		if missing.empty():
			_keep(json_path, stamp)
	if missing.size() > 0:
		push_warning("CharacterPack: %s: %d frame file(s) could not be loaded, first: %s" % [name, missing.size(), missing[0]])
	_read_v2()
	_synthesize_v1()
	_check_v2()
	return true


var base_dir = ""


# top-left offset for a non-centred Sprite so the feet sit on the sprite's position
func sprite_offset() -> Vector2:
	return Vector2(-anchor.x, -anchor.y)


# ---- facing -------------------------------------------------------------------------------------
# A fighter is drawn mirrored when it would otherwise face the wrong way, so one package works on
# either side. `face` is the way it must look in the fight: "left" for the enemy, "right" for the player.

func wants_flip(face):
	return facing != face


# the Sprite offset that keeps the feet on the sprite's position: mirrored, the anchor sits on the far side
func sprite_offset_for(face):
	if not wants_flip(face):
		return sprite_offset()
	return Vector2(-(_frame_width() - anchor.x), -anchor.y)


# shot origins, mirrored along with the sprite
func muzzle_for(face):
	if not wants_flip(face):
		return muzzle
	var out = {}
	for d in muzzle:
		out[d] = Vector2(-muzzle[d].x, muzzle[d].y)
	return out


# every frame is `canvas` pixels wide (the package's own number, so it never depends on a texture having loaded)
func _frame_width():
	return canvas.x


# ---- kept loaded between fights (Settings) -------------------------------------------------------------
const KEPT_FIGHTERS = 3          # the most recently used; older ones are let go


# changes whenever the fighter is rebuilt
func _stamp(json_path):
	var f = File.new()
	return "%d %s" % [f.get_modified_time(json_path), f.get_md5(json_path)]


func _kept(json_path, stamp):
	if not GameSettings.get_keep_loaded() or not _holder().has_meta("fighter_textures"):
		return null
	for entry in _holder().get_meta("fighter_textures"):
		if entry.path == json_path and entry.stamp == stamp:
			return entry.textures
	return null


func _keep(json_path, stamp):
	if not GameSettings.get_keep_loaded() or json_path.begins_with("user://preview/"):
		return                                       # the Mapper's scratch builds change all the time
	var list = []
	if _holder().has_meta("fighter_textures"):
		for entry in _holder().get_meta("fighter_textures"):
			if entry.path != json_path:
				list.append(entry)
	list.append({"path": json_path, "stamp": stamp, "textures": textures.duplicate()})
	while list.size() > KEPT_FIGHTERS:
		list.pop_front()
	_holder().set_meta("fighter_textures", list)


func _load_texture(p):
	if ResourceLoader.exists(p):
		return load(p)
	var img = Image.new()
	if img.load(p) == OK:
		var tex = ImageTexture.new()
		tex.create_from_image(img, 0)
		return tex
	return null


# the frame id a broken enemy shows `elapsed` seconds after it broke: the stagger animation if the
# package has one (it holds its last frame, or loops), else the single "stagger" still
func stagger_frame(elapsed):
	if roles.has("stagger"):
		var id = anim_frame(roles["stagger"], elapsed)
		if id != "":
			return id
	var fr = stagger.get("frames", [])
	if fr.empty():
		return "stagger"
	var total = 0.0
	for s in fr:
		total += float(s["d"])
	var x = elapsed
	if bool(stagger.get("loop", false)) and total > 0.0:
		x = fposmod(elapsed, total)
	var acc = 0.0
	for s in fr:
		acc += float(s["d"])
		if x < acc:
			return s["f"]
	return fr[fr.size() - 1]["f"]


# ---- v2: animations, roles, projectiles ---------------------------------------------------------------

func _warn(msg):
	var text = "%s: %s" % [name, msg]
	warnings.append(text)
	push_warning("CharacterPack: " + text)


func _read_v2():
	version = int(data.get("version", 1))
	var an = data.get("animations", {})
	if typeof(an) == TYPE_DICTIONARY:
		for id in an:
			var a = _read_anim(id, an[id])
			if a != null:
				animations[id] = a
	if not animations.empty():
		version = max(version, 2)
	# the role -> animation table is "role_anims" (the builder cannot use "roles": that key is the older list
	# ["enemy", "player"] that menu.gd reads); a "roles" DICTIONARY is accepted too
	var rl = data.get("role_anims", null)
	if typeof(rl) != TYPE_DICTIONARY:
		rl = data.get("roles", {})
	if typeof(rl) == TYPE_DICTIONARY:
		for r in rl:
			roles[str(r)] = str(rl[r])
	# more than one animation for a hit / strike / dodge slot: roles gets "strike_up@kick" next to "strike_up"
	var rv = data.get("role_variants", {})
	if typeof(rv) == TYPE_DICTIONARY:
		for slot in rv:
			variant_names[slot] = []
			for v in rv[slot]:
				if animations.has(str(v.get("anim", ""))):
					roles["%s@%s" % [slot, v["name"]]] = str(v["anim"])
					variant_names[slot].append(str(v["name"]))
				else:
					_warn("variant '%s' of %s points to animation '%s', which does not exist" % [v.get("name", "?"), slot, v.get("anim", "")])
	var pj = data.get("projectiles", {})
	if typeof(pj) == TYPE_DICTIONARY:
		for id in pj:
			var p = pj[id]
			if typeof(p) != TYPE_DICTIONARY:
				_warn("projectile '%s' is not an object" % id)
				continue
			var an2 = p.get("anchor", [0, 0])
			var cv = p.get("canvas", [0, 0])
			projectiles[id] = {"fly": str(p.get("fly", "")), "spawn": str(p.get("spawn", "")), "impact": str(p.get("impact", "")),
					"anchor": Vector2(float(an2[0]), float(an2[1])), "canvas": Vector2(float(cv[0]), float(cv[1])),
					"kind": str(p.get("kind", "bullet")),
					"pieces": p.get("pieces", []), "backoff": float(p.get("backoff", 0.0))}


func _read_anim(id, a):
	if typeof(a) != TYPE_DICTIONARY or typeof(a.get("frames", null)) != TYPE_ARRAY or a["frames"].empty():
		_warn("animation '%s' has no frames" % id)
		return null
	var frames = []
	var total = 0.0
	for s in a["frames"]:
		if typeof(s) != TYPE_DICTIONARY or not s.has("f"):
			_warn("animation '%s' has a frame entry without an \"f\"" % id)
			return null
		var d = float(s.get("d", 0.0))
		if d <= 0.0:
			_warn("animation '%s': frame '%s' has a duration of %s; using 0.001" % [id, s["f"], str(s.get("d", 0.0))])
			d = 0.001
		frames.append({"f": str(s["f"]), "d": d})
		total += d
	var ls = int(clamp(int(a.get("loop_start", 0)), 0, frames.size() - 1))
	# "phases" (hit / strike / dodge): its first `startup` frames are the wind-up the player never gets to
	# show, so `skip` is how many seconds of the animation to start in (see anim_skip)
	var skip = 0.0
	var ph = a.get("phases", null)
	if typeof(ph) == TYPE_DICTIONARY:
		for i in range(int(clamp(int(ph.get("startup", 0)), 0, frames.size() - 1))):
			skip += frames[i]["d"]
	return {"frames": frames, "loop": bool(a.get("loop", false)), "loop_start": ls, "length": total, "skip": skip, "reach": float(a.get("reach", -1.0))}


# v1 packs: idle (and stagger) as animations built from the old keys, under ids that cannot clash with a real one
func _synthesize_v1():
	if not roles.has("idle"):
		var ids = data.get("idle", {}).get("frames", [])
		if not ids.empty():
			var fr = []
			for f in ids:
				fr.append({"f": str(f), "d": idle_period / float(ids.size())})
			animations["_v1_idle"] = {"frames": fr, "loop": true, "loop_start": 0, "length": idle_period}
			roles["idle"] = "_v1_idle"
	if not roles.has("stagger"):
		var sf = stagger.get("frames", [])
		if not sf.empty():
			var fr2 = []
			var total = 0.0
			for s in sf:
				fr2.append({"f": str(s["f"]), "d": float(s["d"])})
				total += float(s["d"])
			animations["_v1_stagger"] = {"frames": fr2, "loop": bool(stagger.get("loop", false)), "loop_start": 0, "length": total}
			roles["stagger"] = "_v1_stagger"
		elif textures.has("stagger"):
			animations["_v1_stagger"] = {"frames": [{"f": "stagger", "d": 1.0}], "loop": false, "loop_start": 0, "length": 1.0}
			roles["stagger"] = "_v1_stagger"


func _check_v2():
	for r in roles:
		if not animations.has(roles[r]):
			_warn("role '%s' points at animation '%s', which does not exist" % [r, roles[r]])
	for id in animations:
		for s in animations[id]["frames"]:
			if not textures.has(s["f"]):
				_warn("animation '%s' uses frame '%s', which has no texture" % [id, s["f"]])
				break
	for id in projectiles:
		var p = projectiles[id]
		if not animations.has(p["fly"]):
			_warn("projectile '%s': fly animation '%s' does not exist" % [id, p["fly"]])
		for k in ["spawn", "impact"]:
			if p[k] != "" and not animations.has(p[k]):
				_warn("projectile '%s': %s animation '%s' does not exist" % [id, k, p[k]])
		if p["kind"] != "bullet" and p["kind"] != "beam":
			_warn("projectile '%s': kind must be bullet or beam, not '%s'" % [id, p["kind"]])
	for id in moves:
		var mv = moves[id]
		if mv.has("projectile") and not projectiles.has(mv["projectile"]):
			_warn("move '%s' fires projectile '%s', which does not exist" % [id, mv["projectile"]])
		if mv.has("style") and mv["style"] != "melee" and mv["style"] != "ranged":
			_warn("move '%s': style must be melee or ranged, not '%s'" % [id, mv["style"]])
		if mv.get("style", "") == "ranged" and not mv.has("projectile"):
			_warn("move '%s' is ranged but names no projectile" % id)
		if mv.has("muzzle") and (typeof(mv["muzzle"]) != TYPE_ARRAY or mv["muzzle"].size() != 2):
			_warn("move '%s': muzzle must be [x, y]" % id)
		if mv.has("fire_frame"):
			var ns = mv.get("startup", []).size()
			var total = ns + mv.get("contact", []).size() + mv.get("recovery", []).size()
			var ff = int(mv["fire_frame"])
			if ff < ns:
				_warn("move '%s': fire_frame %d is inside its startup (frames 0-%d); the shot will leave at the first strike frame" % [id, ff, ns - 1])
			elif ff >= total:
				_warn("move '%s': fire_frame %d is outside its %d frames" % [id, ff, total])


# the names of the combos this character carries
func combo_names():
	return combos.keys()


func has_anim(id):
	return animations.has(id)


func has_role(role):
	return roles.has(role) and animations.has(roles[role])


# the animation id playing a role ("idle", "stagger", "hit_up", "strike_side", "dodge_down" ...), or ""
func role_anim(role):
	if has_role(role):
		return roles[role]
	return ""


# Which pose to show for a note: `pose` ("strike_up" ...) or, when the note asks for one of the slot's extra animations,
# "strike_up@kick". A note asks by name ("response": "kick") or by number ("variant": 1 = the first extra one);
# nothing asked, or something this fighter does not have, gives the default.
func resolve_pose(pose, note):
	var names = variant_names.get(pose, [])
	if names.empty() or typeof(note) != TYPE_DICTIONARY:
		return pose
	var want = str(note.get("response", ""))
	if want != "" and want in names:
		return "%s@%s" % [pose, want]
	var v = int(note.get("variant", 0))
	if want == "" and v == 0 and note.has("spread"):
		v = int(note["spread"]) % (names.size() + 1)          # variety.gd: default, then each extra one
	if want == "" and v > 0 and v <= names.size():
		return "%s@%s" % [pose, names[v - 1]]
	return pose


# The attack (a move id) this fighter counters with in direction `dir`: the one the note names ("response"), else the
# direction's attacks in turn (`n` counts counters). Melee attacks are preferred. "" when it has none for that direction.
func counter_move(dir, note, n):
	var ids = moves_by_dir.get(dir, [])
	if ids.empty():
		return ""
	var want = str(note.get("response", ""))
	if want != "" and want in ids:
		return want
	var melee = []
	for id in ids:
		if not moves[id].has("projectile"):
			melee.append(id)
	var list = ids if melee.empty() else melee
	return list[n % list.size()]


# seconds at the start of the animation that a player pose skips (its startup frames), 0 when it has none
func anim_skip(id):
	if not animations.has(id):
		return 0.0
	return float(animations[id].get("skip", 0.0))


# seconds one pass of the animation takes at `speed` (1 = as authored, 2 = twice as fast); 0 if unknown
# how fast the fighter really walks / runs, game px per second, for the movement role "walk_fwd", "walk_back", "run" or
# "run_back" (read from the .cns by the builder); 0 when the character has no such figure
func footwork_speed(role):
	var fw = data.get("footwork", {})
	if typeof(fw) != TYPE_DICTIONARY:
		return 0.0
	return float(fw.get(role, 0.0))


# How the player dodges: {"mode": "move_anim" (move away AND play the dodge animation) or "move" (only move away, standing in the
# stance), "distance": game px, "hop": game px a dodge of a LOW attack jumps}. The builder writes it from the mapping; a character
# without it moves away 0.4 heights and plays its animations.
func dodge_settings():
	var d = data.get("dodge", {})
	var h = height if height > 0.0 else 160.0
	if typeof(d) != TYPE_DICTIONARY:
		d = {}
	var mode = str(d.get("mode", "move_anim"))
	return {"mode": mode if mode == "move" else "move_anim", "distance": float(d.get("distance", h * 0.4)), "hop": float(d.get("hop", 0.0))}


func anim_length(id, speed = 1.0):
	if not animations.has(id):
		return 0.0
	return animations[id]["length"] / max(speed, 0.001)


# The frame id showing `t` seconds after the animation started, played at `speed`. Plays once and holds
# its last frame; if the animation loops it repeats from its loop_start frame. "" for an unknown animation.
func anim_frame(id, t, speed = 1.0):
	var a = animations.get(id, null)
	if a == null:
		return ""
	var fr = a["frames"]
	var x = max(t, 0.0) * max(speed, 0.001)
	var total = a["length"]
	if x >= total:
		if not a["loop"]:
			return fr[fr.size() - 1]["f"]
		var pre = 0.0
		for i in range(a["loop_start"]):
			pre += fr[i]["d"]
		var span = total - pre
		x = pre
		if span > 0.0:
			x = pre + fposmod(max(t, 0.0) * max(speed, 0.001) - pre, span)
	var acc = 0.0
	for s in fr:
		acc += s["d"]
		if x < acc:
			return s["f"]
	return fr[fr.size() - 1]["f"]


# where a move's shot leaves the character, relative to its feet, as a Vector2 (mirrored along with the
# sprite for `face`, like muzzle_for), or null when the move has no muzzle of its own
# how far a strike pose of the player reaches (px from its feet, forward): -1 when the character does not say
func strike_reach(dir):
	var id = role_anim("strike_" + str(dir))
	if id != "" and animations.has(id):
		return float(animations[id].get("reach", -1.0))
	return -1.0


func move_muzzle(mv, face):
	if not mv.has("muzzle"):
		return null
	var v = Vector2(float(mv["muzzle"][0]), float(mv["muzzle"][1]))
	if wants_flip(face):
		v.x = -v.x
	return v


# the Sprite offset that puts a projectile's anchor on the sprite's position (mirrored for `face` like a
# character's: the anchor then sits on the far side of the projectile's canvas)
func projectile_offset(proj, face):
	if not wants_flip(face):
		return Vector2(-proj["anchor"].x, -proj["anchor"].y)
	return Vector2(-(proj["canvas"].x - proj["anchor"].x), -proj["anchor"].y)


# a projectile's description (see pack.projectiles), or null
func projectile(id):
	return projectiles.get(id, null)


# the window: it is freed (and the pictures with it) before the renderer shuts down, which the Engine singleton is not
static func _holder():
	return Engine.get_main_loop().root

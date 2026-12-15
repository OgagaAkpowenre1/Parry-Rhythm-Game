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
var canvas = Vector2(560, 460)
var anchor = Vector2(360, 420) # where the feet are inside every frame (pixels)
var idle_frames = 8
var idle_period = 1.0
var rec_frames = 4
var moves = {}
var moves_by_dir = {}          # "up" -> [move ids], sorted, so charts pick moves deterministically
var muzzle = {}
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

	var ids = moves.keys()
	ids.sort()
	for id in ids:
		var d = moves[id].get("dir", "side")
		if not moves_by_dir.has(d):
			moves_by_dir[d] = []
		moves_by_dir[d].append(id)
		if moves[id].get("startup", []).empty():
			push_warning("CharacterPack: move %s of %s has no startup frames" % [id, name])

	var frames = data.get("frames", {})
	for id in frames:
		var tex = _load_texture(base_dir + "/" + frames[id])
		if tex == null:
			missing.append(frames[id])
		else:
			textures[id] = tex
	if missing.size() > 0:
		push_warning("CharacterPack: %s: %d frame file(s) could not be loaded, first: %s" % [name, missing.size(), missing[0]])
	return true


var base_dir = ""


# top-left offset for a non-centred Sprite so the feet sit on the sprite's position
func sprite_offset() -> Vector2:
	return Vector2(-anchor.x, -anchor.y)


func _load_texture(p):
	if ResourceLoader.exists(p):
		return load(p)
	var img = Image.new()
	if img.load(p) == OK:
		var tex = ImageTexture.new()
		tex.create_from_image(img, 0)
		return tex
	return null

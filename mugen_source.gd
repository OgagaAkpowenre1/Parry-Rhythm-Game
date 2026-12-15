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
var _images = {}        # "id|flip" -> Image
var _textures = {}      # "id|flip" -> ImageTexture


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
	if actions.empty():
		error = json_path + " has no actions"
		return false
	return true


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

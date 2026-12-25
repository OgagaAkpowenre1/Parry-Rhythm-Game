class_name SongLibrary
extends Reference
# Finds the songs and fighters the select screen offers.
#   songs:     <root>/<name>/map.osu  (and its audio)       roots: res://songs/      user://songs/
#   fighters:  <root>/<name>/character.json                 roots: res://characters/ user://characters/
# Whatever is in user:// is the player's own: in an exported game that is where a built MUGEN fighter
# or an added song goes, because res:// cannot be written to.

const SONG_ROOTS = ["res://songs/", "user://songs/"]
const FIGHTER_ROOTS = ["res://characters/", "user://characters/"]
const OSU_FILE = "map.osu"


static func _subdirs(root):
	var out = []
	var d = Directory.new()
	if d.open(root) != OK:
		return out
	d.list_dir_begin(true, true)
	var n = d.get_next()
	while n != "":
		if d.current_is_dir():
			out.append(n)
		n = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


# [{"osu", "dir", "folder", "title", "artist", "version", "own"}]
static func songs():
	var out = []
	var f = File.new()
	for root in SONG_ROOTS:
		for n in _subdirs(root):
			var osu = root + n + "/" + OSU_FILE
			if not f.file_exists(osu):
				continue
			var meta = read_osu_meta(osu)
			out.append({"osu": osu, "dir": root + n + "/", "folder": n, "title": meta["title"],
					"artist": meta["artist"], "version": meta["version"], "own": root.begins_with("user://")})
	return out


static func read_osu_meta(osu_path):
	var meta = {"title": "", "artist": "", "version": ""}
	var f = File.new()
	if f.open(osu_path, File.READ) != OK:
		return meta
	while not f.eof_reached():
		var line = f.get_line().strip_edges()
		if line.begins_with("[TimingPoints]") or line.begins_with("[HitObjects]"):
			break
		if line.begins_with("Title:") and meta["title"] == "":
			meta["title"] = line.substr(6).strip_edges()
		elif line.begins_with("Artist:") and meta["artist"] == "":
			meta["artist"] = line.substr(7).strip_edges()
		elif line.begins_with("Version:") and meta["version"] == "":
			meta["version"] = line.substr(8).strip_edges()
	f.close()
	return meta


static func song_label(s):
	var text = s["folder"]
	if s["title"] != "":
		text = s["title"]
		if s["artist"] != "":
			text = s["artist"] + " - " + s["title"]
	if s["version"] != "":
		text += "  [" + s["version"] + "]"
	return text


# [{"json", "dir", "name", "facing", "style", "thumb", "own"}]
# roles says who it can be, "enemy" and/or "player". Older packages without it are treated by their facing:
# facing right = the player, facing left = the enemy.
static func fighters():
	var out = []
	var f = File.new()
	for root in FIGHTER_ROOTS:
		for n in _subdirs(root):
			var path = root + n + "/character.json"
			if f.open(path, File.READ) != OK:
				continue
			var parsed = JSON.parse(f.get_as_text())
			f.close()
			if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
				continue
			var data = parsed.result
			if data.get("format", "") != "rhythm-character":
				continue
			var frames = data.get("frames", {})
			var thumb = str(data.get("portrait", ""))          # a tight crop made by the builder, when there is one
			if thumb == "":
				thumb = str(frames.get("idle_00", frames.get("idle", "")))
			var facing = str(data.get("facing", "left"))
			var roles = []
			for r in data.get("roles", ["player"] if facing == "right" else ["enemy"]):
				roles.append(str(r))
			out.append({"json": path, "dir": root + n + "/", "name": str(data.get("name", n)),
					"facing": facing, "roles": roles, "style": str(data.get("style", "melee")),
					"thumb": (root + n + "/" + thumb) if thumb != "" else "", "own": root.begins_with("user://")})
	return out


static func fighter_label(fi):
	var text = fi["name"]
	if fi["style"] == "ranged":
		text += "  (ranged)"
	if fi["own"]:
		text += "  (yours)"
	return text


# a small picture of the fighter, or null if it cannot be loaded
static func thumbnail(path):
	if path == "":
		return null
	if ResourceLoader.exists(path):
		var t = load(path)
		if t is Texture:
			return t
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return null
	var buf = f.get_buffer(f.get_len())
	f.close()
	var img = Image.new()
	if img.load_png_from_buffer(buf) != OK:
		return null
	var tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	return tex


# a song's audio: an imported resource (res://) or a raw .mp3 / .ogg the player added (user://)
static func load_audio(path):
	if ResourceLoader.exists(path):
		return load(path)
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return null
	var buf = f.get_buffer(f.get_len())
	f.close()
	var ext = path.get_extension().to_lower()
	if ext == "mp3":
		var mp3 = AudioStreamMP3.new()
		mp3.data = buf
		return mp3
	if ext == "ogg":
		var ogg = AudioStreamOGGVorbis.new()
		ogg.data = buf
		return ogg
	return null


# ---- song folders: every chart, finished marks, importing ------------------------------------------
# songs/<name>/ holds the audio, map.osu (original), chart.json / <x>.chart.json (tap recorder) and
# song.json ({"finished": [chart file names]}).

static func import_root():
	return "res://songs/" if OS.has_feature("editor") else "user://songs/"


static func _files(dir):
	var out = []
	var d = Directory.new()
	if d.open(dir) != OK:
		return out
	d.list_dir_begin(true, true)
	var n = d.get_next()
	while n != "":
		if not d.current_is_dir():
			if n.ends_with(".import"):          # an exported game only lists the .import file
				n = n.get_basename()
			if not out.has(n):
				out.append(n)
		n = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


# the audio file that goes with a chart (or with a song folder's path, ending in "/")
static func audio_for(path):
	var dir = path.get_base_dir() + "/"
	var files = _files(dir)
	for n in files:       # a map's own audio beats any other sound file in the folder
		if n.get_extension() == "osu":
			var a = _audio_name(_bytes(dir + n))
			if a != "" and files.has(a):
				return dir + a
	for n in files:
		if n.get_extension().to_lower() in ["mp3", "ogg"]:
			return dir + n
	return ""


static func read_info(dir):
	var f = File.new()
	if f.open(dir + "song.json", File.READ) != OK:
		return {}
	var p = JSON.parse(f.get_as_text())
	f.close()
	return p.result if p.error == OK and typeof(p.result) == TYPE_DICTIONARY else {}


static func is_finished(chart):
	return read_info(chart.get_base_dir() + "/").get("finished", []).has(chart.get_file())


static func set_finished(chart, on):
	var dir = chart.get_base_dir() + "/"
	var info = read_info(dir)
	var list = info.get("finished", [])
	list.erase(chart.get_file())
	if on:
		list.append(chart.get_file())
	info["finished"] = list
	var f = File.new()
	if f.open(dir + "song.json", File.WRITE) == OK:
		f.store_string(JSON.print(info, "\t"))
		f.close()


# [{"dir", "title", "charts": [{"path", "name", "original", "finished"}]}]
static func all_songs():
	var out = []
	for root in SONG_ROOTS:
		for n in _subdirs(root):
			var dir = root + n + "/"
			var charts = []
			var title = n
			for file in _files(dir):
				if file.get_extension() == "osu":
					var meta = read_osu_meta(dir + file)
					title = song_label({"folder": n, "title": meta["title"], "artist": meta["artist"], "version": ""})
					charts.append({"path": dir + file, "name": meta["version"] if meta["version"] != "" else "original",
							"original": true, "finished": true})
				elif file == "chart.json" or file.ends_with(".chart.json"):
					charts.append({"path": dir + file, "name": file.trim_suffix(".json").trim_suffix(".chart"),
							"original": false, "finished": is_finished(dir + file)})
			if charts.empty() and audio_for(dir) == "":
				continue
			out.append({"dir": dir, "title": title, "charts": charts})
	return out


static func chart_tag(c):
	return "original" if c["original"] else ("finished" if c["finished"] else "draft")


const Osz = preload("res://osz_reader.gd")


# Accepts an .osz (every difficulty + its audio), a .osu (the whole unzipped set around it) or an
# .mp3 / .ogg (plus any .osu beside it that uses that file). Returns the song folder, or "".
static func import_song(src):
	var ext = src.get_extension().to_lower()
	var maps = {}       # file name -> bytes
	var zip = Osz.entries(src) if ext in ["osz", "zip"] else {}
	var folder = src.get_base_dir() + "/"
	if ext in ["osz", "zip"]:
		for key in zip:
			if key.get_extension() == "osu":
				maps[zip[key]["name"].get_file()] = Osz.read(src, zip[key])
	else:
		for n in _files(folder):
			if n.get_extension().to_lower() == "osu":
				var bytes = _bytes(folder + n)
				if ext == "osu" or _audio_name(bytes).to_lower() == src.get_file().to_lower():
					maps[n] = bytes
	var audio = {}      # file name as the maps spell it -> bytes
	for n in maps:
		var a = _audio_name(maps[n])
		if a != "" and not audio.has(a):
			var bytes = PoolByteArray()
			if not zip.empty():
				if zip.has(a.to_lower()):
					bytes = Osz.read(src, zip[a.to_lower()])
			else:
				bytes = _bytes(folder + a)
			if not bytes.empty():
				audio[a] = bytes
	if ext in ["mp3", "ogg"] and maps.empty():
		audio["audio." + ext] = _bytes(src)
	if audio.empty():
		return ""

	var d = Directory.new()
	var base = src.get_file().get_basename() if ext != "osu" else src.get_base_dir().get_file()
	for bad in [":", "/", "\\", "?", "*", "\"", "|", "%", "<", ">", "."]:
		base = base.replace(bad, "_")
	base = base.strip_edges()
	var dir = import_root() + base + "/"
	var i = 2
	while d.dir_exists(dir):
		dir = import_root() + base + "_" + str(i) + "/"
		i += 1
	if d.make_dir_recursive(dir) != OK:
		return ""
	for set in [maps, audio]:
		for n in set:
			var f = File.new()
			if f.open(dir + n, File.WRITE) == OK:
				f.store_buffer(set[n])
				f.close()
	return dir


static func _bytes(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return PoolByteArray()
	var b = f.get_buffer(f.get_len())
	f.close()
	return b


static func _audio_name(osu):
	for line in osu.get_string_from_utf8().split("\n"):
		if line.begins_with("AudioFilename:"):
			return line.substr(14, line.length()).strip_edges().get_file()
	return ""

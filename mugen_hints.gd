class_name MugenHints
extends Reference
# Suggestions read from a MUGEN fighter's own files, kept apart from the importer on purpose: the importer is
# about getting sprites and animations in, this only ever SUGGESTS. Nothing here is required by anything.
#
#   hints = MugenHints.scan_def("C:/mugen/chars/kfm/kfm.def")    what the state files and the .def say
#   MugenHints.write(fighter_folder, hints)                       saves it as hints.json next to fighter.json
#
# What it reads: the .def's [Files] (cmd, cns, st, stcommon, st0..st9) and [Info] localcoord / [Size] xscale, yscale;
# then each state file for Projectile controllers (projanim, projhitanim, projremanim, projcancelanim), for Helper
# controllers and the animation of the state they start (the Statedef's anim, or a ChangeAnim). Values written as
# expressions are reported under "unreadable", never guessed.
#
# Text files are read as raw bytes and decoded as UTF-8, UTF-16 (with a byte-order mark) or Latin-1, because
# File.get_as_text() returns an EMPTY string for anything that is not valid UTF-8, and many downloaded MUGEN files
# are Latin-1 or Shift-JIS with accented or Japanese comments. Only the ASCII keywords matter here.
#
# It also reads the fighter's movement constants (walk and run speed, jump velocity and gravity): see read_motion.
#
# The importer calls scan_and_write() after a successful import; the mapper's "Scan .def" button calls scan_def().


# the text of a file whatever its encoding ("" if it cannot be opened). MugenText (the importer's reader) does the work.
static func read_text(path):
	return MugenText.read(path)


static func decode(b):
	return MugenText.decode(b)


# {"files": {"cmd": ..., "st": ...}, "size": {...}} from a .def's text. Section and key names are lower-cased.
static func read_def(def_path):
	var text = read_text(def_path)
	var vals = {}
	var section = ""
	for raw in text.split("\n"):
		var line = raw.split(";")[0].strip_edges()
		if line.begins_with("\ufeff"):
			line = line.substr(1).strip_edges()
		if line.begins_with("[") and line.find("]") > 0:
			section = line.substr(1, line.find("]") - 1).strip_edges().to_lower()
			continue
		var eq = line.find("=")
		if eq > 0 and section != "":
			var k = section + "." + line.left(eq).strip_edges().to_lower()
			if not vals.has(k):
				vals[k] = line.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
	var state_files = []
	for k in vals:
		if k == "files.cmd" or k == "files.cns" or k == "files.stcommon" or k == "files.st" \
				or (k.begins_with("files.st") and k.substr(8).is_valid_integer()):
			if str(vals[k]) != "" and not state_files.has(vals[k]):
				state_files.append(vals[k])
	# how big the sprites were meant to be: [Info] localcoord = 1280,720 and [Size] xscale / yscale
	var size = {"found": false, "localcoord": null, "xscale": 1.0, "yscale": 1.0}
	var lc = str(vals.get("info.localcoord", "")).split(",")
	if lc.size() >= 2 and lc[0].strip_edges().is_valid_float() and lc[1].strip_edges().is_valid_float() \
			and float(lc[0].strip_edges()) > 0.0 and float(lc[1].strip_edges()) > 0.0:
		size["localcoord"] = [float(lc[0].strip_edges()), float(lc[1].strip_edges())]
		size["found"] = true
	for k in ["xscale", "yscale"]:
		var v = str(vals.get("size." + k, "")).strip_edges()
		if v.is_valid_float() and float(v) > 0.0:
			size[k] = float(v)
			size["found"] = true
	return {"text_found": text != "", "state_files": state_files, "size": size, "cns": str(vals.get("files.cns", ""))}


# Scans the .def and the state files it lists and returns
#   {"def", "scanned": [files], "missing": [files not found], "projectiles": [{"state", "file", "fly", "hit",
#    "remove", "cancel"} with whichever of those could be read], "helpers": [{"anim", "stateno", "state", "file"}],
#    "size": {"found", "localcoord", "xscale", "yscale"}, "unreadable": [lines it could not read]}
static func scan_def(def_path):
	var hints = {"format": "rhythm-mugen-hints", "version": 1, "def": def_path, "scanned": [], "missing": [],
			"projectiles": [], "helpers": [], "unreadable": [],
			"size": {"found": false, "localcoord": null, "xscale": 1.0, "yscale": 1.0}}
	var info = read_def(def_path)
	if not info["text_found"]:
		hints["unreadable"].append("could not read " + def_path)
		return hints
	hints["size"] = info["size"]
	# the fighter's own constants: how fast it walks and runs, how it jumps (see read_motion)
	var cns_path = _find_rel(def_path.get_base_dir(), str(info["cns"])) if str(info["cns"]) != "" else ""
	hints["motion"] = read_motion(read_text(cns_path)) if cns_path != "" else {"found": false}
	var acc = {"projectiles": [], "helpers": [], "explods": [], "statedef_anim": {}, "changeanim": [], "unreadable": []}
	for name in info["state_files"]:
		var p = _find_rel(def_path.get_base_dir(), str(name))
		var text = read_text(p) if p != "" else ""
		if p == "":
			hints["missing"].append(str(name))
			continue
		hints["scanned"].append(str(name))
		_scan_states(text, str(name).get_file(), acc)
	hints["projectiles"] = acc["projectiles"]
	# an effect belongs to the animation its state shows
	hints["explods"] = []
	for x in acc["explods"]:
		var owners = []
		if acc["statedef_anim"].has(str(x.stateno)):
			owners.append(int(acc["statedef_anim"][str(x.stateno)]))
		for c in acc["changeanim"]:
			if str(c["stateno"]) == str(x.stateno):
				owners.append(int(c["anim"]))
		for o in owners:
			hints["explods"].append({"attack": o, "anim": x.anim, "elem": x.elem, "x": x.x, "y": x.y})
	hints["unreadable"] = acc["unreadable"]
	# a helper shows whatever its starting state animates
	var seen = {}
	for h in acc["helpers"]:
		var s = str(h["stateno"])
		var anims = []
		if acc["statedef_anim"].has(s):
			anims.append(int(acc["statedef_anim"][s]))
		for c in acc["changeanim"]:
			if str(c["stateno"]) == s and not anims.has(int(c["anim"])):
				anims.append(int(c["anim"]))
		for an in anims:
			var key = "%d|%s" % [an, s]
			if not seen.has(key):
				seen[key] = true
				hints["helpers"].append({"anim": an, "stateno": int(h["stateno"]), "state": h["state"], "file": h["file"]})
	return hints


# The movement constants of a fighter's .cns ([Velocity], [Movement], [Size]), in the fighter's own units (px per tick, px per
# tick squared; one tick is 1/60 s):
#   {"found", "walk_fwd", "walk_back", "run_fwd" (x), "run_back" [x, y], "jump_neu" / "jump_fwd" / "jump_back" [x, y],
#    "yaccel", "height", "ground_front", "ground_back"}  with whichever of those the file has.
# A value that is not a plain number (an expression) is left out, never guessed.
static func read_motion(text):
	var out = {"found": false}
	var section = ""
	var singles = {"velocity.walk.fwd": "walk_fwd", "velocity.walk.back": "walk_back", "movement.yaccel": "yaccel",
			"size.height": "height", "size.ground.front": "ground_front", "size.ground.back": "ground_back"}
	var pairs = {"velocity.run.fwd": "run_fwd", "velocity.run.back": "run_back", "velocity.jump.neu": "jump_neu",
			"velocity.jump.fwd": "jump_fwd", "velocity.jump.back": "jump_back"}
	for raw in text.split("\n"):
		var line = raw.split(";")[0].strip_edges()
		if line.begins_with("\ufeff"):
			line = line.substr(1).strip_edges()
		if line.begins_with("[") and line.find("]") > 0:
			section = line.substr(1, line.find("]") - 1).strip_edges().to_lower()
			continue
		var eq = line.find("=")
		if eq <= 0 or section == "":
			continue
		var key = section + "." + line.left(eq).strip_edges().to_lower()
		if not singles.has(key) and not pairs.has(key):
			continue
		var nums = []
		for part in line.substr(eq + 1).split(","):
			var p = part.strip_edges()
			if p.is_valid_float():
				nums.append(float(p))
			else:
				break
		if nums.empty():
			continue
		if singles.has(key):
			out[singles[key]] = nums[0]
		elif pairs.has(key):
			out[pairs[key]] = [nums[0], nums[1] if nums.size() > 1 else 0.0]
	out["found"] = out.has("walk_fwd") or out.has("yaccel")
	if out.has("run_fwd"):
		out["run_fwd"] = out["run_fwd"][0]
	return out


# hints.json next to fighter.json
static func write(out_dir, hints):
	var f = File.new()
	if f.open(out_dir + "/hints.json", File.WRITE) != OK:
		return false
	f.store_string(JSON.print(hints, "\t"))
	f.close()
	return true


# the importer's one call: scan and save; true when something was written
static func scan_and_write(def_path, out_dir):
	return write(out_dir, scan_def(def_path))


static func _is_anim_number(v):
	var t = str(v).strip_edges()
	return t.is_valid_integer() and int(t) >= 0


# reads one state file's text and adds what it finds to `acc`
static func _scan_states(text, file_name, acc):
	var kind = ""          # "statedef", "state", or "" for any other section
	var label = ""
	var owner = null       # the number of the last [Statedef N]
	var params = {}
	for raw in text.split("\n"):
		var line = raw.split(";")[0].strip_edges()
		if line.begins_with("\ufeff"):
			line = line.substr(1).strip_edges()
		if line == "":
			continue
		if line.begins_with("[") and line.ends_with("]"):
			_flush_section(kind, label, owner, params, file_name, acc)
			params = {}
			label = line
			var inner = line.substr(1, line.length() - 2).strip_edges().to_lower()
			if inner.begins_with("statedef"):
				kind = "statedef"
				var num = inner.substr(8).strip_edges()
				owner = int(num) if num.is_valid_integer() else null
			elif inner.begins_with("state"):
				kind = "state"
			else:
				kind = ""
			continue
		var eq = line.find("=")
		if eq < 0 or kind == "":
			continue
		var k = line.left(eq).strip_edges().to_lower()
		if not params.has(k):
			params[k] = line.substr(eq + 1).strip_edges()
	_flush_section(kind, label, owner, params, file_name, acc)


static func _flush_section(kind, label, owner, params, file_name, acc):
	if kind == "statedef":
		if owner != null and params.has("anim") and _is_anim_number(params["anim"]):
			acc["statedef_anim"][str(owner)] = int(str(params["anim"]).strip_edges())
		return
	if kind != "state":
		return
	var t = str(params.get("type", "")).to_lower()
	if t == "explod":
		var elem = 1
		for k in params:
			if k.begins_with("trigger"):
				var v = str(params[k]).to_lower().replace(" ", "")
				var at = v.find("animelem=")
				if at >= 0 and v.substr(at + 9).split(",")[0].is_valid_integer():
					elem = int(v.substr(at + 9).split(",")[0])
		var xy = str(params.get("pos", "0,0")).split(",")
		var x = float(xy[0].strip_edges()) if xy[0].strip_edges().is_valid_float() else 0.0
		var y = float(xy[1].strip_edges()) if xy.size() > 1 and xy[1].strip_edges().is_valid_float() else 0.0
		if owner != null and params.has("anim") and _is_anim_number(params["anim"]):
			acc["explods"].append({"stateno": owner, "anim": int(str(params["anim"]).strip_edges()), "elem": elem, "x": x, "y": y})
		return
	if t == "projectile":
		var g = {"state": label, "file": file_name}
		for pair in [["projanim", "fly"], ["projhitanim", "hit"], ["projremanim", "remove"], ["projcancelanim", "cancel"]]:
			if not params.has(pair[0]):
				continue
			if _is_anim_number(params[pair[0]]):
				g[pair[1]] = int(str(params[pair[0]]).strip_edges())
			elif str(params[pair[0]]).strip_edges() != "-1":
				acc["unreadable"].append("%s %s: %s = %s" % [file_name, label, pair[0], params[pair[0]]])
		if g.has("fly") or g.has("hit") or g.has("remove") or g.has("cancel"):
			acc["projectiles"].append(g)
	elif t == "helper":
		if params.has("stateno") and _is_anim_number(params["stateno"]):
			acc["helpers"].append({"stateno": int(str(params["stateno"]).strip_edges()), "state": label, "file": file_name})
		elif params.has("stateno"):
			acc["unreadable"].append("%s %s: stateno = %s" % [file_name, label, params["stateno"]])
	elif t == "changeanim" or t == "changeanim2":
		if owner != null and params.has("value") and _is_anim_number(params["value"]):
			acc["changeanim"].append({"stateno": owner, "anim": int(str(params["value"]).strip_edges()), "state": label, "file": file_name})


# a file below `base_dir`, e.g. "states/kfm.st", with every part found ignoring upper/lower case; "" if absent
static func _find_rel(base_dir, rel):
	var cur = base_dir
	for part in str(rel).replace("\\", "/").split("/", false):
		var want = part.to_lower()
		if want == ".":
			continue
		if want == "..":
			cur = cur.get_base_dir()
			continue
		var d = Directory.new()
		if d.open(cur) != OK:
			return ""
		var found = ""
		d.list_dir_begin(true, true)
		var n = d.get_next()
		while n != "":
			if n.to_lower() == want:
				found = n
				break
			n = d.get_next()
		d.list_dir_end()
		if found == "":
			return ""
		cur = cur + "/" + found
	return cur

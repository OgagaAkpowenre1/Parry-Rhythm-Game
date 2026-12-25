class_name MugenImporter
extends Reference
# Imports a MUGEN fighter straight from its own files, inside Godot: the same lossless result as
# mugen_import.py (fighter.json + sprites/G_I.png), but from the .def / .air / .sff with no Fighter
# Factory and no Python. The mapper reads the result exactly as before.
#
#   var res = MugenImporter.import_def("C:/mugen/chars/kfm/kfm.def", "user://fighters")
#   if res["ok"]: print(res["json"]) else: print(res["problems"])
#
# Rules: import what can be imported and say exactly what could not be.
#   * Only a fighter with no readable .air or .sff at all fails (and, if nothing the .air uses can be drawn).
#   * A sprite the .air uses but the .sff lacks, or that cannot be decoded, becomes a frame with "sprite": null
#     (it draws nothing, as in MUGEN) and is listed in the report; the rest of the fighter imports normally.
#   * A .def that does not name its .sff / .air falls back to the ones in the same folder.
#   * Everything not understood is kept in the "warnings" list; the full account is "import_report" in
#     fighter.json and "report" in the result.
# Text files are read as raw bytes (MugenText), so legacy code pages and UTF-16 load like any other.

const TICKS_PER_SEC = 60


# `def_path` is the fighter's .def file. Files are looked up next to it, ignoring upper/lower case.
static func import_def(def_path, out_root):
	var info = read_def(def_path)
	if info.has("error"):
		return {"ok": false, "problems": [info["error"]]}
	var base = def_path.get_base_dir()
	var fallbacks = []
	var sff_path = _locate(base, str(info["sprite"]))
	var air_path = _locate(base, str(info["anim"]))
	if sff_path == "":
		if str(info["sprite"]) == "":
			fallbacks.append("the .def has no 'sprite =' line")
		else:
			fallbacks.append("the .def names the sprite file '%s', which is not there" % info["sprite"])
		sff_path = _pick_by_ext(base, "sff", def_path, fallbacks)
	if air_path == "":
		if str(info["anim"]) == "":
			fallbacks.append("the .def has no 'anim =' line")
		else:
			fallbacks.append("the .def names the animation file '%s', which is not there" % info["anim"])
		air_path = _pick_by_ext(base, "air", def_path, fallbacks)
	var problems = []
	if sff_path == "":
		problems.append("no sprite file (.sff) found: the .def does not name a usable one and there is none next to it")
	if air_path == "":
		problems.append("no animation file (.air) found: the .def does not name a usable one and there is none next to it")
	if not problems.empty():
		return {"ok": false, "problems": problems}
	var res = import_files(air_path, sff_path, out_root, str(info["name"]), def_path, fallbacks)
	if res["ok"]:
		MugenHints.scan_and_write(def_path, res["dir"])     # suggestions for the mapper (projectiles, size); never blocks
	return res


# {"name", "sprite", "anim", "state_files", "size": {"found", "localcoord", "xscale", "yscale"}} from a .def, or {"error"}
static func read_def(def_path):
	var f = File.new()
	if f.open(def_path, File.READ) != OK:
		return {"error": "cannot open " + def_path}
	f.close()
	var text = MugenText.read(def_path)
	var section = ""
	var vals = {}
	for raw in text.split("\n"):
		var line = raw.split(";")[0].strip_edges()
		if line.begins_with("\ufeff"):
			line = line.substr(1)
		if line == "":
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2).strip_edges().to_lower()
			continue
		var eq = line.find("=")
		if eq < 0:
			continue
		var k = line.left(eq).strip_edges().to_lower()
		var v = line.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
		if not vals.has(section + "." + k):
			vals[section + "." + k] = v
	# a missing sprite / anim line is not an error here: import_def falls back to the files in the same folder
	var nm = str(vals.get("info.displayname", ""))
	if nm == "" or "?" in nm:                              # "?" marks a character that was not plain ASCII
		nm = str(vals.get("info.name", ""))
	if nm == "" or "?" in nm:
		nm = def_path.get_file().get_basename()
	# the files that hold state controllers (they are scanned for projectile hints)
	var state_files = []
	for k in vals:
		if k == "files.cmd" or k == "files.cns" or k == "files.stcommon" or k == "files.st" \
				or (k.begins_with("files.st") and k.substr(8).is_valid_integer()):
			if str(vals[k]) != "" and not state_files.has(vals[k]):
				state_files.append(vals[k])
	# how big the sprites were meant to be: [Info] localcoord = 1280,720 (the canvas they were drawn for;
	# MUGEN's own is 320 wide) and [Size] xscale / yscale (an extra multiplier)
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
	return {"name": nm, "sprite": str(vals.get("files.sprite", "")), "anim": str(vals.get("files.anim", "")),
			"state_files": state_files, "size": size}


# the file a .def names: as a path below the .def's folder (e.g. "sprites/kfm.sff"), else by file name in that
# folder, found ignoring upper/lower case; "" if there is no such file
static func _locate(base, name):
	if str(name) == "":
		return ""
	var p = _find_rel(base, name)
	if p != "":
		return p
	return _find(base, name)


# the .sff / .air to use when the .def does not name a usable one: the one with the .def's own name, else the
# only one, else the largest. What was done is added to `fallbacks`; "" if the folder has none.
static func _pick_by_ext(base, ext, def_path, fallbacks):
	var d = Directory.new()
	if d.open(base) != OK:
		return ""
	var cands = []
	d.list_dir_begin(true, true)
	var n = d.get_next()
	while n != "":
		if not d.current_is_dir() and n.get_extension().to_lower() == ext:
			cands.append(n)
		n = d.get_next()
	d.list_dir_end()
	if cands.empty():
		return ""
	cands.sort()
	var want = def_path.get_file().get_basename().to_lower()
	var pick = ""
	var how = ""
	for c in cands:
		if c.get_basename().to_lower() == want:
			pick = c
			how = "same name as the .def"
	if pick == "":
		if cands.size() == 1:
			pick = cands[0]
			how = "the only .%s file there" % ext
		else:
			var best = -1
			for c in cands:
				var f = File.new()
				if f.open(base + "/" + c, File.READ) == OK:
					if f.get_len() > best:
						best = f.get_len()
						pick = c
					f.close()
			how = "the largest of %d .%s files" % [cands.size(), ext]
	fallbacks.append("used %s (%s)" % [pick, how])
	return base + "/" + pick


# a file next to the .def, found ignoring case (MUGEN fighters are often written on case-insensitive systems)
static func _find(dir_path, name):
	var want = name.replace("\\", "/").get_file().to_lower()
	var d = Directory.new()
	if d.open(dir_path) != OK:
		return ""
	d.list_dir_begin(true, true)
	var n = d.get_next()
	while n != "":
		if not d.current_is_dir() and n.to_lower() == want:
			d.list_dir_end()
			return dir_path + "/" + n
		n = d.get_next()
	d.list_dir_end()
	return ""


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


static func folder_name(display_name):
	var out = ""
	for c in display_name.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-":
			out += c
		elif c == " ":
			out += "_"
	return out if out != "" else "fighter"


static func import_files(air_path, sff_path, out_root, display_name, def_path = "", fallbacks = []):
	var air = MugenAir.new()
	if not air.load_from(air_path):
		return {"ok": false, "problems": [air.error]}
	var sff = MugenSff.new()
	if not sff.load_from(sff_path):
		return {"ok": false, "problems": [sff.error]}

	var used = {}
	for aid in air.actions:
		for fr in air.actions[aid]["frames"]:
			if fr["grp"] >= 0:
				used["%d_%d" % [fr["grp"], fr["img"]]] = [fr["grp"], fr["img"]]

	var out_dir = out_root + "/" + folder_name(display_name)
	var dir = Directory.new()
	if dir.make_dir_recursive(out_dir + "/sprites") != OK:
		return {"ok": false, "problems": ["could not create the folder " + out_dir]}

	var ids = used.keys()
	ids.sort()
	var sprites = {}
	var missing = []                 # used by the .air, not in the .sff
	var skipped = []                 # in the .sff, but could not be decoded: {"id", "reason"}
	for k in ids:
		var g = used[k][0]
		var i = used[k][1]
		if not sff.has(g, i):
			missing.append(k)
			continue
		var img = sff.image_of(g, i)
		if img == null:
			skipped.append({"id": k, "reason": sff.error})
			continue
		if img.save_png("%s/sprites/%s.png" % [out_dir, k]) != OK:
			return {"ok": false, "problems": ["could not write %s/sprites/%s.png" % [out_dir, k]]}
		var ax = sff.axis(g, i)
		sprites[k] = {"file": "sprites/%s.png" % k, "axis": [ax[0], ax[1]], "size": [img.get_width(), img.get_height()]}
	if sprites.empty() and not used.empty():
		var why = "none of the %d sprites the .air uses could be read" % used.size()
		if not skipped.empty():
			why += " (first: %s)" % skipped[0]["reason"]
		elif not missing.empty():
			why += " (they are not in the .sff, first: %s)" % PoolStringArray(missing.slice(0, 4)).join(", ")
		return {"ok": false, "problems": [why]}

	var actions = {}
	var n_frames = 0
	var n_attack = 0
	var blank = 0
	for aid in air.actions:
		var a = air.actions[aid]
		var frames = []
		var atk = []
		var total = 0
		for idx in range(a["frames"].size()):
			var fr = a["frames"][idx]
			var sid = "%d_%d" % [fr["grp"], fr["img"]]
			var has_sprite = fr["grp"] >= 0 and sprites.has(sid)
			if fr["grp"] >= 0 and not has_sprite:
				blank += 1                                    # draws nothing, like a sprite MUGEN cannot find
			frames.append({"sprite": sid if has_sprite else null,
					"x": fr["x"], "y": fr["y"], "ticks": fr["ticks"], "flip": fr["flip"], "blend": fr["blend"],
					"clsn1": fr["clsn1"], "clsn2": fr["clsn2"]})
			if not fr["clsn1"].empty():
				atk.append(idx)
			if fr["ticks"] > 0:
				total += fr["ticks"]
		n_frames += frames.size()
		if not atk.empty():
			n_attack += 1
		actions[str(aid)] = {"loop_start": a["loop_start"], "ticks_total": total,
				"holds_last_frame": (not frames.empty()) and frames[frames.size() - 1]["ticks"] == -1,
				"attack_frames": atk, "frames": frames}

	# the account of what could not be imported, one line each in the warnings and in full in the report
	var warnings = air.warnings.duplicate()
	for w in sff.warnings:
		warnings.append(str(w))
	for fb in fallbacks:
		warnings.append("fallback: " + str(fb))
	if not missing.empty():
		warnings.append("%d sprite(s) the .air uses are not in the .sff (first: %s); the frames that use them draw nothing" % [missing.size(), PoolStringArray(missing.slice(0, 5)).join(", ")])
	if not skipped.empty():
		warnings.append("%d sprite(s) in the .sff could not be read (first: %s: %s); the frames that use them draw nothing" % [skipped.size(), skipped[0]["id"], skipped[0]["reason"]])
	var report = {"missing_sprites": missing, "skipped_sprites": skipped, "blank_frames": blank, "fallbacks": fallbacks.duplicate()}

	var doc = {"format": "rhythm-mugen-source", "version": 1, "name": folder_name(display_name),
			"display_name": display_name, "ticks_per_sec": TICKS_PER_SEC,
			"source": {"air": air_path.get_file(), "sff": sff_path.get_file(), "axis_from": "sff", "def": def_path},
			"sprites": sprites, "actions": actions, "mapping": {}, "warnings": warnings, "import_report": report}
	var f = File.new()
	if f.open(out_dir + "/fighter.json", File.WRITE) != OK:
		return {"ok": false, "problems": ["could not write " + out_dir + "/fighter.json"]}
	f.store_string(JSON.print(doc, "\t"))
	f.close()
	return {"ok": true, "problems": [], "dir": out_dir, "json": out_dir + "/fighter.json", "name": display_name,
			"actions": actions.size(), "frames": n_frames, "attack_actions": n_attack, "sprites": sprites.size(),
			"unused_sprites": sff.count() - used.size(), "warnings": warnings, "report": report, "blank_frames": blank}

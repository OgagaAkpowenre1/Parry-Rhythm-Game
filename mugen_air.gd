class_name MugenAir
extends Reference
# Parses a MUGEN .air file: every action, every frame (sprite, offset, duration in ticks, flips),
# hitboxes (Clsn1 = attack boxes, Clsn2 = hurtboxes) and LoopStart.
# Nothing is dropped silently: anything not understood, or inconsistent in a way MUGEN itself shrugs off
# (a Clsn block with the wrong box count, a frame time of 0), is kept as best it can be and listed in
# `warnings`. Only a file that cannot be read at all, or has no actions, is an error.
# The text is read from raw bytes (MugenText), so a legacy code page or UTF-16 file loads like any other.
#
#   var air = MugenAir.new()
#   if not air.load_from("kfm.air"): print(air.error)
#   air.actions   {id (int): {"frames": [...], "loop_start": int or null}}
#   air.warnings  [String]

var error = ""
var actions = {}
var warnings = []

var _re_begin
var _re_head
var _re_box
var _re_int


func load_from(path) -> bool:
	error = ""
	actions = {}
	warnings = []
	_re_begin = RegEx.new()
	_re_begin.compile("(?i)^\\[\\s*begin\\s+action\\s+(-?\\d+)\\s*\\]$")
	_re_head = RegEx.new()
	_re_head.compile("(?i)^clsn([12])(default)?\\s*:\\s*(\\d+)$")
	_re_box = RegEx.new()
	_re_box.compile("(?i)^clsn([12])(?:default)?\\[\\s*\\d+\\s*\\]\\s*=\\s*(-?\\d+)\\s*,\\s*(-?\\d+)\\s*,\\s*(-?\\d+)\\s*,\\s*(-?\\d+)$")
	_re_int = RegEx.new()
	_re_int.compile("^-?\\d+$")

	var f = File.new()
	if f.open(path, File.READ) != OK:
		error = "cannot open " + path
		return false
	f.close()
	var text = MugenText.read(path)

	var cur = null
	var defaults = {1: [], 2: []}
	var pending = {1: null, 2: null}
	var open_ = null
	var lineno = 0
	for raw in text.split("\n"):
		lineno += 1
		var line = raw.split(";")[0].strip_edges()
		if line == "":
			continue

		var m = _re_begin.search(line)
		if m:
			if not _close(open_, defaults, pending, path):
				return false
			open_ = null
			var aid = int(m.get_string(1))
			if actions.has(aid):
				warnings.append("line %d: action %d is defined twice; keeping the first" % [lineno, aid])
				cur = {"frames": [], "loop_start": null}          # parsed, then discarded
			else:
				cur = {"frames": [], "loop_start": null}
				actions[aid] = cur
			defaults = {1: [], 2: []}
			pending = {1: null, 2: null}
			continue

		if cur == null:
			warnings.append("line %d: before the first [Begin Action]: %s" % [lineno, line.left(60)])
			continue

		m = _re_head.search(line)
		if m:
			if not _close(open_, defaults, pending, path):
				return false
			open_ = {"kind": int(m.get_string(1)), "is_default": m.get_string(2) != "", "expected": int(m.get_string(3)),
					"boxes": [], "line": lineno}
			if open_["expected"] == 0:
				_close(open_, defaults, pending, path)
				open_ = null
			continue

		m = _re_box.search(line)
		if m:
			if open_ == null:
				warnings.append("line %d: a Clsn box with no 'Clsn?:' header above it (or more boxes than its header declared); ignored" % lineno)
				continue
			if open_["kind"] != int(m.get_string(1)):
				warnings.append("line %d: Clsn%s box listed under a Clsn%d header; treated as part of that header" % [lineno, m.get_string(1), open_["kind"]])
			open_["boxes"].append([int(m.get_string(2)), int(m.get_string(3)), int(m.get_string(4)), int(m.get_string(5))])
			if open_["boxes"].size() == open_["expected"]:
				_close(open_, defaults, pending, path)
				open_ = null
			continue

		if line.to_lower() == "loopstart":
			if not _close(open_, defaults, pending, path):
				return false
			open_ = null
			cur["loop_start"] = cur["frames"].size()
			continue

		var parts = []
		for s in line.split(","):
			parts.append(s.strip_edges())
		var is_frame = parts.size() >= 5
		if is_frame:
			for k in range(5):
				if not _re_int.search(parts[k]):
					is_frame = false
		if is_frame:
			if not _close(open_, defaults, pending, path):
				return false
			open_ = null
			var ticks = int(parts[4])
			var tok = parts[5].to_upper() if parts.size() > 5 else ""
			var blend = parts[6].to_upper() if parts.size() > 6 else ""
			var flip = ""
			if tok == "H" or tok == "V":
				flip = tok
			elif tok == "HV" or tok == "VH":
				flip = "HV"
			elif tok != "":
				if blend != "":
					warnings.append("line %d: unrecognised flip/blend field %s" % [lineno, "'" + parts[5] + "'"])
				else:
					blend = tok
			if ticks == 0:
				warnings.append("line %d: frame time 0 (shows for no time); using 1 tick" % lineno)
				ticks = 1
			elif ticks < -1:
				warnings.append("line %d: frame time %d is not valid; treated as -1 (hold)" % [lineno, ticks])
				ticks = -1
			var b1 = pending[1] if pending[1] != null else defaults[1]
			var b2 = pending[2] if pending[2] != null else defaults[2]
			cur["frames"].append({"grp": int(parts[0]), "img": int(parts[1]), "x": int(parts[2]), "y": int(parts[3]),
					"ticks": ticks, "flip": flip, "blend": blend, "clsn1": b1.duplicate(true), "clsn2": b2.duplicate(true)})
			pending = {1: null, 2: null}
			continue

		warnings.append("line %d: not understood, ignored: %s" % [lineno, line.left(60)])

	if not _close(open_, defaults, pending, path):
		return false
	for aid in actions:
		if actions[aid]["frames"].empty():
			warnings.append("action %d has no frames" % aid)
	if actions.empty():
		error = path + " contains no [Begin Action ...] blocks"
		return false
	return true


func _close(open_, defaults, pending, path):
	if open_ == null:
		return true
	if open_["boxes"].size() != open_["expected"]:
		warnings.append("line %d: Clsn%d block declares %d boxes but has %d; kept the %d it has" % [open_["line"], open_["kind"], open_["expected"], open_["boxes"].size(), open_["boxes"].size()])
	if open_["is_default"]:
		defaults[open_["kind"]] = open_["boxes"]
	else:
		pending[open_["kind"]] = open_["boxes"]
	return true

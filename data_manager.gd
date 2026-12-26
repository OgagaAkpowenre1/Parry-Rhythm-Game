extends WindowDialog
# Delete fighters: the built one (characters/), the imported MUGEN sprites (fighters/), or both. The player's own
# folders are under user://; in the editor the project's own characters/ and fighters/ are listed too, and say so.

var list = null
var confirm = null
var total = null
var _pending = []            # [[path, keep file name or ""]]


func _init():
	window_title = "Manage fighter data"
	rect_min_size = Vector2(720, 460)
	var box = VBoxContainer.new()
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.margin_left = 12
	box.margin_top = 12
	box.margin_right = -12
	box.margin_bottom = -12
	add_child(box)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	total = Label.new()
	box.add_child(total)
	var row = HBoxContainer.new()
	box.add_child(row)
	_button(row, "Open my data folder", "_on_open_folder", [])
	_button(row, "Clear preview builds", "_on_clear_preview", [])
	confirm = ConfirmationDialog.new()
	confirm.window_title = "Delete"
	confirm.connect("confirmed", self, "_on_confirmed")
	add_child(confirm)
	connect("about_to_show", self, "refresh")


func _button(parent, text, method, args):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method, args)
	parent.add_child(b)
	return b


static func roots(kind):
	var out = ["user://%s/" % kind]
	if OS.has_feature("editor"):
		out.append("res://%s/" % kind)
	return out


# [{"name", "project", "built": path or "", "source": path or ""}]
static func entries():
	var found = {}
	for kind in ["characters", "fighters"]:
		for root in roots(kind):
			var d = Directory.new()
			if d.open(root) != OK:
				continue
			d.list_dir_begin(true, true)
			var n = d.get_next()
			while n != "":
				if d.current_is_dir():
					var path = root + n
					var name = n
					if kind == "fighters":                  # the mapping knows what it was built as
						var f = File.new()
						if f.open(path + "/mapping.json", File.READ) == OK:
							var doc = parse_json(f.get_as_text())
							if typeof(doc) == TYPE_DICTIONARY:
								name = str(doc.get("name", n))
							f.close()
					var project = root.begins_with("res://")
					var key = ("res " if project else "user ") + name.to_lower()
					if not found.has(key):
						found[key] = {"name": name, "project": project, "built": "", "source": ""}
					found[key]["built" if kind == "characters" else "source"] = path
				n = d.get_next()
	var out = []
	var keys = found.keys()
	keys.sort()
	for k in keys:
		out.append(found[k])
	return out


static func size_of(path):
	var d = Directory.new()
	var total_bytes = 0
	if d.open(path) != OK:
		return 0
	d.list_dir_begin(true, false)
	var n = d.get_next()
	while n != "":
		if d.current_is_dir():
			total_bytes += size_of(path + "/" + n)
		else:
			var f = File.new()
			if f.open(path + "/" + n, File.READ) == OK:
				total_bytes += f.get_len()
				f.close()
		n = d.get_next()
	return total_bytes


# only folders INSIDE the fighter and preview folders may ever be removed
static func allowed(path):
	if ".." in path:
		return false
	for root in roots("characters") + roots("fighters") + ["user://preview/"]:
		if path.begins_with(root) and path.length() > root.length():
			return true
	return false


# removes the folder; `keep` (a file name at its top) stays, and then so does the folder
static func delete_folder(path, keep = ""):
	if not allowed(path):
		return false
	_wipe(path, keep)
	return true


static func _wipe(path, keep):
	var d = Directory.new()
	if d.open(path) != OK:
		return
	var names = []
	d.list_dir_begin(true, false)
	var n = d.get_next()
	while n != "":
		names.append([n, d.current_is_dir()])
		n = d.get_next()
	d.list_dir_end()
	for item in names:
		if item[1]:
			_wipe(path + "/" + item[0], "")
		elif item[0] != keep:
			d.remove(path + "/" + item[0])
	if keep == "" or not d.file_exists(path + "/" + keep):
		Directory.new().remove(path)


static func _mb(bytes):
	return "%.1f MB" % (bytes / 1048576.0)


func refresh():
	for c in list.get_children():
		c.queue_free()
	var sum = 0
	var all = entries()
	for e in all:
		var built = size_of(e.built) if e.built != "" else 0
		var source = size_of(e.source) if e.source != "" else 0
		sum += built + source
		var row = HBoxContainer.new()
		list.add_child(row)
		var l = Label.new()
		l.text = "%s%s   built %s, MUGEN data %s" % [e.name, " (project files)" if e.project else "",
			_mb(built) if e.built != "" else "none", _mb(source) if e.source != "" else "none"]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		_button(row, "Delete MUGEN data", "_ask", [e, false]).disabled = e.source == ""
		_button(row, "Delete fighter", "_ask", [e, true])
	total.text = "No fighters found." if all.empty() else "Total: " + _mb(sum)


func _ask(e, whole):
	_pending = []
	if whole:
		for p in [e.built, e.source]:
			if p != "":
				_pending.append([p, ""])
		confirm.dialog_text = "Delete %s completely? This cannot be undone." % e.name
	else:
		_pending.append([e.source, "mapping.json"])
		confirm.dialog_text = "Delete the imported MUGEN data of %s?\nThe built fighter and your mapping choices stay.\nImport the .def again before changing or rebuilding it." % e.name
	for item in _pending:
		confirm.dialog_text += "\n" + ProjectSettings.globalize_path(item[0])
	confirm.popup_centered(Vector2(560, 160))


func _on_confirmed():
	for item in _pending:
		delete_folder(item[0], item[1])
	_pending = []
	refresh()


func _on_open_folder():
	OS.shell_open(ProjectSettings.globalize_path("user://"))


func _on_clear_preview():
	var d = Directory.new()
	if d.open("user://preview") == OK:
		d.list_dir_begin(true, true)
		var names = []
		var n = d.get_next()
		while n != "":
			names.append(n)
			n = d.get_next()
		for name in names:
			delete_folder("user://preview/" + name)

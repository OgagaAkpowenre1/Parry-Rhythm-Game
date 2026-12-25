extends WindowDialog
# Edits the pieces of one projectile (see shot_pieces.gd). The rows are made from ShotPieces.FIELDS.

const Pieces = preload("res://shot_pieces.gd")
const Builder = preload("res://mugen_builder.gd")

var mapper
var pid = ""
var piece_opt
var preset_opt
var rows = {}             # key -> control
var note
var backoff_spin
var _loading = false


func _ready():
	window_title = "Projectile pieces"
	resizable = true
	var scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0
	scroll.anchor_bottom = 1.0
	scroll.margin_left = 8
	scroll.margin_top = 8
	scroll.margin_right = -8
	scroll.margin_bottom = -8
	add_child(scroll)
	var box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	preset_opt = OptionButton.new()
	for n in Pieces.PRESETS:
		preset_opt.add_item(n)
	_row(box, "Preset", preset_opt)
	_button(box, "Use this preset (replaces the pieces)", "_on_preset")
	piece_opt = OptionButton.new()
	piece_opt.connect("item_selected", self, "_on_piece")
	_row(box, "Piece", piece_opt)
	_button(box, "Add a piece (action on screen)", "_on_add")
	_button(box, "Delete this piece", "_on_delete")
	note = Label.new()
	note.autowrap = true
	note.rect_min_size = Vector2(360, 0)
	box.add_child(note)

	for f in [["action", "Action number", null, 0], ["from", "From frame", null, 0], ["to", "To frame (-1 = last)", null, -1]] + Pieces.FIELDS:
		var c
		if f[2] != null:
			c = OptionButton.new()
			for choice in f[2]:
				c.add_item(choice)
			c.connect("item_selected", self, "_on_value", [f[0]])
		elif typeof(f[3]) == TYPE_BOOL:
			c = CheckBox.new()
			c.connect("toggled", self, "_on_value", [f[0]])
		else:
			c = _spin(f[3])
			c.connect("value_changed", self, "_on_value", [f[0]])
		rows[f[0]] = c
		_row(box, f[1], c)
	backoff_spin = _spin(0)
	backoff_spin.connect("value_changed", self, "_on_backoff")
	_row(box, "Player backs off (px, 0 = from size)", backoff_spin)


func _spin(default):
	var s = SpinBox.new()
	s.min_value = -100000
	s.max_value = 100000
	s.step = 0.01 if typeof(default) == TYPE_REAL else 1
	return s


func _row(box, text, control):
	var r = HBoxContainer.new()
	box.add_child(r)
	var l = Label.new()
	l.text = text
	l.rect_min_size = Vector2(230, 0)
	r.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(control)


func _button(box, text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	box.add_child(b)


func open_for(owner_mapper, id):
	mapper = owner_mapper
	pid = id
	window_title = "Pieces of projectile '%s'" % pid
	var pr = _proj()
	if not pr.has("pieces"):
		# an older projectile: its fly / spawn / impact become pieces
		var list = []
		for p in Pieces.preset("Beam" if str(pr.get("kind", "")) == "beam" else "Bullet"):
			if pr.has(p["part"]):
				for k in pr[p["part"]]:
					p[k] = pr[p["part"]][k]
				list.append(p)
				pr.erase(p["part"])
		pr["pieces"] = list
		mapper._changed()
	_loading = true
	backoff_spin.value = float(pr.get("backoff", 0.0))
	_loading = false
	popup_centered(Vector2(440, 560))
	_reload(0)


func _proj():
	return mapper.mapping["projectiles"][pid]


func _piece():
	var list = _proj()["pieces"]
	var i = piece_opt.selected
	return list[i] if i >= 0 and i < list.size() else null


func _reload(select):
	piece_opt.clear()
	var list = _proj()["pieces"]
	for i in range(list.size()):
		var p = list[i]
		piece_opt.add_item("%d: action %s, %s%s" % [i + 1, str(p.get("action", "?")), str(Pieces.opt(p, "move")),
				" (hits)" if Pieces.opt(p, "hits") else ""])
	if not list.empty():
		piece_opt.selected = int(clamp(select, 0, list.size() - 1))
	_show_piece()


func _show_piece():
	var p = _piece()
	note.text = "No pieces yet: add one, or use a preset." if p == null else "Try it with 'Preview fight' in the mapper."
	if p == null:
		return
	_loading = true
	for key in rows:
		var c = rows[key]
		var v = Pieces.opt(p, key)
		if key == "action":
			v = int(p.get("action", 0))
		elif key == "from":
			v = int(p.get("from", 0))
		elif key == "to":
			v = int(p.get("to", -1))
		if c is OptionButton:
			for i in range(c.get_item_count()):
				if c.get_item_text(i) == str(v):
					c.selected = i
		elif c is CheckBox:
			c.pressed = bool(v)
		else:
			c.value = float(v)
	_loading = false


func _on_piece(_i):
	_show_piece()


func _on_value(v, key):
	var p = _piece()
	if _loading or p == null:
		return
	var c = rows[key]
	if c is OptionButton:
		p[key] = c.get_item_text(v)
	elif key == "action":
		p[key] = str(int(v))
	else:
		p[key] = v
	if key == "hits" and v:
		for other in _proj()["pieces"]:
			if other != p:
				other["hits"] = false
	mapper._changed()
	if key == "hits" or key == "action" or key == "move":
		_reload(piece_opt.selected)


func _on_backoff(v):
	if not _loading:
		_proj()["backoff"] = v
		mapper._changed()


func _current():
	return {"action": str(int(mapper.cur_id)), "from": 0, "to": -1} if mapper.cur_action != null else null


func _on_add():
	var p = _current()
	if p == null:
		note.text = "Pick an action in the mapper first."
		return
	p["hits"] = _proj()["pieces"].empty()
	_proj()["pieces"].append(p)
	mapper._changed()
	_reload(_proj()["pieces"].size() - 1)


func _on_delete():
	if _piece() != null:
		_proj()["pieces"].remove(piece_opt.selected)
		mapper._changed()
		_reload(0)


# each preset piece keeps the animation already given to that part; only the hit piece falls back to the action on screen
func _on_preset():
	var old = {}
	for p in _proj()["pieces"]:
		old[str(p.get("part", "fly" if Pieces.opt(p, "hits") else ""))] = p
	var list = []
	for p in Pieces.preset(Pieces.PRESETS[preset_opt.selected]):
		var src = old.get(p["part"], _current() if p.get("hits", false) else null)
		if src == null:
			continue
		for k in ["action", "from", "to", "speed"]:
			if src.has(k):
				p[k] = src[k]
		list.append(p)
	if list.empty():
		note.text = "Pick an action in the mapper first."
		return
	_proj()["pieces"] = list
	_proj()["kind"] = "beam" if preset_opt.selected == 1 else "bullet"
	mapper._changed()
	_reload(0)

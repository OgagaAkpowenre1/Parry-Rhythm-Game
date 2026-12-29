extends WindowDialog
# The tap recorder's song event editor (key E). Every change is saved to the song folder's events.json at once.

var recorder
var doc = {}
var shown = []                 # indices into doc.events, as listed
var list
var type_opt
var color_btn
var dur_spin
var power_spin
var target_opt
var art_opt
var style_opt
var text_edit
var kiai_check
var note


func _init():
	window_title = "Song events"
	rect_min_size = Vector2(620, 520)
	var box = VBoxContainer.new()
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.margin_left = 10
	box.margin_top = 10
	box.margin_right = -10
	box.margin_bottom = -10
	add_child(box)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.connect("item_selected", self, "_on_select")
	box.add_child(list)
	var grid = GridContainer.new()
	grid.columns = 4
	box.add_child(grid)
	type_opt = OptionButton.new()
	for n in SongFx.TYPES:
		type_opt.add_item(n)
	type_opt.connect("item_selected", self, "_on_type")
	_field(grid, "Event", type_opt)
	color_btn = ColorPickerButton.new()
	color_btn.color = Color(1, 1, 1)
	color_btn.edit_alpha = false
	color_btn.rect_min_size = Vector2(90, 0)
	_field(grid, "Colour", color_btn)
	dur_spin = _spin(0.05, 600.0, 0.05)
	_field(grid, "Seconds", dur_spin)
	power_spin = _spin(0.0, 1.0, 0.05)
	_field(grid, "Strength", power_spin)
	target_opt = OptionButton.new()
	for n in SongFx.TARGETS:
		target_opt.add_item(n)
	target_opt.connect("item_selected", self, "_on_target")
	_field(grid, "Aura on", target_opt)
	art_opt = OptionButton.new()
	_field(grid, "Aura art", art_opt)
	style_opt = OptionButton.new()
	for n in SongFx.LINE_STYLES:
		style_opt.add_item(n)
	_field(grid, "Line style", style_opt)
	text_edit = LineEdit.new()
	text_edit.rect_min_size = Vector2(160, 0)
	_field(grid, "Words", text_edit)
	var row = HBoxContainer.new()
	box.add_child(row)
	_button(row, "Add at playhead", "_on_add")
	_button(row, "Change selected", "_on_change")
	_button(row, "Delete selected", "_on_delete")
	kiai_check = CheckBox.new()
	kiai_check.text = "Automatic effects in osu! kiai sections"
	kiai_check.connect("toggled", self, "_on_kiai")
	box.add_child(kiai_check)
	note = Label.new()
	note.autowrap = true
	box.add_child(note)


const SongFx = preload("res://song_fx.gd")


func _field(grid, text, c):
	var l = Label.new()
	l.text = text
	grid.add_child(l)
	grid.add_child(c)


func _spin(lo, hi, step):
	var s = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	return s


func _button(row, text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	row.add_child(b)


func open_for(owner_recorder):
	recorder = owner_recorder
	doc = SongFx.load_file(recorder._path())
	kiai_check.set_block_signals(true)
	kiai_check.pressed = doc.auto_kiai
	kiai_check.set_block_signals(false)
	_on_type(type_opt.selected)
	_fill(-1)
	note.text = "Saved in " + ProjectSettings.globalize_path(SongFx.path_for(recorder._path()))
	if doc.get("broken", false):
		note.text = "events.json could not be read, so nothing will be saved over it. Fix or remove it first."
	popup_centered()


func _fill(select):
	list.clear()
	for i in range(doc.events.size()):
		var e = doc.events[i]
		var extra = str(e.get("text", "")) if e.type == "text" else (str(e.get("target", "both")) if e.type == "aura" else "")
		list.add_item("%7.2f s   %s %s   (%.2f s)" % [float(e.t), e.type, extra, float(e.get("dur", 0.0))])
	if select >= 0 and select < list.get_item_count():
		list.select(select)


func _on_type(i):
	var type = SongFx.TYPES[i]
	dur_spin.value = SongFx.DEFAULT_DUR[type]
	if power_spin.value == 0.0:
		power_spin.value = 0.6
	target_opt.disabled = type != "aura"
	art_opt.disabled = type != "aura"
	text_edit.editable = type == "text"
	style_opt.disabled = type != "lines"
	_on_target(target_opt.selected)


# sprite art comes from a projectile of the fighter wearing the aura
func _on_target(_i):
	var want = art_opt.get_item_text(art_opt.selected) if art_opt.get_item_count() > 0 else "none"
	art_opt.clear()
	art_opt.add_item("none")
	var pack = recorder.player_pack if recorder != null and target_opt.selected == 2 else (recorder.enemy_pack if recorder != null else null)
	if pack != null and target_opt.selected != 0:
		for id in pack.projectiles:
			art_opt.add_item(str(id))
			if str(id) == want:
				art_opt.select(art_opt.get_item_count() - 1)


func _read(t):
	var e = {"t": stepify(t, 0.01), "type": SongFx.TYPES[type_opt.selected], "dur": dur_spin.value,
		"strength": power_spin.value, "color": color_btn.color.to_html(false)}
	if e.type == "aura":
		e["target"] = SongFx.TARGETS[target_opt.selected]
		if art_opt.selected > 0:
			e["art"] = art_opt.get_item_text(art_opt.selected)
	if e.type == "text":
		e["text"] = text_edit.text
	if e.type == "lines":
		e["style"] = SongFx.LINE_STYLES[style_opt.selected]
	return e


func _save(selected):
	if not SongFx.save_file(recorder._path(), doc):
		note.text = "NOT saved: cannot write " + SongFx.path_for(recorder._path())
	_fill(doc.events.find(selected))
	recorder.refresh_events()


func _on_add():
	var e = _read(recorder.song_time())
	doc.events.append(e)
	_save(e)


func _current():
	var picked = list.get_selected_items()
	return picked[0] if picked.size() > 0 else -1


func _on_change():
	var i = _current()
	if i >= 0:
		var e = _read(float(doc.events[i].t))
		doc.events[i] = e
		_save(e)


func _on_delete():
	var i = _current()
	if i >= 0:
		doc.events.remove(i)
		_save(null)


func _on_select(i):
	var e = doc.events[i]
	type_opt.select(SongFx.TYPES.find(e.type))
	_on_type(type_opt.selected)
	color_btn.color = Color(str(e.get("color", "ffffff")))
	dur_spin.value = float(e.get("dur", SongFx.DEFAULT_DUR[e.type]))
	power_spin.value = float(e.get("strength", 0.6))
	target_opt.select(SongFx.TARGETS.find(str(e.get("target", "both"))))
	_on_target(0)
	for k in range(art_opt.get_item_count()):
		if art_opt.get_item_text(k) == str(e.get("art", "none")):
			art_opt.select(k)
	text_edit.text = str(e.get("text", ""))
	style_opt.select(int(max(SongFx.LINE_STYLES.find(str(e.get("style", "impact"))), 0)))


func _on_kiai(on):
	doc.auto_kiai = on
	_save(null)

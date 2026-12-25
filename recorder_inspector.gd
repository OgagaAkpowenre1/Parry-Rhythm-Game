extends WindowDialog
# The recorder's note window: everything about the selected note in one place (what kind of note it is, its delay, which attack
# the enemy uses, which animation the player answers with), and tools that spread variety over the whole chart. It is a
# separate small window you can drag away, close, and bring back with [I]. It changes nothing by itself: every choice goes
# through the recorder (tap_recorder.gd), so the keys and this window always agree.

var rec = null
var _busy = false
var info
var kind_opt
var delay_opt
var move_opt
var resp_opt
var hold_check
var move_note
var resp_note
var overwrite_check
var legend
var status

const KINDS = ["either", "parry", "dodge", "feint"]
const KIND_LABELS = ["Either (parry or dodge)", "Parry only", "Dodge only", "Feint (a bluff)"]
const DELAYS = [0.0, 0.3, 0.45, 0.6]


func setup(recorder):
	rec = recorder
	window_title = "Note  [I] hides / shows"
	resizable = true
	popup_exclusive = false
	var vs = get_viewport_rect().size
	rect_size = Vector2(350, 560)
	rect_position = Vector2(max(vs.x - 370.0, 0.0), 10.0)
	var scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0
	scroll.anchor_bottom = 1.0
	scroll.margin_left = 8
	scroll.margin_top = 6
	scroll.margin_right = -8
	scroll.margin_bottom = -8
	add_child(scroll)
	var box = VBoxContainer.new()
	box.rect_min_size = Vector2(310, 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	info = _label(box, "")
	kind_opt = _option(box, "Kind of note", KIND_LABELS, "_on_kind")
	delay_opt = _option(box, "Delay (a delayed strike)", ["none", "0.30 s", "0.45 s", "0.60 s"], "_on_delay")
	hold_check = CheckBox.new()
	hold_check.text = "Hold note"
	hold_check.connect("toggled", self, "_on_hold")
	box.add_child(hold_check)
	move_opt = _option(box, "Enemy's attack", [], "_on_move")
	move_note = _label(box, "")
	resp_opt = _option(box, "Player's answer", [], "_on_response")
	resp_note = _label(box, "")

	box.add_child(HSeparator.new())
	_label(box, "Variety for the whole chart")
	overwrite_check = CheckBox.new()
	overwrite_check.text = "Replace choices I already made"
	box.add_child(overwrite_check)
	for spec in [["Attacks: cycle in order", "move", "cycle"], ["Attacks: shuffle", "move", "shuffle"],
			["Answers: cycle in order", "response", "cycle"], ["Answers: shuffle", "response", "shuffle"]]:
		var b = Button.new()
		b.text = spec[0]
		b.connect("pressed", self, "_on_mix", [spec[1], spec[2]])
		box.add_child(b)
	var row = HBoxContainer.new()
	box.add_child(row)
	for spec in [["Clear attacks", "move"], ["Clear answers", "response"]]:
		var b2 = Button.new()
		b2.text = spec[0]
		b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b2.connect("pressed", self, "_on_clear", [spec[1]])
		row.add_child(b2)
	var undo = Button.new()
	undo.text = "Undo the last variety change"
	undo.connect("pressed", self, "_on_undo")
	box.add_child(undo)
	status = _label(box, "")
	box.add_child(HSeparator.new())
	legend = _label(box, "")
	show()
	refresh()


func _label(parent, text):
	var l = Label.new()
	l.text = text
	l.autowrap = true
	l.rect_min_size = Vector2(300, 0)
	parent.add_child(l)
	return l


func _option(parent, caption, items, handler):
	_label(parent, caption)
	var o = OptionButton.new()
	for it in items:
		o.add_item(it)
	o.connect("item_selected", self, handler)
	parent.add_child(o)
	return o


# fills the window from the recorder's state; called whenever the recorder redraws its own UI
func refresh():
	if rec == null or info == null:
		return
	_busy = true
	var i = rec.selected_tap_index
	var ok = i >= 0 and i < rec.taps.size()
	for c in [kind_opt, delay_opt, move_opt, resp_opt, hold_check]:
		c.disabled = not ok
	move_opt.clear()
	resp_opt.clear()
	move_note.text = ""
	resp_note.text = ""
	if not ok:
		info.text = "No note selected. Click a note in the timeline (or PgUp / PgDn) to choose its attack and answer here."
	else:
		var tap = rec.taps[i]
		info.text = "Note #%d at %.2f s: a %s attack" % [i, tap.t, tap.dir]
		kind_opt.selected = 3 if tap.fake else max(KINDS.find(str(tap.kind)), 0)
		var d = 0
		for k in range(DELAYS.size()):
			if abs(DELAYS[k] - float(tap.delay)) < 0.001:
				d = k
		delay_opt.selected = d
		hold_check.pressed = float(tap.hold) > 0.0
		var ids = rec.move_options(tap.dir)
		for k in range(ids.size()):
			move_opt.add_item(ids[k] + ("  (default)" if k == 0 else ""))
		var at = ids.find(str(tap.get("move", "")))
		move_opt.selected = max(at, 0)
		if ids.size() < 2:
			move_opt.disabled = true
			move_note.text = "Only %d attack is mapped for %s, so there is nothing to choose. Add more in the mapper." % [ids.size(), tap.dir]
		var names = rec.response_options(tap)
		for k in range(names.size()):
			resp_opt.add_item("default" if names[k] == "" else names[k])
		var rat = names.find(str(tap.get("response", "")))
		resp_opt.selected = max(rat, 0)
		if names.size() < 2:
			resp_opt.disabled = true
			resp_note.text = "The player has one answer for this note. Add variants of the pose in the mapper (\"Add as another variant\")."
	legend.text = rec.variety_summary()
	_busy = false


func _on_kind(idx):
	if _busy:
		return
	rec.set_selected_kind(KINDS[idx])


func _on_delay(idx):
	if _busy:
		return
	rec.set_selected_delay(DELAYS[idx])


func _on_hold(on):
	if _busy:
		return
	if on != (float(rec.taps[rec.selected_tap_index].hold) > 0.0):
		rec._toggle_hold()


func _on_move(idx):
	if _busy:
		return
	var ids = rec.move_options(rec.taps[rec.selected_tap_index].dir)
	if idx < ids.size():
		rec.set_selected_move(ids[idx])


func _on_response(idx):
	if _busy:
		return
	var names = rec.response_options(rec.taps[rec.selected_tap_index])
	if idx < names.size():
		rec.set_selected_response(names[idx])


func _on_mix(key, mode):
	var n = rec.mix_variety(key, mode, overwrite_check.pressed)
	status.text = "%d notes set. Undo puts them back." % n if n > 0 else "Nothing to change: no direction has more than one choice, or every note already has one (tick \"Replace choices I already made\")."


func _on_clear(key):
	var n = rec.clear_variety(key)
	status.text = "Cleared %d notes." % n


func _on_undo():
	status.text = "Put them back." if rec.undo_variety() else "Nothing to undo."

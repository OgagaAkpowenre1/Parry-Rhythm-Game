extends WindowDialog
# The mapper's sequence window: build an action out of clips of other actions (a jump launch, the in-air frame, a dive strike,
# a landing ...). A sequence appears in the action list as an ordinary action ("SEQ name"), so you map it like any other:
# as an attack, a pose, a movement role. The recipe lives in the mapping (mapping.json), so re-importing the fighter never
# touches it. Every change goes through the mapper (mugen_mapper.gd) and Builder; this window only shows and asks.
#
# How a clip is chosen: select an action in the mapper's list (and tick "Use a range of frames" for part of it), then press
# "Add the selected action / range as a step". One step can be marked ELASTIC: when the enemy's wind-up has spare time before the
# strike, the sequence holds on that step's last frame (an "in the air" pose is the usual choice).

var mapper = null
var _busy = false
var seq_opt
var name_edit
var steps_list
var speed_spin
var info
var status
var elastic_btn
var names = []


func setup(m):
	mapper = m
	window_title = "Sequences"
	resizable = true
	popup_exclusive = false
	var vs = get_viewport_rect().size
	rect_size = Vector2(420, 620)
	rect_position = Vector2(max(vs.x - 440.0, 0.0), 60.0)
	var scroll = ScrollContainer.new()
	scroll.anchor_right = 1.0
	scroll.anchor_bottom = 1.0
	scroll.margin_left = 8
	scroll.margin_top = 6
	scroll.margin_right = -8
	scroll.margin_bottom = -8
	add_child(scroll)
	var box = VBoxContainer.new()
	box.rect_min_size = Vector2(380, 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	_label(box, "A sequence is an action made of clips of other actions. Pick an action (and a range of frames) in the list, then add it as a step.")
	seq_opt = OptionButton.new()
	seq_opt.connect("item_selected", self, "_on_pick")
	box.add_child(seq_opt)
	var row = HBoxContainer.new()
	box.add_child(row)
	row.add_child(_button("New sequence", "_on_new"))
	row.add_child(_button("Delete", "_on_delete"))
	row.add_child(_button("Show in the action list", "_on_show"))
	var row2 = HBoxContainer.new()
	box.add_child(row2)
	name_edit = LineEdit.new()
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.placeholder_text = "name (a-z, 0-9, _)"
	row2.add_child(name_edit)
	row2.add_child(_button("Rename", "_on_rename"))

	box.add_child(HSeparator.new())
	_label(box, "Steps, in order:")
	steps_list = ItemList.new()
	steps_list.rect_min_size = Vector2(380, 150)
	steps_list.connect("item_selected", self, "_on_step_selected")
	box.add_child(steps_list)
	box.add_child(_button("Add the selected action / range as a step", "_on_add_step"))
	var row3 = HBoxContainer.new()
	box.add_child(row3)
	row3.add_child(_button("Remove step", "_on_remove_step"))
	row3.add_child(_button("Move up", "_on_up"))
	row3.add_child(_button("Move down", "_on_down"))
	var row4 = HBoxContainer.new()
	box.add_child(row4)
	row4.add_child(_label_only("Step speed"))
	speed_spin = SpinBox.new()
	speed_spin.min_value = 0.1
	speed_spin.max_value = 10.0
	speed_spin.step = 0.05
	speed_spin.value = 1.0
	row4.add_child(speed_spin)
	row4.add_child(_button("Set", "_on_set_speed"))
	elastic_btn = _button("Hold on this step's last frame when there is spare time (elastic)", "_on_elastic")
	box.add_child(elastic_btn)
	info = _label(box, "")
	status = _label(box, "")
	show()
	refresh()


func _label(parent, text):
	var l = Label.new()
	l.text = text
	l.autowrap = true
	l.rect_min_size = Vector2(380, 0)
	parent.add_child(l)
	return l


func _label_only(text):
	var l = Label.new()
	l.text = text
	return l


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	return b


func _current():
	var i = seq_opt.selected
	return names[i] if i >= 0 and i < names.size() else ""


func _selected_step():
	var sel = steps_list.get_selected_items()
	return sel[0] if not sel.empty() else -1


# fills the window from the mapping; `keep` is the sequence to show
func refresh(keep = ""):
	if mapper == null or mapper.mapping.empty() or seq_opt == null:
		return
	_busy = true
	if keep == "":
		keep = _current()
	var seqs = MugenBuilder.sequences_of(mapper.mapping)
	names = seqs.keys()
	names.sort()
	seq_opt.clear()
	for n in names:
		seq_opt.add_item(n)
	steps_list.clear()
	var cur = keep if names.has(keep) else (names[0] if not names.empty() else "")
	if cur != "":
		seq_opt.selected = names.find(cur)
		name_edit.text = cur
		var seq = seqs[cur]
		for i in range(seq["steps"].size()):
			var st = seq["steps"][i]
			var to_txt = "last" if int(st.get("to", -1)) < 0 else str(int(st["to"]))
			var txt = "%d.  action %s, frames %d to %s, speed x%.2f" % [i + 1, str(st["action"]), int(st.get("from", 0)), to_txt, float(st.get("speed", 1.0))]
			if int(seq.get("elastic", -1)) == i:
				txt += "   [elastic]"
			steps_list.add_item(txt)
		var a = mapper.src.action(seq["id"])
		if a == null:
			info.text = "Not buildable yet: %s" % PoolStringArray(mapper.src.sequence_problems).join(" ")
		else:
			info.text = "Action %d: %d frames, %.2f s%s. Select it in the action list and map it like any action (an attack, a pose, a movement role)." % [
					int(seq["id"]), a.frames.size(), mapper.src.action_seconds(a, float(mapper.mapping["hold_seconds"])),
					", with attack boxes" if not a.attack_frames.empty() else ", no attack boxes (to use it as an attack, mark its strike frames in the mapper)"]
	else:
		name_edit.text = ""
		info.text = "No sequences yet. Press New sequence."
	_busy = false


func _tell(text):
	status.text = text


func _on_pick(_i):
	if _busy:
		return
	refresh(_current())


func _on_new():
	var n = MugenBuilder.add_sequence(mapper.mapping, name_edit.text.strip_edges().to_lower() if name_edit.text.strip_edges() != "" and not names.has(name_edit.text.strip_edges().to_lower()) else "")
	if n == "":
		_tell("That name cannot be used (a-z, 0-9 and _, not already taken).")
		return
	mapper.sequences_changed()
	refresh(n)
	_tell("Created '%s'. Add steps below." % n)


func _on_delete():
	var n = _current()
	if n == "":
		return
	MugenBuilder.remove_sequence(mapper.mapping, n)
	mapper.sequences_changed()
	refresh()
	_tell("Deleted '%s' and everything that was mapped to it." % n)


func _on_rename():
	var n = _current()
	var new = name_edit.text.strip_edges().to_lower()
	if n == "" or new == "":
		return
	if MugenBuilder.rename_sequence(mapper.mapping, n, new):
		mapper.sequences_changed()
		refresh(new)
		_tell("Renamed to '%s'." % new)
	else:
		_tell("That name cannot be used (a-z, 0-9 and _, not already taken).")


func _on_show():
	var n = _current()
	if n != "":
		mapper.show_action(MugenBuilder.sequence_id(mapper.mapping, n))


func _on_add_step():
	var n = _current()
	if n == "":
		_tell("Create a sequence first.")
		return
	if mapper.cur_action == null:
		_tell("Select an action in the list first.")
		return
	if mapper.cur_action.get("virtual", false):
		_tell("A sequence cannot contain another sequence. Pick a real action.")
		return
	var from_i = 0
	var to_i = -1
	if mapper.range_check.pressed:
		from_i = int(mapper.from_spin.value)
		to_i = int(mapper.to_spin.value)
		if from_i > to_i:
			_tell("The range starts after it ends.")
			return
	MugenBuilder.add_step(mapper.mapping, n, mapper.cur_id, from_i, to_i, 1.0)
	mapper.sequences_changed()
	refresh(n)
	_tell("Added action %d%s." % [mapper.cur_id, (", frames %d to %d" % [from_i, to_i]) if to_i >= 0 else ""])


func _on_step_selected(i):
	var n = _current()
	if n == "" or i < 0:
		return
	var seq = MugenBuilder.sequences_of(mapper.mapping)[n]
	speed_spin.value = float(seq["steps"][i].get("speed", 1.0))


func _on_remove_step():
	var n = _current()
	var i = _selected_step()
	if n == "" or i < 0:
		return
	MugenBuilder.remove_step(mapper.mapping, n, i)
	mapper.sequences_changed()
	refresh(n)


func _on_up():
	_move(-1)


func _on_down():
	_move(1)


func _move(delta):
	var n = _current()
	var i = _selected_step()
	if n == "" or i < 0:
		return
	if MugenBuilder.move_step(mapper.mapping, n, i, delta):
		mapper.sequences_changed()
		refresh(n)
		steps_list.select(i + delta)


func _on_set_speed():
	var n = _current()
	var i = _selected_step()
	if n == "" or i < 0:
		_tell("Select a step first.")
		return
	MugenBuilder.set_step_speed(mapper.mapping, n, i, speed_spin.value)
	mapper.sequences_changed()
	refresh(n)
	steps_list.select(i)


func _on_elastic():
	var n = _current()
	var i = _selected_step()
	if n == "" or i < 0:
		_tell("Select a step first.")
		return
	var seq = MugenBuilder.sequences_of(mapper.mapping)[n]
	MugenBuilder.set_elastic(mapper.mapping, n, -1 if int(seq.get("elastic", -1)) == i else i)
	mapper.sequences_changed()
	refresh(n)
	steps_list.select(i)
	_tell("Elastic step cleared." if int(MugenBuilder.sequences_of(mapper.mapping)[n].get("elastic", -1)) < 0 else "Step %d is elastic: the wind-up holds on its last frame when there is spare time." % (i + 1))

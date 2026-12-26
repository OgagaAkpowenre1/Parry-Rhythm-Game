extends WindowDialog
# The mapper's COMBO PREVIEW: chain moves together and watch how they flow.
#
# Add clips in the order they happen: an attack you mapped, a movement or pose you assigned (walk, run, dash back, a dodge, a hit ...), any frames of
# any action, or a pause, then press Play. The fighter is drawn with the imported art (so it works before you build anything), moving the way each
# clip says (a run covers ground, a dodge slides away, a leap rises like an aerial attack) with an after-image trail so the path is visible.
# A dashed line marks where the opponent stands, so you can see whether a strike reaches. The combos are saved in the mapping (mapping.json,
# "combos"), so they are still there next time. The maths is in combo_kit.gd; this window only shows and asks.

const ComboTime = preload("res://combo_time.gd")
const COL_CLIP = {"attack": Color(0.9, 0.35, 0.3), "role": Color(0.35, 0.6, 0.95), "frames": Color(0.65, 0.65, 0.7), "wait": Color(0.35, 0.37, 0.42)}

var mapper = null
var src = null
var mapping = {}
var cur_name = ""
var clips = []
var tl = {"segments": [], "total": 0.0, "end_x": 0.0, "hold_seconds": 0.2}
var t = 0.0
var playing = false
var _busy = false

var combo_opt
var list
var stage
var strip
var play_btn
var loop_check
var speed_opt
var time_label
var info_label
var carry_label
var trail_check
var boxes_check
var opp_spin
var attack_opt
var role_opt
var act_spin
var from_spin
var to_spin
var frames_info
var f_label
var f_from
var f_to
var f_speed
var f_dur
var f_end
var f_dx
var f_peak
var f_land
var status


func _label(text, wrap = false):
	var l = Label.new()
	l.text = text
	l.autowrap = wrap
	return l


func _spin(minv, maxv, step, val = 0.0):
	var s = SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = val
	s.rect_min_size = Vector2(80, 0)
	s.connect("value_changed", self, "_on_field_changed")
	return s


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	return b


func setup(m):
	mapper = m
	window_title = "Combo preview"
	resizable = true
	popup_exclusive = false
	var vs = get_viewport_rect().size
	rect_size = Vector2(min(1040.0, vs.x - 40.0), min(660.0, vs.y - 40.0))
	rect_position = Vector2(20, 20)
	var root = HBoxContainer.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.margin_left = 8
	root.margin_top = 34                            # below the window's title bar
	root.margin_right = -8
	root.margin_bottom = -8
	root.add_constant_override("separation", 10)
	add_child(root)

	# ---- left: the combo, its clips, adding, the selected clip ----
	var left = VBoxContainer.new()
	left.rect_min_size = Vector2(360, 0)
	left.add_constant_override("separation", 4)
	root.add_child(left)
	var crow = HBoxContainer.new()
	left.add_child(crow)
	combo_opt = OptionButton.new()
	combo_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	combo_opt.connect("item_selected", self, "_on_combo_selected")
	crow.add_child(combo_opt)
	crow.add_child(_button("New", "_on_new_combo"))
	crow.add_child(_button("Delete", "_on_delete_combo"))
	list = ItemList.new()
	list.rect_min_size = Vector2(0, 150)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.connect("item_selected", self, "_on_clip_selected")
	left.add_child(list)
	var brow = HBoxContainer.new()
	left.add_child(brow)
	brow.add_child(_button("Up", "_on_move_up"))
	brow.add_child(_button("Down", "_on_move_down"))
	brow.add_child(_button("Copy", "_on_duplicate"))
	brow.add_child(_button("Remove", "_on_remove"))

	left.add_child(_label("Add to the combo:"))
	var r1 = HBoxContainer.new()
	left.add_child(r1)
	attack_opt = OptionButton.new()
	attack_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(attack_opt)
	r1.add_child(_button("Add attack", "_on_add_attack"))
	var r2 = HBoxContainer.new()
	left.add_child(r2)
	role_opt = OptionButton.new()
	role_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(role_opt)
	r2.add_child(_button("Add movement / pose", "_on_add_role"))
	var r3 = HBoxContainer.new()
	left.add_child(r3)
	r3.add_child(_label("action"))
	act_spin = SpinBox.new()
	act_spin.max_value = 99999
	act_spin.connect("value_changed", self, "_on_action_spin")
	r3.add_child(act_spin)
	r3.add_child(_label("frames"))
	from_spin = SpinBox.new()
	from_spin.max_value = 9999
	r3.add_child(from_spin)
	r3.add_child(_label("to"))
	to_spin = SpinBox.new()
	to_spin.max_value = 9999
	r3.add_child(to_spin)
	var r4 = HBoxContainer.new()
	left.add_child(r4)
	r4.add_child(_button("Add these frames", "_on_add_frames"))
	r4.add_child(_button("Take the mapper's", "_on_take_mapper"))
	r4.add_child(_button("Add a pause", "_on_add_wait"))
	frames_info = _label("", true)
	left.add_child(frames_info)

	left.add_child(_label("The selected clip:"))
	var g = GridContainer.new()
	g.columns = 4
	left.add_child(g)
	f_label = LineEdit.new()
	f_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f_label.connect("text_changed", self, "_on_label_changed")
	g.add_child(_label("name"))
	g.add_child(f_label)
	g.add_child(_label(""))
	g.add_child(_label(""))
	f_from = _spin(0, 9999, 1)
	f_to = _spin(0, 9999, 1)
	g.add_child(_label("from frame"))
	g.add_child(f_from)
	g.add_child(_label("to frame"))
	g.add_child(f_to)
	f_speed = _spin(0.1, 8.0, 0.05, 1.0)
	f_dur = _spin(0.0, 30.0, 0.05)
	g.add_child(_label("speed x"))
	g.add_child(f_speed)
	g.add_child(_label("lasts s"))
	g.add_child(f_dur)
	f_dx = _spin(-2000, 2000, 5)
	f_end = OptionButton.new()
	f_end.add_item("hold the last frame")
	f_end.add_item("loop")
	f_end.connect("item_selected", self, "_on_end_selected")
	g.add_child(_label("moves px"))
	g.add_child(f_dx)
	g.add_child(_label("longer: "))
	g.add_child(f_end)
	f_peak = _spin(0, 2000, 5)
	f_land = _spin(0, 2000, 5)
	g.add_child(_label("leap peak"))
	g.add_child(f_peak)
	g.add_child(_label("at strike"))
	g.add_child(f_land)
	left.add_child(_label("lasts 0 = its own length. moves: + forward, - back. A leap lifts the fighter like an aerial attack.", true))

	# ---- right: the stage, the strip, the transport ----
	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_constant_override("separation", 4)
	root.add_child(right)
	stage = Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.rect_min_size = Vector2(420, 280)
	stage.rect_clip_content = true
	stage.connect("draw", self, "_draw_stage")
	right.add_child(stage)
	info_label = _label("")
	right.add_child(info_label)
	carry_label = _label("", true)
	right.add_child(carry_label)
	strip = Control.new()
	strip.rect_min_size = Vector2(0, 40)
	strip.connect("draw", self, "_draw_strip")
	strip.connect("gui_input", self, "_on_strip_input")
	right.add_child(strip)
	var tr = HBoxContainer.new()
	right.add_child(tr)
	play_btn = _button("Play", "_on_play")
	tr.add_child(play_btn)
	tr.add_child(_button("Start", "_on_start"))
	loop_check = CheckBox.new()
	loop_check.text = "Loop"
	loop_check.pressed = true
	tr.add_child(loop_check)
	speed_opt = OptionButton.new()
	for s in ["1x", "0.5x", "0.25x", "2x"]:
		speed_opt.add_item(s)
	tr.add_child(speed_opt)
	time_label = _label("0.00 / 0.00 s")
	tr.add_child(time_label)
	var orow = HBoxContainer.new()
	right.add_child(orow)
	trail_check = CheckBox.new()
	trail_check.text = "Trail"
	trail_check.pressed = true
	trail_check.connect("toggled", self, "_on_option_toggled")
	orow.add_child(trail_check)
	boxes_check = CheckBox.new()
	boxes_check.text = "Boxes"
	boxes_check.connect("toggled", self, "_on_option_toggled")
	orow.add_child(boxes_check)
	orow.add_child(_label("opponent at"))
	opp_spin = _spin(20, 1000, 5, 140)
	orow.add_child(opp_spin)
	orow.add_child(_label("px"))
	status = _label("", true)
	right.add_child(status)
	set_process(true)
	refresh()


# ---- data ---------------------------------------------------------------------------------------------------------------

func combos():
	if not mapping.has("combos") or typeof(mapping["combos"]) != TYPE_DICTIONARY:
		mapping["combos"] = {}
	return mapping["combos"]


func hold_seconds():
	return float(mapping.get("hold_seconds", 0.2))


# re-reads the mapper's fighter and mapping (called when the window opens and when the mapping changes)
func refresh():
	if mapper == null:
		return
	src = mapper.src
	mapping = mapper.mapping
	if src == null or mapping.empty():
		return
	_busy = true
	var cs = combos()
	if cs.empty():
		cs["combo 1"] = ComboKit.new_combo()
	if not cs.has(cur_name):
		cur_name = str(mapping.get("combo_open", ""))
		if not cs.has(cur_name):
			cur_name = cs.keys()[0]
	combo_opt.clear()
	var i = 0
	for k in cs.keys():
		combo_opt.add_item(str(k))
		if k == cur_name:
			combo_opt.select(i)
		i += 1
	attack_opt.clear()
	for e in mapping.get("attacks", []):
		attack_opt.add_item("%s (%s)" % [str(e.get("name", e.get("action"))), str(e.get("dir", ""))])
	role_opt.clear()
	for r in ["idle", "neutral", "walk_fwd", "walk_back", "run", "run_back", "taunt", "hop_back", "dash_in", "dodge_up", "dodge_side", "dodge_down",
			"hit_up", "hit_side", "hit_down", "strike_up", "strike_side", "strike_down", "stagger"]:
		if MugenBuilder.role_of(mapping, r) != null:
			role_opt.add_item(r)
	clips = cs[cur_name]["clips"]
	opp_spin.value = float(cs[cur_name].get("opponent", 140.0))
	_busy = false
	_rebuild(true)


func _combo():
	return combos()[cur_name]


func _save():
	mapping["combo_open"] = cur_name
	if mapper != null:
		mapper._save_mapping()


# rebuild the timeline and everything that shows it
func _rebuild(keep_selection = false):
	var sel = list.get_selected_items()
	var keep = sel[0] if (keep_selection and not sel.empty()) else -1
	tl = ComboKit.build(src, clips, hold_seconds())
	list.clear()
	for c in clips:
		list.add_item(ComboKit.describe(src, c, hold_seconds()))
	if keep >= 0 and keep < clips.size():
		list.select(keep)
	elif not clips.empty() and keep_selection:
		list.select(0)
	t = clamp(t, 0.0, tl["total"])
	_load_fields()
	_refresh_views()


func _refresh_views():
	time_label.text = "%.2f / %.2f s" % [t, tl["total"]]
	_update_carry()
	if stage != null:
		stage.update()
	if strip != null:
		strip.update()
	var p = _pose()
	if p.empty():
		info_label.text = "Add a clip to begin."
	else:
		var c = clips[p["clip"]]
		var phase = (" (" + p["phase"] + ")") if p["phase"] != "" else ""
		info_label.text = "clip %d of %d: %s   frame %d%s   at %+d px   %d px up" % [p["clip"] + 1, clips.size(), str(c["label"]), p["index"], phase, int(round(p["x"])), int(round(p["y"]))]


# says whether the built character will carry this combo (it needs two or more attacks that are still mapped)
func _update_carry():
	if carry_label == null or src == null:
		return
	var names = {}
	for e in mapping.get("attacks", []):
		names[str(e["name"])] = true
	var n = ComboTime.moves_of(src, clips, hold_seconds(), names).size()
	if n >= 2:
		carry_label.text = "Building the fighter carries this combo (%d attacks, %.2f s apart first to last). In the tap recorder, K stamps it as notes or as a chain." % [n, float(ComboTime.moves_of(src, clips, hold_seconds(), names)[n - 1]["at"])]
	else:
		carry_label.text = "It needs two or more attacks to be carried into the game and the recorder (%d now)." % n


func _pose():
	if src == null or clips.empty():
		return {}
	return ComboKit.pose_at(src, tl, clips, t, MugenBuilder.role_of(mapping, "idle"))


func total_time():
	return tl["total"]


func seek(sec):
	t = clamp(sec, 0.0, tl["total"])
	_refresh_views()


# ---- adding clips -------------------------------------------------------------------------------------------------------

func _add(c):
	if c == null:
		_say("That is not assigned in the mapper yet.")
		return
	if clips.size() >= ComboKit.MAX_CLIPS:
		_say("A combo holds up to %d clips." % ComboKit.MAX_CLIPS)
		return
	var sel = list.get_selected_items()
	var at = sel[0] + 1 if not sel.empty() else clips.size()
	clips.insert(at, c)
	_rebuild(false)
	list.select(at)
	_load_fields()
	_save()


func add_attack(i):
	var atk = mapping.get("attacks", [])
	if i < 0 or i >= atk.size():
		return
	_add(ComboKit.clip_for_attack(src, mapping, atk[i]))


func add_role(name):
	_add(ComboKit.clip_for_role(src, mapping, name))


func add_frames(aid, from_i, to_i):
	if src.action(aid) == null:
		_say("There is no action %s." % str(aid))
		return
	_add(ComboKit.clip_for_frames(src, aid, from_i, to_i))


func add_wait(sec = ComboKit.WAIT_DEFAULT):
	_add(ComboKit.clip_wait(sec))


func _on_add_attack():
	add_attack(attack_opt.selected)


func _on_add_role():
	if role_opt.get_item_count() > 0:
		add_role(role_opt.get_item_text(role_opt.selected))


func _on_add_frames():
	add_frames(int(act_spin.value), int(from_spin.value), int(to_spin.value))


func _on_add_wait():
	add_wait()


# the action and frames shown in the mapper (its range, if "use a range" is ticked)
func _on_take_mapper():
	if mapper.cur_id == null or mapper.cur_action == null:
		_say("Select an action in the mapper first.")
		return
	act_spin.value = int(mapper.cur_id)
	var n = mapper.cur_action.frames.size()
	if mapper.range_check.pressed:
		from_spin.value = int(mapper.from_spin.value)
		to_spin.value = int(mapper.to_spin.value)
	else:
		from_spin.value = 0
		to_spin.value = n - 1
	_on_action_spin(0)


func _on_action_spin(_v):
	var a = src.action(int(act_spin.value)) if src != null else null
	if a == null:
		frames_info.text = "There is no action %d." % int(act_spin.value)
	else:
		frames_info.text = "action %d has %d frames (0 to %d)" % [int(act_spin.value), a.frames.size(), a.frames.size() - 1]
		to_spin.max_value = a.frames.size() - 1
		from_spin.max_value = a.frames.size() - 1


func _say(msg):
	status.text = msg


# ---- editing the list ---------------------------------------------------------------------------------------------------

func selected():
	var sel = list.get_selected_items()
	return sel[0] if not sel.empty() else -1


func _on_clip_selected(_i):
	_load_fields()
	var seg = tl["segments"][selected()] if selected() >= 0 and selected() < tl["segments"].size() else null
	if seg != null and not playing:
		t = seg["t0"]
		_refresh_views()


func remove_selected():
	var i = selected()
	if i < 0:
		return
	clips.remove(i)
	_rebuild(false)
	if not clips.empty():
		list.select(min(i, clips.size() - 1))
	_load_fields()
	_save()


func move_selected(delta):
	var i = selected()
	var j = i + delta
	if i < 0 or j < 0 or j >= clips.size():
		return
	var c = clips[i]
	clips.remove(i)
	clips.insert(j, c)
	_rebuild(false)
	list.select(j)
	_load_fields()
	_save()


func _on_remove():
	remove_selected()


func _on_move_up():
	move_selected(-1)


func _on_move_down():
	move_selected(1)


func _on_duplicate():
	var i = selected()
	if i < 0:
		return
	var c = clips[i].duplicate(true)
	clips.insert(i + 1, c)
	_rebuild(false)
	list.select(i + 1)
	_save()


func _on_combo_selected(i):
	if _busy:
		return
	cur_name = combo_opt.get_item_text(i)
	t = 0.0
	refresh()


func _on_new_combo():
	var n = 1
	while combos().has("combo %d" % n):
		n += 1
	cur_name = "combo %d" % n
	combos()[cur_name] = ComboKit.new_combo()
	t = 0.0
	refresh()
	_save()


func _on_delete_combo():
	if combos().size() <= 1:
		combos()[cur_name] = ComboKit.new_combo()
	else:
		combos().erase(cur_name)
		cur_name = ""
	t = 0.0
	refresh()
	_save()


# ---- the selected clip's fields -----------------------------------------------------------------------------------------

func _load_fields():
	_busy = true
	var i = selected()
	var on = i >= 0 and i < clips.size()
	for w in [f_label, f_from, f_to, f_speed, f_dur, f_dx, f_peak, f_land]:
		if w is LineEdit:
			w.editable = on
		else:
			w.editable = on
	f_end.disabled = not on
	if on:
		var c = clips[i]
		f_label.text = str(c["label"])
		var a = src.action(c["action"]) if c["kind"] != "wait" else null
		var n = a.frames.size() if a != null else 1
		f_from.max_value = max(n - 1, 0)
		f_to.max_value = max(n - 1, 0)
		f_from.value = int(c["from"])
		f_to.value = int(c["to"])
		f_speed.value = float(c["speed"])
		f_dur.value = float(c["dur"])
		f_dx.value = float(c["dx"])
		f_end.select(1 if c["end"] == "loop" else 0)
		var air = c["air"] if typeof(c["air"]) == TYPE_DICTIONARY else {}
		f_peak.value = float(air.get("peak", 0))
		f_land.value = float(air.get("land", 0))
	_busy = false


func _on_label_changed(txt):
	var i = selected()
	if _busy or i < 0:
		return
	clips[i]["label"] = txt
	list.set_item_text(i, ComboKit.describe(src, clips[i], hold_seconds()))
	_save()


func _on_end_selected(_i):
	_on_field_changed(0)


func _on_field_changed(_v):
	var i = selected()
	if _busy or i < 0 or i >= clips.size():
		return
	var c = clips[i]
	if c["kind"] != "wait":
		c["from"] = int(f_from.value)
		c["to"] = max(int(f_to.value), int(f_from.value))
		c["speed"] = float(f_speed.value)
	c["dur"] = float(f_dur.value)
	c["dx"] = float(f_dx.value)
	c["end"] = "loop" if f_end.selected == 1 else "hold"
	var air = c["air"].duplicate() if typeof(c["air"]) == TYPE_DICTIONARY else {}
	air["peak"] = int(f_peak.value)
	air["land"] = int(f_land.value)
	if int(air["peak"]) <= 0 and int(air["land"]) <= 0:
		air = {}
	c["air"] = air
	_rebuild(true)
	_save()


# ---- playing ------------------------------------------------------------------------------------------------------------

func _on_play():
	playing = not playing
	if playing and t >= tl["total"] - 0.001:
		t = 0.0
	play_btn.text = "Pause" if playing else "Play"


func _on_start():
	t = 0.0
	_refresh_views()


func _on_option_toggled(_on):
	_refresh_views()


func speed_multiplier():
	return [1.0, 0.5, 0.25, 2.0][speed_opt.selected]


func _process(delta):
	if not playing or not visible:
		return
	t += delta * speed_multiplier()
	if t >= tl["total"]:
		if loop_check.pressed and tl["total"] > 0.0:
			t = fposmod(t, tl["total"])
		else:
			t = tl["total"]
			playing = false
			play_btn.text = "Play"
	_refresh_views()


func _on_strip_input(ev):
	var press = ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT and ev.pressed
	var drag = ev is InputEventMouseMotion and (ev.button_mask & BUTTON_MASK_LEFT) != 0
	if press or drag:
		seek(ev.position.x / max(strip.rect_size.x, 1.0) * tl["total"])
		var seg = ComboKit.segment_at(tl, t)
		if seg != null and ev is InputEventMouseButton:
			list.select(seg["i"])
			_load_fields()


# ---- drawing ------------------------------------------------------------------------------------------------------------

func _draw_frame(cv, fr, origin, z, alpha, flip, boxes):
	if fr == null:
		return
	var r = src.frame_rect(fr)
	if r != null:
		var tex = src.texture_of(fr.sprite, str(fr.flip))
		if tex != null:
			if flip:
				cv.draw_set_transform(origin, 0.0, Vector2(-1.0, 1.0))
				cv.draw_texture_rect(tex, Rect2(r.position * z, r.size * z), false, Color(1, 1, 1, alpha))
				cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			else:
				cv.draw_texture_rect(tex, Rect2(origin + r.position * z, r.size * z), false, Color(1, 1, 1, alpha))
	if boxes:
		for b in fr.clsn2:
			_box(cv, origin, b, z, Color(0.25, 0.55, 1.0))
		for b in fr.clsn1:
			_box(cv, origin, b, z, Color(1.0, 0.25, 0.2))


func _box(cv, origin, b, z, col):
	var x1 = min(float(b[0]), float(b[2]))
	var x2 = max(float(b[0]), float(b[2]))
	var y1 = min(float(b[1]), float(b[3]))
	var y2 = max(float(b[1]), float(b[3]))
	cv.draw_rect(Rect2(origin + Vector2(x1, y1) * z, Vector2(x2 - x1, y2 - y1) * z), col, false, 1.0)


func _draw_stage():
	var cv = stage
	var sz = cv.rect_size
	cv.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.09, 0.1, 0.12))
	if src == null or clips.empty():
		cv.draw_string(cv.get_font("font", "Label"), Vector2(14, 28), "Add clips on the left, then press Play.", Color(0.6, 0.62, 0.68))
		return
	var f = cv.get_font("font", "Label")
	var ground = sz.y * 0.8
	# the zoom: the fighter and its highest leap must fit
	var hmax = max(_stand_height(), 40.0)
	var top = hmax
	for c in clips:
		if typeof(c["air"]) == TYPE_DICTIONARY:
			top = max(top, hmax + max(float(c["air"].get("peak", 0)), float(c["air"].get("land", 0))))
	var z = clamp((ground - 24.0) / (top * 1.1), 0.3, 3.0)
	var p = _pose()
	if p.empty():
		return
	var cam = p["x"]
	var ox = sz.x * 0.4 - cam * z                       # where combo x = 0 is on the screen
	cv.draw_line(Vector2(0, ground), Vector2(sz.x, ground), Color(0.4, 0.42, 0.48), 1.0)
	# ground ticks that slide past as it moves
	var step = 50.0
	var first = floor((cam - sz.x * 0.4 / z) / step) * step
	var x = first
	while ox + x * z < sz.x:
		var sx = ox + x * z
		cv.draw_line(Vector2(sx, ground), Vector2(sx, ground + (8.0 if int(round(x / step)) % 2 == 0 else 4.0)), Color(0.4, 0.42, 0.48), 1.0)
		if int(round(x / step)) % 2 == 0:
			cv.draw_string(f, Vector2(sx - 10, ground + 22), str(int(x)), Color(0.45, 0.47, 0.53))
		x += step
	# where it began, and the opponent
	var sx0 = ox
	_dashed(cv, Vector2(sx0, ground - hmax * z * 1.2), Vector2(sx0, ground), Color(0.5, 0.9, 0.55, 0.6))
	cv.draw_string(f, Vector2(sx0 + 4, ground - hmax * z * 1.2 + 12), "start", Color(0.5, 0.9, 0.55))
	var opp = float(opp_spin.value)
	var sxo = ox + opp * z
	var idle = MugenBuilder.role_of(mapping, "idle")
	var standing = ComboKit._idle_frame(src, idle, t, hold_seconds())
	if standing["frame"] != null:
		_draw_frame(cv, standing["frame"], Vector2(sxo, ground), z, 0.35, true, false)      # the opponent, facing it
	_dashed(cv, Vector2(sxo, ground - hmax * z * 1.2), Vector2(sxo, ground), Color(1.0, 0.6, 0.3, 0.6))
	cv.draw_string(f, Vector2(sxo + 4, ground - hmax * z * 1.2 + 12), "opponent", Color(1.0, 0.6, 0.3))
	# the trail: where it was a moment ago
	if trail_check.pressed:
		for k in range(6, 0, -1):
			var tt = t - 0.07 * k
			if tt < 0.0:
				continue
			var q = ComboKit.pose_at(src, tl, clips, tt, idle)
			if q.empty():
				continue
			_draw_frame(cv, q["frame"], Vector2(ox + q["x"] * z, ground - q["y"] * z), z, 0.05 + 0.10 * float(7 - k) / 6.0, false, false)
	# the fighter now
	var origin = Vector2(ox + p["x"] * z, ground - p["y"] * z)
	if p["y"] > 0.5:
		_dashed(cv, Vector2(origin.x, ground), origin, Color(1, 1, 1, 0.3))
	_draw_frame(cv, p["frame"], origin, z, 1.0, false, boxes_check.pressed)


func _stand_height():
	var h = MugenBuilder.measure_height(src, mapping)
	return h if h > 0.0 else 120.0


func _dashed(cv, a, b, col):
	var d = a.distance_to(b)
	if d < 1.0:
		return
	var dir = (b - a) / d
	var s = 0.0
	while s < d:
		cv.draw_line(a + dir * s, a + dir * min(s + 6.0, d), col, 1.0)
		s += 11.0


func _draw_strip():
	var cv = strip
	var sz = cv.rect_size
	var f = cv.get_font("font", "Label")
	cv.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.08, 0.09, 0.1))
	if tl["total"] <= 0.0:
		return
	var sel = selected()
	for s in tl["segments"]:
		var x0 = s["t0"] / tl["total"] * sz.x
		var x1 = s["t1"] / tl["total"] * sz.x
		var col = COL_CLIP.get(clips[s["i"]]["kind"], Color(0.5, 0.5, 0.5))
		cv.draw_rect(Rect2(x0 + 1.0, 4.0, max(x1 - x0 - 2.0, 1.0), sz.y - 8.0), Color(col.r, col.g, col.b, 0.85 if s["i"] == sel else 0.5))
		if x1 - x0 > 30.0:
			cv.draw_string(f, Vector2(x0 + 5.0, sz.y * 0.5 + 5.0), str(clips[s["i"]]["label"]).left(int((x1 - x0) / 7.0)), Color.white)
	var cx = t / tl["total"] * sz.x
	cv.draw_line(Vector2(cx, 0), Vector2(cx, sz.y), Color(1, 1, 1, 0.9), 2.0)

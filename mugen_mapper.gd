extends Control
# The MUGEN mapper. Open MugenMapper.tscn and press F6 (Run Current Scene).
#
#   1. Every action in the fighter is listed on the left; pick one to watch it play.
#      Yellow cross = the fighter's feet. Blue box = hurtbox, red box = attack box.
#   2. Tell the game what each action IS:
#        Idle loop      the animation that plays while standing
#        Attack         a move the enemy performs. Its direction (up / side / down) is SUGGESTED from
#                       where its attack box sits, and you can change it
#        Pose           one frame used as a reaction: stagger, hit, parry (strike) or dodge. Scrub to
#                       the frame you want, then assign
#   3. The checklist on the right lists everything still missing. When it is empty, press Build.
#
# Your choices are saved as mapping.json next to fighter.json after every change.
# Build writes character.json + poses/ (the format the game already loads) and then checks the result
# by loading it with the game's own CharacterPack / MoveKit code.

const Source = preload("res://mugen_source.gd")
const Builder = preload("res://mugen_builder.gd")
const Preview = preload("res://mugen_preview.gd")

export var fighter_path = "res://fighters/kfm/fighter.json"

var src = null
var mapping = {}
var mapping_path = ""
var cur_id = -1
var cur_action = null
var playing = true
var play_t = 0.0
var _setting = false          # true while the code (not the player) is changing a widget

# widgets
var title_label
var filter_opt
var list
var preview
var play_btn
var scrub
var frame_label
var zoom_slider
var boxes_check
var info_label
var role_opt
var atk_box
var dir_opt
var suggest_label
var antic_spin
var parts_label
var pose_box
var slot_opt
var pose_label
var use_opt
var scale_spin
var hold_spin
var out_edit
var check_label
var status_label
var file_dialog

# [label, slots] for the Pose menu
const POSE_CHOICES = [
	["stagger (enemy is broken)", ["stagger"]],
	["hit, all three directions", ["hit_up", "hit_side", "hit_down"]],
	["hit up", ["hit_up"]], ["hit side", ["hit_side"]], ["hit down", ["hit_down"]],
	["parry (strike), all three directions", ["strike_up", "strike_side", "strike_down"]],
	["parry up", ["strike_up"]], ["parry side", ["strike_side"]], ["parry down", ["strike_down"]],
	["dodge, all three directions", ["dodge_up", "dodge_side", "dodge_down"]],
	["dodge up", ["dodge_up"]], ["dodge side", ["dodge_side"]], ["dodge down", ["dodge_down"]],
]


func _ready():
	_build_ui()
	set_process(true)
	_load_fighter(fighter_path)


# ---- loading and saving ----------------------------------------------------------------------------

func _load_fighter(path):
	var s = Source.new()
	if not s.load_from(path):
		_status("Could not load the fighter: " + s.error, false)
		return
	src = s
	fighter_path = path
	mapping_path = src.dir + "/mapping.json"
	mapping = Builder.new_mapping(src.name)
	var f = File.new()
	if f.file_exists(mapping_path) and f.open(mapping_path, File.READ) == OK:
		var parsed = JSON.parse(f.get_as_text())
		f.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			for k in parsed.result:
				mapping[k] = parsed.result[k]
			mapping["name"] = src.name
	title_label.text = "%s   (%d actions, %d sprites)   %s" % [src.name, src.actions.size(), src.sprites.size(), path]
	_sync_settings()
	out_edit.text = _default_out_dir()
	_refresh_list()
	var ids = src.action_ids()
	if not ids.empty():
		_select_action(ids[0])
		list.select(0)
	_refresh_check()
	var msg = "Loaded %d actions." % src.actions.size()
	if not src.warnings.empty():
		msg += " (The importer left %d warning(s) in fighter.json.)" % src.warnings.size()
	_status(msg, true)


func _save_mapping():
	if src == null:
		return
	var f = File.new()
	if f.open(mapping_path, File.WRITE) != OK:
		_status("Could not save " + mapping_path + " (are you in an exported game? choose a folder you can write to)", false)
		return
	f.store_string(JSON.print(mapping, "\t"))
	f.close()


func _default_out_dir():
	var base = "res://characters/" if OS.has_feature("editor") else "user://characters/"
	return base + str(mapping.get("name", "fighter"))


# ---- interface -------------------------------------------------------------------------------------

func _label(text, wrap = false):
	var l = Label.new()
	l.text = text
	l.autowrap = wrap
	return l


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	return b


func _build_ui():
	var root = VBoxContainer.new()
	add_child(root)
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.margin_left = 8
	root.margin_top = 8
	root.margin_right = -8
	root.margin_bottom = -8

	var top = HBoxContainer.new()
	root.add_child(top)
	title_label = _label("no fighter loaded")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_label)
	top.add_child(_button("Open fighter.json...", "_on_open"))
	top.add_child(_button("Suggest idle / stagger / hit", "_on_suggest"))
	top.add_child(_button("Add all attack actions", "_on_add_attacks"))

	var main = HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)

	# left: the action list
	var left = VBoxContainer.new()
	left.rect_min_size = Vector2(300, 0)
	main.add_child(left)
	filter_opt = OptionButton.new()
	filter_opt.add_item("All actions")
	filter_opt.add_item("Only actions with attack boxes")
	filter_opt.add_item("Only assigned actions")
	filter_opt.connect("item_selected", self, "_on_filter")
	left.add_child(filter_opt)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.connect("item_selected", self, "_on_list_selected")
	left.add_child(list)

	# centre: preview
	var centre = VBoxContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_stretch_ratio = 2.0
	main.add_child(centre)
	preview = Preview.new()
	preview.rect_min_size = Vector2(420, 360)
	preview.rect_clip_content = true
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	centre.add_child(preview)
	var ctl = HBoxContainer.new()
	centre.add_child(ctl)
	play_btn = _button("Pause", "_on_play")
	ctl.add_child(play_btn)
	scrub = HSlider.new()
	scrub.step = 1
	scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scrub.connect("value_changed", self, "_on_scrub")
	ctl.add_child(scrub)
	frame_label = _label("")
	frame_label.rect_min_size = Vector2(240, 0)
	ctl.add_child(frame_label)
	var ctl2 = HBoxContainer.new()
	centre.add_child(ctl2)
	ctl2.add_child(_label("Zoom"))
	zoom_slider = HSlider.new()
	zoom_slider.min_value = 1
	zoom_slider.max_value = 8
	zoom_slider.step = 0.5
	zoom_slider.value = 3
	zoom_slider.rect_min_size = Vector2(160, 0)
	zoom_slider.connect("value_changed", self, "_on_zoom")
	ctl2.add_child(zoom_slider)
	boxes_check = CheckBox.new()
	boxes_check.text = "Show hitboxes"
	boxes_check.pressed = true
	boxes_check.connect("toggled", self, "_on_boxes")
	ctl2.add_child(boxes_check)

	# right: what is this action, settings, checklist
	var scroll = ScrollContainer.new()
	scroll.rect_min_size = Vector2(360, 0)
	main.add_child(scroll)
	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(right)

	info_label = _label("", true)
	right.add_child(info_label)
	right.add_child(HSeparator.new())
	right.add_child(_label("Use this action as:"))
	role_opt = OptionButton.new()
	role_opt.add_item("Idle loop")
	role_opt.add_item("Attack")
	role_opt.add_item("Pose (one frame)")
	role_opt.connect("item_selected", self, "_on_role")
	right.add_child(role_opt)

	atk_box = VBoxContainer.new()
	right.add_child(atk_box)
	atk_box.add_child(_label("Attack direction:"))
	dir_opt = OptionButton.new()
	for d in Builder.DIRS:
		dir_opt.add_item(d)
	atk_box.add_child(dir_opt)
	suggest_label = _label("", true)
	atk_box.add_child(suggest_label)
	atk_box.add_child(_label("Anticipation frame: the wind-up pose the enemy holds while the player reads the attack (a startup frame number)", true))
	antic_spin = SpinBox.new()
	antic_spin.step = 1
	atk_box.add_child(antic_spin)
	parts_label = _label("", true)
	atk_box.add_child(parts_label)

	pose_box = VBoxContainer.new()
	right.add_child(pose_box)
	pose_box.add_child(_label("Pose slot:"))
	slot_opt = OptionButton.new()
	for c in POSE_CHOICES:
		slot_opt.add_item(c[0])
	pose_box.add_child(slot_opt)
	pose_label = _label("", true)
	pose_box.add_child(pose_label)

	var row = HBoxContainer.new()
	right.add_child(row)
	row.add_child(_button("Assign", "_on_assign"))
	row.add_child(_button("Remove this action's roles", "_on_clear"))

	right.add_child(HSeparator.new())
	right.add_child(_label("This fighter will be the:"))
	use_opt = OptionButton.new()
	use_opt.add_item("Enemy (drawn facing left)")
	use_opt.add_item("Player (drawn facing right)")
	use_opt.connect("item_selected", self, "_on_settings")
	right.add_child(use_opt)
	right.add_child(_label("Pixel scale (whole number; MUGEN sprites are small):"))
	scale_spin = SpinBox.new()
	scale_spin.min_value = 1
	scale_spin.max_value = 8
	scale_spin.step = 1
	scale_spin.connect("value_changed", self, "_on_settings")
	right.add_child(scale_spin)
	right.add_child(_label("A 'hold forever' frame in an animation shows for (seconds):", true))
	hold_spin = SpinBox.new()
	hold_spin.min_value = 0.05
	hold_spin.max_value = 2.0
	hold_spin.step = 0.05
	hold_spin.connect("value_changed", self, "_on_settings")
	right.add_child(hold_spin)

	right.add_child(HSeparator.new())
	right.add_child(_label("Output folder:"))
	out_edit = LineEdit.new()
	right.add_child(out_edit)
	right.add_child(_button("Build character package", "_on_build"))
	right.add_child(HSeparator.new())
	right.add_child(_label("Checklist:"))
	check_label = _label("", true)
	right.add_child(check_label)

	status_label = _label("", true)
	root.add_child(status_label)

	file_dialog = FileDialog.new()
	file_dialog.mode = FileDialog.MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.add_filter("*.json ; fighter.json")
	file_dialog.connect("file_selected", self, "_load_fighter")
	add_child(file_dialog)


func _status(text, ok = true):
	status_label.text = text
	status_label.modulate = Color(1, 1, 1) if ok else Color(1, 0.45, 0.4)


# ---- the action list -------------------------------------------------------------------------------

func _row_text(id):
	var a = src.action(id)
	var roles = Builder.roles_of(mapping, id)
	var text = "%4d   %2d frames  %4.2fs" % [id, a.frames.size(), src.action_seconds(a, float(mapping["hold_seconds"]))]
	if not a.attack_frames.empty():
		text += "   [attack boxes]"
	if not roles.empty():
		text += "   -> " + PoolStringArray(roles).join(", ")
	return text


func _refresh_list():
	if src == null:
		return
	var keep = cur_id
	list.clear()
	for id in src.action_ids():
		var a = src.action(id)
		if filter_opt.selected == 1 and a.attack_frames.empty():
			continue
		if filter_opt.selected == 2 and Builder.roles_of(mapping, id).empty():
			continue
		list.add_item(_row_text(id))
		var i = list.get_item_count() - 1
		list.set_item_metadata(i, id)
		if id == keep:
			list.select(i)


func _on_filter(_i):
	_refresh_list()


func _on_list_selected(i):
	_select_action(int(list.get_item_metadata(i)))


func _select_action(id):
	cur_id = id
	cur_action = src.action(id)
	play_t = 0.0
	var n = cur_action.frames.size()
	_setting = true
	scrub.min_value = 0
	scrub.max_value = max(n - 1, 0)
	scrub.value = 0
	_setting = false
	_update_info()
	_show_frame(0)


# the height the attack suggestions are measured against: the idle action's hurtbox
func _reference_height():
	var ref = null
	if str(mapping["idle"]) != "":
		ref = src.action(mapping["idle"])
	if ref == null:
		ref = src.action(0)
	if ref == null:
		return 0.0
	return src.standing_height(ref)


func _update_info():
	var a = cur_action
	var hold = float(mapping["hold_seconds"])
	var text = "Action %d: %d frames, %.2f seconds." % [cur_id, a.frames.size(), src.action_seconds(a, hold)]
	var roles = Builder.roles_of(mapping, cur_id)
	if not roles.empty():
		text += "\nAssigned: " + PoolStringArray(roles).join(", ")
	info_label.text = text

	var has_attack = not a.attack_frames.empty()
	_setting = true
	if has_attack:
		var parts = Builder.attack_parts(src, a)
		var ratio = src.attack_height_ratio(a, _reference_height())
		var existing = Builder.attack_entry(mapping, cur_id)
		var sugg = "side"
		if ratio >= 0.0:
			sugg = src.suggest_dir(ratio)
			suggest_label.text = "Suggested: %s (its attack box is at %d%% of the fighter's height)" % [sugg, int(round(ratio * 100.0))]
		else:
			suggest_label.text = "No suggestion: there is no standing hurtbox to measure against yet."
		dir_opt.selected = Builder.DIRS.find(str(existing["dir"]) if existing != null else sugg)
		var n = parts["startup"].size()
		antic_spin.min_value = 0
		antic_spin.max_value = max(n - 1, 0)
		antic_spin.value = int(existing["anticipation"]) if existing != null else Builder.default_anticipation(src, a)
		parts_label.text = "Startup %d frames, contact %d, recovery %d." % [n, parts["contact"].size(), parts["recovery"].size()]
		if n == 0:
			parts_label.text += " It hits on its first frame, so there is no wind-up to read."
		role_opt.selected = 1
	else:
		suggest_label.text = ""
		parts_label.text = "This action has no attack boxes, so it can be a Pose or the Idle loop but not an Attack."
		if role_opt.selected == 1:
			role_opt.selected = 2
	_setting = false
	_on_role(role_opt.selected)


func _on_role(i):
	atk_box.visible = (i == 1)
	pose_box.visible = (i == 2)
	_update_pose_label()


func _update_pose_label():
	pose_label.text = "The pose will be frame %d of action %d, the frame showing in the preview. Scrub to choose it." % [int(scrub.value), cur_id]


# ---- preview ---------------------------------------------------------------------------------------

func _frame_start(i):
	var t = 0.0
	for k in range(i):
		t += src.frame_seconds(cur_action.frames[k], float(mapping["hold_seconds"]))
	return t


func _show_frame(i):
	if cur_action == null or cur_action.frames.empty():
		preview.show_frame(src, null)
		frame_label.text = "(no frames)"
		return
	i = int(clamp(i, 0, cur_action.frames.size() - 1))
	var fr = cur_action.frames[i]
	preview.show_frame(src, fr)
	var phase = ""
	if not cur_action.attack_frames.empty():
		var parts = Builder.attack_parts(src, cur_action)
		if parts["startup"].has(i):
			phase = "   startup"
		elif parts["contact"].has(i):
			phase = "   ATTACK"
		else:
			phase = "   recovery"
	var ticks = "hold" if int(fr.ticks) < 0 else "%d ticks" % int(fr.ticks)
	frame_label.text = "frame %d of %d   %s%s" % [i, cur_action.frames.size() - 1, ticks, phase]
	_update_pose_label()


func _process(delta):
	if not playing or cur_action == null or cur_action.frames.empty():
		return
	play_t += delta
	var i = src.frame_index_at(cur_action, play_t, float(mapping["hold_seconds"]))
	if i != int(scrub.value):
		_setting = true
		scrub.value = i
		_setting = false
		_show_frame(i)


func _on_play():
	playing = not playing
	play_btn.text = "Pause" if playing else "Play"
	if playing and cur_action != null:
		play_t = _frame_start(int(scrub.value))


func _on_scrub(v):
	if _setting or cur_action == null:
		return
	playing = false
	play_btn.text = "Play"
	_show_frame(int(v))


func _on_zoom(v):
	preview.zoom = v
	preview.update()


func _on_boxes(on):
	preview.show_boxes = on
	preview.update()


# ---- assigning roles -------------------------------------------------------------------------------

func _on_assign():
	if cur_action == null:
		return
	match role_opt.selected:
		0:
			Builder.set_idle(mapping, cur_id)
			_status("Action %d is now the idle loop." % cur_id)
		1:
			if cur_action.attack_frames.empty():
				_status("Action %d has no attack boxes, so it cannot be an attack. Use it as a Pose." % cur_id, false)
				return
			Builder.set_attack(mapping, cur_id, Builder.DIRS[dir_opt.selected], int(antic_spin.value))
			_status("Action %d is now a %s attack." % [cur_id, Builder.DIRS[dir_opt.selected]])
		2:
			var slots = POSE_CHOICES[slot_opt.selected][1]
			for s in slots:
				Builder.set_pose(mapping, s, cur_id, int(scrub.value))
			_status("Frame %d of action %d is now: %s." % [int(scrub.value), cur_id, PoolStringArray(slots).join(", ")])
	_changed()


func _on_clear():
	if cur_action == null:
		return
	Builder.clear_action(mapping, cur_id)
	_status("Removed every role from action %d." % cur_id)
	_changed()


func _changed():
	_save_mapping()
	_refresh_list()
	_update_info()
	_refresh_check()


# ---- settings and the checklist --------------------------------------------------------------------

func _sync_settings():
	_setting = true
	use_opt.selected = 1 if str(mapping.get("use", "enemy")) == "player" else 0
	scale_spin.value = int(mapping.get("scale", 2))
	hold_spin.value = float(mapping.get("hold_seconds", 0.2))
	_setting = false


func _on_settings(_v):
	if _setting or src == null:
		return
	mapping["use"] = "player" if use_opt.selected == 1 else "enemy"
	mapping["scale"] = int(scale_spin.value)
	mapping["hold_seconds"] = float(hold_spin.value)
	_save_mapping()
	_refresh_check()


func _refresh_check():
	if src == null:
		return
	var problems = Builder.validate(src, mapping)
	var text = ""
	if problems.empty():
		text = "Ready to build."
	else:
		text = "Still needed:"
		for p in problems:
			text += "\n- " + p
	var notes = Builder.notes(src, mapping)
	if not notes.empty():
		text += "\n\nGood to know:"
		for n in notes:
			text += "\n- " + n
	check_label.text = text


# ---- the helper buttons ----------------------------------------------------------------------------

func _on_open():
	file_dialog.popup_centered(Vector2(720, 480))


# MUGEN's engine itself uses action 0 as the standing animation and the 5000s as hit reactions, so
# these are safe things to PROPOSE; you can see and change every one of them afterwards.
func _on_suggest():
	if src == null:
		return
	var said = []
	if src.action(0) != null:
		Builder.set_idle(mapping, 0)
		said.append("idle = action 0")
	var hit = src.action(5000)
	if hit != null:
		for s in ["stagger", "hit_up", "hit_side", "hit_down"]:
			Builder.set_pose(mapping, s, 5000, 0)
		said.append("stagger and hit = frame 0 of action 5000")
	if said.empty():
		_status("This fighter has no action 0 or 5000 to suggest from.", false)
		return
	_status("Suggested: " + PoolStringArray(said).join(", ") + ". Check them in the preview.")
	_changed()


func _on_add_attacks():
	if src == null:
		return
	var height = _reference_height()
	if height <= 0.0:
		_status("Choose the idle loop first (or use Suggest): attack directions are measured against the idle hurtbox.", false)
		return
	var added = 0
	for id in src.action_ids():
		var a = src.action(id)
		if a.attack_frames.empty() or Builder.attack_entry(mapping, id) != null:
			continue
		var dir = src.suggest_dir(src.attack_height_ratio(a, height))
		Builder.set_attack(mapping, id, dir, Builder.default_anticipation(src, a))
		added += 1
	_status("Added %d attack actions with suggested directions. Remove any you do not want (supers and very long moves usually do not suit a rhythm game)." % added)
	_changed()


func _on_build():
	if src == null:
		return
	_status("Building...")
	var out_dir = out_edit.text.strip_edges()
	var res = Builder.build(src, mapping, out_dir)
	if not res["ok"]:
		var text = "Cannot build yet:"
		for p in res["problems"]:
			text += "\n- " + str(p)
		_status(text, false)
		return
	var problems = Builder.verify(res["json"])
	if not problems.empty():
		var text = "Built, but the game would have trouble with it:"
		for p in problems:
			text += "\n- " + str(p)
		_status(text, false)
		return
	_status("Built %d frames (%d images, canvas %dx%d) in %s. The game loads it without missing frames. Point ENEMY_PACK / PLAYER_PACK at %s" % [res["frames"], res["files"], int(res["canvas"].x), int(res["canvas"].y), res["dir"], res["json"]])

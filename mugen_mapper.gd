extends Control
# The MUGEN mapper. Open MugenMapper.tscn and press F6 (Run Current Scene).
#
#   0. Press "Import MUGEN fighter (.def)..." and choose a fighter's .def file. Its animations and sprites
#      are read straight from the fighter's own files (the .def, .air and .sff next to it).
#   1. Every action in the fighter is listed on the left; pick one to watch it play.
#      Yellow cross = the fighter's feet. Blue box = hurtbox, red box = attack box.
#   2. Tell the game what each action IS:
#        Idle loop      the animation that plays while standing
#        Attack         a move the enemy performs. Its direction (up / side / down) is SUGGESTED from
#                       where its attack box sits, and you can change it
#        Stagger        the animation the enemy plays when its rhythm breaks (the whole action)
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
const LeapView = preload("res://leap_view.gd")

export var fighter_path = "res://fighters/inverse_tohka/fighter.json"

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
var seq_editor = null
var combo_win = null
var peak_spin
var land_spin
var jump_label
var jump_btn
var strike_check            # "mark the strike frames myself": for an action with no attack boxes
var strike_from
var strike_to
var take_check              # tie the leap to the animation's frames
var take_spin
var apex_spin
var descend_check
var leap_view
var strip_check             # show the frame-by-frame filmstrip too
var _lift_zoom_on = false    # the preview's zoom was lowered to fit the jump: put the slider's value back afterwards
var move_opt
var lift_box
var lift_spins = {}
var lift_down
var lift_view
var lift_preview_check
var _setting_lift = false
var move_box
var atk_box
var dir_opt
var suggest_label
var antic_spin
var parts_label
var pose_box
var slot_opt
var pose_label
var stagger_box
var end_opt
var chan_opt
var fx_list
var fx_spins = {}
var fx_behind
var fx_follow
var fx_center
var ground_spin
var fx_place
var _fx_loading = false
var chan_row
var chan_from
var chan_to
var aspeed_spin
var speed_spin
var use_opt
var scale_spin
var resize_opt
var size_label
var fit_spin
var match_dialog
var hold_spin
var dodge_mode_opt
var dodge_dist_spin
var dodge_hop_spin
var out_edit
var check_label
var status_label
var file_dialog
var import_dialog
var scan_dialog
var report_dialog
var atk_name_edit
var atk_order_label
var variants_box
var variant_name_edit
var variants_list
var report_text_edit
var preview_dialog
var _preview_focus = ""          # the projectile the preview opens on
# frame ranges (idle, stagger, poses, projectile parts)
var range_box
var range_check
var range_hint
var range_rows
var from_spin
var to_spin
var contact_box
var contact_check
var contact_rows
var cfrom_spin
var cto_spin
# projectile parts
var proj_box
var proj_name_edit
var piece_editor = null
var temper_opt
var proj_existing_opt
var proj_part_opt
var proj_kind_opt
var proj_hint_label
# ranged attacks
var atk_style_opt
var ranged_box
var atk_proj_opt
var fire_spin
var muzzle_label
var overlay                   # drawn over the preview: the spawn point
var pending_muzzle = null     # Vector2, px from the feet: the spawn point of the attack on screen

# the movement roles the Movement part of the panel offers: [label, role]
const TEMPERAMENTS = ["balanced", "aggressive", "jumpy", "patient"]
const MOVE_CHOICES = [
	["Stance (a loop while nothing happens)", "neutral"],
	["Walk forward (toward the opponent)", "walk_fwd"],
	["Walk backward (away from the opponent)", "walk_back"],
	["Run forward", "run"],
	["Run / dash backward", "run_back"],
	["Taunt (optional: plays once during a long pause)", "taunt"],
	["Hop back (optional: plays once as it backs off; a jump-back sequence works)", "hop_back"],
	["Dash in (optional: plays once as it rushes in)", "dash_in"],
	["Jump (optional: used by jumping moves)", "jump"],
	["Crouch (optional: used when ducking)", "crouch"],
]
# [label, slots] for the Pose menu
const POSE_CHOICES = [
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
	var had_mapping = false
	if f.file_exists(mapping_path) and f.open(mapping_path, File.READ) == OK:
		var parsed = JSON.parse(f.get_as_text())
		f.close()
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			for k in parsed.result:
				mapping[k] = parsed.result[k]
			mapping["name"] = src.name
			had_mapping = true
	Builder.upgrade_mapping(mapping)
	src.apply_sequences(mapping["sequences"])
	_update_jump_hint()
	if not had_mapping:
		mapping["scale"] = _whole_if_whole(Builder.suggested_scale(src))   # what the .def asks for (2 for a plain fighter)
	title_label.text = "%s   (%d actions, %d sprites)   %s" % [src.name, src.actions.size(), src.sprites.size(), path]
	_sync_settings()
	out_edit.text = _default_out_dir()
	_refresh_list()
	var ids = src.action_ids()
	if not ids.empty():
		_select_action(ids[0])
		list.select(0)
	_refresh_check()
	_auto_zoom()
	var loaded_h = Builder.measure_height(src, mapping)
	if loaded_h > 0.0:
		fit_spin.value = int(round(loaded_h * float(mapping.get("scale", 2))))     # the height it has now
	var msg = "Loaded %d actions." % src.actions.size()
	if not src.warnings.empty():
		msg += " (The importer left %d warning(s) in fighter.json.)" % src.warnings.size()
	var bs = src.blank_summary()
	if bs["frames"] > 0:
		msg += " %d frame(s) in %d action(s) are blank (see 'Import report...')." % [bs["frames"], bs["actions"]]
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
	l.autowrap = wrap or text.length() > 34         # long text wraps instead of widening the panel
	return l


# a row "<text> [spin box] [= the frame showing]" added to `parent`; returns the SpinBox
func _frame_row(parent, text, changed_method, here_method):
	var row = HBoxContainer.new()
	parent.add_child(row)
	row.add_child(_label(text))
	var sp = SpinBox.new()
	sp.step = 1
	sp.connect("value_changed", self, changed_method)
	row.add_child(sp)
	row.add_child(_button("= the frame showing", here_method))
	return sp


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.connect("pressed", self, method)
	return b


# the layout lives in MugenMapper.tscn (open it in the editor to move things around); the code only fills in what changes:
# menus, the list, the settings of the selected action
func _node(path):
	return get_node("Margin/Main/" + path)


# a menu button's list: entries are [text, method name] or null for a separator; choosing one calls the method
func _setup_menu(button, entries):
	var popup = button.get_popup()
	popup.clear()
	for i in range(entries.size()):
		if entries[i] == null:
			popup.add_separator()
		else:
			popup.add_item(entries[i][0], i)
	popup.connect("id_pressed", self, "_on_menu_item", [entries])


func _on_menu_item(id, entries):
	if id >= 0 and id < entries.size() and entries[id] != null:
		call(entries[id][1])


# When this script is made on its own (tests, other code) instead of by the scene, take the layout from MugenMapper.tscn
func _adopt_scene_layout():
	var inst = load("res://MugenMapper.tscn").instance()
	for child in inst.get_children():
		inst.remove_child(child)
		add_child(child)
	inst.free()


# long plain labels wrap instead of widening the panel (the right panel scrolls sideways if something is still too wide)
func _fit_texts(node):
	for child in node.get_children():
		if child is Label and not child.autowrap and child.text.length() > 34:
			child.autowrap = true
		_fit_texts(child)


func _build_ui():
	if not has_node("Margin"):
		_adopt_scene_layout()
	title_label = _node("TopBar/TitleLabel")
	_setup_menu(_node("TopBar/FileMenu"), [["Import MUGEN fighter (.def)...", "_on_import"], ["Open fighter.json...", "_on_open"], null,
			["Build character package", "_on_build"], ["Build and preview fight", "_on_preview_fight"]])
	_setup_menu(_node("TopBar/SuggestMenu"), [["Suggest idle / defeated / hit", "_on_suggest"], ["Suggest movement + jumps", "_on_suggest_movement"], null,
			["Add all attack actions", "_on_add_attacks"], ["Use directional attacks as parries", "_on_attacks_as_parries"], ["Add projectiles found in the CNS", "_on_add_cns_projectiles"]])
	_setup_menu(_node("TopBar/ToolsMenu"), [["Scan .def for projectile hints...", "_on_scan"], ["Import report...", "_on_report"], ["Sequences...", "_on_sequences"], ["Combo preview...", "_on_combos"]])
	_node("TopBar/SequencesButton").connect("pressed", self, "_on_sequences")
	var cb = Button.new()                                       # next to Sequences: chain moves together and watch how they flow
	cb.text = "Combos"
	cb.hint_tooltip = "Chain attacks, movement, dodges or any frames together and play them back"
	cb.connect("pressed", self, "_on_combos")
	_node("TopBar").add_child(cb)
	_node("TopBar").move_child(cb, _node("TopBar/SequencesButton").get_index() + 1)

	# left: the action list
	var left = _node("Body/LeftPane")
	filter_opt = left.get_node("FilterOption")
	filter_opt.add_item("All actions")
	filter_opt.add_item("Only actions with attack boxes")
	filter_opt.add_item("Only assigned actions")
	filter_opt.add_item("Only projectile candidates")
	filter_opt.connect("item_selected", self, "_on_filter")
	list = left.get_node("ActionList")
	list.connect("item_selected", self, "_on_list_selected")

	# centre: the preview and its controls
	var centre = _node("Body/RightSplit/CentrePane")
	preview = centre.get_node("Preview")
	overlay = preview.get_node("Overlay")
	overlay.connect("draw", self, "_draw_overlay")
	preview.connect("gui_input", self, "_on_preview_input")
	play_btn = centre.get_node("PlayRow/PlayButton")
	play_btn.connect("pressed", self, "_on_play")
	scrub = centre.get_node("PlayRow/ScrubSlider")
	scrub.connect("value_changed", self, "_on_scrub")
	frame_label = centre.get_node("PlayRow/FrameLabel")
	zoom_slider = centre.get_node("ZoomRow/ZoomSlider")
	zoom_slider.connect("value_changed", self, "_on_zoom")
	boxes_check = centre.get_node("ZoomRow/BoxesCheck")
	boxes_check.connect("toggled", self, "_on_boxes")

	# right: what is this action, settings, build, checklist. The sections are nodes of the scene; their controls are made here.
	var panel = _node("Body/RightSplit/RightPane/RightPanel")
	info_label = panel.get_node("ActionInfo")
	var right = panel.get_node("RoleSection")
	right.add_child(_label("Use this action as:"))
	role_opt = OptionButton.new()
	role_opt.add_item("Idle loop")
	role_opt.add_item("Attack")
	role_opt.add_item("Pose (hit / parry / dodge)")
	role_opt.add_item("Defeated animation (rhythm broken)")
	role_opt.add_item("Projectile part (flight / spawn / impact)")
	role_opt.add_item("Movement (stance / walk / run)")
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
	antic_spin.connect("value_changed", self, "_on_antic_changed")
	atk_box.add_child(antic_spin)
	var leap_start = atk_box.get_child_count()
	atk_box.add_child(_label("Leap (optional): the enemy rises to this height (px) during the wind-up and is this high at the strike. 0 and 0 = stays on the ground.", true))
	var air_row = HBoxContainer.new()
	atk_box.add_child(air_row)
	air_row.add_child(_label("peak"))
	peak_spin = SpinBox.new()
	peak_spin.max_value = 1000
	air_row.add_child(peak_spin)
	air_row.add_child(_label("at the strike"))
	land_spin = SpinBox.new()
	land_spin.max_value = 1000
	air_row.add_child(land_spin)
	jump_label = _label("", true)
	atk_box.add_child(jump_label)
	jump_btn = _button("Use the fighter's own jump height as the peak", "_on_use_jump")
	atk_box.add_child(jump_btn)
	atk_box.add_child(_label("Leap view: every frame of the attack at the height the game will lift it to, next to a reference figure. Change the numbers and watch it.", true))
	take_check = CheckBox.new()
	take_check.text = "Tie the rise to the animation's frames"
	take_check.hint_tooltip = "Off: the enemy rises over the TIME of the wind-up. On: it leaves the ground on the frame you choose and is highest on the frame you choose, so the sprite and its height agree."
	take_check.connect("toggled", self, "_on_leap_changed")
	atk_box.add_child(take_check)
	var tk_row = HBoxContainer.new()
	atk_box.add_child(tk_row)
	tk_row.add_child(_label("leaves the ground at frame"))
	take_spin = SpinBox.new()
	take_spin.step = 1
	take_spin.connect("value_changed", self, "_on_leap_changed")
	tk_row.add_child(take_spin)
	tk_row.add_child(_label("highest at frame"))
	apex_spin = SpinBox.new()
	apex_spin.step = 1
	apex_spin.connect("value_changed", self, "_on_leap_changed")
	tk_row.add_child(apex_spin)
	descend_check = CheckBox.new()
	descend_check.text = "Come down across the landing frames (otherwise it stays up through the recovery, then drops)"
	descend_check.connect("toggled", self, "_on_leap_changed")
	atk_box.add_child(descend_check)
	for sp in [peak_spin, land_spin, antic_spin]:
		sp.connect("value_changed", self, "_on_leap_changed")
	atk_box.add_child(_label("The big preview above shows the jump: the current frame raised to its height, next to the fighter standing, with a guide at the peak. Scrub or press Play to watch it.", true))
	strip_check = CheckBox.new()
	strip_check.text = "Also show the frame-by-frame filmstrip"
	strip_check.connect("toggled", self, "_on_strip_toggled")
	atk_box.add_child(strip_check)
	leap_view = LeapView.new()
	leap_view.visible = false
	atk_box.add_child(leap_view)
	atk_box.add_child(_label("On the ground from frame (-1 = at the end; needs the landing to come down):", true))
	ground_spin = SpinBox.new()
	ground_spin.min_value = -1
	ground_spin.max_value = 999
	ground_spin.value = -1
	ground_spin.connect("value_changed", self, "_on_ground_changed")
	atk_box.add_child(ground_spin)
	_fold(atk_box, leap_start, atk_box.get_child_count(), "Leap (jump) settings")
	_build_effect_controls()
	atk_box.add_child(_label("While a HOLD note lasts, the attack's strike frames:", true))
	chan_opt = OptionButton.new()
	chan_opt.add_item("Hold the last strike frame")
	chan_opt.add_item("Loop (play over and over, like a barrage)")
	chan_opt.add_item("Loop only a range of frames")
	chan_opt.connect("item_selected", self, "_on_chan")
	atk_box.add_child(chan_opt)
	chan_row = HBoxContainer.new()
	atk_box.add_child(chan_row)
	chan_row.add_child(_label("frames"))
	chan_from = SpinBox.new()
	chan_row.add_child(chan_from)
	chan_row.add_child(_label("to"))
	chan_to = SpinBox.new()
	chan_row.add_child(chan_to)
	chan_row.visible = false
	parts_label = _label("", true)
	atk_box.add_child(parts_label)
	strike_check = CheckBox.new()
	strike_check.text = "Mark the strike frames myself (an action with no attack boxes, such as a projectile throw)"
	strike_check.hint_tooltip = "The game splits an attack into wind-up / strike / landing by its attack boxes. Without any, say which frames are the strike here."
	strike_check.connect("toggled", self, "_on_strike_changed")
	atk_box.add_child(strike_check)
	var sk_row = HBoxContainer.new()
	atk_box.add_child(sk_row)
	sk_row.add_child(_label("strike from frame"))
	strike_from = SpinBox.new()
	strike_from.step = 1
	strike_from.connect("value_changed", self, "_on_strike_changed")
	sk_row.add_child(strike_from)
	sk_row.add_child(_label("to frame"))
	strike_to = SpinBox.new()
	strike_to.step = 1
	strike_to.connect("value_changed", self, "_on_strike_changed")
	sk_row.add_child(strike_to)
	atk_box.add_child(_label("Name (what a chart calls this attack):", true))
	atk_name_edit = LineEdit.new()
	atk_name_edit.connect("text_changed", self, "_on_attack_name")
	atk_box.add_child(atk_name_edit)
	atk_order_label = _label("", true)
	atk_box.add_child(atk_order_label)
	atk_box.add_child(_button("Make this the default for its direction", "_on_make_default_attack"))
	var parry_btn = _button("Also use this attack as a parry", "_on_attack_as_parry")
	parry_btn.hint_tooltip = "Adds it to the parry list of its direction. It stays an attack. (Suggest menu: the same for every attack.)"
	atk_box.add_child(parry_btn)
	atk_box.add_child(_label("Attack style:"))
	atk_style_opt = OptionButton.new()
	atk_style_opt.add_item("Melee")
	atk_style_opt.add_item("Ranged (fires a projectile)")
	atk_style_opt.connect("item_selected", self, "_on_ranged_changed")
	atk_box.add_child(atk_style_opt)
	ranged_box = VBoxContainer.new()
	atk_box.add_child(ranged_box)
	ranged_box.add_child(_label("Projectile it fires (make one with 'Projectile part'):", true))
	atk_proj_opt = OptionButton.new()
	atk_proj_opt.connect("item_selected", self, "_on_ranged_changed")
	ranged_box.add_child(atk_proj_opt)
	ranged_box.add_child(_label("Fire frame: the frame of this action where it leaves the hand:", true))
	fire_spin = _frame_row(ranged_box, "frame", "_on_ranged_changed", "_on_fire_here")
	muzzle_label = _label("", true)
	ranged_box.add_child(muzzle_label)

	pose_box = VBoxContainer.new()
	right.add_child(pose_box)
	pose_box.add_child(_label("Pose slot:"))
	slot_opt = OptionButton.new()
	for c in POSE_CHOICES:
		slot_opt.add_item(c[0])
	slot_opt.connect("item_selected", self, "_on_slot")
	pose_box.add_child(slot_opt)
	pose_label = _label("", true)
	pose_box.add_child(pose_label)

	stagger_box = VBoxContainer.new()
	right.add_child(stagger_box)
	stagger_box.add_child(_label("When the animation ends:"))
	end_opt = OptionButton.new()
	end_opt.add_item("Hold the last frame")
	end_opt.add_item("Loop")
	stagger_box.add_child(end_opt)

	move_box = VBoxContainer.new()
	right.add_child(move_box)
	move_box.visible = false
	move_box.add_child(_label("Movement:"))
	move_opt = OptionButton.new()
	for c in MOVE_CHOICES:
		move_opt.add_item(c[0])
	move_opt.connect("item_selected", self, "_on_move")
	move_box.add_child(move_opt)
	move_box.add_child(_label("Temperament as an enemy (which moves it favours):"))
	temper_opt = OptionButton.new()
	for n in TEMPERAMENTS:
		temper_opt.add_item(n)
	temper_opt.connect("item_selected", self, "_on_temper")
	move_box.add_child(temper_opt)
	move_box.add_child(_label("Plays as a loop when the fighter moves about between blows; its steps follow the distance it covers. Anything left empty falls back (walk back plays the forward walk in reverse, run uses the walk, no walk slides the idle).", true))

	variants_box = VBoxContainer.new()
	right.add_child(variants_box)
	variants_box.add_child(_label("This slot's animations (the first is the default). Assigning a different animation to the same slot adds it here by itself:", true))
	variants_list = ItemList.new()
	variants_list.rect_min_size = Vector2(0, 90)
	variants_box.add_child(variants_list)
	variants_box.add_child(_label("Name for the next one you add (optional):"))
	variant_name_edit = LineEdit.new()
	variant_name_edit.placeholder_text = "e.g. kick (otherwise v2, v3 ...)"
	variants_box.add_child(variant_name_edit)
	variants_box.add_child(_button("Make the selected one the default", "_on_variant_default"))
	variants_box.add_child(_button("Remove the selected animation", "_on_variant_remove"))

	proj_box = VBoxContainer.new()
	right.add_child(proj_box)
	proj_box.add_child(_label("Projectile name (a-z, 0-9 and _):"))
	proj_name_edit = LineEdit.new()
	proj_name_edit.text = "p1"
	proj_name_edit.connect("text_changed", self, "_on_proj_name")
	proj_box.add_child(proj_name_edit)
	proj_box.add_child(_label("or one you already made:"))
	proj_existing_opt = OptionButton.new()
	proj_existing_opt.connect("item_selected", self, "_on_proj_existing")
	proj_box.add_child(proj_existing_opt)
	proj_box.add_child(_button("Delete this projectile", "_on_proj_delete"))
	proj_box.add_child(_button("Edit pieces and presets...", "_on_proj_pieces"))
	proj_box.add_child(_button("Preview and tune this projectile", "_on_proj_preview"))
	proj_box.add_child(_label("This action is its:"))
	proj_part_opt = OptionButton.new()
	proj_part_opt.add_item("Flight: loops while it travels (required)")
	proj_part_opt.add_item("Spawn: plays once at the muzzle, before it flies")
	proj_part_opt.add_item("Impact: plays where it hits")
	proj_part_opt.connect("item_selected", self, "_on_proj_part")
	proj_box.add_child(proj_part_opt)
	proj_box.add_child(_label("Kind:"))
	proj_kind_opt = OptionButton.new()
	proj_kind_opt.add_item("Bullet")
	proj_kind_opt.add_item("Beam")
	proj_box.add_child(proj_kind_opt)
	proj_hint_label = _label("", true)
	proj_box.add_child(proj_hint_label)

	range_box = VBoxContainer.new()
	right.add_child(range_box)
	range_check = CheckBox.new()
	range_check.text = "Use a range of frames"
	range_check.connect("toggled", self, "_on_range_toggled")
	range_box.add_child(range_check)
	range_hint = _label("", true)
	range_box.add_child(range_hint)
	range_rows = VBoxContainer.new()
	range_box.add_child(range_rows)
	from_spin = _frame_row(range_rows, "from frame", "_on_range_changed", "_on_from_here")
	to_spin = _frame_row(range_rows, "to frame", "_on_range_changed", "_on_to_here")
	contact_box = VBoxContainer.new()
	range_box.add_child(contact_box)
	contact_check = CheckBox.new()
	contact_check.text = "Mark which frames are the contact"
	contact_check.connect("toggled", self, "_on_range_toggled")
	contact_box.add_child(contact_check)
	contact_rows = VBoxContainer.new()
	contact_box.add_child(contact_rows)
	cfrom_spin = _frame_row(contact_rows, "contact from", "_on_range_changed", "_on_cfrom_here")
	cto_spin = _frame_row(contact_rows, "contact to", "_on_range_changed", "_on_cto_here")

	right.add_child(_label("Speed of this action (1 = as drawn; multiplies the overall speed):", true))
	aspeed_spin = SpinBox.new()
	aspeed_spin.min_value = 0.25
	aspeed_spin.max_value = 4.0
	aspeed_spin.step = 0.05
	aspeed_spin.value = 1.0
	aspeed_spin.connect("value_changed", self, "_on_aspeed")
	right.add_child(aspeed_spin)

	var row = HBoxContainer.new()
	right.add_child(row)
	lift_box = VBoxContainer.new()                     # raise this slot's sprites (poses, movement, idle, defeated)
	right.add_child(lift_box)
	lift_box.add_child(_label("Jump / height (sprite px; 0 = on the ground). Applied by Assign, seen in the fight after Build.", true))
	var grid = GridContainer.new()
	grid.columns = 2
	lift_box.add_child(grid)
	for item in [["lift", "Peak height"], ["lift_take", "Leaves the ground at frame"], ["lift_apex", "Highest at frame"],
			["lift_from", "Landing starts at frame"], ["lift_land", "Height when landing starts"], ["lift_ground", "On the ground from frame (-1 = end)"]]:
		var l = Label.new()
		l.text = item[1]
		grid.add_child(l)
		var sp = SpinBox.new()
		sp.max_value = 2000
		if item[0] == "lift_ground":
			sp.min_value = -1
		sp.connect("value_changed", self, "_on_lift_changed")
		grid.add_child(sp)
		lift_spins[item[0]] = sp
	lift_down = CheckBox.new()
	lift_down.text = "Come down across the landing frames"
	lift_down.connect("toggled", self, "_on_lift_changed")
	lift_box.add_child(lift_down)
	lift_box.add_child(_button("Use the fighter's own jump height", "_on_lift_own"))
	lift_box.add_child(_button("Hold at the peak (floating)", "_on_lift_float"))
	lift_preview_check = CheckBox.new()
	lift_preview_check.text = "Show the jump preview (filmstrip, and the raised sprite above)"
	lift_preview_check.pressed = true
	lift_preview_check.connect("toggled", self, "_on_lift_preview_toggled")
	lift_box.add_child(lift_preview_check)
	lift_box.add_child(_button("Remove the jump (then press Assign)", "_on_lift_remove"))
	lift_view = LeapView.new()
	lift_box.add_child(lift_view)
	_fold(lift_box, 0, lift_box.get_child_count(), "Jump / height settings")
	row.add_child(_button("Assign", "_on_assign"))
	row.add_child(_button("Remove this action's roles", "_on_clear"))


	right = panel.get_node("FighterSection")
	right.add_child(_label("This fighter will be used as (the game mirrors it to face the right way):", true))
	use_opt = OptionButton.new()
	use_opt.add_item("Enemy only")
	use_opt.add_item("Player only")
	use_opt.add_item("Either (needs every pose)")
	use_opt.connect("item_selected", self, "_on_settings")
	right.add_child(use_opt)
	right.add_child(_label("Scale (a whole number keeps pixel art crisp; an HD fighter needs well under 1):", true))
	scale_spin = SpinBox.new()
	scale_spin.min_value = 0.05
	scale_spin.max_value = 16
	scale_spin.step = 0.01
	scale_spin.connect("value_changed", self, "_on_settings")
	right.add_child(scale_spin)
	resize_opt = OptionButton.new()
	resize_opt.add_item("Resize: automatic")
	resize_opt.add_item("Resize: always pixel-crisp")
	resize_opt.add_item("Resize: always smooth")
	resize_opt.connect("item_selected", self, "_on_settings")
	right.add_child(resize_opt)
	size_label = _label("", true)
	right.add_child(size_label)
	right.add_child(_button("Use the scale the .def asks for", "_on_use_def_scale"))
	right.add_child(_label("Fit to a height (optional): how tall the fighter should stand in the game, in px:", true))
	fit_spin = SpinBox.new()
	fit_spin.min_value = 20
	fit_spin.max_value = 3000
	fit_spin.step = 1
	fit_spin.value = 300
	right.add_child(fit_spin)
	right.add_child(_button("Fit to this height", "_on_fit"))
	right.add_child(_button("Take the height of another built fighter...", "_on_match"))
	right.add_child(_label("Overall animation speed (1 = as drawn, 2 = twice as fast):", true))
	speed_spin = SpinBox.new()
	speed_spin.min_value = 0.25
	speed_spin.max_value = 4.0
	speed_spin.step = 0.05
	speed_spin.connect("value_changed", self, "_on_settings")
	right.add_child(speed_spin)
	right.add_child(_label("A 'hold forever' frame in an animation shows for (seconds):", true))
	hold_spin = SpinBox.new()
	hold_spin.min_value = 0.05
	hold_spin.max_value = 2.0
	hold_spin.step = 0.05
	hold_spin.connect("value_changed", self, "_on_settings")
	right.add_child(hold_spin)
	right.add_child(_label("When the player dodges, it always moves away from the enemy. Should it also play its dodge animation?", true))
	dodge_mode_opt = OptionButton.new()
	dodge_mode_opt.add_item("Move away and play the dodge animation")
	dodge_mode_opt.add_item("Only move away (stand in the stance)")
	dodge_mode_opt.connect("item_selected", self, "_on_settings")
	right.add_child(dodge_mode_opt)
	right.add_child(_label("How far it moves away (px, 0 = 0.4 of its height). With no dodge animation, or only moving, it moves 1.6 times as far so it still reads:", true))
	dodge_dist_spin = SpinBox.new()
	dodge_dist_spin.max_value = 1000
	dodge_dist_spin.connect("value_changed", self, "_on_settings")
	right.add_child(dodge_dist_spin)
	right.add_child(_label("Jump height when dodging a LOW attack (px, 0 = none, unless it has no animation: then a small hop):", true))
	dodge_hop_spin = SpinBox.new()
	dodge_hop_spin.max_value = 1000
	dodge_hop_spin.connect("value_changed", self, "_on_settings")
	right.add_child(dodge_hop_spin)


	right = panel.get_node("BuildSection")
	right.add_child(_label("Output folder:"))
	out_edit = LineEdit.new()
	right.add_child(out_edit)
	right.add_child(_button("Build character package", "_on_build"))
	right.add_child(_button("Build and preview fight", "_on_preview_fight"))

	right = panel.get_node("ChecklistSection")
	right.add_child(_label("Checklist:"))
	check_label = _label("", true)
	right.add_child(check_label)

	status_label = _node("StatusLabel")
	_fit_texts(panel)

	import_dialog = FileDialog.new()
	import_dialog.mode = FileDialog.MODE_OPEN_FILE
	import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	import_dialog.add_filter("*.def ; MUGEN character")
	import_dialog.connect("file_selected", self, "_on_def_chosen")
	add_child(import_dialog)

	preview_dialog = FightPreview.new()
	add_child(preview_dialog)

	report_dialog = AcceptDialog.new()
	report_dialog.window_title = "Import report"
	report_text_edit = TextEdit.new()
	report_text_edit.readonly = true
	report_text_edit.rect_min_size = Vector2(740, 400)
	report_dialog.add_child(report_text_edit)
	add_child(report_dialog)

	scan_dialog = FileDialog.new()
	scan_dialog.mode = FileDialog.MODE_OPEN_FILE
	scan_dialog.access = FileDialog.ACCESS_FILESYSTEM
	scan_dialog.add_filter("*.def ; MUGEN character")
	scan_dialog.connect("file_selected", self, "_run_scan")
	add_child(scan_dialog)

	match_dialog = FileDialog.new()
	match_dialog.mode = FileDialog.MODE_OPEN_FILE
	match_dialog.access = FileDialog.ACCESS_FILESYSTEM
	match_dialog.add_filter("character.json ; a built fighter")
	match_dialog.add_filter("*.json ; JSON")
	match_dialog.connect("file_selected", self, "_on_match_chosen")
	add_child(match_dialog)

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

func _row_text(id, ref_h = 0.0):
	var a = src.action(id)
	var roles = Builder.roles_of(mapping, id)
	var text = "%4d   %2d frames  %4.2fs" % [id, a.frames.size(), src.action_seconds(a, float(mapping["hold_seconds"]))]
	if a.get("virtual", false):
		text += "   [SEQ %s]" % str(a.get("sequence", ""))
	if not a.attack_frames.empty():
		text += "   [attack boxes]"
	var tag = _projectile_tag(a, id, ref_h)
	if tag != "":
		text += "   " + tag
	var blanks = src.blank_count(a)
	if blanks > 0:
		text += "   [blank]" if blanks == a.frames.size() else "   [%d blank]" % blanks
	if not roles.empty():
		text += "   -> " + PoolStringArray(roles).join(", ")
	return text


# what the state files or the shape of the action suggest it is (hints only)
func _projectile_tag(a, id, ref_h):
	var parts = src.hint_parts(id)
	if not parts.empty():
		return "[CNS: %s]" % PoolStringArray(parts).join("/")
	var kind = src.projectile_like(a, ref_h)
	if kind == "fly":
		return "[looks like a projectile]"
	if kind == "effect":
		return "[effect?]"
	return ""


func _is_projectile_candidate(a, id, ref_h):
	return not src.hint_parts(id).empty() or src.projectile_like(a, ref_h) == "fly" \
			or not Builder.projectile_parts_of(mapping, id).empty()


func _refresh_list():
	if src == null:
		return
	var keep = cur_id
	var ref_h = _reference_height()
	list.clear()
	for id in src.action_ids():
		var a = src.action(id)
		if filter_opt.selected == 1 and a.attack_frames.empty():
			continue
		if filter_opt.selected == 2 and Builder.roles_of(mapping, id).empty():
			continue
		if filter_opt.selected == 3 and not _is_projectile_candidate(a, id, ref_h):
			continue
		list.add_item(_row_text(id, ref_h))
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
	if Builder.idle_id(mapping) != "":
		ref = src.action(Builder.idle_id(mapping))
	if ref == null:
		ref = src.action(0)
	if ref == null:
		return 0.0
	return src.standing_height(ref)


# auto_role: also pick the "Use this action as" entry that suits the action (not after the player assigns something)
func _update_info(auto_role = true):
	var a = cur_action
	var hold = float(mapping["hold_seconds"])
	var ref_h = _reference_height()
	var kind = src.projectile_like(a, ref_h)
	var text = "Action %d: %d frames, %.2f seconds." % [cur_id, a.frames.size(), src.action_seconds(a, hold)]
	var roles = Builder.roles_of(mapping, cur_id)
	if not roles.empty():
		text += "\nAssigned: " + PoolStringArray(roles).join(", ")
	var blank_here = src.blank_count(a)
	if blank_here > 0:
		text += "\n%d of its %d frames are blank: their sprites could not be imported (see 'Import report...')." % [blank_here, a.frames.size()]
	if kind == "fly":
		text += "\nLooks like a projectile: it has attack boxes but no hurtbox, and small sprites."
	elif kind == "effect":
		text += "\nLooks like an effect (spark, spawn or impact): no boxes, small sprites."
	for h in src.hint_notes(cur_id):
		text += "\nCNS: " + h
	info_label.text = text

	var existing = Builder.attack_entry(mapping, cur_id)
	var manual = existing != null and existing.has("strike")
	var has_attack = not a.attack_frames.empty() or manual
	var assigned_parts = Builder.projectile_parts_of(mapping, cur_id)
	var hint_parts = src.hint_parts(cur_id)
	_setting = true
	if has_attack:
		var parts = Builder.attack_parts(src, a, existing)
		var ratio = src.attack_height_ratio(a, ref_h)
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
		antic_spin.value = int(existing["anticipation"]) if existing != null else Builder.default_anticipation(src, a, existing)
		var air = existing.get("air", null) if existing != null else null
		peak_spin.value = int(air["peak"]) if typeof(air) == TYPE_DICTIONARY else 0
		land_spin.value = int(air["land"]) if typeof(air) == TYPE_DICTIONARY else 0
		_update_jump_hint()
		var ch_now = str(existing.get("channel", "")) if existing != null else ""
		chan_opt.selected = 2 if ch_now == "range" else (1 if (ch_now == "loop" or (ch_now == "" and existing != null and existing.has("projectile"))) else 0)
		chan_row.visible = chan_opt.selected == 2
		for spin in [chan_from, chan_to]:
			spin.max_value = max(a.frames.size() - 1, 0)
		chan_from.value = int(existing.get("channel_from", 0)) if existing != null else 0
		chan_to.value = int(existing.get("channel_to", a.frames.size() - 1)) if existing != null else a.frames.size() - 1
		parts_label.text = "Startup %d frames, contact %d, recovery %d." % [n, parts["contact"].size(), parts["recovery"].size()]
		if n == 0:
			parts_label.text += " It hits on its first frame, so there is no wind-up to read (the anticipation frame can only be 0)."
	else:
		suggest_label.text = ""
		parts_label.text = "This action has no attack boxes. It can be a Pose, the Idle loop, the Defeated animation or a projectile part. To use it as an Attack, tick \"Mark the strike frames myself\" below and choose the frames."
	# the leap and strike controls, from the mapping (whatever the action)
	var air_now = existing.get("air", null) if existing != null else null
	var n_frames = max(a.frames.size(), 1)
	take_spin.max_value = n_frames
	apex_spin.max_value = n_frames
	strike_from.max_value = n_frames - 1
	strike_to.max_value = n_frames - 1
	take_check.pressed = typeof(air_now) == TYPE_DICTIONARY and (air_now.has("takeoff") or air_now.has("apex"))
	take_spin.value = int(air_now.get("takeoff", 0)) if typeof(air_now) == TYPE_DICTIONARY else 0
	apex_spin.value = int(air_now.get("apex", antic_spin.value)) if typeof(air_now) == TYPE_DICTIONARY else int(antic_spin.value)
	descend_check.pressed = typeof(air_now) == TYPE_DICTIONARY and bool(air_now.get("descend", false))
	strike_check.pressed = manual
	if manual:
		strike_from.value = int(existing["strike"][0])
		strike_to.value = int(existing["strike"][1])
	elif not a.attack_frames.empty():
		strike_from.value = int(a.attack_frames[0])
		strike_to.value = int(a.attack_frames[a.attack_frames.size() - 1])
	else:
		strike_from.value = int(n_frames / 2)
		strike_to.value = n_frames - 1
	if auto_role:
		if existing != null:
			role_opt.selected = 1
		elif not assigned_parts.empty():
			role_opt.selected = 4
		elif kind == "fly" or hint_parts.has("fly") or hint_parts.has("impact"):
			role_opt.selected = 4
		elif has_attack:
			role_opt.selected = 1
		# the projectile controls: the part it already is, else what the hints say
		if not assigned_parts.empty():
			proj_name_edit.text = assigned_parts[0][0]
			proj_part_opt.selected = Builder.PART_NAMES.find(assigned_parts[0][1])
		else:
			if proj_name_edit.text.strip_edges() == "":
				proj_name_edit.text = "p1"
			proj_part_opt.selected = 2 if (hint_parts.has("impact") and not hint_parts.has("fly") and kind != "fly") else 0
		var pj = mapping["projectiles"].get(proj_name_edit.text.strip_edges().to_lower(), null)
		if pj != null:
			proj_kind_opt.selected = 1 if str(pj.get("kind", "bullet")) == "beam" else 0
	if not has_attack and role_opt.selected == 1:
		role_opt.selected = 2
	aspeed_spin.value = float(mapping["speeds"].get(str(cur_id), 1.0))
	_setting = false
	_on_role(role_opt.selected)
	_update_leap_view()


func _on_role(i):
	atk_box.visible = (i == 1)
	pose_box.visible = (i == 2)
	stagger_box.visible = (i == 2 or i == 3 or i == 5)
	proj_box.visible = (i == 4)
	move_box.visible = (i == 5)
	variants_box.visible = (i == 2 or i == 5)
	range_box.visible = true
	_load_extras()
	_load_lift()
	_sync_end_opt()
	_update_pose_label()


func _on_slot(_i):
	if _setting:
		return
	_load_extras()
	_load_lift()
	_sync_end_opt()
	_update_pose_label()


func _on_move(_i):
	if _setting:
		return
	_load_extras()
	_load_lift()
	_sync_end_opt()
	_update_pose_label()


func _proj_name():
	return proj_name_edit.text.strip_edges().to_lower()


# the slot's default if it plays the action on screen, else the variant that does, else null
func _role_or_variant(slot):
	var d = Builder.role_of(mapping, slot)
	if d != null and str(d["action"]) == str(cur_id):
		return d
	for v in Builder.variants_of(mapping, slot):
		if str(v["action"]) == str(cur_id):
			return v
	return d


# the role (a dictionary) the controls on screen describe, if this action already has it; else null
func _current_role():
	var r = null
	match role_opt.selected:
		0:
			r = Builder.role_of(mapping, "idle")
		2:
			r = _role_or_variant(POSE_CHOICES[slot_opt.selected][1][0])
		3:
			r = Builder.role_of(mapping, "stagger")
		5:
			r = _role_or_variant(MOVE_CHOICES[move_opt.selected][1])
		4:
			var pj = mapping["projectiles"].get(_proj_name(), null)
			var part = Builder.PART_NAMES[proj_part_opt.selected]
			if pj != null and pj.has(part):
				r = pj[part]
	if r != null and str(r["action"]) == str(cur_id):
		return r
	return null


# fills the range, contact, projectile and ranged-attack controls from the mapping
func _load_extras():
	_fx_refresh()
	if cur_action == null:
		return
	_setting = true
	var ge = Builder.attack_entry(mapping, cur_id)
	ground_spin.value = int(ge.get("air_ground", -1)) if ge != null else -1
	var n = cur_action.frames.size()
	for sp in [from_spin, to_spin, cfrom_spin, cto_spin, fire_spin]:
		sp.min_value = 0
		sp.max_value = max(n - 1, 0)
	_refresh_proj_lists()
	from_spin.value = 0
	to_spin.value = max(n - 1, 0)
	cfrom_spin.value = 0
	cto_spin.value = 0
	contact_check.pressed = false
	var wide = false
	var r = _current_role()
	if r != null:
		var rng = Builder.role_range(src, r)
		from_spin.value = clamp(rng[0], 0, max(n - 1, 0))
		to_spin.value = clamp(rng[1], 0, max(n - 1, 0))
		if role_opt.selected == 2:
			wide = rng[1] != rng[0]
		else:
			wide = not (rng[0] == 0 and rng[1] == n - 1)
		if r.has("contact") and typeof(r["contact"]) == TYPE_ARRAY and r["contact"].size() == 2:
			contact_check.pressed = true
			cfrom_spin.value = clamp(int(r["contact"][0]), 0, max(n - 1, 0))
			cto_spin.value = clamp(int(r["contact"][1]), 0, max(n - 1, 0))
	range_check.pressed = wide
	# a ranged attack's settings
	pending_muzzle = null
	atk_style_opt.selected = 0
	var e = Builder.attack_entry(mapping, cur_id)
	fire_spin.value = Builder.default_fire_frame(src, cur_action, e) if (not cur_action.attack_frames.empty() or (e != null and e.has("strike"))) else 0
	if e != null and str(e.get("style", "melee")) == "ranged":
		atk_style_opt.selected = 1
		for i in range(atk_proj_opt.get_item_count()):
			if atk_proj_opt.get_item_text(i) == str(e.get("projectile", "")):
				atk_proj_opt.selected = i
		fire_spin.value = clamp(int(e.get("fire_frame", fire_spin.value)), 0, max(n - 1, 0))
		var mz = e.get("muzzle", null)
		if typeof(mz) == TYPE_ARRAY and mz.size() == 2:
			pending_muzzle = Vector2(float(mz[0]), float(mz[1]))
	atk_name_edit.text = Builder.attack_name(mapping, cur_id) if Builder.attack_entry(mapping, cur_id) != null else Builder.free_attack_name(mapping, Builder.DIRS[dir_opt.selected])
	variant_name_edit.text = ""
	var vs_now = _variant_slots()
	variant_name_edit.placeholder_text = ("e.g. kick (otherwise %s)" % Builder.auto_variant_name(mapping, vs_now[0])) if not vs_now.empty() else ""
	range_hint.text = [
		"Off: the whole action loops as the idle. On: only the frames below.",
		"",
		"Off: the one frame showing in the preview is the pose. On: the frames below play as an animation (the player's parry or dodge, or the hit reaction).",
		"Off: the whole action. On: only the frames below.",
		"Off: the whole action. On: only the frames below.",
		"Off: the whole action loops. On: only the frames below.",
	][role_opt.selected]
	var hint = ""
	if role_opt.selected == 4:
		for g in src.projectile_groups():
			if g["fly"] == cur_id:
				hint = "The state files say this is a projectile's flight" + ((" and its impact is action %d." % g["impact"]) if g["impact"] != null else ".")
		if hint == "" and not src.hint_notes(cur_id).empty():
			hint = "The state files mention it: " + src.hint_notes(cur_id)[0] + "."
	proj_hint_label.text = hint
	_setting = false
	_update_extras()


func _refresh_proj_lists():
	var keep = ""
	if atk_proj_opt.get_item_count() > 0 and atk_proj_opt.selected >= 0:
		keep = atk_proj_opt.get_item_text(atk_proj_opt.selected)
	atk_proj_opt.clear()
	proj_existing_opt.clear()
	var ids = Builder.projectile_ids(mapping)
	for pid in ids:
		atk_proj_opt.add_item(pid)
		proj_existing_opt.add_item(pid)
	if ids.empty():
		atk_proj_opt.add_item("(none yet)")
		proj_existing_opt.add_item("(none yet)")
	else:
		for i in range(ids.size()):
			if ids[i] == keep:
				atk_proj_opt.selected = i


# which of the extra controls show, and the texts that depend on them
func _update_extras():
	_refresh_variants()
	_update_attack_order()
	ranged_box.visible = atk_style_opt.selected == 1
	range_rows.visible = range_check.pressed
	contact_box.visible = role_opt.selected == 2 and range_check.pressed
	contact_rows.visible = contact_check.pressed
	if pending_muzzle == null:
		muzzle_label.text = "Spawn point: not set. Click in the preview where the projectile comes out."
	else:
		muzzle_label.text = "Spawn point: x %d, y %d (px from the feet, up is negative). Click the preview to move it." % [int(pending_muzzle.x), int(pending_muzzle.y)]
	overlay.update()
	_update_pose_label()


# "When the animation ends" shows what the action on screen already does in this slot, else the usual: a movement loops, the rest hold
func _sync_end_opt():
	var cr = _current_role()
	if cr != null:
		end_opt.selected = 1 if str(cr.get("end", "hold")) == "loop" else 0
	else:
		end_opt.selected = 1 if role_opt.selected == 5 else 0


# the slots the variant list and its buttons work on: the pose group chosen, or the movement slot chosen
func _variant_slots():
	match role_opt.selected:
		2:
			return POSE_CHOICES[slot_opt.selected][1]
		5:
			return [MOVE_CHOICES[move_opt.selected][1]]
	return []


# the slot's animations: the default first, then the variants
func _refresh_variants():
	variants_list.clear()
	var slots = _variant_slots()
	if slots.empty():
		return
	var slot = slots[0]
	var r = Builder.role_of(mapping, slot)
	if r == null:
		variants_list.add_item("(nothing assigned to %s yet: the next animation you assign becomes its default)" % slot)
		variants_list.set_item_metadata(0, null)
		return
	variants_list.add_item("1  default:  " + _role_text(r))
	variants_list.set_item_metadata(0, "")
	var n = 2
	for v in Builder.variants_of(mapping, slot):
		variants_list.add_item("%d  %s:  %s" % [n, v["name"], _role_text(v)])
		variants_list.set_item_metadata(variants_list.get_item_count() - 1, str(v["name"]))
		n += 1


func _role_text(r):
	var to_i = int(r.get("to", -1))
	return "action %s, frames %d to %s" % [r["action"], int(r.get("from", 0)), "the end" if to_i < 0 else str(to_i)]


func _update_attack_order():
	var dir = Builder.DIRS[dir_opt.selected]
	var names = []
	for e in Builder.attacks_of_dir(mapping, dir):
		names.append(str(e["name"]) + (" (default)" if names.empty() else ""))
	if names.empty():
		atk_order_label.text = "No %s attack yet." % dir
	else:
		atk_order_label.text = "%s attacks, default first: %s" % [dir.capitalize(), PoolStringArray(names).join(", ")]


func _on_attack_name(_t):
	pass


func _on_variant_toggled(_on):
	if _setting:
		return
	_update_extras()


func _selected_variant():
	var sel = variants_list.get_selected_items()
	if sel.empty():
		return null
	return variants_list.get_item_metadata(sel[0])


func _on_variant_default():
	var name = _selected_variant()
	if name == null or name == "":
		_status("Select one of the variants (not the default) first.", false)
		return
	for s_ in _variant_slots():
		Builder.make_variant_default(mapping, s_, name)
	_changed()
	_status("'%s' is now the default for %s." % [name, PoolStringArray(_variant_slots()).join(", ")])


func _on_variant_remove():
	var name = _selected_variant()
	if name == null:
		_status("Select the animation to remove first.", false)
		return
	var slots = _variant_slots()
	var promoted = ""
	if name == "" and not slots.empty():
		var vs = Builder.variants_of(mapping, slots[0])
		if not vs.empty():
			promoted = str(vs[0]["name"])
	for s_ in slots:
		Builder.remove_animation(mapping, s_, name)
	_changed()
	if name != "":
		_status("Animation '%s' removed from %s." % [name, PoolStringArray(slots).join(", ")])
	elif promoted != "":
		_status("The default was removed: '%s' is the new default for %s." % [promoted, PoolStringArray(slots).join(", ")])
	else:
		_status("Removed the animation of %s." % PoolStringArray(slots).join(", "))


func _on_make_default_attack():
	if cur_action == null or Builder.attack_entry(mapping, cur_id) == null:
		_status("Assign this action as an attack first.", false)
		return
	Builder.make_default_attack(mapping, cur_id)
	_changed()
	_status("'%s' is now the default %s attack." % [Builder.attack_name(mapping, cur_id), Builder.attack_entry(mapping, cur_id)["dir"]])


func _on_range_toggled(_on):
	if _setting:
		return
	_update_extras()


func _on_range_changed(_v):
	if _setting:
		return
	_update_pose_label()
	preview.update()
	_show_frame(int(scrub.value))


func _on_from_here():
	from_spin.value = scrub.value


func _on_to_here():
	to_spin.value = scrub.value


func _on_cfrom_here():
	cfrom_spin.value = scrub.value


func _on_cto_here():
	cto_spin.value = scrub.value


func _on_fire_here():
	fire_spin.value = scrub.value


func _on_proj_name(_t):
	if _setting:
		return
	var pj = mapping["projectiles"].get(_proj_name(), null)
	if pj != null:
		_setting = true
		proj_kind_opt.selected = 1 if str(pj.get("kind", "bullet")) == "beam" else 0
		_setting = false
	_load_extras()


func _on_proj_part(_i):
	if _setting:
		return
	_load_extras()


func _on_proj_existing(i):
	if _setting or Builder.projectile_ids(mapping).empty():
		return
	proj_name_edit.text = proj_existing_opt.get_item_text(i)
	_on_proj_name(proj_name_edit.text)


func _on_proj_pieces():
	var pid = _proj_name()
	if not Builder.valid_projectile_id(pid):
		_status("A projectile's name may only use a-z, 0-9 and _ (and cannot be empty).", false)
		return
	if piece_editor == null:
		piece_editor = load("res://piece_editor.gd").new()
		add_child(piece_editor)
	if not mapping["projectiles"].has(pid):
		Builder.set_projectile(mapping, pid)
	piece_editor.open_for(self, pid)


func _on_temper(i):
	if i == 0:
		mapping.erase("temperament")
	else:
		mapping["temperament"] = TEMPERAMENTS[i]
	_changed()


# the selected attack's animation is also added to the parry list of its direction
func _on_attack_as_parry():
	var e = Builder.attack_entry(mapping, cur_id)
	if e == null:
		_status("Assign this action as an attack first (the Assign button), then add it to the parries.", false)
		return
	var slot = "strike_" + str(e["dir"])
	var res = Builder.assign_animation(mapping, slot, e["action"], 0, -1, "hold", "", e.get("strike", null))
	if res.problem != "":
		_status(res.problem, false)
		return
	match res.kind:
		"default":
			_status("Action %d is now your %s parry, and still an attack." % [cur_id, e["dir"]])
		"variant":
			_status("Added to your %s parries as '%s', and still an attack. It plays when a note's Response names it." % [e["dir"], res.name])
		_:
			_status("Action %d is already in your %s parries." % [cur_id, e["dir"]])
	_changed()


# every attack's animation also becomes your parry for its direction (the first is the default, the rest are variants)
func _on_attacks_as_parries():
	var n = 0
	var bad = []
	for e in mapping["attacks"]:
		var res = Builder.assign_animation(mapping, "strike_" + str(e["dir"]), e["action"], 0, -1, "hold", "", e.get("strike", null))
		if res.problem == "":
			n += 1
		else:
			bad.append("action %s: %s" % [str(e["action"]), res.problem])
	if mapping["attacks"].empty():
		_status("There are no directional attacks yet.", false)
		return
	_status("%d attack(s) set as parry animations.%s" % [n, "" if bad.empty() else " Skipped: " + PoolStringArray(bad).join("; ")], bad.empty())
	_changed()


# removes the projectile named in the box; attacks that fired it go back to melee (the animations themselves stay)
func _on_proj_delete():
	var pid = _proj_name()
	if not mapping["projectiles"].has(pid):
		_status("There is no projectile called '%s'." % pid, false)
		return
	var users = 0
	for e in mapping["attacks"]:
		if str(e.get("projectile", "")) == pid:
			users += 1
	Builder.remove_projectile(mapping, pid)
	_status("Projectile '%s' deleted. %d attack(s) that fired it are melee again." % [pid, users])
	_changed()


# the name of the projectile chosen for the attack on screen, or "" when there is none
func _attack_projectile():
	if atk_proj_opt.get_item_count() == 0 or atk_proj_opt.selected < 0:
		return ""
	var t = atk_proj_opt.get_item_text(atk_proj_opt.selected)
	return t if mapping["projectiles"].has(t) else ""


# the style / projectile / fire frame of the attack on screen changed; an attack that is already
# assigned is updated and saved at once, a new one when Assign is pressed
func _on_ranged_changed(_v):
	if _setting or cur_action == null:
		return
	var e = Builder.attack_entry(mapping, cur_id)
	if e != null:
		if atk_style_opt.selected == 1 and _attack_projectile() != "":
			Builder.set_attack_ranged(mapping, cur_id, _attack_projectile(), int(fire_spin.value), pending_muzzle)
		elif atk_style_opt.selected == 0:
			Builder.set_attack_melee(mapping, cur_id)
		_save_mapping()
		_refresh_list()
		_refresh_check()
	_update_extras()
	_show_frame(int(scrub.value))


# the spawn point is set by clicking the preview, while an attack is on screen and set to Ranged
func _on_preview_input(ev):
	if not (ev is InputEventMouseButton) or not ev.pressed or ev.button_index != BUTTON_LEFT:
		return
	if cur_action != null and role_opt.selected == 1 and fx_place != null and fx_place.pressed and fx_place.is_visible_in_tree():
		var feet = Vector2(preview.rect_size.x * 0.5, preview.rect_size.y * 0.8)
		var spot = ((ev.position - feet) / preview.zoom).round()
		fx_spins["x"].value = spot.x
		fx_spins["y"].value = spot.y
		overlay.update()
		return
	if cur_action == null or role_opt.selected != 1 or atk_style_opt.selected != 1:
		return
	var origin = Vector2(preview.rect_size.x * 0.5, preview.rect_size.y * 0.8)   # where Preview draws the feet
	pending_muzzle = ((ev.position - origin) / preview.zoom).round()
	_on_ranged_changed(0)


func _draw_overlay():
	if cur_action != null and role_opt.selected == 1 and fx_list != null and fx_list.is_visible_in_tree():
		var feet = Vector2(preview.rect_size.x * 0.5, preview.rect_size.y * 0.8)
		var spots = [[Vector2(fx_spins["x"].value, fx_spins["y"].value), int(fx_spins["at"].value), Color(1.0, 0.8, 0.2)]]
		var entry = _fx_entry()
		if entry != null:
			for ef in entry.get("effects", []):
				spots.append([Vector2(float(ef["x"]), float(ef["y"])), int(ef["at"]), Color(1.0, 0.45, 0.8)])
		for item in spots:
			var at_px = feet + item[0] * preview.zoom
			var c = item[2]
			c.a = 1.0 if int(scrub.value) >= item[1] else 0.35
			overlay.draw_arc(at_px, 9.0, 0.0, TAU, 20, c, 2.0, true)
			overlay.draw_line(at_px - Vector2(5, 0), at_px + Vector2(5, 0), c, 2)
			overlay.draw_line(at_px - Vector2(0, 5), at_px + Vector2(0, 5), c, 2)
	if pending_muzzle == null or cur_action == null or role_opt.selected != 1 or atk_style_opt.selected != 1:
		return
	var origin = Vector2(preview.rect_size.x * 0.5, preview.rect_size.y * 0.8)
	var p = origin + pending_muzzle * preview.zoom
	var bright = int(scrub.value) == int(fire_spin.value)
	var col = Color(0.3, 1.0, 0.4, 1.0 if bright else 0.4)
	overlay.draw_circle(p, 5, Color(col.r, col.g, col.b, col.a * 0.35))
	overlay.draw_line(p - Vector2(10, 0), p + Vector2(10, 0), col, 2)
	overlay.draw_line(p - Vector2(0, 10), p + Vector2(0, 10), col, 2)


# the role dictionary the Pose controls describe (a range, with its contact mark if there is one)
func _pose_role_dict():
	var r = {"action": str(cur_id), "from": int(from_spin.value), "to": int(to_spin.value), "end": "hold"}
	if contact_check.pressed:
		r["contact"] = [int(cfrom_spin.value), int(cto_spin.value)]
	return r


func _update_pose_label():
	if cur_action == null:
		return
	if role_opt.selected == 2 and range_check.pressed:
		var r = _pose_role_dict()
		var probs = Builder._role_problems(src, "Range", r, true)
		if not probs.empty():
			pose_label.text = probs[0]
			return
		var parts = Builder.role_parts(src, r)
		var how = {"clsn1": "from its attack boxes", "marked": "as marked", "default": "no attack box, so the first frame counts as the contact"}[parts["source"]]
		pose_label.text = "Plays frames %d to %d of action %d: startup %d, contact %d, recovery %d (%s)." % [r["from"], r["to"],
				cur_id, parts["startup"].size(), parts["contact"].size(), parts["recovery"].size(), how]
	else:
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
	var strike_e = _strike_entry()
	if not cur_action.attack_frames.empty() or strike_e != null:
		var parts = Builder.attack_parts(src, cur_action, strike_e)
		if parts["startup"].has(i):
			phase = "   startup"
		elif parts["contact"].has(i):
			phase = "   ATTACK"
		else:
			phase = "   recovery"
	if role_opt.selected == 1 and atk_style_opt.selected == 1 and i == int(fire_spin.value):
		phase += "   FIRE"
	if range_check.pressed and i >= int(from_spin.value) and i <= int(to_spin.value):
		phase += "   [in range]"
	var ticks = "hold" if int(fr.ticks) < 0 else "%d ticks" % int(fr.ticks)
	frame_label.text = "frame %d of %d   %s%s" % [i, cur_action.frames.size() - 1, ticks, phase]
	overlay.update()
	_update_pose_label()
	_update_leap_view()


func _process(delta):
	if not playing or cur_action == null or cur_action.frames.empty():
		return
	play_t += delta * Builder.speed_of(mapping, cur_id)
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


func _on_aspeed(v):
	if _setting or cur_action == null:
		return
	Builder.set_speed(mapping, cur_id, float(v))
	_save_mapping()
	_refresh_check()


func _on_zoom(v):
	preview.zoom = v
	preview.update()
	overlay.update()
	_update_lift_preview()               # the jump view fits itself to the space: keep that after a change of zoom


func _on_boxes(on):
	preview.show_boxes = on
	preview.update()


# ---- assigning roles -------------------------------------------------------------------------------

func _on_assign():
	if cur_action == null:
		return
	var ranged = range_check.pressed
	var from_i = int(from_spin.value)
	var to_i = int(to_spin.value)
	if ranged and from_i > to_i:
		_status("The range starts after it ends (from frame %d, to frame %d)." % [from_i, to_i], false)
		return
	var where = (" (frames %d to %d)" % [from_i, to_i]) if ranged else ""
	match role_opt.selected:
		0:
			if ranged:
				Builder.set_role(mapping, "idle", cur_id, from_i, to_i, "loop")
			else:
				Builder.set_idle(mapping, cur_id)
			_apply_lift(["idle"], from_i if ranged else 0, to_i if ranged else -1)
			_status("Action %d%s is now the idle loop." % [cur_id, where])
		1:
			var manual = strike_check.pressed
			var sk_from = int(strike_from.value)
			var sk_to = int(strike_to.value)
			if manual and sk_from > sk_to:
				_status("The strike starts after it ends (frame %d to %d)." % [sk_from, sk_to], false)
				return
			if ranged and not (from_i == 0 and to_i >= cur_action.frames.size() - 1):
				if cur_action.get("virtual", false):
					_status("A sequence cannot be cut to a range: change its own steps in the Sequences window.", false)
					return
				# the clip's frames are numbered from 0: the strike frames chosen on the whole action move with them.
				# Checked BEFORE the clip is made, so a refusal leaves nothing behind
				var n_clip = min(to_i, cur_action.frames.size() - 1) - from_i + 1
				sk_from = max(sk_from - from_i, 0)
				sk_to = sk_to - from_i
				if manual and (sk_to < 0 or sk_from > n_clip - 1):
					_status("The strike frames you marked are outside the range you chose.", false)
					return
				sk_to = min(sk_to, n_clip - 1)
				var clip = _make_clip(cur_id, from_i, to_i)               # the frames chosen become a one-clip sequence
				cur_id = Builder.sequence_id(mapping, clip)
				cur_action = src.action(cur_id)
				where = " (frames %d to %d, kept as the sequence '%s')" % [from_i, to_i, clip]
			if cur_action.attack_frames.empty() and not manual:
				_status("Action %d has no attack boxes. Tick \"Mark the strike frames myself\" to use it as an attack, or use it as a Pose." % cur_id, false)
				return
			var nm = atk_name_edit.text.strip_edges().to_lower()
			if nm != "":
				if not Builder.valid_name(nm):
					_status("An attack's name may only use a-z, 0-9 and _.", false)
					return
				if Builder.attack_name_taken(mapping, nm, cur_id):
					_status("Another attack is already called '%s'." % nm, false)
					return
			Builder.set_attack(mapping, cur_id, Builder.DIRS[dir_opt.selected], int(antic_spin.value), nm)
			if manual:
				Builder.set_attack_strike(mapping, cur_id, sk_from, sk_to)
			else:
				Builder.clear_attack_strike(mapping, cur_id)
			Builder.set_attack_air(mapping, cur_id, peak_spin.value, land_spin.value,
				int(take_spin.value) if take_check.pressed else -1, int(apex_spin.value) if take_check.pressed else -1, descend_check.pressed)
			Builder.set_attack_channel(mapping, cur_id, ["hold", "loop", "range"][chan_opt.selected])
			var ce = Builder.attack_entry(mapping, cur_id)
			if ce != null and chan_opt.selected == 2:
				ce["channel_from"] = int(chan_from.value)
				ce["channel_to"] = int(max(chan_to.value, chan_from.value))
			var msg = "Action %d is now a %s attack." % [cur_id, Builder.DIRS[dir_opt.selected]]
			if atk_style_opt.selected == 1 and _attack_projectile() != "":
				Builder.set_attack_ranged(mapping, cur_id, _attack_projectile(), int(fire_spin.value), pending_muzzle)
				msg = "Action %d is now a ranged %s attack that fires %s at frame %d." % [cur_id, Builder.DIRS[dir_opt.selected], _attack_projectile(), int(fire_spin.value)]
				if pending_muzzle == null:
					msg += " It still needs a spawn point: click in the preview."
			elif atk_style_opt.selected == 1:
				Builder.set_attack_melee(mapping, cur_id)
				msg += " It is melee for now: make a projectile first (Projectile part), then choose it here."
			else:
				Builder.set_attack_melee(mapping, cur_id)
			_status(msg)
		2:
			var slots = POSE_CHOICES[slot_opt.selected][1]
			var vf = from_i if ranged else int(scrub.value)
			var vt = to_i if ranged else int(scrub.value)
			var contact = [int(cfrom_spin.value), int(cto_spin.value)] if (ranged and contact_check.pressed) else null
			if not _assign_slots(slots, vf, vt, "loop" if end_opt.selected == 1 else "hold", contact):
				return
			_apply_lift(slots, vf, vt)
		3:
			var end = "loop" if end_opt.selected == 1 else "hold"
			if ranged:
				Builder.set_role(mapping, "stagger", cur_id, from_i, to_i, end)
			else:
				Builder.set_stagger(mapping, cur_id, end)
			_apply_lift(["stagger"], from_i if ranged else 0, to_i if ranged else -1)
			_status("Action %d%s is now the defeated animation (%s)." % [cur_id, where, "loops" if end == "loop" else "holds its last frame"])
		5:
			if not _assign_slots([MOVE_CHOICES[move_opt.selected][1]], from_i if ranged else 0, to_i if ranged else -1, "loop" if end_opt.selected == 1 else "hold", null):
				return
			_apply_lift([MOVE_CHOICES[move_opt.selected][1]], from_i if ranged else 0, to_i if ranged else -1)
		4:
			var pid = _proj_name()
			if not Builder.valid_projectile_id(pid):
				_status("A projectile's name may only use a-z, 0-9 and _ (and cannot be empty).", false)
				return
			var part = Builder.PART_NAMES[proj_part_opt.selected]
			Builder.set_projectile(mapping, pid, "beam" if proj_kind_opt.selected == 1 else "bullet")
			if ranged:
				Builder.set_projectile_part(mapping, pid, part, cur_id, from_i, to_i)
			else:
				Builder.set_projectile_part(mapping, pid, part, cur_id)
			_status("Action %d%s is now the %s of projectile '%s'." % [cur_id, where, part, pid])
	_changed()


# moves the children from..to of `parent` under a button that shows and hides them (hidden to begin with)
func _fold(parent, from_i, to_i, title):
	var nodes = []
	for i in range(from_i, to_i):
		nodes.append(parent.get_child(i))
	var body = VBoxContainer.new()
	body.visible = false
	var head = Button.new()
	head.text = "+ " + title
	head.align = Button.ALIGN_LEFT
	head.connect("pressed", self, "_on_fold", [head, body, title])
	parent.add_child(head)
	parent.move_child(head, from_i)
	parent.add_child(body)
	parent.move_child(body, from_i + 1)
	for n in nodes:
		parent.remove_child(n)
		body.add_child(n)


func _on_fold(head, body, title):
	body.visible = not body.visible
	head.text = ("- " if body.visible else "+ ") + title


# the slots the Assign button would fill now, for the height controls
func _lift_slots():
	match role_opt.selected:
		0:
			return ["idle"]
		2:
			return POSE_CHOICES[slot_opt.selected][1]
		3:
			return ["stagger"]
		5:
			return [MOVE_CHOICES[move_opt.selected][1]]
	return []


# shows the jump already saved for this action in the chosen slot (no height, and a usual shape ready, when none)
func _load_lift():
	if lift_box == null:
		return
	var slots = _lift_slots()
	lift_box.visible = not slots.empty()
	var found = null
	for s_ in slots:
		for r in [Builder.role_of(mapping, s_)] + Array(Builder.variants_of(mapping, s_)):
			if found == null and r != null and str(r["action"]) == str(cur_id) and r.has("lift"):
				found = r
	var last = max((cur_action.frames.size() - 1) if cur_action != null else 0, 0)
	var v = {"lift": 0, "lift_take": 0, "lift_apex": int(last * 0.4), "lift_from": int(ceil(last * 0.7)), "lift_land": 0, "lift_ground": -1}
	var down = true
	if found != null:
		for k in v:
			v[k] = found.get(k, v[k])
		down = bool(found.get("lift_down", true))
		if not found.has("lift_take") and str(found.get("lift_shape", "jump")) == "held":
			v = {"lift": found.lift, "lift_take": 0, "lift_apex": 0, "lift_from": last + 1, "lift_land": found.lift, "lift_ground": -1}
			down = false
	_setting_lift = true
	for k in v:
		lift_spins[k].value = float(v[k])
	lift_down.pressed = down
	_setting_lift = false
	_update_lift_preview()


func _lift_values():
	var out = {}
	for k in lift_spins:
		out[k] = int(lift_spins[k].value)
	out["lift_down"] = lift_down.pressed
	return out


func _apply_lift(slots, vf, vt):
	for s_ in slots:
		Builder.set_lift(mapping, s_, cur_id, vf, vt, _lift_values())


func _on_lift_changed(_v = null):
	if not _setting_lift:
		_update_lift_preview()


func _on_lift_own():
	var js = src.jump_stats() if src != null else {}
	if js.empty():
		_status("No jump constants were found in this fighter's .cns: type a height instead.", false)
		return
	lift_spins["lift"].value = int(round(js["peak"]))


func _on_lift_preview_toggled(_on):
	_update_lift_preview()


func _on_lift_remove():
	_setting_lift = true
	lift_spins["lift"].value = 0
	lift_spins["lift_land"].value = 0
	_setting_lift = false
	_update_lift_preview()


func _on_lift_float():
	_setting_lift = true
	if lift_spins["lift"].value <= 0:
		lift_spins["lift"].value = 80
	lift_spins["lift_take"].value = 0
	lift_spins["lift_apex"].value = 0
	lift_spins["lift_from"].value = (cur_action.frames.size()) if cur_action != null else 1
	lift_spins["lift_land"].value = lift_spins["lift"].value
	lift_down.pressed = false
	_setting_lift = false
	_update_lift_preview()


# the jump of a pose or movement slot: in its own filmstrip, and the big preview raised to the current frame's height
func _update_slot_jump():
	if lift_view == null or lift_box == null or not lift_box.visible or cur_action == null or src == null:
		return false
	lift_view.visible = lift_preview_check.pressed
	if not lift_preview_check.pressed:
		return false                              # the ordinary preview takes over again
	var v = _lift_values()
	var n = cur_action.frames.size()
	var last = n - 1
	if range_check != null and range_check.pressed:
		last = int(min(last, to_spin.value))
	var heights = []
	for i in range(n):
		heights.append(Builder.jump_height(v, float(i), float(last)))
	var from = int(clamp(v.lift_from, 0, n))
	var rise = []
	var land = []
	for i in range(n):
		(rise if i < from else land).append(i)
	lift_view.profile = heights
	lift_view.set_data(src, cur_action, {"startup": rise, "contact": [], "recovery": land},
		{"peak": v.lift, "land": v.lift_land, "takeoff": v.lift_take, "apex": v.lift_apex}, v.lift_apex,
		_reference_height(), 0.0, 0.0, 0.0, float(mapping.get("scale", 1.0)), int(scrub.value))
	if (v.lift <= 0 and v.lift_land <= 0) or preview == null:
		return false
	var track = []
	for i in range(n):
		track.append({"i": i, "h": heights[i], "color": Color(0.45, 0.75, 1.0) if i < from else Color(0.5, 0.9, 0.55)})
	var own_h = max(_reference_height(), 1.0)
	var top = max(v.lift, v.lift_land)
	var fit = preview.fit_zoom(top + own_h * 1.1)
	if fit < zoom_slider.value:
		preview.zoom = fit
		_lift_zoom_on = true
	preview.set_lift(true, heights[int(clamp(scrub.value, 0, n - 1))], null, own_h,
		[{"h": float(top), "color": Color(1.0, 0.85, 0.3), "text": "peak %d px" % top}], track, int(scrub.value))
	overlay.update()
	return true


# Gives every slot of the group this animation (frames vf to vt of the action on screen): a default when the slot has none, otherwise a
# variant by itself (see Builder.assign_animation). One name is used for the whole group so a chart can ask for it. false when refused.
func _assign_slots(slots, vf, vt, end, contact):
	var name = variant_name_edit.text.strip_edges().to_lower()
	if name != "" and (not Builder.valid_name(name) or name == "default"):
		_status("A name may only use a-z, 0-9 and _, and cannot be 'default'.", false)
		return false
	if name == "":
		var n = 2
		for s_ in slots:
			n = max(n, Builder.variants_of(mapping, s_).size() + 2)
		var clash = true
		while clash:
			clash = false
			for s_ in slots:
				for v in Builder.variants_of(mapping, s_):
					if str(v["name"]) == "v%d" % n:
						clash = true
			if clash:
				n += 1
		name = "v%d" % n
	var defaults = []
	var variants = []
	var updated = []
	for s_ in slots:
		var res = Builder.assign_animation(mapping, s_, cur_id, vf, vt, end, name, contact)
		if res["problem"] != "":
			_status(res["problem"], false)
			_changed()
			return false
		match res["kind"]:
			"variant":
				variants.append(s_)
			"updated":
				updated.append(s_)
			_:
				defaults.append(s_)
	var what = "frames %d to %d of action %d" % [vf, vt, cur_id] if vt != vf else "frame %d of action %d" % [vf, cur_id]
	if vt < 0:
		what = "action %d" % cur_id
	var parts = []
	if not defaults.empty():
		parts.append("is now the default for " + PoolStringArray(defaults).join(", "))
	if not variants.empty():
		parts.append("was added as the variant '%s' of %s (the first one stays the default)" % [name, PoolStringArray(variants).join(", ")])
	if not updated.empty():
		parts.append("was already used by " + PoolStringArray(updated).join(", ") + ": updated")
	_status("%s %s." % [what.capitalize(), PoolStringArray(parts).join("; ")])
	return true


# a one-clip sequence holding frames from_i to to_i of an action; the same range gives the same sequence again
func _make_clip(aid, from_i, to_i):
	var name = "clip_%d_%d_%d" % [aid, from_i, to_i]
	if not mapping["sequences"].has(name):
		Builder.add_sequence(mapping, name)
		Builder.add_step(mapping, name, aid, from_i, to_i, 1.0)
		src.apply_sequences(mapping["sequences"])
	return name


func _on_clear():
	if cur_action == null:
		return
	Builder.clear_action(mapping, cur_id)
	_status("Removed every role from action %d." % cur_id)
	_changed()


# the sequence window changed the mapping's sequences: rebuild them as actions and refresh everything
func sequences_changed():
	src.apply_sequences(mapping["sequences"])
	if src.action(cur_id) == null:
		var ids = src.action_ids()
		if not ids.empty():
			_select_action(ids[0])
	else:
		# the action may be shorter now (a step was removed while it was playing): keep the preview inside it
		cur_action = src.action(cur_id)
		var n = cur_action.frames.size()
		_setting = true
		scrub.max_value = max(n - 1, 0)
		scrub.value = min(scrub.value, max(n - 1, 0))
		_setting = false
		play_t = _frame_start(int(scrub.value)) if n > 0 else 0.0
		_show_frame(int(scrub.value))
	_changed()


# select an action in the list and in the preview (used by the sequence window)
func show_action(id):
	if src == null or src.action(id) == null:
		return
	_select_action(id)
	for i in range(list.get_item_count()):
		if int(list.get_item_metadata(i)) == int(id):
			list.select(i)
			list.ensure_current_is_visible()


func _on_sequences():
	if src == null:
		_status("Load a fighter first.", false)
		return
	if seq_editor == null or not is_instance_valid(seq_editor):
		seq_editor = load("res://sequence_editor.gd").new()
		add_child(seq_editor)
		seq_editor.setup(self)
	else:
		seq_editor.show()
		seq_editor.refresh()


# the combo preview: chain moves together and watch how they flow (combo_preview.gd)
func _on_combos():
	if src == null:
		_status("Load a fighter first.", false)
		return
	if combo_win == null or not is_instance_valid(combo_win):
		combo_win = load("res://combo_preview.gd").new()
		add_child(combo_win)
		combo_win.setup(self)
	else:
		combo_win.refresh()
	combo_win.popup()


func _changed():
	_save_mapping()
	if seq_editor != null and is_instance_valid(seq_editor):
		seq_editor.refresh()
	if combo_win != null and is_instance_valid(combo_win):
		combo_win.refresh()
	_refresh_list()
	_update_info(false)
	_refresh_check()


# ---- settings and the checklist --------------------------------------------------------------------

func _sync_settings():
	_setting = true
	use_opt.selected = ["enemy", "player", "both"].find(str(mapping.get("use", "enemy")))
	if use_opt.selected < 0:
		use_opt.selected = 0
	scale_spin.value = float(mapping.get("scale", 2))
	resize_opt.selected = max(Builder.FILTERS.find(str(mapping.get("filter", "auto"))), 0)
	speed_spin.value = float(mapping.get("speed", 1.0))
	hold_spin.value = float(mapping.get("hold_seconds", 0.2))
	var dd = mapping.get("dodge", {})
	temper_opt.selected = int(max(TEMPERAMENTS.find(str(mapping.get("temperament", ""))), 0))
	dodge_mode_opt.selected = 1 if (typeof(dd) == TYPE_DICTIONARY and str(dd.get("mode", "")) == "move") else 0
	dodge_dist_spin.value = float(dd.get("distance", 0)) if typeof(dd) == TYPE_DICTIONARY else 0
	dodge_hop_spin.value = float(dd.get("hop", 0)) if typeof(dd) == TYPE_DICTIONARY else 0
	_setting = false


func _on_settings(_v):
	if _setting or src == null:
		return
	mapping["use"] = ["enemy", "player", "both"][use_opt.selected]
	mapping["scale"] = _whole_if_whole(scale_spin.value)
	mapping["filter"] = Builder.FILTERS[resize_opt.selected]
	mapping["speed"] = float(speed_spin.value)
	mapping["hold_seconds"] = float(hold_spin.value)
	if dodge_mode_opt.selected == 1 or dodge_dist_spin.value > 0 or dodge_hop_spin.value > 0:
		Builder.set_dodge(mapping, "move" if dodge_mode_opt.selected == 1 else "move_anim", dodge_dist_spin.value, dodge_hop_spin.value)
	else:
		mapping.erase("dodge")
	_save_mapping()
	_refresh_check()


# 2.0 -> 2, 0.5 stays 0.5 (so a whole-number scale is saved as one)
func _whole_if_whole(v):
	v = stepify(float(v), 0.001)
	return int(v) if v == float(int(v)) else v


func _update_size_label():
	var h = Builder.measure_height(src, mapping)
	var sc = float(mapping.get("scale", 1))
	var text = ""
	if h > 0.0:
		text = "Standing height: %d px in the sprites, about %d px in the game at this scale." % [int(round(h)), int(round(h * sc))]
	else:
		text = "Standing height: unknown (choose the idle loop first)."
	var ds = src.def_size()
	if ds["found"]:
		var bits = []
		if ds["localcoord"] != null:
			bits.append("localcoord %dx%d" % [int(ds["localcoord"].x), int(ds["localcoord"].y)])
		bits.append("xscale %s" % str(ds["xscale"]))
		text += "\nThe .def says %s, so it asks for a scale of about %s." % [PoolStringArray(bits).join(", "), str(Builder.suggested_scale(src))]
	else:
		text += "\nNo size information from the .def yet (use 'Scan .def for projectile hints...' to read it)."
	size_label.text = text


func _on_use_def_scale():
	if src == null:
		return
	mapping["scale"] = _whole_if_whole(Builder.suggested_scale(src))
	_sync_settings()
	_changed()
	_status("Scale set to %s, what the .def asks for." % str(mapping["scale"]))


# makes the fighter stand fit_spin px tall in the game
func _on_fit():
	if src == null:
		return
	var h = Builder.measure_height(src, mapping)
	if h <= 0.0:
		_status("Cannot measure this fighter's height yet: choose its idle loop first.", false)
		return
	mapping["scale"] = _whole_if_whole(Builder.fit_scale(src, mapping, fit_spin.value))
	_sync_settings()
	_changed()
	_status("Scale set to %s, so the fighter stands about %d px tall." % [str(mapping["scale"]), int(round(h * float(mapping["scale"])))])


func _on_match():
	match_dialog.popup_centered(Vector2(720, 480))


# fills the target height from another fighter's character.json (it records its height when it is built)
func _on_match_chosen(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		_status("Could not open " + path, false)
		return
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY or not parsed.result.has("height"):
		_status("That file has no recorded height. Build that fighter again with this version, then try again.", false)
		return
	fit_spin.value = float(parsed.result["height"])
	_status("Target height set to %d px (from %s). Press 'Fit to this height' to use it." % [int(parsed.result["height"]), str(parsed.result.get("name", path.get_file()))])


# a fighter drawn for a big canvas is huge at the usual zoom: zoom out so it fits (a normal one keeps the default)
func _auto_zoom():
	var h = Builder.measure_height(src, mapping)
	if h <= 0.0:
		return
	var avail = max(preview.rect_size.y, 360.0)
	if h * 3.0 > avail * 0.8 or h * 3.0 < avail * 0.15:
		zoom_slider.value = clamp(stepify(avail * 0.5 / h, 0.05), zoom_slider.min_value, zoom_slider.max_value)
	else:
		zoom_slider.value = 3.0


func _refresh_check():
	if src == null:
		return
	_update_size_label()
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

func _on_import():
	import_dialog.popup_centered(Vector2(720, 480))


# reads the fighter's .def / .air / .sff and writes fighter.json + sprites/ (the editor project's
# fighters folder, or user://fighters in an exported game), then opens it
func _on_def_chosen(path):
	_status("Importing %s ... (a fighter with many sprites can take a while)" % path.get_file())
	yield(get_tree(), "idle_frame")
	yield(get_tree(), "idle_frame")
	var root = "res://fighters" if OS.has_feature("editor") else "user://fighters"
	var res = MugenImporter.import_def(path, root)
	if not res["ok"]:
		var text = "Could not import %s:" % path.get_file()
		for p in res["problems"]:
			text += "\n- " + str(p)
		_status(text, false)
		return
	_load_fighter(res["json"])
	var with_boxes = 0
	for aid in src.actions:
		if not src.actions[aid].attack_frames.empty():
			with_boxes += 1
	var msg = "Imported %s: %d actions, %d sprites, %d actions have attack boxes. Saved in %s." % [str(res.get("name", src.name)), src.actions.size(), src.sprites.size(), with_boxes, str(res.get("dir", src.dir))]
	var ws = res.get("warnings", [])
	if not ws.empty():
		msg += " (%d warning(s) about oddities in the files are saved in fighter.json.)" % ws.size()
	var bs = src.blank_summary()
	if bs["frames"] > 0:
		msg += " %d frame(s) in %d action(s) could not get their sprite and are blank: see 'Import report...'." % [bs["frames"], bs["actions"]]
	_status(msg)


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
		Builder.set_stagger(mapping, 5000, "hold")
		for s in ["hit_up", "hit_side", "hit_down"]:
			Builder.set_pose(mapping, s, 5000, 0)
		said.append("defeated = the whole of action 5000, hit = its frame 0")
	if said.empty():
		_status("This fighter has no action 0 or 5000 to suggest from.", false)
		return
	_status("Suggested: " + PoolStringArray(said).join(", ") + ". Check them in the preview.")
	_changed()


# ---- the leap view and the strike frames ---------------------------------------------------------------------

# the attack entry the strike frames come from while the player edits: a transient one when "mark the strike frames myself" is ticked,
# else null (the attack boxes decide)
func _strike_entry():
	if strike_check != null and strike_check.pressed:
		return {"strike": [int(min(strike_from.value, strike_to.value)), int(max(strike_from.value, strike_to.value))]}
	return null


func _on_strike_changed(_v = null):
	if _setting or cur_action == null:
		return
	var e = _strike_entry()
	var parts = Builder.attack_parts(src, cur_action, e)
	var n = parts["startup"].size()
	antic_spin.max_value = max(n - 1, 0)
	if int(antic_spin.value) > max(n - 1, 0):
		antic_spin.value = Builder.default_anticipation(src, cur_action, e)
	parts_label.text = "Startup %d frames, strike %d, recovery %d." % [n, parts["contact"].size(), parts["recovery"].size()]
	if n == 0:
		parts_label.text += " It hits on its first frame, so there is no wind-up to read (the anticipation frame can only be 0)."
	_show_frame(int(scrub.value))


# ---- attack effects: pictures that appear on a frame of the attack ----------------------------------------
const FX_FIELDS = [["action", "Effect action number", 0, 999999, 1, 0], ["from", "From frame", 0, 999, 1, 0], ["to", "To frame (-1 = last)", -1, 999, 1, -1],
		["at", "Appears on attack frame", 0, 999, 1, 0], ["x", "Forward (px from the feet)", -2000, 2000, 1, 40], ["y", "Down (negative = up)", -2000, 2000, 1, -60],
		["size", "Size", 0.05, 10, 0.05, 1], ["speed", "Speed", 0.05, 10, 0.05, 1], ["opacity", "Opacity", 0, 1, 0.05, 1], ["loops", "Times it plays", 1, 50, 1, 1], ["delay", "Extra wait (s)", 0, 5, 0.01, 0],
		["angle", "Rotate (degrees)", -360, 360, 1, 0], ["spin", "Spin (degrees per second)", -3600, 3600, 10, 0]]


func _build_effect_controls():
	var start = atk_box.get_child_count()
	atk_box.add_child(_label("Assign the attack first. Add as many as you like: each has its own frame and place.", true))
	fx_list = ItemList.new()
	fx_list.rect_min_size = Vector2(0, 90)
	fx_list.connect("item_selected", self, "_on_fx_select")
	atk_box.add_child(fx_list)
	var grid = GridContainer.new()
	grid.columns = 2
	atk_box.add_child(grid)
	for f in FX_FIELDS:
		var l = Label.new()
		l.text = f[1]
		grid.add_child(l)
		var sp = SpinBox.new()
		sp.min_value = f[2]
		sp.max_value = f[3]
		sp.step = f[4]
		sp.value = f[5]
		grid.add_child(sp)
		fx_spins[f[0]] = sp
	fx_behind = CheckBox.new()
	fx_behind.text = "Draw behind the fighters"
	atk_box.add_child(fx_behind)
	fx_follow = CheckBox.new()
	fx_follow.text = "Moves with the fighter"
	atk_box.add_child(fx_follow)
	atk_box.add_child(_button("Appears on the frame now on screen", "_on_fx_frame"))
	fx_center = CheckBox.new()
	fx_center.text = "Place by the drawing's middle"
	atk_box.add_child(fx_center)
	fx_place = CheckBox.new()
	fx_place.text = "Click the preview to place it"
	atk_box.add_child(fx_place)
	var row = HBoxContainer.new()
	atk_box.add_child(row)
	row.add_child(_button("Add", "_on_fx_add"))
	row.add_child(_button("Change selected", "_on_fx_change"))
	row.add_child(_button("Delete selected", "_on_fx_delete"))
	atk_box.add_child(_button("Suggest from the fighter's files", "_on_fx_suggest"))
	_fold(atk_box, start, atk_box.get_child_count(), "Effects (sparks, blasts)")


func _fx_entry():
	return Builder.attack_entry(mapping, cur_id) if cur_action != null else null


func _fx_refresh(select = -1):
	if fx_list == null:
		return
	fx_list.clear()
	var e = _fx_entry()
	if e == null:
		return
	for ef in e.get("effects", []):
		fx_list.add_item("action %s on frame %d at (%d, %d)" % [str(ef["action"]), int(ef["at"]), int(ef["x"]), int(ef["y"])])
	if select >= 0 and select < fx_list.get_item_count():
		fx_list.select(select)
	overlay.update()


func _fx_read():
	var ef = {}
	for k in fx_spins:
		ef[k] = fx_spins[k].value if k in ["size", "speed", "opacity", "delay", "angle", "spin"] else int(fx_spins[k].value)
	ef["action"] = str(int(fx_spins["action"].value))
	ef["behind"] = fx_behind.pressed
	ef["follow"] = fx_follow.pressed
	ef["center"] = fx_center.pressed
	return ef


func _fx_selected():
	var sel = fx_list.get_selected_items()
	return sel[0] if sel.size() > 0 else -1


# adds (i < 0) or replaces effect i of the attack on screen
func _fx_store(i):
	var e = _fx_entry()
	if e == null:
		_status("Assign this action as an attack first, then add effects to it.", false)
		return
	var ef = _fx_read()
	if src == null or src.action(ef["action"]) == null:
		_status("There is no action %s to use as the effect." % ef["action"], false)
		return
	if not e.has("effects"):
		e["effects"] = []
	if i < 0:
		e["effects"].append(ef)
		i = e["effects"].size() - 1
	else:
		e["effects"][i] = ef
	_changed()
	_fx_refresh(i)
	_status("Effect saved. Build (or preview the fight) to see it move.")


func _on_fx_add():
	_fx_store(-1)


func _on_fx_change():
	if _fx_selected() >= 0:
		_fx_store(_fx_selected())


func _on_fx_delete():
	var e = _fx_entry()
	if e != null and _fx_selected() >= 0:
		e["effects"].remove(_fx_selected())
		_changed()
		_fx_refresh()


# the effects the fighter's own state files start during this attack
func _on_fx_suggest():
	var e = _fx_entry()
	if e == null:
		_status("Assign this action as an attack first.", false)
		return
	if not src.hints.has("explods"):
		_status("Press 'Scan .def for projectile hints' once more: the saved hints have no effects in them yet.", false)
		return
	var added = 0
	for x in src.hints["explods"]:
		if str(int(x["attack"])) != str(cur_id) or src.action(str(int(x["anim"]))) == null:
			continue
		if not e.has("effects"):
			e["effects"] = []
		var ef = {"action": str(int(x["anim"])), "from": 0, "to": -1, "at": int(max(int(x["elem"]) - 1, 0)), "x": int(x["x"]), "y": int(x["y"]),
				"size": 1.0, "speed": 1.0, "opacity": 1.0, "loops": 1, "behind": false, "follow": false}
		if not e["effects"].has(ef):
			e["effects"].append(ef)
			added += 1
	if added > 0:
		_changed()
		_fx_refresh()
	_status("Added %d effect(s) from the state files. Check their places." % added if added > 0 else "The state files name no effects for this action (many use shared MUGEN sparks, which are not in the fighter).", added > 0)


func _on_fx_select(i):
	var ef = _fx_entry()["effects"][i]
	for k in fx_spins:
		fx_spins[k].value = float(ef.get(k, fx_spins[k].value))
	fx_behind.pressed = ef.get("behind", false)
	fx_follow.pressed = ef.get("follow", false)
	fx_center.pressed = ef.get("center", false)


func _on_fx_frame():
	fx_spins["at"].value = int(scrub.value)


func _on_chan(i):
	chan_row.visible = i == 2


func _on_ground_changed(v):
	var e = Builder.attack_entry(mapping, cur_id) if cur_action != null else null
	if _setting or e == null:
		return
	e["air_ground"] = int(v)
	_changed()


func _on_antic_changed(v):
	if _setting or cur_action == null:
		return
	var e = Builder.attack_entry(mapping, cur_id)
	if e != null:
		e["anticipation"] = int(v)
		_changed()


func _on_strip_toggled(on):
	leap_view.visible = on


func _on_leap_changed(_v = null):
	if _setting:
		return
	if take_check != null and take_check.pressed and apex_spin.value < take_spin.value:
		apex_spin.value = take_spin.value
	_update_leap_view()


# redraws the leap view from the controls (the numbers it shows are the ones Assign will store)
func _update_leap_view():
	if leap_view == null or cur_action == null or src == null or mapping.empty():
		return
	var e = _strike_entry()
	if cur_action.attack_frames.empty() and e == null:
		leap_view.set_data(null, null, {}, {}, 0, 0.0, 0.0, 0.0, 0.0, 1.0, -1)
		_update_lift_preview()
		return
	var air = {"peak": int(peak_spin.value), "land": int(land_spin.value)}
	if take_check.pressed:
		air["takeoff"] = int(take_spin.value)
		air["apex"] = int(apex_spin.value)
	if descend_check.pressed:
		air["descend"] = true
	var js = src.jump_stats() if src != null else {}
	var sc = float(mapping.get("scale", 1.0))
	# the game's screen above the ground: the fight puts the ground at 78% of a 720 px high screen
	var stage_px = 562.0 / max(sc, 0.05)
	leap_view.set_data(src, cur_action, Builder.attack_parts(src, cur_action, e), air, int(antic_spin.value), _reference_height(),
		0.0, float(js.get("peak", 0.0)) if not js.empty() else 0.0, stage_px, sc, int(scrub.value))
	_update_lift_preview()


# The jump view in the big preview: while an aerial attack is being set up, the frame on screen is drawn RAISED to the height the game will
# lift it to, beside the fighter standing, so there is nothing to guess.
func _update_lift_preview():
	if preview == null or src == null or cur_action == null:
		return
	if _update_slot_jump():
		return
	var on = false
	if leap_view != null and leap_view.action != null and atk_box.visible and (peak_spin.value > 0 or land_spin.value > 0):
		on = true
	if not on:
		preview.set_lift(false, 0.0, null, 1.0, [], [], -1)
		if _lift_zoom_on:
			preview.zoom = zoom_slider.value
			_lift_zoom_on = false
			preview.update()
			overlay.update()
		return
	var i = int(scrub.value)
	var own_h = max(_reference_height(), 1.0)
	var peak = float(peak_spin.value)
	var land = float(land_spin.value)
	var marks = []
	marks.append({"h": max(peak, land), "color": Color(1.0, 0.85, 0.3), "text": "peak %d px  (%.1f x its height)" % [int(max(peak, land)), max(peak, land) / own_h]})
	if land > 0.0 and land < max(peak, land):
		marks.append({"h": land, "color": Color(1.0, 0.45, 0.4), "text": "at the strike %d px" % int(land)})
	var js = src.jump_stats()
	if not js.empty() and float(js.get("peak", 0.0)) > 0.0:
		marks.append({"h": float(js["peak"]), "color": Color(0.5, 0.9, 0.55), "text": "its own jump %d px" % int(js["peak"])})
	var track = []
	var parts = leap_view.parts
	for k in range(cur_action.frames.size()):
		var col = Color(0.45, 0.75, 1.0)
		if parts.has("contact") and parts["contact"].has(k):
			col = Color(1.0, 0.4, 0.35)
		elif parts.has("recovery") and parts["recovery"].has(k):
			col = Color(0.5, 0.9, 0.55)
		track.append({"i": k, "h": leap_view.height_of_frame(k), "color": col})
	# the idle frame to stand beside it
	var idle = null
	var ia = src.action(Builder.idle_id(mapping)) if Builder.idle_id(mapping) != "" else src.action(0)
	if ia != null and not ia.frames.empty():
		idle = ia.frames[0]
	# fit everything above the ground: the highest mark plus the sprite on top of it
	var top = max(max(peak, land), own_h * 0.0)
	var need = max(top + own_h * 1.1, own_h * 1.3)
	var fit = preview.fit_zoom(need)
	if fit < zoom_slider.value:
		preview.zoom = fit
		_lift_zoom_on = true
	elif _lift_zoom_on:
		preview.zoom = zoom_slider.value
		_lift_zoom_on = false
	preview.set_lift(true, leap_view.height_of_frame(i), idle, own_h, marks, track, i)
	overlay.update()


# the leap row's hint: this fighter's own jump, from its constants
func _update_jump_hint():
	if jump_label == null or src == null:
		return
	var js = src.jump_stats()
	if js.empty():
		jump_label.text = "(No jump constants were found in this fighter's .cns, so there is no suggested height.)"
		jump_btn.disabled = true
	else:
		jump_label.text = "This fighter's own jump (from its .cns): about %d px high, %.2f s in the air. A sequence such as air_600 starts and lands the jump for you." % [int(round(js["peak"])), js["ticks"] / MugenSource.TICKS_PER_SEC]
		jump_btn.disabled = false


func _on_use_jump():
	var js = src.jump_stats() if src != null else {}
	if js.empty():
		return
	peak_spin.value = int(round(js["peak"]))
	_status("Peak set to the fighter's own jump height (%d px). Press the assign button to apply it." % int(round(js["peak"])))


# fills the movement roles from the usual action numbers and makes the jump sequences
func _on_suggest_movement():
	if src == null:
		return
	var said = Builder.suggest_movement(src, mapping)
	var made = Builder.suggest_sequences(src, mapping)
	if said.empty() and made.empty():
		_status("Nothing to suggest: this fighter has none of the usual walk / run / jump actions (20, 21, 100, 105, 40, 41, 47), or they are already assigned.", false)
		return
	var msg = "Suggested: " + (PoolStringArray(said).join(", ") if not said.empty() else "no new movement roles")
	if not made.empty():
		msg += ". Sequences made: " + PoolStringArray(made).join(", ") + " (see the Sequences window; map one as an attack to make a leap)"
	_status(msg + ". Check them in the preview.")
	sequences_changed()


func _on_add_attacks():
	if src == null:
		return
	var height = _reference_height()
	if height <= 0.0:
		_status("Choose the idle loop first (or use Suggest): attack directions are measured against the idle hurtbox.", false)
		return
	var added = 0
	var skipped = 0
	for id in src.action_ids():
		var a = src.action(id)
		if a.attack_frames.empty() or Builder.attack_entry(mapping, id) != null:
			continue
		if src.projectile_like(a, height) == "fly" or src.hint_parts(id).has("fly"):
			skipped += 1                                   # a projectile, not a move of the fighter's
			continue
		var dir = src.suggest_dir(src.attack_height_ratio(a, height))
		Builder.set_attack(mapping, id, dir, Builder.default_anticipation(src, a))
		added += 1
	var msg = "Added %d attack actions with suggested directions. Remove any you do not want (supers and very long moves usually do not suit a rhythm game)." % added
	if skipped > 0:
		msg += " Left out %d that look like projectiles (see 'Add projectiles found in the CNS')." % skipped
	_status(msg)
	_changed()


# One projectile for every Projectile controller the state files describe (hints.json): its flight, and
# its impact when the controller names one. Spawn parts and the attacks that fire them are still yours to set.
func _on_add_cns_projectiles():
	if src == null:
		return
	var groups = src.projectile_groups()
	if groups.empty():
		var why = "No projectile controllers were found in the state files."
		if src.hints.empty():
			why += " (There is no hints.json yet: use 'Scan .def for projectile hints...'.)"
		_status(why, false)
		return
	var added = 0
	var seen = {}
	for g in groups:
		var key = "%d|%s" % [g["fly"], str(g["impact"])]
		if seen.has(key):
			continue
		seen[key] = true
		var exists = false
		for old in Builder.projectile_ids(mapping):
			var pj = mapping["projectiles"][old]
			if Builder.projectile_parts_of(mapping, g["fly"]).has([old, "fly"]):
				exists = true
		if exists:
			continue
		var n = 1
		while mapping["projectiles"].has("p%d" % n):
			n += 1
		var pid = "p%d" % n
		Builder.set_projectile(mapping, pid, "bullet")
		Builder.set_projectile_part(mapping, pid, "fly", g["fly"])
		if g["impact"] != null:
			Builder.set_projectile_part(mapping, pid, "impact", g["impact"])
		added += 1
	var msg = "Added %d projectile(s) from the state files." % added
	var helpers = src.hints.get("helpers", []).size()
	if helpers > 0:
		msg += " They also start %d helper animation(s); if any is a projectile, assign it by hand (the list tags them [CNS: helper])." % helpers
	msg += " Now choose which attack fires each one."
	_status(msg)
	_changed()


func _on_report():
	if src == null:
		return
	report_text_edit.text = src.report_text()
	report_dialog.popup_centered(Vector2(780, 480))


func _on_scan():
	if src == null:
		return
	var p = src.def_path()
	if p != "" and File.new().file_exists(p):
		_run_scan(p)
	else:
		scan_dialog.popup_centered(Vector2(720, 480))


# reads the .def's state files for projectile hints and saves them as hints.json next to fighter.json
func _run_scan(def_path):
	var hints = MugenHints.scan_def(def_path)
	MugenHints.write(src.dir, hints)
	src.hints = hints
	_refresh_list()
	_update_info(false)
	_refresh_check()
	var msg = "Scanned %d file(s): %d projectile controller(s), %d helper animation(s)." % [hints["scanned"].size(), hints["projectiles"].size(), hints["helpers"].size()]
	if not hints["missing"].empty():
		msg += " Not found: " + PoolStringArray(hints["missing"]).join(", ") + "."
	if not hints["unreadable"].empty():
		msg += " %d value(s) were written as expressions and could not be read." % hints["unreadable"].size()
	_status(msg)


# Builds the fighter into user://preview (the real build folder is not touched) and plays a sample chart with it
# in a small window, with autoplay on, so a mapping can be judged without leaving the mapper.
func _on_proj_preview():
	var pid = _proj_name()
	if not mapping.get("projectiles", {}).has(pid):
		_status("Assign an action to the projectile '%s' first." % pid, false)
		return
	_preview_focus = pid
	_on_preview_fight()


func _on_preview_fight():
	if src == null:
		return
	var problems = Builder.validate(src, mapping)
	if not problems.empty():
		_status("The checklist is not empty yet: " + problems[0], false)
		return
	if not _size_checked("_on_preview_fight"):
		return
	var out = "user://preview/" + str(mapping.get("name", "fighter")).to_lower().replace(" ", "_")
	var r = yield(_build_in_background(out), "completed")
	if not r["ok"]:
		_status("Could not build it for the preview: " + str(r["problems"][0]), false)
		return
	var enemy = CharacterPack.new()
	if not enemy.load_from(out + "/character.json"):
		_status("The game cannot load what was built: " + enemy.error, false)
		return
	var player = enemy
	if str(mapping.get("use", "enemy")) == "enemy":
		player = _other_player_pack()
		if player == null:
			_status("This fighter is enemy-only and no player fighter was found to fight it. Build one that can be the player first, or set this one to 'Either'.", false)
			return
	preview_dialog.open_with(enemy, player, self, _preview_focus)
	_preview_focus = ""
	preview_dialog.popup_centered()
	_status("Previewing with autoplay. Untick it in the window to watch the fighter respond to nobody.")


# the first built fighter that can be the player, for previewing an enemy-only fighter
func _other_player_pack():
	for fi in SongLibrary.fighters():
		if fi["roles"].has("player"):
			var p = CharacterPack.new()
			if p.load_from(fi["json"]):
				return p
	return null


# ---- a warning before building something huge ----------------------------------------------------------
const BIG_BUILD_MB = 400
var size_dialog = null
var _size_ok = false
var _size_next = ""


# true when the build may go ahead; otherwise asks, and calls `method` again on yes
func _size_checked(method):
	if _size_ok:
		_size_ok = false
		return true
	var m = {}
	var res = Builder.build(src, mapping, "", m)
	var mb = int(m.get("bytes", 0) / 1048576)
	if not res["ok"] or mb <= BIG_BUILD_MB:
		return true                       # problems are reported by the build itself
	if size_dialog == null:
		size_dialog = ConfirmationDialog.new()
		size_dialog.window_title = "Very large fighter"
		size_dialog.get_ok().text = "Build anyway"
		size_dialog.connect("confirmed", self, "_on_size_confirmed")
		add_child(size_dialog)
	var c = m.get("canvas", Vector2())
	size_dialog.dialog_text = ("This fighter would need about %d MB of memory once loaded (%d images, each pose %dx%d px).\n" % [mb, m.get("images", 0), int(c.x), int(c.y)]
			+ "That can freeze or crash the computer. Check the height (scale) and any large jump heights first.")
	_size_next = method
	size_dialog.popup_centered()
	_status("Not built: about %d MB in memory. Check the height setting." % mb, false)
	return false


func _on_size_confirmed():
	_size_ok = true
	call(_size_next)


func _on_build():
	if src == null:
		return
	if not _size_checked("_on_build"):
		return
	_status("Building...")
	var out_dir = out_edit.text.strip_edges()
	var res = yield(_build_in_background(out_dir), "completed")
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


func _on_back_pressed():
	$LeaveDialog.popup_centered()


func _on_leave_confirmed():
	get_tree().change_scene("res://Title.tscn")


# Builds on a thread behind a "Building..." popup. The tree is paused meanwhile, so nothing else
# touches the fighter files or the mapping while the thread is using them.
func _build_in_background(out):
	$Busy.popup_centered()
	get_tree().paused = true
	var thread = Thread.new()
	thread.start(self, "_build_job", out)
	while thread.is_alive():
		yield(get_tree(), "idle_frame")
	var result = thread.wait_to_finish()
	get_tree().paused = false
	$Busy.hide()
	return result


func _build_job(out):
	return Builder.build(src, mapping, out)

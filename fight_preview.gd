class_name FightPreview
extends WindowDialog
# A small window that plays a sample chart with a fighter, as a perfect player would, so you can see a mapped
# fighter fight without setting any picks. Used by the mapper's "Build and preview fight".
#
#   var p = FightPreview.new(); add_child(p)
#   p.open_with(enemy_pack, player_pack)       two loaded CharacterPacks
#   p.popup_centered()
#
# The sample chart has every direction, dodges, a delayed strike, a hold note and a feint; it loops.

const AREA = Vector2(860, 470)
const PANEL_W = 340
const Pieces = preload("res://shot_pieces.gd")
const LAB_MOVE = "__lab"
const SHOTS = ["Parried", "Dodged", "Held"]

var enemy = null
var player = null
var mapper = null            # set when opened from the mapper: tuning is saved into its mapping
var show_opt = null          # the sample fight, or one projectile on a loop
var shot_opt = null
var panel = null
var piece_opt = null
var rows = {}                # piece option -> control
var backoff_spin = null
var lead_spin = null
var pause_check = null
var scrub = null
var beat_label = null
var beats = []
var tune_note = null
var _loading = false

var stage = null
var area = null
var t = 0.0
var end_t = 1.0
var autoplay_check = null
var time_label = null


func _init():
	window_title = "Preview fight"
	rect_min_size = Vector2(AREA.x + PANEL_W + 34, AREA.y + 134)
	resizable = false
	var box = VBoxContainer.new()
	box.margin_left = 10
	box.margin_top = 8
	box.margin_right = AREA.x + 14
	box.margin_bottom = AREA.y + 124
	add_child(box)
	var row = HBoxContainer.new()
	box.add_child(row)
	autoplay_check = CheckBox.new()
	autoplay_check.text = "Autoplay (a perfect player)"
	autoplay_check.pressed = true
	autoplay_check.connect("toggled", self, "_on_autoplay")
	row.add_child(autoplay_check)
	var restart = Button.new()
	restart.text = "Restart"
	restart.connect("pressed", self, "_on_restart")
	row.add_child(restart)
	time_label = Label.new()
	row.add_child(time_label)
	var pick = HBoxContainer.new()
	box.add_child(pick)
	var l = Label.new()
	l.text = "Show"
	pick.add_child(l)
	show_opt = OptionButton.new()
	show_opt.connect("item_selected", self, "_on_show")
	pick.add_child(show_opt)
	shot_opt = OptionButton.new()
	for n in SHOTS:
		shot_opt.add_item(n)
	shot_opt.connect("item_selected", self, "_on_show")
	pick.add_child(shot_opt)
	_make_panel()
	var line = HBoxContainer.new()
	box.add_child(line)
	pause_check = CheckBox.new()
	pause_check.text = "Pause"
	line.add_child(pause_check)
	for step in [["<", -1], [">", 1]]:
		var b = Button.new()
		b.text = step[0]
		b.hint_tooltip = "One sixtieth of a second"
		b.connect("pressed", self, "_on_step", [step[1]])
		line.add_child(b)
	scrub = HSlider.new()
	scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scrub.step = 0.001
	scrub.connect("value_changed", self, "_on_scrub")
	line.add_child(scrub)
	beat_label = Label.new()
	beat_label.rect_min_size = Vector2(190, 0)
	line.add_child(beat_label)
	area = Control.new()
	area.rect_min_size = AREA
	area.rect_clip_content = true
	box.add_child(area)


# a chart that shows off a fighter: [time, direction, kind, delay, hold, fake]
static func sample_chart():
	var plan = [
		["up", "either", 0.0, 0.0, false], ["side", "either", 0.0, 0.0, false], ["down", "either", 0.0, 0.0, false],
		["up", "dodge", 0.0, 0.0, false], ["side", "either", 0.5, 0.0, false], ["down", "either", 0.0, 1.4, false],
		["side", "either", 0.0, 0.0, true], ["up", "either", 0.0, 0.0, false], ["down", "dodge", 0.0, 0.0, false],
		["side", "either", 0.0, 1.0, false]]
	var taps = []
	var t = 1.6
	for p in plan:
		taps.append({"t": t, "dir": p[0], "kind": p[1], "fake": p[4], "delay": p[2], "hold": p[3]})
		t += 3.0 if p[3] > 0.0 else 2.0
	return taps


func open_with(enemy_pack, player_pack, owner_mapper = null, focus = ""):
	enemy = enemy_pack
	player = player_pack
	mapper = owner_mapper
	show_opt.clear()
	show_opt.add_item("Sample fight")
	for id in enemy.projectiles:
		show_opt.add_item("Projectile: " + str(id))
		show_opt.set_item_metadata(show_opt.get_item_count() - 1, str(id))
		if str(id) == focus:
			show_opt.select(show_opt.get_item_count() - 1)
	_restart_stage()


# the projectile being looked at, "" for the sample fight
func projectile_id():
	if show_opt.selected <= 0:
		return ""
	return str(show_opt.get_item_metadata(show_opt.selected))


# a move that fires `id`: the character's own when it has one, else a stand-in so that an unused projectile can be seen too
func _move_firing(id):
	for mid in enemy.moves:
		if mid != LAB_MOVE and str(enemy.moves[mid].get("projectile", "")) == id and str(enemy.moves[mid].get("style", "ranged")) != "melee":
			return mid
	var mv = enemy.moves.values()[0].duplicate(true)
	mv["projectile"] = id
	mv["style"] = "ranged"
	enemy.moves[LAB_MOVE] = mv
	return LAB_MOVE


func _projectile_chart(id):
	var shot = shot_opt.selected
	var mid = _move_firing(id)
	var taps = []
	for i in range(3):
		taps.append({"t": 1.6 + i * (3.0 if shot == 2 else 2.2), "dir": enemy.moves[mid].get("dir", "side"), "move": mid,
			"kind": "dodge" if shot == 1 else "either", "fake": false, "delay": 0.0, "hold": 1.4 if shot == 2 else 0.0})
	return taps


func _restart_stage():
	var id = projectile_id()
	shot_opt.visible = id != ""
	_load_panel()
	if stage != null:
		stage.queue_free()
	stage = load("res://fight_stage.gd").new()
	area.add_child(stage)
	stage.setup(Rect2(Vector2.ZERO, AREA), enemy, player)
	stage.z_index = 20                 # the stage asks to sit behind the UI (for the tap recorder); in a window that hides it
	stage.autoplay = autoplay_check.pressed
	var taps = sample_chart() if id == "" else _projectile_chart(id)
	stage.set_chart(taps)
	end_t = float(taps[taps.size() - 1]["t"]) + 3.0
	t = 0.0
	beats = []
	for tap in taps:
		beats.append(float(tap["t"]))
	scrub.max_value = end_t
	_show()


func _show():
	stage.show_time(t)
	scrub.set_block_signals(true)
	scrub.value = t
	scrub.set_block_signals(false)
	var near = 1.0e9
	for b in beats:
		if abs(t - b) < abs(near):
			near = t - b
	beat_label.text = "ON THE BEAT" if abs(near) < 0.009 else "beat %+.2f s" % -near


func _on_scrub(v):
	pause_check.pressed = true
	t = v
	_show()


func _on_step(dir):
	pause_check.pressed = true
	t = clamp(t + dir / 60.0, 0.0, end_t)
	_show()


func _on_autoplay(on):
	if stage != null:
		stage.autoplay = on


func _on_restart():
	t = 0.0


func _process(delta):
	if stage == null or not visible:
		return
	if not pause_check.pressed:
		t += delta
		if t > end_t:
			t = 0.0
	_show()
	time_label.text = "   %.1f / %.1f s" % [t, end_t]


func _on_show(_i):
	_restart_stage()


# ---- tuning the pieces: applied to the running preview at once (no rebuild), and written into the mapping --------

func _make_panel():
	panel = ScrollContainer.new()
	panel.margin_left = AREA.x + 24
	panel.margin_top = 8
	panel.margin_right = AREA.x + 24 + PANEL_W
	panel.margin_bottom = AREA.y + 90
	panel.scroll_horizontal_enabled = false
	add_child(panel)
	var box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	piece_opt = OptionButton.new()
	piece_opt.connect("item_selected", self, "_on_piece")
	_row(box, "Piece", piece_opt)
	for f in Pieces.FIELDS:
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
	_row(box, "Player jumps back (px, 0 = auto)", backoff_spin)
	lead_spin = _spin(0.25)
	lead_spin.max_value = 2.0
	lead_spin.connect("value_changed", self, "_on_lead")
	_row(box, "... this long before the hit (s)", lead_spin)
	tune_note = Label.new()
	tune_note.autowrap = true
	tune_note.rect_min_size = Vector2(PANEL_W - 20, 0)
	box.add_child(tune_note)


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
	l.clip_text = true
	l.hint_tooltip = text
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.rect_min_size = Vector2(170, 0)
	r.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(control)


func _built():
	var pr = enemy.projectile(projectile_id())
	return pr.get("pieces", []) if pr != null else []


func _load_panel():
	var id = projectile_id()
	panel.visible = id != ""
	if id == "":
		return
	var keep = max(piece_opt.selected, 0)
	piece_opt.clear()
	var list = _built()
	for i in range(list.size()):
		piece_opt.add_item("%d: %s%s" % [i + 1, str(Pieces.opt(list[i], "move")), " (hits)" if Pieces.opt(list[i], "hits") else ""])
	if list.empty():
		tune_note.text = "This projectile has no pieces yet: open 'Edit pieces and presets' in the mapper, then preview again."
		return
	piece_opt.select(int(min(keep, list.size() - 1)))
	tune_note.text = "Changes show at once and are saved. To change a piece's sprites or add one, use 'Edit pieces' and preview again." if mapper != null else "Changes are for this preview only."
	_show_piece()


func _show_piece():
	var p = _built()[piece_opt.selected]
	_loading = true
	for key in rows:
		var c = rows[key]
		var v = Pieces.opt(p, key)
		if c is OptionButton:
			for i in range(c.get_item_count()):
				if c.get_item_text(i) == str(v):
					c.select(i)
		elif c is CheckBox:
			c.pressed = bool(v)
		else:
			c.value = float(v)
	backoff_spin.value = float(enemy.projectile(projectile_id()).get("backoff", 0.0))
	lead_spin.value = float(enemy.projectile(projectile_id()).get("backoff_lead", 0.25))
	_loading = false


func _on_piece(_i):
	_show_piece()


func _on_value(v, key):
	if _loading or _built().empty():
		return
	var c = rows[key]
	var value = c.get_item_text(v) if c is OptionButton else v
	set_piece_value(piece_opt.selected, key, value)


func set_piece_value(i, key, value):
	var lists = [_built()]
	var saved = _saved()
	if saved != null and saved.has("pieces") and saved["pieces"].size() == _built().size():
		lists.append(saved["pieces"])
	for list in lists:
		list[i][key] = value
		if key == "hits" and value:
			for k in range(list.size()):
				if k != i:
					list[k]["hits"] = false
	if saved != null:
		mapper._changed()


func _saved():
	if mapper == null:
		return null
	return mapper.mapping["projectiles"].get(projectile_id(), null)


func _on_backoff(v):
	if _loading:
		return
	enemy.projectile(projectile_id())["backoff"] = v
	if _saved() != null:
		_saved()["backoff"] = v
		mapper._changed()


func _on_lead(v):
	if _loading:
		return
	enemy.projectile(projectile_id())["backoff_lead"] = v
	if _saved() != null:
		_saved()["backoff_lead"] = v
		mapper._changed()

class_name BattleResults
extends Reference
# The results screen: BattleResults.show(host) when the fight is over. It saves the run to the score book, then shows
#   the title, a grade, the points and accuracy, whether it is a new best,
#   the counts (perfect / good / missed / feints / holds / dodges / combo / rhythm left / timing),
#   a histogram of how early or late every press was, a strip with one mark per note, accuracy per direction,
#   and Retry / Menu buttons (ENTER and ESC still work, as before).
# Everything is a Control anchored to the screen, and the page scrolls when the window is too small for it.

const LAYER = 20


static func show(host):
	var score = host.score
	var left = int(round(host.rhythm_left / host.rhythm_total * 100.0))
	var summary = score.summary(host.broken, left)
	var key = BattleScore.book_key(GameSettings.get_pick("song", host.MAP_DIR + host.MAP_FILE), host.enemy_pack.path, host.player_pack.path, not host.drain, host.custom_bonus > 0.0)
	var rec = {"new_best": false, "first": false, "previous": null, "plays": 0}
	if not host.autoplay_used:                  # the perfect fighter's runs never become your best
		rec = BattleScore.submit(key, summary)
	var s = Screen.new()
	s.build(host, score, summary, rec)
	host.add_child(s)
	return s


class Histogram extends Control:
	const RANGE = 150.0
	const BINS = 30
	var deltas = []
	var window_ms = 120.0

	func _init():
		rect_min_size = Vector2(560, 110)

	func _draw():
		var w = rect_size.x
		var h = rect_size.y
		var base = h - 16.0
		draw_rect(Rect2(0, 0, w, h), Color(0.12, 0.13, 0.17))
		var bins = []
		for i in range(BINS):
			bins.append(0)
		for d in deltas:
			var i = int(clamp(floor((d + RANGE) / (2.0 * RANGE) * BINS), 0, BINS - 1))
			bins[i] += 1
		var peak = 1
		for b in bins:
			peak = max(peak, b)
		var bw = w / BINS
		for i in range(BINS):
			var bh = (base - 6.0) * bins[i] / float(peak)
			var col = Color("63d8ff") if i < BINS / 2 else Color("ff9f43")
			draw_rect(Rect2(i * bw + 1, base - bh, bw - 2, bh), col)
		for s in [-1.0, 1.0]:                                   # the edges of the parry window
			var x = w * (0.5 + s * window_ms / (2.0 * RANGE))
			draw_line(Vector2(x, 0), Vector2(x, base), Color(1, 1, 1, 0.25), 1.0)
		draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, base), Color(1, 1, 1, 0.7), 2.0)
		if not deltas.empty():
			var sum = 0.0
			for d in deltas:
				sum += d
			var x = clamp(w * (0.5 + (sum / deltas.size()) / (2.0 * RANGE)), 0.0, w)
			draw_colored_polygon(PoolVector2Array([Vector2(x, base), Vector2(x - 6, h), Vector2(x + 6, h)]), Color("ffd23f"))
		var font = get_font("font", "Label")
		draw_string(font, Vector2(6, h - 2), "EARLY", Color("63d8ff"))
		draw_string(font, Vector2(w - 40, h - 2), "LATE", Color("ff9f43"))


class Strip extends Control:
	var marks = []
	var duration = 1.0

	func _init():
		rect_min_size = Vector2(560, 26)

	func _draw():
		draw_rect(Rect2(0, 0, rect_size.x, rect_size.y), Color(0.12, 0.13, 0.17))
		for m in marks:
			var x = clamp(m["t"] / max(duration, 0.001), 0.0, 1.0) * (rect_size.x - 3.0)
			var col = Color("ffd23f") if m["r"] == "perfect" else (Color("7bed9f") if m["r"] == "good" else Color("ff6b6b"))
			draw_rect(Rect2(x, 4, 3, rect_size.y - 8), col)


class Screen extends CanvasLayer:
	var host = null
	var panel = null
	var grade_label = null
	var points_label = null
	var best_label = null
	var title_label = null
	var histogram = null
	var strip = null
	var retry_btn = null
	var menu_btn = null
	var dir_bars = {}

	func _font(size):
		if ResourceLoader.exists("res://Orbitron.ttf"):
			var f = DynamicFont.new()
			f.font_data = load("res://Orbitron.ttf")
			f.size = size
			return f
		return null

	func _label(text, size, color = null, align = Label.ALIGN_LEFT):
		var l = Label.new()
		l.text = text
		l.align = align
		var f = _font(size)
		if f != null:
			l.add_font_override("font", f)
		if color != null:
			l.add_color_override("font_color", Color(color))
		return l

	func build(h, score, summary, rec):
		host = h
		layer = LAYER
		var root = Control.new()
		root.anchor_right = 1.0
		root.anchor_bottom = 1.0
		add_child(root)
		var dim = ColorRect.new()
		dim.color = Color(0, 0, 0, 0.72)
		dim.anchor_right = 1.0
		dim.anchor_bottom = 1.0
		root.add_child(dim)
		var scroll = ScrollContainer.new()                       # the page scrolls when the window is too small
		scroll.anchor_left = 0.5
		scroll.anchor_right = 0.5
		scroll.anchor_top = 0.03
		scroll.anchor_bottom = 0.97
		scroll.margin_left = -340
		scroll.margin_right = 340
		scroll.scroll_horizontal_enabled = false
		root.add_child(scroll)
		panel = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(panel)
		var margin = MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			margin.add_constant_override("margin_" + side, 24)
		panel.add_child(margin)
		var box = VBoxContainer.new()
		box.add_constant_override("separation", 12)
		margin.add_child(box)

		var broken = summary["broken"]
		title_label = _label("RHYTHM BROKEN" if broken else ("SURVIVED" if host.drain else "SONG COMPLETE"), 34, "ffd23f" if broken else "ffffff", Label.ALIGN_CENTER)
		box.add_child(title_label)
		if host.autoplay_used:
			box.add_child(_label("AUTOPLAY: this score is not saved", 14, "ffd43b", Label.ALIGN_CENTER))
		box.add_child(_label("%s  -  score x%.2f" % ["Your own multiplier" if host.custom_bonus > 0.0 else BattleScore.RING_NAMES.get(host.ring_mode, host.ring_mode), score.bonus], 14, "aaaaaa", Label.ALIGN_CENTER))

		var head = HBoxContainer.new()
		head.alignment = BoxContainer.ALIGN_CENTER
		head.add_constant_override("separation", 28)
		box.add_child(head)
		grade_label = _label(summary["grade"], 96, BattleScore.GRADE_COLORS.get(summary["grade"], "aaaaaa"), Label.ALIGN_CENTER)
		grade_label.rect_min_size = Vector2(110, 0)
		head.add_child(grade_label)
		var nums = VBoxContainer.new()
		nums.alignment = BoxContainer.ALIGN_CENTER
		head.add_child(nums)
		points_label = _label(BattleHud.commas(summary["points"]) + " pts", 34)
		nums.add_child(points_label)
		nums.add_child(_label("accuracy %.1f %%    max combo %d" % [summary["accuracy"] * 100.0, summary["max_combo"]], 18))

		var best = ""
		if host.autoplay_used:
			best = "Autoplay run"
		elif rec["first"]:
			best = "First time on this song with these fighters"
		elif rec["new_best"]:
			best = "NEW BEST!   (was %s, grade %s)" % [BattleHud.commas(rec["previous"]["points"]), rec["previous"]["grade"]]
		else:
			best = "Best: %s pts, grade %s     (played %d times)" % [BattleHud.commas(rec["previous"]["points"]), rec["previous"]["grade"], rec["plays"]]
		best_label = _label(best, 18, "ffd23f" if rec["new_best"] else "cccccc", Label.ALIGN_CENTER)
		box.add_child(best_label)

		var grid = GridContainer.new()
		grid.columns = 4
		grid.add_constant_override("hseparation", 18)
		box.add_child(grid)
		var c = score.counts
		var avg = score.average_ms()
		var rows = [
			["PERFECT", str(c["perfect"])], ["GOOD", str(c["good"])],
			["MISSED", str(c["missed"] + c["dropped"])], ["FEINTS FALLEN FOR", str(c["feints"])],
			["PARRIES", str(c["parries"])], ["DODGES", str(c["dodges"])],
			["HOLDS HELD", "%d  (dropped %d)" % [c["held"], c["dropped"]]], ["ENEMY RHYTHM LEFT", "%d %%" % summary["rhythm_left"] if host.drain else "not drained"],
			["AVERAGE TIMING", "%s%d ms" % ["+" if avg >= 0 else "", int(round(avg))]], ["TYPICAL ERROR", "%d ms" % int(round(score.typical_error_ms()))]]
		for r in rows:
			grid.add_child(_label(r[0], 14, "999999"))
			grid.add_child(_label(r[1], 18))

		box.add_child(_label("How early or late each press was (centre = on the beat)", 14, "999999"))
		histogram = Histogram.new()
		histogram.deltas = score.deltas
		histogram.window_ms = host.WINDOW * 1000.0
		box.add_child(histogram)

		box.add_child(_label("Every note, in song order", 14, "999999"))
		strip = Strip.new()
		strip.marks = score.strip
		var last = 1.0
		for m in score.strip:
			last = max(last, m["t"])
		strip.duration = last
		box.add_child(strip)

		var dirs = HBoxContainer.new()
		dirs.add_constant_override("separation", 24)
		box.add_child(dirs)
		for d in ["up", "down", "side"]:
			var col = VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			dirs.add_child(col)
			var t = score.by_dir[d]["total"]
			var pct = (100.0 * score.by_dir[d]["ok"] / t) if t > 0 else 0.0
			col.add_child(_label("%s  %d / %d" % [d.to_upper(), score.by_dir[d]["ok"], t], 14, "999999"))
			var bar = ProgressBar.new()
			bar.rect_min_size = Vector2(0, 14)
			bar.percent_visible = false
			bar.value = pct
			col.add_child(bar)
			dir_bars[d] = bar

		var buttons = HBoxContainer.new()
		buttons.alignment = BoxContainer.ALIGN_CENTER
		buttons.add_constant_override("separation", 20)
		box.add_child(buttons)
		retry_btn = Button.new()
		retry_btn.text = "Play again  (Enter)"
		retry_btn.rect_min_size = Vector2(220, 48)
		retry_btn.connect("pressed", self, "_on_retry")
		buttons.add_child(retry_btn)
		menu_btn = Button.new()
		menu_btn.text = "Menu  (Esc)"
		menu_btn.rect_min_size = Vector2(160, 48)
		menu_btn.connect("pressed", self, "_on_menu")
		buttons.add_child(menu_btn)

	func _ready():
		retry_btn.grab_focus()                                     # (only possible once the screen is in the tree)

	func _on_retry():
		get_tree().reload_current_scene()

	func _on_menu():
		get_tree().change_scene(host.MENU_SCENE)

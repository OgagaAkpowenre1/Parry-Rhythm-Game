extends Control
# The select screen: pick a song, an enemy and your fighter, then fight.
#   Mouse, or Tab / arrow keys to move between and within the lists, Enter or the button to fight.
# The three picks are remembered (GameSettings) and read by battle.gd, so retrying a fight, or
# coming back after Esc, keeps them.
#
# A fighter appears under Enemy and/or You according to the roles it was built for (the mapper's
# "used as" setting). The fight mirrors it to face the right way.

export var battle_scene = "res://Battle.tscn"

var groups = []              # [{"title", "maps": [...]}]: one row per song
var songs = []               # the chosen song's maps
var enemies = []
var players = []

onready var song_list = $Centre/Box/Cols/SongCol/Songs
onready var map_list = $Centre/Box/Cols/SongCol/Maps
onready var enemy_list = $Centre/Box/Cols/EnemyCol/Enemies
onready var player_list = $Centre/Box/Cols/YouCol/Players
onready var enemy_pic = $Centre/Box/Cols/EnemyCol/Pic
onready var player_pic = $Centre/Box/Cols/YouCol/Pic
onready var song_info = $Centre/Box/Cols/SongCol/Info
onready var start_btn = $Centre/Box/Start
onready var note_label = $Centre/Box/Note
var show_drafts = false
var best_label
var auto_check
var render_check


func _ready():
	best_label = Label.new()                     # the saved score of this song with these two, just above Fight
	best_label.align = Label.ALIGN_CENTER
	$Centre/Box.add_child(best_label)
	$Centre/Box.move_child(best_label, start_btn.get_index())
	auto_check = CheckBox.new()
	auto_check.text = "Watch a perfect fighter (autoplay, not saved)"
	auto_check.pressed = Engine.has_meta("autoplay") and bool(Engine.get_meta("autoplay"))
	$Centre/Box/Row.add_child(auto_check)
	render_check = CheckBox.new()
	render_check.text = "Render a video of it"
	render_check.hint_tooltip = "Draws a perfect fight picture by picture into the data folder (slow, but smooth however slow the PC)"
	$Centre/Box/Row.add_child(render_check)
	for fi in SongLibrary.fighters():
		if "player" in fi["roles"]:
			players.append(fi)
		if "enemy" in fi["roles"]:
			enemies.append(fi)
	for fi in enemies:
		enemy_list.add_item(SongLibrary.fighter_label(fi))
	for fi in players:
		player_list.add_item(SongLibrary.fighter_label(fi))
	_fill_songs()
	_restore(enemy_list, enemies, "json", "enemy")
	_restore(player_list, players, "json", "player")
	_refresh()
	song_list.grab_focus()


# one row per song; its maps (difficulties and your own charts) are listed below it. "osu" is the chart's path, "" = none yet
func _fill_songs():
	groups = []
	var by_title = {}
	for s in SongLibrary.all_songs():
		var maps = []
		for c in s["charts"]:
			if c["finished"] or show_drafts:
				maps.append({"osu": c["path"], "title": s["title"], "label": "%s  (%s)" % [c["name"], SongLibrary.chart_tag(c)]})
		if s["charts"].empty() and show_drafts:
			maps.append({"osu": "", "title": s["title"], "label": "(no chart yet)"})
		if maps.empty():
			continue
		if not by_title.has(s["title"]):          # the same song imported into several folders is one row
			by_title[s["title"]] = groups.size()
			groups.append({"title": s["title"], "maps": []})
		groups[by_title[s["title"]]]["maps"] += maps
	song_list.clear()
	var saved = GameSettings.get_pick("song", "")
	var chosen = 0
	for i in range(groups.size()):
		var g = groups[i]
		song_list.add_item(g["title"] if g["maps"].size() == 1 else "%s   (%d maps)" % [g["title"], g["maps"].size()])
		for m in g["maps"]:
			if m["osu"] == saved:
				chosen = i
	if not groups.empty():
		song_list.select(chosen)
	_fill_maps()


func _fill_maps():
	var sel = song_list.get_selected_items()
	songs = [] if sel.empty() else groups[sel[0]]["maps"]
	map_list.clear()
	for m in songs:
		map_list.add_item(m["label"])
		if m["osu"] == "":
			map_list.set_item_custom_fg_color(map_list.get_item_count() - 1, Color(0.5, 0.5, 0.5))
	_restore(map_list, songs, "osu", "song")


func _on_song(_i):
	_fill_maps()
	_refresh()


func _on_drafts(on):
	show_drafts = on
	_fill_songs()
	_refresh()


func _on_import():
	$ImportDialog.popup_centered()


func _on_imported(_dir):
	$Centre/Box/Row/Drafts.pressed = true      # a new song has no chart yet
	_fill_songs()
	_refresh()


func _on_settings():
	$SettingsDialog.popup_centered()


func _back():
	get_tree().change_scene("res://Title.tscn")


# ---- picking ---------------------------------------------------------------------------------------

# re-select what was picked last time, else the first entry
func _restore(list, items, key, setting):
	if items.empty():
		return
	var saved = GameSettings.get_pick(setting, "")
	var idx = 0
	for i in range(items.size()):
		if items[i][key] == saved:
			idx = i
	list.select(idx)


func _selected(list, items):
	var sel = list.get_selected_items()
	if sel.empty():
		return null
	return items[sel[0]]


func _on_pick(_i):
	_refresh()


func _on_activated(_i):
	_start()


func _refresh():
	var s = _selected(map_list, songs)
	var e = _selected(enemy_list, enemies)
	var p = _selected(player_list, players)
	song_info.text = "" if s == null else "%s\n%s\n\n%s" % [s["title"], s["label"], s["osu"]]
	enemy_pic.texture = null if e == null else SongLibrary.thumbnail(e["thumb"])
	player_pic.texture = null if p == null else SongLibrary.thumbnail(p["thumb"])
	var missing = []
	if s == null or s["osu"] == "":
		missing.append("a chart (import a song, then chart it in the Tap Recorder)")
	if e == null:
		missing.append("an enemy (build one in the MUGEN mapper as Enemy or Either)")
	if p == null:
		missing.append("a player fighter (build one in the MUGEN mapper as Player or Either)")
	if missing.empty():
		note_label.text = ""
	else:
		note_label.text = "Nothing to choose for: " + PoolStringArray(missing).join("; ")
	start_btn.disabled = not missing.empty()
	best_label.text = "" if not missing.empty() else best_text(s["osu"], e["json"], p["json"])


static func best_text(song, enemy, player):
	var book = BattleScore.load_book()
	var full = not GameSettings.get_drain()
	var custom = GameSettings.get_custom_bonus() > 0.0
	var entry = book.get(BattleScore.book_key(song, enemy, player, full, custom), null)
	var text = "Not played yet with these two"
	if entry != null and entry.get("best", null) != null:
		var b = entry["best"]
		text = "Best: %d   %s   %.1f%%   max combo %d   (%d plays)" % [int(b.points), str(b.grade), float(b.accuracy) * 100.0,
				int(b.max_combo), int(entry.get("plays", 1))]
	var top = 0
	for key in book:
		if key.begins_with(song + "|") and (key.find("|full") >= 0) == full and (key.find("|custom") >= 0) == custom and book[key].get("best", null) != null:
			top = int(max(top, int(book[key].best.points)))
	if top > 0:
		text += "\nHighest on this song with any fighters: %d" % top
	return text


func _start():
	var s = _selected(map_list, songs)
	var e = _selected(enemy_list, enemies)
	var p = _selected(player_list, players)
	if s == null or s["osu"] == "" or e == null or p == null:
		return
	Engine.set_meta("autoplay", auto_check.pressed)
	Engine.set_meta("render", render_check.pressed)
	GameSettings.set_pick("song", s["osu"])
	GameSettings.set_pick("enemy", e["json"])
	GameSettings.set_pick("player", p["json"])
	get_tree().change_scene(battle_scene)


func _unhandled_input(event):
	if $SettingsDialog.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode in [KEY_ENTER, KEY_KP_ENTER]:
			_start()
		elif event.scancode == KEY_ESCAPE:
			_back()

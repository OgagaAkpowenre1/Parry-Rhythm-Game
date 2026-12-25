extends Control
# The select screen: pick a song, an enemy and your fighter, then fight.
#   Mouse, or Tab / arrow keys to move between and within the lists, Enter or the button to fight.
# The three picks are remembered (GameSettings) and read by battle.gd, so retrying a fight, or
# coming back after Esc, keeps them.
#
# A fighter appears under Enemy and/or You according to the roles it was built for (the mapper's
# "used as" setting). The fight mirrors it to face the right way.

export var battle_scene = "res://Battle.tscn"

var songs = []
var enemies = []
var players = []

onready var song_list = $Centre/Box/Cols/SongCol/Songs
onready var enemy_list = $Centre/Box/Cols/EnemyCol/Enemies
onready var player_list = $Centre/Box/Cols/YouCol/Players
onready var enemy_pic = $Centre/Box/Cols/EnemyCol/Pic
onready var player_pic = $Centre/Box/Cols/YouCol/Pic
onready var song_info = $Centre/Box/Cols/SongCol/Info
onready var start_btn = $Centre/Box/Start
onready var note_label = $Centre/Box/Note
var show_drafts = false


func _ready():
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


# one row per chart ("osu" is the chart's path, .osu or .json; "" = the song has none yet)
func _fill_songs():
	songs = []
	song_list.clear()
	for s in SongLibrary.all_songs():
		for c in s["charts"]:
			if c["finished"] or show_drafts:
				songs.append({"osu": c["path"], "label": "%s  [%s, %s]" % [s["title"], c["name"], SongLibrary.chart_tag(c)]})
		if s["charts"].empty() and show_drafts:
			songs.append({"osu": "", "label": s["title"] + "  (no chart yet)"})
	for i in range(songs.size()):
		song_list.add_item(songs[i]["label"])
		if songs[i]["osu"] == "":
			song_list.set_item_custom_fg_color(i, Color(0.5, 0.5, 0.5))
	_restore(song_list, songs, "osu", "song")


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
	var s = _selected(song_list, songs)
	var e = _selected(enemy_list, enemies)
	var p = _selected(player_list, players)
	song_info.text = "" if s == null else "%s\n\n%s" % [s["label"], s["osu"]]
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


func _start():
	var s = _selected(song_list, songs)
	var e = _selected(enemy_list, enemies)
	var p = _selected(player_list, players)
	if s == null or s["osu"] == "" or e == null or p == null:
		return
	GameSettings.set_pick("song", s["osu"])
	GameSettings.set_pick("enemy", e["json"])
	GameSettings.set_pick("player", p["json"])
	get_tree().change_scene(battle_scene)


func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode in [KEY_ENTER, KEY_KP_ENTER]:
			_start()
		elif event.scancode == KEY_ESCAPE:
			_back()

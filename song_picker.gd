extends Control
# Pick a song and one of its charts (or start a new one), then open the tap recorder.

const OLD_CHART = "user://chart.json"      # where the recorder saved before songs had folders

onready var song_list = $Centre/Box/Cols/Songs
onready var chart_list = $Centre/Box/Cols/Charts
onready var row = $Centre/Box/Row
var songs = []


func _ready():
	_fill_fighters($Centre/Box/Fighters/Enemy, "enemy", "rec_enemy")
	_fill_fighters($Centre/Box/Fighters/You, "player", "rec_player")
	_fill("")


# the preview's fighters; starts on the last choice here, else the last fight's
func _fill_fighters(opt, role, key):
	var want = GameSettings.get_pick(key, GameSettings.get_pick(role, ""))
	for fi in SongLibrary.fighters():
		if not role in fi["roles"]:
			continue
		opt.add_item(SongLibrary.fighter_label(fi))
		opt.set_item_metadata(opt.get_item_count() - 1, fi["json"])
		if fi["json"] == want:
			opt.select(opt.get_item_count() - 1)
	if opt.get_item_count() == 0:
		opt.add_item("(none built: use the Mapper)")
		opt.disabled = true


func _save_fighters():
	for pair in [[$Centre/Box/Fighters/Enemy, "rec_enemy"], [$Centre/Box/Fighters/You, "rec_player"]]:
		if not pair[0].disabled:
			GameSettings.set_pick(pair[1], pair[0].get_selected_metadata())


func _fill(dir, chart = 0):
	songs = SongLibrary.all_songs()
	song_list.clear()
	var at = 0
	for i in range(songs.size()):
		song_list.add_item(songs[i]["title"])
		if songs[i]["dir"] == dir:
			at = i
	if not songs.empty():
		song_list.select(at)
	_on_song(at)
	if chart < chart_list.get_item_count():
		chart_list.select(chart)
		_on_chart(chart)


func _song():
	var sel = song_list.get_selected_items()
	return null if sel.empty() else songs[sel[0]]


func _chart():
	var sel = chart_list.get_selected_items()
	return null if sel.empty() else _song()["charts"][sel[0]]


func _on_song(_i):
	chart_list.clear()
	var s = _song()
	if s != null:
		for c in s["charts"]:
			chart_list.add_item("%s  [%s]" % [c["name"], SongLibrary.chart_tag(c)])
		if not s["charts"].empty():
			chart_list.select(0)
	_on_chart(0)


func _on_chart(_i):
	var c = _chart()
	var mine = c != null and not c["original"]
	row.get_node("Open").disabled = not mine
	row.get_node("Finish").disabled = not mine
	row.get_node("Finish").text = "Unmark finished" if mine and c["finished"] else "Mark finished"
	row.get_node("New").disabled = _song() == null
	row.get_node("Attach").disabled = _song() == null or not File.new().file_exists(OLD_CHART)


# a chart path in this song folder that is not taken yet
func _free_path(dir, wanted):
	wanted = wanted.strip_edges().replace("/", "_").replace("\\", "_").replace(".", "_").replace(":", "_")
	var path = dir + ("chart.json" if wanted == "" else wanted + ".chart.json")
	var i = 2
	while File.new().file_exists(path):
		path = dir + "%s_%d.chart.json" % [wanted if wanted != "" else "chart", i]
		i += 1
	return path


func _record(path):
	_save_fighters()
	Engine.set_meta("recorder_chart", path)
	get_tree().change_scene("res://TapRecorder.tscn")


func _on_New():
	_record(_free_path(_song()["dir"], $Centre/Box/NewName.text))


func _on_Open():
	_record(_chart()["path"])


func _on_activated(_i):
	if not row.get_node("Open").disabled:
		_on_Open()


func _on_Finish():
	var c = _chart()
	SongLibrary.set_finished(c["path"], not c["finished"])
	_fill(_song()["dir"], chart_list.get_selected_items()[0])


func _on_Attach():
	var dir = _song()["dir"]
	var path = _free_path(dir, $Centre/Box/NewName.text)
	var d = Directory.new()
	d.copy(OLD_CHART, path)
	for extra in [".direction.json", ".movement.json"]:
		if d.file_exists(OLD_CHART.get_basename() + extra):
			d.copy(OLD_CHART.get_basename() + extra, path.get_basename() + extra)
	_fill(dir)


func _on_Import():
	$ImportDialog.popup_centered()


func _on_imported(dir):
	_fill(dir)


func _on_Back():
	get_tree().change_scene("res://Title.tscn")


func _unhandled_input(event):
	if event.is_action_pressed("ui_cancel"):
		_on_Back()

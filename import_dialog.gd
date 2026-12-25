extends FileDialog
# Pick an .osz, .osu, .mp3 or .ogg from the computer; it is copied into the songs folder.

signal imported(dir)


func _on_file_selected(path):
	var dir = SongLibrary.import_song(path)
	if dir == "":
		OS.alert("Could not import " + path)
	else:
		emit_signal("imported", dir)

extends Control


func _ready():
	$Centre/Box/Fight.grab_focus()


func _on_Fight():
	get_tree().change_scene("res://Menu.tscn")


func _on_Mapper():
	get_tree().change_scene("res://MugenMapper.tscn")


func _on_Recorder():
	get_tree().change_scene("res://SongPicker.tscn")


func _on_Quit():
	get_tree().quit()

extends WindowDialog
# Settings (title and select screens): the timing ring's assist level and the cue sounds. Saved as soon as changed.

const RING_INFO = {
	"full": "The ring closes all the way onto the beat.",
	"fade_hit": "The ring vanishes just before the hit: you finish the timing yourself.",
	"fade_streak": "The ring fades as your combo grows and comes back when you miss.",
	"off": "No ring. A glint flashes on the enemy a fixed time before each strike.",
	"none": "No ring and no glint: read the enemy.",
}

onready var ring = $Margin/Box/Ring
onready var info = $Margin/Box/Info
onready var markers = $Margin/Box/Markers
onready var song_fx = $Margin/Box/SongFx
onready var flashes = $Margin/Box/Flashes
onready var counter_only = $Margin/Box/CounterOnly
onready var pinning = $Margin/Box/Pinning
onready var cues = $Margin/Box/Cues
onready var count_in = $Margin/Box/CountIn
onready var beats = $Margin/Box/Beats
onready var volume = $Margin/Box/VolumeRow/Volume
onready var score_label = $Margin/Box/Score

var _loading = false


const DataManager = preload("res://data_manager.gd")

var data = null


func _on_data():
	if data == null:
		data = DataManager.new()
		get_parent().add_child(data)
	hide()
	data.popup_centered()


const Controls = preload("res://controls_dialog.gd")

var controls = null


func _on_controls():
	if controls == null:
		controls = Controls.new()
		get_parent().add_child(controls)
	hide()
	controls.popup_centered()


func _ready():
	var rebind = Button.new()
	rebind.text = "Controls..."
	rebind.connect("pressed", self, "_on_controls")
	$Margin/Box.add_child(rebind)
	var manage = Button.new()
	manage.text = "Manage fighter data..."
	manage.connect("pressed", self, "_on_data")
	$Margin/Box.add_child(manage)
	for m in GameSettings.RING_MODES:
		ring.add_item(BattleScore.RING_NAMES[m])
	ring.connect("item_selected", self, "_on_changed")
	for box in [pinning, counter_only, song_fx, flashes, markers, cues, count_in, beats]:
		box.connect("toggled", self, "_on_changed")
	volume.connect("value_changed", self, "_on_changed")
	connect("about_to_show", self, "_load")


func _load():
	_loading = true
	ring.select(GameSettings.RING_MODES.find(GameSettings.get_ring()))
	markers.pressed = GameSettings.get_markers()
	song_fx.pressed = GameSettings.get_song_fx()
	flashes.pressed = GameSettings.get_flashes()
	counter_only.pressed = GameSettings.get_counter_hits_only()
	pinning.pressed = GameSettings.get_pinning()
	cues.pressed = GameSettings.get_cues()
	count_in.pressed = GameSettings.get_count_in()
	beats.pressed = GameSettings.get_beat_sounds()
	volume.value = GameSettings.get_cue_volume() * 100.0
	_loading = false
	_describe()


func _on_changed(_v):
	if _loading:
		return
	GameSettings.set_value("assist", "ring", GameSettings.RING_MODES[ring.selected])
	GameSettings.set_value("assist", "markers", markers.pressed)
	GameSettings.set_value("fx", "events", song_fx.pressed)
	GameSettings.set_value("fx", "flashes", flashes.pressed)
	GameSettings.set_value("fight", "counter_hits_only", counter_only.pressed)
	GameSettings.set_value("fight", "pinning", pinning.pressed)
	GameSettings.set_cues(cues.pressed)
	GameSettings.set_value("audio", "count_in", count_in.pressed)
	GameSettings.set_value("audio", "beat_sounds", beats.pressed)
	GameSettings.set_value("audio", "cue_volume", volume.value / 100.0)
	_describe()


func _describe():
	var mode = GameSettings.RING_MODES[ring.selected]
	info.text = RING_INFO[mode]
	count_in.disabled = not cues.pressed
	beats.disabled = not cues.pressed
	volume.editable = cues.pressed
	var heard = cues.pressed and count_in.pressed and volume.value > 0
	score_label.text = "Score bonus: x%.2f" % BattleScore.assist_bonus(mode, heard, markers.pressed)

extends WindowDialog
# Settings (title and select screens): the timing ring's assist level and the cue sounds. Saved as soon as changed.

const RING_INFO = {
	"full": "The ring closes all the way onto the beat.",
	"fade_hit": "The ring vanishes just before the hit: you finish the timing yourself.",
	"fade_streak": "The ring fades as your combo grows and comes back when you miss.",
	"off": "No ring. A glint flashes on the enemy a fixed time before each strike.",
	"none": "No ring and no glint: read the enemy.",
}

onready var ring = $Scroll/Margin/Box/Ring
onready var info = $Scroll/Margin/Box/Info
onready var markers = $Scroll/Margin/Box/Markers
onready var song_fx = $Scroll/Margin/Box/SongFx
onready var flashes = $Scroll/Margin/Box/Flashes
onready var counter_only = $Scroll/Margin/Box/CounterOnly
onready var pinning = $Scroll/Margin/Box/Pinning
onready var push = $Scroll/Margin/Box/PushRow/Push
onready var push_text = $Scroll/Margin/Box/PushRow/Value
onready var windup_on = $Scroll/Margin/Box/WindupRow/WindupOn
onready var windup = $Scroll/Margin/Box/WindupRow/Windup
onready var windup_text = $Scroll/Margin/Box/WindupRow/Value
onready var custom_on = $Scroll/Margin/Box/BonusRow/CustomOn
onready var custom = $Scroll/Margin/Box/BonusRow/Custom
onready var endless = $Scroll/Margin/Box/Endless
onready var counter_ghosts = $Scroll/Margin/Box/CounterGhosts
onready var footwork = $Scroll/Margin/Box/FootRow/Foot
onready var dodge_share = $Scroll/Margin/Box/DodgeRow/Dodge
onready var keep = $Scroll/Margin/Box/KeepLoaded
onready var warn = $Scroll/Margin/Box/Warn
onready var drain = $Scroll/Margin/Box/Drain
onready var spacing = $Scroll/Margin/Box/Spacing
onready var trail = $Scroll/Margin/Box/TrailRow/Trail
onready var other = $Scroll/Margin/Box/OtherRow/Other
onready var stage = $Scroll/Margin/Box/StageRow/Stage
onready var stage_text = $Scroll/Margin/Box/StageRow/Value
onready var cues = $Scroll/Margin/Box/Cues
onready var count_in = $Scroll/Margin/Box/CountIn
onready var beats = $Scroll/Margin/Box/Beats
onready var volume = $Scroll/Margin/Box/VolumeRow/Volume
onready var score_label = $Scroll/Margin/Box/Score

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
	$Scroll/Margin/Box.add_child(rebind)
	var manage = Button.new()
	manage.text = "Manage fighter data..."
	manage.connect("pressed", self, "_on_data")
	$Scroll/Margin/Box.add_child(manage)
	for m in GameSettings.RING_MODES:
		ring.add_item(BattleScore.RING_NAMES[m])
	ring.connect("item_selected", self, "_on_changed")
	for box in [keep, counter_ghosts, endless, windup_on, custom_on, warn, drain, spacing, pinning, counter_only, song_fx, flashes, markers, cues, count_in, beats]:
		box.connect("toggled", self, "_on_changed")
	volume.connect("value_changed", self, "_on_changed")
	for n in ["Full preview", "Strike frames only", "Off"]:
		trail.add_item(n)
	trail.connect("item_selected", self, "_on_changed")
	other.connect("value_changed", self, "_on_changed")
	stage.connect("value_changed", self, "_on_changed")
	for slider in [footwork, dodge_share, push, windup, custom]:
		slider.connect("value_changed", self, "_on_changed")
	connect("about_to_show", self, "_load")


func _load():
	_loading = true
	ring.select(GameSettings.RING_MODES.find(GameSettings.get_ring()))
	markers.pressed = GameSettings.get_markers()
	song_fx.pressed = GameSettings.get_song_fx()
	flashes.pressed = GameSettings.get_flashes()
	counter_only.pressed = GameSettings.get_counter_hits_only()
	pinning.pressed = GameSettings.get_pinning()
	push.value = GameSettings.get_push_scale() * 100.0
	windup_on.pressed = bool(GameSettings.get_value("fight", "windup_on", false))
	windup.value = float(GameSettings.get_value("fight", "windup", 0.35))
	custom_on.pressed = bool(GameSettings.get_value("score", "custom_on", false))
	custom.value = float(GameSettings.get_value("score", "custom", 1.0))
	endless.pressed = GameSettings.get_endless_counter()
	counter_ghosts.pressed = GameSettings.get_counter_ghosts()
	footwork.value = GameSettings.get_footwork() * 100.0
	dodge_share.value = GameSettings.get_dodge_share() * 100.0
	keep.pressed = GameSettings.get_keep_loaded()
	warn.pressed = GameSettings.get_warn_follow()
	drain.pressed = GameSettings.get_drain()
	spacing.pressed = GameSettings.get_spacing()
	trail.select(GameSettings.TRAIL_MODES.find(GameSettings.get_trail_mode()))
	other.value = GameSettings.get_trail_other() * 100.0
	stage.value = GameSettings.get_stage_width()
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
	GameSettings.set_value("fight", "push_scale", push.value / 100.0)
	GameSettings.set_value("fight", "windup_on", windup_on.pressed)
	GameSettings.set_value("fight", "windup", windup.value)
	GameSettings.set_value("score", "custom_on", custom_on.pressed)
	GameSettings.set_value("score", "custom", custom.value)
	GameSettings.set_value("fight", "endless_counter", endless.pressed)
	GameSettings.set_value("trail", "during_counters", counter_ghosts.pressed)
	GameSettings.set_value("fight", "footwork", footwork.value / 100.0)
	GameSettings.set_value("fight", "dodge_share", dodge_share.value / 100.0)
	GameSettings.set_value("fight", "keep_loaded", keep.pressed)
	if not keep.pressed:
		GameSettings.forget_loaded()
	GameSettings.set_value("trail", "warn_follow", warn.pressed)
	GameSettings.set_value("fight", "drain", drain.pressed)
	GameSettings.set_value("trail", "spacing", spacing.pressed)
	GameSettings.set_value("trail", "mode", GameSettings.TRAIL_MODES[trail.selected])
	GameSettings.set_value("trail", "other", other.value / 100.0)
	GameSettings.set_value("fight", "stage_width", stage.value)
	GameSettings.set_cues(cues.pressed)
	GameSettings.set_value("audio", "count_in", count_in.pressed)
	GameSettings.set_value("audio", "beat_sounds", beats.pressed)
	GameSettings.set_value("audio", "cue_volume", volume.value / 100.0)
	_describe()


func _describe():
	var mode = GameSettings.RING_MODES[ring.selected]
	other.editable = trail.selected == 0
	stage_text.text = "%.2f screens" % stage.value
	info.text = RING_INFO[mode]
	count_in.disabled = not cues.pressed
	beats.disabled = not cues.pressed
	volume.editable = cues.pressed
	var heard = cues.pressed and count_in.pressed and volume.value > 0
	push_text.text = "%d%%" % int(push.value)
	windup_text.text = "%.2f s" % windup.value
	windup.editable = windup_on.pressed
	custom.editable = custom_on.pressed
	if custom_on.pressed:
		score_label.text = "Score bonus: x%.2f (yours; kept as separate bests)" % custom.value
	else:
		score_label.text = "Score bonus: x%.2f" % BattleScore.assist_bonus(mode, heard, markers.pressed)

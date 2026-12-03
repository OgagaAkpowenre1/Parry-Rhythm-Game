extends Node2D

# Scene: Node2D (this script) with children:
#   Music (AudioStreamPlayer), Enemy (Sprite), Player (Sprite), Ghost (Sprite),
#   Label, Tween, Timer (one-shot countdown, "timeout" connected to _on_Timer_timeout)
# The extra "upcoming frame" ghosts are created in code, so no scene changes for them.

const WINDOW = 0.12        # +/- seconds for a successful parry
const TELEGRAPH = 0.8      # the whole wind-up sequence lasts this long, ending at contact
const SEQ_LEN = 12         # frames per telegraph. MUST match what fighters.py prints
						   # (3 * (--inbetweens + 1); default 12)
const KNOCKBACK = 30       # px the enemy is pushed back (use -30 if mirrored)
const HIT_TIME = 0.14      # enemy shows the hit pose this long after a parry
const STAGGER_TIME = 0.18  # then the stagger pose, unless a telegraph interrupts it
const PLAYER_FLINCH = 0.25 # how long the player shows the hit pose on a miss

# ghosts
const GHOST_MAX_ALPHA = 0.8     # contact-pose ghost, brightest at contact
const NEXT_GHOSTS = 2           # how many upcoming frames are previewed
const GHOST_STRIDE = 2          # how many frames ahead each ghost looks (2 = every other frame)
const NEXT_GHOST_ALPHA = 0.4    # first upcoming-frame ghost; later ones are fainter

export var offset = 0.0    # latency calibration, seconds

const MAP_DIR = "res://songs/test/"
const MAP_FILE = "map.osu"
const MIN_GAP = 0.9        # try 0.5 for denser charts
const START_AFTER = 1.5

const ENEMY_DIR = "res://enemy/gunman_"
const PLAYER_DIR = "res://player/swordsman_"
const DIRS = ["up", "down", "side"]

var attacks = []
var next = 0
var e_tex = {}   # enemy poses
var p_tex = {}   # player poses
var enemy_home = Vector2.ZERO
var keys = {"ui_up": "up", "ui_down": "down", "ui_right": "side"}
var dir_colors = {
	"up": Color("3ec6ff"),
	"down": Color("ff5c8a"),
	"side": Color("ffd23f"),
}
var next_ghosts = []

# reactions, all in song time
var hit_until = 0.0
var hit_dir = "side"
var stagger_until = 0.0
var player_until = 0.0
var player_pose = "idle"

onready var music = $Music
onready var enemy = $Enemy
onready var player = $Player
onready var ghost = $Ghost      # contact-pose ghost
onready var label = $Label
onready var tween = $Tween
onready var timer = $Timer


func _ready():
	var size = get_viewport_rect().size

	# anchor sprites at their feet (generator: hip x = 200, ground y = 420, width 560)
	enemy.centered = false
	player.centered = false
	ghost.centered = false
	player.offset = Vector2(-200, -420)   # generated facing right
	enemy.offset = Vector2(-360, -420)    # generated with --facing left (560 - 200)
	ghost.offset = enemy.offset
	player.position = Vector2(size.x * 0.3, size.y * 0.78)
	enemy.position = Vector2(size.x * 0.7, size.y * 0.78)
	enemy_home = enemy.position
	ghost.position = enemy.position

	# ghosts are drawn behind the enemy and tinted by a shader
	var tint_shader = load("res://silhouette_tint.shader")
	ghost.z_index = -1
	ghost.visible = false
	ghost.material = _make_tint_material(tint_shader)
	for i in range(NEXT_GHOSTS):
		var g = Sprite.new()
		g.centered = false
		g.offset = enemy.offset
		g.z_index = -2
		g.visible = false
		g.material = _make_tint_material(tint_shader)
		add_child(g)
		next_ghosts.append(g)

	# chart + song
	var chart = ChartLoader.load_osu(MAP_DIR + MAP_FILE, MIN_GAP, START_AFTER)
	attacks = chart.attacks
	music.stream = load(MAP_DIR + chart.audio)
	# or, from the tap recorder:
	# attacks = ChartLoader.load_json("user://chart.json")

	# enemy poses
	for pose in ["idle", "stagger"]:
		e_tex[pose] = load(ENEMY_DIR + pose + ".svg")
	for d in DIRS:
		for kind in ["strike_", "hit_", "ghost_"]:
			e_tex[kind + d] = load(ENEMY_DIR + kind + d + ".svg")
		for i in range(SEQ_LEN):
			var key = "seq_%s_%02d" % [d, i]
			e_tex[key] = load(ENEMY_DIR + key + ".svg")

	# player poses
	p_tex["idle"] = load(PLAYER_DIR + "idle.svg")
	for d in DIRS:
		p_tex["strike_" + d] = load(PLAYER_DIR + "strike_" + d + ".svg")
		p_tex["hit_" + d] = load(PLAYER_DIR + "hit_" + d + ".svg")

	timer.start()


func _make_tint_material(shader):
	var m = ShaderMaterial.new()
	m.shader = shader
	return m


func song_time():
	return music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency() + offset


func _process(_delta):
	# countdown label while the timer is running
	if not timer.is_stopped():
		label.text = str(int(ceil(timer.time_left)))
		return
	var t = song_time()

	# which pose does the next attack ask for right now?
	# The telegraph is SEQ_LEN frames at an EQUAL time step, ending exactly at contact.
	var pose = "idle"
	if next < attacks.size():
		var a = attacks[next]
		if t > a.t + WINDOW:
			on_miss(a.dir, t)
			next += 1
		elif t >= a.t:
			pose = "strike_" + a.dir
		elif t > a.t - TELEGRAPH:
			pose = "seq_%s_%02d" % [a.dir, _frame_index(t, a.t)]

	# enemy texture: forced hit pose > telegraph > stagger > idle
	if t < hit_until:
		enemy.texture = e_tex["hit_" + hit_dir]
	elif pose != "idle":
		enemy.texture = e_tex[pose]
	elif t < stagger_until:
		enemy.texture = e_tex["stagger"]
	else:
		enemy.texture = e_tex["idle"]

	# player texture
	if t < player_until:
		player.texture = p_tex[player_pose]
	else:
		player.texture = p_tex["idle"]

	_update_ghosts(t)


# 0 .. SEQ_LEN-1 across the telegraph window (a.t - TELEGRAPH  ->  a.t)
func _frame_index(t, contact):
	var p = (t - (contact - TELEGRAPH)) / TELEGRAPH
	return int(clamp(int(p * SEQ_LEN), 0, SEQ_LEN - 1))


func _update_ghosts(t):
	ghost.visible = false
	for g in next_ghosts:
		g.visible = false
	if next >= attacks.size():
		return
	var a = attacks[next]
	if t >= a.t or t < a.t - TELEGRAPH:
		return

	var p = (t - (a.t - TELEGRAPH)) / TELEGRAPH   # 0 -> 1 as contact approaches
	var idx = _frame_index(t, a.t)
	var base = dir_colors[a.dir]

	# contact ghost: where the hit will land, fading in as it gets closer
	var c = base
	c.a = GHOST_MAX_ALPHA * p * p
	_show_ghost(ghost, e_tex["ghost_" + a.dir], c)

	# upcoming-frame ghosts: where the enemy's body is about to be
	for k in range(NEXT_GHOSTS):
		var fi = idx + (k + 1) * GHOST_STRIDE
		if fi >= SEQ_LEN:
			break   # past the last frame: the contact ghost already covers it
		var fc = base
		fc.a = NEXT_GHOST_ALPHA / float(k + 1)
		_show_ghost(next_ghosts[k], e_tex["seq_%s_%02d" % [a.dir, fi]], fc)


func _show_ghost(g, texture, color):
	g.texture = texture
	g.position = enemy.position
	g.material.set_shader_param("tint", color)
	g.visible = true


func _unhandled_input(event):
	if next >= attacks.size():
		return
	for action in keys:
		if event.is_action_pressed(action):
			var a = attacks[next]
			if keys[action] == a.dir and abs(song_time() - a.t) <= WINDOW:
				next += 1
				on_parry_success(a.dir)
			else:
				label.text = "WRONG / EARLY"


func on_parry_success(dir):
	var t = song_time()
	label.text = "PARRY!"
	hit_dir = dir
	hit_until = t + HIT_TIME
	stagger_until = hit_until + STAGGER_TIME
	player_pose = "strike_" + dir
	player_until = t + HIT_TIME

	# knock back, then ease home
	tween.stop_all()
	enemy.position = enemy_home
	tween.interpolate_property(enemy, "position", enemy_home,
		enemy_home + Vector2(KNOCKBACK, 0), 0.07, Tween.TRANS_QUAD, Tween.EASE_OUT)
	tween.interpolate_property(enemy, "position", enemy_home + Vector2(KNOCKBACK, 0),
		enemy_home, 0.30, Tween.TRANS_QUAD, Tween.EASE_IN_OUT, 0.07)
	tween.start()


func on_miss(dir, t):
	label.text = "MISS"
	player_pose = "hit_" + dir
	player_until = t + PLAYER_FLINCH


func _on_Timer_timeout():
	label.text = "GO!"
	music.play()

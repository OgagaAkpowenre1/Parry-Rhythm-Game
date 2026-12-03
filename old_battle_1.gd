extends Node2D

# Scene: Node2D (this script) with children:
#   Music (AudioStreamPlayer), Enemy (Sprite), Player (Sprite), Ghost (Sprite),
#   Label, Timer (one-shot countdown, "timeout" connected to _on_Timer_timeout)
# (The Tween node is no longer used; you can delete it.)
# Upcoming-frame ghosts and bullets are created in code.
#
# Controls: Up / Down / Right arrows parry that direction. One dodge key (DODGE_ACTION)
# dodges ANY attack; the game picks the matching dodge pose from the attack's direction
# (high -> duck, low -> jump, mid -> sway back).
#
# Chart timing: each attack's "t" is the moment of CONTACT, i.e. when the bullet arrives
# at the player (ranged) or the blow lands (melee). Existing charts work unchanged.

# ---- enemy type -------------------------------------------------------------
# "ranged": fires a bullet that flies for BULLET_TRAVEL seconds and lands at "t"
# "melee" : lunges toward the player during the telegraph and strikes at "t"
# For melee, also set ENEMY_DIR to a melee fighter, e.g. "res://enemy/swordsman_"
const ENEMY_KIND = "melee"#"ranged"
const ENEMY_DIR = "res://enemy2/karate_"#"res://enemy/gunman_"
const PLAYER_DIR = "res://player/swordsman_"

# ---- timing -----------------------------------------------------------------
const WINDOW = 0.12            # +/- seconds around "t" for a successful parry
const TELEGRAPH = 0.8          # melee: wind-up sequence length, ending at contact
const TELEGRAPH_RANGED = 0.5   # ranged: wind-up ends when the gun fires (bullet adds more lead)
const BULLET_TRAVEL = 0.5      # seconds the bullet flies; total warning = telegraph + travel
const STRIKE_SHOW = 0.2        # how long the strike pose stays up
const SEQ_LEN = 12             # frames per telegraph. MUST match what fighters.py prints

# ---- layout -----------------------------------------------------------------
const PLAYER_X = 0.35          # fractions of screen width / height
const ENEMY_X = 0.65
const GROUND_Y = 0.78
const MELEE_REACH = 210.0      # px from enemy hip to player hip when a melee blow lands
const LUNGE_START = 0.4        # lunge begins this far (0-1) into the telegraph
const LUNGE_RETURN = 4.0       # how fast the enemy retreats afterwards (higher = faster)
const KNOCKBACK = 30           # px the enemy is pushed back by a parry
const KNOCK_RETURN = 12.0

# ---- reactions --------------------------------------------------------------
const HIT_TIME = 0.14
const STAGGER_TIME = 0.18
const PLAYER_FLINCH = 0.25

# ---- dodge ------------------------------------------------------------------
const DODGE_ACTION = "ui_dodge"  # Space / Enter by default. Add a custom input action later.
const DODGE_WINDOW = 0.12         # +/- seconds around "t" for a successful dodge
const DODGE_TIME = 0.3            # how long the dodge pose is held
const DODGE_LOCKOUT = 0.5         # a mistimed dodge locks the key out this long (stops mashing)

# ---- ghosts -----------------------------------------------------------------
const GHOST_MAX_ALPHA = 0.8
const NEXT_GHOSTS = 2
const GHOST_STRIDE = 2
const NEXT_GHOST_ALPHA = 0.4

export var offset = 0.0        # latency calibration, seconds

const MAP_DIR = "res://songs/rfc/"
const MAP_FILE = "map.osu"
const MIN_GAP = 0.9            # try 0.5 for denser charts
const START_AFTER = 1.5
const DIRS = ["up", "down", "side"]

# Bullet start (relative to the enemy's feet, enemy faces left) and aim point (relative to
# the player's feet). These are eyeballed from the poses; nudge them until bullets leave
# the muzzle and land on the body convincingly.
var muzzle = {
	"up": Vector2(-50, -310),
	"side": Vector2(-120, -200),
	"down": Vector2(-70, -100),
}
var aim = {
	"up": Vector2(0, -260),
	"side": Vector2(0, -190),
	"down": Vector2(0, -70),
}
var dir_colors = {
	"up": Color("3ec6ff"),
	"down": Color("ff5c8a"),
	"side": Color("ffd23f"),
}

var attacks = []
var anim_i = 0           # which attack the enemy is currently animating
var input_i = 0          # which attack the player is currently being judged on
var fired = false        # has the bullet for attacks[anim_i] been spawned?
var ranged = true
var telegraph = TELEGRAPH
var e_tex = {}
var p_tex = {}
var keys = {"ui_up": "up", "ui_down": "down", "ui_right": "side"}
var next_ghosts = []
var bullets = []

var enemy_home = Vector2.ZERO
var lunge_dist = 0.0
var lunge = 0.0
var knock = 0.0

# reactions, all in song time
var hit_until = 0.0
var hit_dir = "side"
var stagger_until = 0.0
var player_until = 0.0
var player_pose = "idle"
var dodge_locked_until = 0.0

onready var music = $Music
onready var enemy = $Enemy
onready var player = $Player
onready var ghost = $Ghost      # contact-pose ghost
onready var label = $Label
onready var timer = $Timer


func _ready():
	var size = get_viewport_rect().size
	ranged = (ENEMY_KIND == "ranged")
	telegraph = TELEGRAPH_RANGED if ranged else TELEGRAPH

	# anchor sprites at their feet (generator: hip x = 200, ground y = 420, width 560)
	enemy.centered = false
	player.centered = false
	ghost.centered = false
	player.offset = Vector2(-200, -420)   # generated facing right
	enemy.offset = Vector2(-360, -420)    # generated with --facing left (560 - 200)
	ghost.offset = enemy.offset
	player.position = Vector2(size.x * PLAYER_X, size.y * GROUND_Y)
	enemy.position = Vector2(size.x * ENEMY_X, size.y * GROUND_Y)
	enemy_home = enemy.position
	ghost.position = enemy.position

	# melee enemies close the gap so the blow lands at striking range
	if not ranged:
		lunge_dist = max(0.0, (enemy_home.x - player.position.x) - MELEE_REACH)

	# ghosts are drawn behind the enemy and tinted by a shader
	var tint_shader = load("res://silhouette_tint.shader")
	ghost.z_index = -1
	ghost.visible = false
	ghost.material = _make_tint_material(tint_shader)
	for _i in range(NEXT_GHOSTS):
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
		p_tex["dodge_" + d] = load(PLAYER_DIR + "dodge_" + d + ".svg")

	timer.start()


func _make_tint_material(shader):
	var m = ShaderMaterial.new()
	m.shader = shader
	return m


func song_time():
	return music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency() + offset


# When the enemy's strike pose appears. Ranged: the moment the gun fires, which is
# BULLET_TRAVEL before the chart time. Melee: the chart time itself.
func anim_time(a):
	return a.t - (BULLET_TRAVEL if ranged else 0.0)


func _process(delta):
	# countdown label while the timer is running
	if not timer.is_stopped():
		label.text = str(int(ceil(timer.time_left)))
		return
	var t = song_time()

	# 1. judging: did the player let the current attack land?
	if input_i < attacks.size() and t > attacks[input_i].t + max(WINDOW, DODGE_WINDOW):
		on_miss(input_i, t)
		input_i += 1

	# 2. enemy animation, driven by its own pointer so it can already be winding up
	#    for the next attack while the last bullet is still in the air
	var phase = "idle"
	var pose = "idle"
	var p = 0.0
	if anim_i < attacks.size():
		var a = attacks[anim_i]
		var ta = anim_time(a)
		if t >= ta + STRIKE_SHOW:
			anim_i += 1
			fired = false
		elif t >= ta:
			phase = "strike"
			pose = "strike_" + a.dir
			if not fired:
				fired = true
				if ranged:
					spawn_bullet(anim_i)
		elif t > ta - telegraph:
			phase = "tele"
			p = (t - (ta - telegraph)) / telegraph      # 0 -> 1 across the telegraph
			pose = "seq_%s_%02d" % [a.dir, _frame_index(p)]

	# 3. enemy position: lunge in (melee), knockback after a parry
	var target = 0.0
	if phase == "tele":
		target = lunge_curve(p)
	elif phase == "strike":
		target = lunge_dist
	if target >= lunge:
		lunge = target
	else:
		lunge = lerp(lunge, target, min(1.0, LUNGE_RETURN * delta))
	knock = lerp(knock, 0.0, min(1.0, KNOCK_RETURN * delta))
	enemy.position = Vector2(enemy_home.x - lunge + knock, enemy_home.y)

	# 4. enemy texture: forced hit pose > telegraph/strike > stagger > idle
	if t < hit_until:
		enemy.texture = e_tex["hit_" + hit_dir]
	elif pose != "idle":
		enemy.texture = e_tex[pose]
	elif t < stagger_until:
		enemy.texture = e_tex["stagger"]
	else:
		enemy.texture = e_tex["idle"]

	# 5. player texture
	if t < player_until:
		player.texture = p_tex[player_pose]
	else:
		player.texture = p_tex["idle"]

	_update_ghosts(phase, p)
	_update_bullets(t)


# 0 .. SEQ_LEN-1 across the telegraph (p runs 0 -> 1)
func _frame_index(p):
	return int(clamp(int(p * SEQ_LEN), 0, SEQ_LEN - 1))


# how far the melee enemy has lunged at telegraph progress p (eases in toward contact)
func lunge_curve(p):
	if lunge_dist <= 0.0 or p <= LUNGE_START:
		return 0.0
	var u = clamp((p - LUNGE_START) / (1.0 - LUNGE_START), 0.0, 1.0)
	return lunge_dist * u * u


# ---- ghosts -----------------------------------------------------------------

func _update_ghosts(phase, p):
	ghost.visible = false
	for g in next_ghosts:
		g.visible = false
	if phase != "tele":
		return
	var a = attacks[anim_i]
	var idx = _frame_index(p)
	var base = dir_colors[a.dir]

	# contact ghost: where the hit will land, including where a lunging enemy ends up
	var c = base
	c.a = GHOST_MAX_ALPHA * p * p
	_show_ghost(ghost, e_tex["ghost_" + a.dir], c,
		Vector2(enemy_home.x - lunge_dist, enemy_home.y))

	# upcoming-frame ghosts: where the enemy's body is about to be
	for k in range(NEXT_GHOSTS):
		var fi = idx + (k + 1) * GHOST_STRIDE
		if fi >= SEQ_LEN:
			break
		var fc = base
		fc.a = NEXT_GHOST_ALPHA / float(k + 1)
		var fp = float(fi) / SEQ_LEN
		_show_ghost(next_ghosts[k], e_tex["seq_%s_%02d" % [a.dir, fi]], fc,
			Vector2(enemy_home.x - lunge_curve(fp), enemy_home.y))


func _show_ghost(g, texture, color, pos):
	g.texture = texture
	g.position = pos
	g.material.set_shader_param("tint", color)
	g.visible = true


# ---- bullets ----------------------------------------------------------------
# A bullet is just a position computed from the song clock:
#   position = lerp(muzzle, player, (song_time - fire_time) / travel_time)
# so it can never drift out of sync with the music.

func spawn_bullet(i):
	var a = attacks[i]
	var from = enemy_home + muzzle[a.dir]
	var to = player.position + aim[a.dir]

	var node = Node2D.new()
	node.z_index = 1
	var trail = Polygon2D.new()
	trail.polygon = PoolVector2Array([Vector2(-70, 0), Vector2(-6, -5), Vector2(4, 0), Vector2(-6, 5)])
	trail.color = dir_colors[a.dir]
	node.add_child(trail)
	var head = Polygon2D.new()
	head.polygon = _circle(6.0)
	head.color = Color(1, 1, 1)
	node.add_child(head)
	node.position = from
	node.rotation = (to - from).angle()
	add_child(node)

	bullets.append({"node": node, "from": from, "to": to,
		"t0": anim_time(a), "t1": a.t, "idx": i, "dodged": false})


func _update_bullets(t):
	for b in bullets.duplicate():
		var p = (t - b.t0) / (b.t1 - b.t0)
		if not b.dodged:
			p = clamp(p, 0.0, 1.0)         # stops at the player until parried or missed
		b.node.position = b.from.linear_interpolate(b.to, p)   # dodged: flies on past
		var limit = 0.5 if b.dodged else max(WINDOW, DODGE_WINDOW) + 0.05
		if t > b.t1 + limit:               # safety net / cleanup of dodged bullets
			_remove_bullet(b)


func _remove_bullet(b):
	b.node.queue_free()
	bullets.erase(b)


func _remove_bullet_for(idx):
	for b in bullets:
		if b.idx == idx:
			_remove_bullet(b)
			return


func _circle(radius, steps = 12):
	var pts = PoolVector2Array()
	for i in range(steps):
		var ang = TAU * i / steps
		pts.append(Vector2(cos(ang), sin(ang)) * radius)
	return pts


# ---- input / outcomes -------------------------------------------------------

func _unhandled_input(event):
	if event.is_action_pressed(DODGE_ACTION) and not event.is_echo():
		try_dodge()
		return
	if input_i >= attacks.size():
		return
	for action in keys:
		if event.is_action_pressed(action):
			var j = attacks[input_i]
			if keys[action] == j.dir and abs(song_time() - j.t) <= WINDOW:
				var idx = input_i
				input_i += 1
				on_parry_success(idx)
			else:
				label.text = "WRONG / EARLY"


func on_parry_success(idx):
	var t = song_time()
	var dir = attacks[idx].dir
	label.text = "PARRY!"
	_remove_bullet_for(idx)
	hit_dir = dir
	hit_until = t + HIT_TIME
	stagger_until = hit_until + STAGGER_TIME
	player_pose = "strike_" + dir
	player_until = t + HIT_TIME
	knock = KNOCKBACK


# One button, any direction. The pose played is chosen from the incoming attack.
func try_dodge():
	var t = song_time()
	if t < dodge_locked_until:
		return
	var dir = "side"
	if input_i < attacks.size():
		var j = attacks[input_i]
		dir = j.dir
		if abs(t - j.t) <= DODGE_WINDOW:
			var idx = input_i
			input_i += 1
			on_dodge_success(idx)
			return
	# mistimed: you still flinch into the pose, but the key locks out briefly
	label.text = "WHIFF"
	dodge_locked_until = t + DODGE_LOCKOUT
	player_pose = "dodge_" + dir
	player_until = t + DODGE_TIME


# Unlike a parry, a dodge doesn't hurt the enemy: no stagger, the bullet flies on past.
func on_dodge_success(idx):
	var t = song_time()
	label.text = "DODGE!"
	for b in bullets:
		if b.idx == idx:
			b.dodged = true
	player_pose = "dodge_" + attacks[idx].dir
	player_until = t + DODGE_TIME


func on_miss(idx, t):
	label.text = "MISS"
	_remove_bullet_for(idx)
	player_pose = "hit_" + attacks[idx].dir
	player_until = t + PLAYER_FLINCH


func _on_Timer_timeout():
	label.text = "GO!"
	music.play()

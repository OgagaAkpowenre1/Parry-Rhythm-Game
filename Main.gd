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
# Attack kinds (set per attack in the chart):
#   either : parry OR dodge works. No marker.
#   parry  : must be parried. Marked with a ringed diamond (direction colour). Dodging it fails.
#   dodge  : must be dodged. Marked with a red X, red effects. Parrying it fails.
# Using the wrong answer on a parry-only / dodge-only attack counts as getting hit.
#
# Winning: every parry drains the enemy's rhythm bar; dodging gives nothing back, and getting
# hit lets it recover some. Parry enough (BREAK_RATIO of the parry-able attacks) and its rhythm
# BREAKS: it collapses and the fight ends. Otherwise you just outlast it: the song ends and
# you SURVIVE. The results screen shows how it went; Enter plays again.
#
# Rhythm variety (set per attack in the chart):
#   doubles : two attacks close together. The second wind-up is squeezed into the gap, and a
#             ghost of the follow-up appears during the first so the combo can be read.
#   "delay" : seconds the enemy waits, trembling, at the wind-up before snapping through.
#             The ghost stays faint and steady while it waits, so it doesn't give away the beat.
#   "fake"  : a feint. It winds up like a real attack, then pulls back. Its ghost FLICKERS.
#             Pressing parry/dodge on a feint gets you hit ("FEINT!").
#
# AUDIO CUES: the whole chart is baked into one audio track (audio_cues.gd) that plays in sync with
# the song, so you can hear what is coming: two lead-in ticks, then the contact sound. Pitch =
# direction (up high, down low), sound = kind (wooden tick / metallic ping / airy whoosh), a wobble
# = feint, a sustained tone = hold note, a rattle = the enemy waiting (delay). Delays do NOT fool
# the ear: the ticks always count down to the real contact moment. F5 turns them on / off.
#
# HOLD NOTES ("hold" = how many seconds the attack lasts)
#   Ranged enemy : fires a BEAM for that long. Its head reaches you at "t", its tail at t + hold.
#   Melee enemy  : keeps up a BARRAGE of strikes for that long, all in one direction.
#   You press the answer at "t" as usual, then KEEP THE KEY DOWN until the beam runs out / the
#   barrage ends (the bar above your head drains). Hold the matching direction key to block,
#   or the dodge key to evade (parry-only / dodge-only attacks still need their own answer).
#   Let go early and you take it (DROPPED!); holding through the end counts as success.
#   Blocking a hold drains the enemy's rhythm in proportion to its length.
#
# Chart timing: each attack's "t" is the moment of CONTACT, i.e. when the bullet arrives
# at the player (ranged) or the blow lands (melee). Existing charts work unchanged.

# ---- enemy type -------------------------------------------------------------
# "ranged": fires a bullet that flies for BULLET_TRAVEL seconds and lands at "t"
# "melee" : lunges toward the player during the telegraph and strikes at "t"
# For melee, also set ENEMY_DIR to a melee fighter, e.g. "res://enemy/swordsman_"
const ENEMY_KIND = "ranged"
const ENEMY_DIR = "res://gunman/gunman_"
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
const DODGE_ACTION = "ui_accept"  # Space / Enter by default. Add a custom input action later.
const DODGE_WINDOW = 0.12         # +/- seconds around "t" for a successful dodge
const DODGE_LOCKOUT = 0.5         # a mistimed dodge locks the key out this long (stops mashing)

# ---- player animation -------------------------------------------------------
# The pose appears INSTANTLY on input (no lag), is held briefly, then eases back to idle
# through recovery frames.
const PLAYER_POSE_TIME = 0.12         # strike / hit pose hold
const DODGE_POSE_TIME = 0.2           # dodge pose hold
const PLAYER_REC_TIME = 0.25     # time spent easing back to idle
const REC_FRAMES = 4             # MUST match fighters.py --recover-frames (default 4)
const IDLE_FRAMES = 8            # MUST match fighters.py --idle-frames (default 8)
const IDLE_PERIOD = 1.0          # seconds per breathing cycle; set to a beat length to bob in time

# ---- feedback ---------------------------------------------------------------
const MSG_TIME = 0.6             # how long label messages stay up (seconds)
var sfx_db = {"parry": 0.0, "whiff": -8.0, "dodge": -4.0, "hit": -2.0}
const SFX_PITCH_VARIATION = 0.06  # +/- random pitch so repeats don't sound identical

# ---- ghosts -----------------------------------------------------------------
const GHOST_MAX_ALPHA = 0.8
const NEXT_GHOSTS = 2
const GHOST_STRIDE = 2
const NEXT_GHOST_ALPHA = 0.4

# ---- rhythm variety -----------------------------------------------------------
const TELE_MIN = 0.12            # shortest wind-up when attacks are packed tightly (doubles)
const COMBO_GAP = 0.6            # an attack this close behind another is previewed by a ghost
const FOLLOW_GHOST_ALPHA = 0.4
const DELAY_GHOST_ALPHA = 0.25    # delayed strikes: faint, steady ghost while the enemy waits
const FAKE_RETRACT = 0.3         # how long a feint takes to pull back
const FLICKER_HZ = 14.0          # a feint's ghost flickers: its rhythm is wavering

var offset = 0.0               # seconds; loaded from the saved calibration in _ready
var _last_time = 0.0           # keeps the song clock from ever running backwards

# ---- enemy rhythm (the win condition) -----------------------------------------------
const BREAK_RATIO = 0.8          # parry this share of the parry-able attacks to break the enemy
const REGAIN_ON_HIT = 0.5        # a mistake gives the enemy back this many parries' worth
const ENEMY_MIN_ALPHA = 0.45     # the enemy fades toward this as its rhythm runs out
const RESULT_DELAY = 1.6         # seconds between the break and the results screen
const SHOW_RHYTHM_METER = true

# ---- audio cues ------------------------------------------------------------------------
const CUE_VOLUME_DB = 6.0         # relative to the song; F5 toggles them

# ---- hold notes ------------------------------------------------------------------------
const HOLD_END_WINDOW = 0.15       # letting go this close to the end counts as holding all the way
const HOLD_WEIGHT_PER_SEC = 0.75   # a blocked hold drains this much extra rhythm per second
const HOLD_BAR_LEAD = 1.0          # the hold bar appears this long before the note
const HOLD_BAR_PX_PER_SEC = 140.0
const HOLD_BAR_H = 12.0
const FLURRY_HZ = 7.0              # melee: strikes per second during a hold

# ---- timing diagnostics -----------------------------------------------------
const SHOW_HIT_METER = true             # F3 toggles it while playing
const ATTEMPT_RADIUS = 0.35             # presses this close to an attack count as attempts at it
const CALIBRATION_SCENE = "res://calibration.tscn"   # F4 opens it

const MAP_DIR = "res://songs/ml/"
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

var dodge_color = Color("ff3b3b")    # dodge-only attacks, whatever their direction
const MARKER_OFFSET = Vector2(-20, -320)   # kind marker above the enemy's head

var attacks = []
var anim_i = 0           # which attack the enemy is currently animating
var input_i = 0          # which attack the player is currently being judged on
var next_fire = 0         # the next attack whose firing moment has not come yet
var ranged = true
var telegraph = TELEGRAPH
var e_tex = {}
var p_tex = {}
var keys = {"ui_up": "up", "ui_down": "down", "ui_right": "side"}
var next_ghosts = []
var bullets = []

var enemy_home = Vector2.ZERO
var lunge_dist = 0.0
var cfg = {}                     # settings handed to FightKit (the shared timeline code)
var lunge = 0.0
var knock = 0.0

# reactions, all in song time
var hit_until = 0.0
var hit_dir = "side"
var stagger_until = 0.0
var player_pose = "idle"
var player_start = -999.0
var player_hold = 0.0
var label_clear_at = 0.0
var sfx = {}
var meter = null
var marker = null
var follow_ghost = null
var rhythm_total = 1.0           # rhythm units the enemy starts with
var rhythm_left = 1.0
var rhythm_meter = null
var broken = false
var ended = false
var result_at = 0.0
var stats = {"parries": 0, "dodges": 0, "holds": 0, "hits": 0, "feints": 0}
var timing_sum = 0.0             # signed, ms (+ = late)
var timing_abs = 0.0
var timing_n = 0
var marker_key = ""
var dodge_locked_until = 0.0
var cue_player = null            # plays the baked cue track alongside the song
var cues_on = true
var holding = null               # a hold note in progress: {"idx", "mode", "dir", "end", "credited"}
var hold_outcome = {}            # attack index -> "parry" | "dodge" | "hit": how a hold was answered
var beam_pool = []               # [{"node", "outer", "core"}]
var spark = null                 # flashes where a held block is taking the beam / barrage
var hold_bar_bg = null
var hold_bar_fill = null

onready var music = $Music
onready var enemy = $Enemy
onready var player = $Player
onready var ghost = $Ghost      # contact-pose ghost
onready var label = $Label
onready var timer = $Timer


func _ready():
	var size = get_viewport_rect().size
	offset = GameSettings.get_offset()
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
	for i in range(NEXT_GHOSTS):
		var g = Sprite.new()
		g.centered = false
		g.offset = enemy.offset
		g.z_index = -2
		g.visible = false
		g.material = _make_tint_material(tint_shader)
		add_child(g)
		next_ghosts.append(g)
	follow_ghost = Sprite.new()      # previews the NEXT attack when it follows closely (doubles)
	follow_ghost.centered = false
	follow_ghost.offset = enemy.offset
	follow_ghost.z_index = -3
	follow_ghost.visible = false
	follow_ghost.material = _make_tint_material(tint_shader)
	add_child(follow_ghost)

	# chart + song
	var chart = ChartLoader.load_osu(MAP_DIR + MAP_FILE, MIN_GAP, START_AFTER)
	attacks = chart.attacks
	music.stream = load(MAP_DIR + chart.audio)
	# or, from the tap recorder:
	# attacks = ChartLoader.load_json("user://chart.json")
	cfg = {
		"ranged": ranged,
		"telegraph": telegraph,
		"travel": BULLET_TRAVEL,
		"seq_len": SEQ_LEN,
		"strike_show": STRIKE_SHOW,
		"fake_retract": FAKE_RETRACT,
		"tele_min": TELE_MIN,
		"lunge_dist": lunge_dist,
		"lunge_start": LUNGE_START,
		"idle_frames": IDLE_FRAMES,
		"idle_period": IDLE_PERIOD,
		"rec_frames": REC_FRAMES,
		"flurry_hz": FLURRY_HZ,
		"ghost_max": GHOST_MAX_ALPHA,
		"delay_ghost": DELAY_GHOST_ALPHA,
		"follow_ghost": FOLLOW_GHOST_ALPHA,
		"next_ghost": NEXT_GHOST_ALPHA,
		"combo_gap": COMBO_GAP,
	}
	_prepare_attacks()

	# the enemy's rhythm: enough for BREAK_RATIO of the attacks that can be parried
	var parryable = 0.0
	for a in attacks:
		if not is_fake(a) and kind_of(a) != "dodge":
			parryable += parry_weight(a)          # a hold note is worth more than a single parry
	rhythm_total = max(1.0, parryable * BREAK_RATIO)
	rhythm_left = rhythm_total
	if SHOW_RHYTHM_METER:
		rhythm_meter = load("res://rhythm_meter.gd").new()
		rhythm_meter.position = Vector2(size.x * 0.5, 44)
		rhythm_meter.z_index = 10
		add_child(rhythm_meter)
	music.connect("finished", self, "_on_song_finished")

	# audio cues: baked into ONE track, so they are sample-accurate against the song. Always baked,
	# so F5 can switch them on later even if they started off.
	cues_on = GameSettings.get_cues()
	if music.stream != null:
		cue_player = AudioStreamPlayer.new()
		cue_player.stream = AudioCues.new().bake(attacks, cfg, music.stream.get_length())
		cue_player.volume_db = CUE_VOLUME_DB if cues_on else -80.0
		add_child(cue_player)

	# block sparks and the hold bar (drawn in code)
	spark = Polygon2D.new()
	spark.color = Color(1, 1, 1, 0.9)
	spark.z_index = 6
	spark.visible = false
	add_child(spark)
	hold_bar_bg = Polygon2D.new()
	hold_bar_bg.color = Color(0, 0, 0, 0.55)
	hold_bar_bg.z_index = 8
	hold_bar_bg.visible = false
	add_child(hold_bar_bg)
	hold_bar_fill = Polygon2D.new()
	hold_bar_fill.z_index = 9
	hold_bar_fill.visible = false
	add_child(hold_bar_fill)

	# enemy poses
	for pose in ["idle", "stagger"]:
		e_tex[pose] = load(ENEMY_DIR + pose + ".svg")
	for d in DIRS:
		for kind in ["strike_", "strike_dodge_", "hit_", "ghost_"]:
			e_tex[kind + d] = load(ENEMY_DIR + kind + d + ".svg")
		for i in range(SEQ_LEN):
			var key = "seq_%s_%02d" % [d, i]
			e_tex[key] = load(ENEMY_DIR + key + ".svg")

	# enemy idle loop and recoveries (strike follow-through, hit -> idle)
	for i in range(IDLE_FRAMES):
		var ik = "idle_%02d" % i
		e_tex[ik] = load(ENEMY_DIR + ik + ".svg")
	for d in DIRS:
		for kind in ["strike_", "hit_"]:
			for i in range(REC_FRAMES):
				var rk = "rec_%s%s_%d" % [kind, d, i]
				e_tex[rk] = load(ENEMY_DIR + rk + ".svg")

	# player poses
	p_tex["idle"] = load(PLAYER_DIR + "idle.svg")
	for i in range(IDLE_FRAMES):
		var pik = "idle_%02d" % i
		p_tex[pik] = load(PLAYER_DIR + pik + ".svg")
	for d in DIRS:
		p_tex["strike_" + d] = load(PLAYER_DIR + "strike_" + d + ".svg")
		p_tex["hit_" + d] = load(PLAYER_DIR + "hit_" + d + ".svg")
		p_tex["dodge_" + d] = load(PLAYER_DIR + "dodge_" + d + ".svg")
		for kind in ["strike_", "hit_", "dodge_"]:
			for i in range(REC_FRAMES):
				var key = "rec_%s%s_%d" % [kind, d, i]
				p_tex[key] = load(PLAYER_DIR + key + ".svg")

	# sound effects (put the .wav files in res://sfx/)
	for n in ["parry", "whiff", "dodge", "hit"]:
		var sp = AudioStreamPlayer.new()
		sp.stream = load("res://sfx/%s.wav" % n)
		sp.volume_db = sfx_db[n]
		add_child(sp)
		sfx[n] = sp

	# hit-error meter
	if SHOW_HIT_METER:
		meter = load("res://hit_meter.gd").new()
		meter.position = Vector2(size.x * 0.5, size.y * 0.9)
		meter.window_ms = WINDOW * 1000.0
		meter.z_index = 10
		add_child(meter)

	timer.start()


func _make_tint_material(shader):
	var m = ShaderMaterial.new()
	m.shader = shader
	return m


# Godot reports the audio position in chunks, and the latency terms can wobble, so the raw
# value can occasionally step backwards. Never let the game clock do that.
func song_time():
	var t = music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency() + offset
	_last_time = max(t, _last_time)
	return _last_time


# When the enemy's strike pose appears. Ranged: the moment the gun fires, which is
# BULLET_TRAVEL before the chart time. Melee: the chart time itself.
func anim_time(a):
	return FightKit.anim_time(a, cfg)


func is_fake(a):
	return a.get("fake", false)


# Works out how each attack's animation is laid out in time:
#   tele : length of the wind-up (normally TELEGRAPH, squeezed when attacks are packed tightly)
#   delay : extra seconds the enemy waits at the wind-up keyframe before striking (delayed strike)
#   show : how long the strike (or a feint's pull-back) stays up, capped so quick follow-ups fit
func _prepare_attacks():
	attacks = FightKit.prepare(attacks, cfg)


func _process(delta):
	# countdown label while the timer is running
	if not timer.is_stopped():
		label.text = str(int(ceil(timer.time_left)))
		return
	var t = song_time()

	# messages fade after MSG_TIME instead of staying forever
	if label.text != "" and t > label_clear_at:
		label.text = ""

	# 1. judging: did the player let the current attack land? (a feint nobody fell for is fine)
	if input_i < attacks.size():
		var j = attacks[input_i]
		if t > j.t + max(WINDOW, DODGE_WINDOW):
			if not is_fake(j):
				on_miss(input_i, t)
			input_i += 1

	# 2. a hold note the player is in the middle of: is the key still down?
	_update_holding(t)

	# 3. ranged enemies fire a bullet at their firing moment (hold notes use a beam instead)
	while next_fire < attacks.size() and t >= anim_time(attacks[next_fire]):
		var shot = attacks[next_fire]
		if ranged and not is_fake(shot) and FightKit.hold_len(shot) <= 0.0:
			spawn_bullet(next_fire)
		next_fire += 1

	# 4. what the enemy is doing: the same shared function the editor preview uses
	var st = FightKit.state_at(attacks, t, cfg)
	var phase = st.phase
	var pose = st.pose
	var ff = st.ff
	var cur = null
	if st.i >= 0:
		cur = attacks[st.i]
		anim_i = st.i

	# 5. enemy position: lunge in (melee), tremble, knockback after a parry
	var target = 0.0
	if phase == "tele" or phase == "fakeout":
		target = lunge_curve(ff / SEQ_LEN)
	elif phase == "strike" or phase == "channel":
		target = lunge_dist
	if target >= lunge:
		lunge = target
	else:
		lunge = lerp(lunge, target, min(1.0, LUNGE_RETURN * delta))
	knock = lerp(knock, 0.0, min(1.0, KNOCK_RETURN * delta))
	var shake = FightKit.shake_at(attacks, st, t, cfg)
	enemy.position = Vector2(enemy_home.x - lunge + knock, enemy_home.y) + shake

	# 6. enemy texture: forced hit pose > telegraph / strike / hold > stagger > idle
	if t < hit_until:
		enemy.texture = e_tex["hit_" + hit_dir]
	elif pose != "idle":
		enemy.texture = e_tex[pose]
	elif broken:
		enemy.texture = e_tex["stagger"]            # a broken enemy stays slumped
	elif t < stagger_until:
		enemy.texture = e_tex[FightKit.rec_key("hit_" + hit_dir, t - hit_until, STAGGER_TIME, cfg)]
	else:
		enemy.texture = e_tex[FightKit.idle_key(t, cfg)]

	# 7. player texture
	_update_player(t)

	# the enemy fades as its rhythm runs out; once it breaks, the music fades and results follow
	enemy.modulate = Color(1, 1, 1, lerp(1.0, ENEMY_MIN_ALPHA, 1.0 - rhythm_left / rhythm_total))
	if broken and not ended:
		music.volume_db = lerp(music.volume_db, -30.0, min(1.0, 1.2 * delta))
		if t > result_at:
			_show_results()

	_update_ghosts(t, st)
	_update_marker(phase)
	_update_bullets(t)
	_update_beams(t)
	_update_sparks(t)
	_update_hold_bar(t)


# ---- wind-up timeline ---------------------------------------------------------
# The maths for this lives in fight_kit.gd, shared with the editor preview (fight_stage.gd).
# The functions below just hand over to it.
# The wind-up is SEQ_LEN frames at an equal time step. Frame 8 of 12 is the wind-up keyframe.
# A delayed strike plays frames 0-8, WAITS there for "delay" seconds, then plays the last
# frames at the normal speed. With delay = 0 this is the same uniform mapping as before.

func _delay_idx():
	return FightKit.delay_idx(cfg)


# [when the delay starts, when it ends]
func _delay_times(a, ta):
	return FightKit.delay_times(a, ta, cfg)


# position in the sequence, in frames, at song time t
func _frame_float(t, ta, a):
	return FightKit.frame_float(t, ta, a, cfg)


# 0 .. SEQ_LEN-1
func _frame_index(ff):
	return FightKit.frame_index(ff, cfg)


# how far the melee enemy has lunged at sequence progress p (0-1; eases in toward contact)
func lunge_curve(p):
	return FightKit.lunge_curve(p, cfg)


# ---- ghosts -----------------------------------------------------------------

# a feint's ghost flickers (its rhythm is wavering); everything else is steady
func _flicker(t, a):
	if is_fake(a):
		return 0.55 + 0.45 * sin(t * TAU * FLICKER_HZ)
	return 1.0


func _update_ghosts(t, st):
	ghost.visible = false
	follow_ghost.visible = false
	for g in next_ghosts:
		g.visible = false
	for spec in FightKit.ghost_specs(attacks, st, t, cfg, NEXT_GHOSTS, GHOST_STRIDE):
		var g = null
		if spec.slot == "contact":
			g = ghost
		elif spec.slot == "follow":
			g = follow_ghost
		else:
			var k = int(spec.slot.substr(4))          # "next0", "next1", ...
			if k < next_ghosts.size():
				g = next_ghosts[k]
		if g != null:
			_show_ghost(g, e_tex[spec.tex], spec.color, Vector2(enemy_home.x - spec.lunge, enemy_home.y))


func _show_ghost(g, texture, color, pos):
	g.texture = texture
	g.position = pos
	g.material.set_shader_param("tint", color)
	g.visible = true


# ---- attack kinds -------------------------------------------------------------
# Colour alone isn't enough (colour-blind players), so each kind also has a shape.

func kind_of(a):
	return a.get("kind", "either")     # charts without a kind are "either"


func attack_color(a):
	if kind_of(a) == "dodge":
		return dodge_color
	return dir_colors[a.dir]


func make_marker(a):
	return FightKit.make_marker(a)


func _bar(angle_deg, half_len, half_w):
	var r = deg2rad(angle_deg)
	var pts = PoolVector2Array()
	for c in [Vector2(-half_len, -half_w), Vector2(half_len, -half_w),
			Vector2(half_len, half_w), Vector2(-half_len, half_w)]:
		pts.append(c.rotated(r))
	return pts


# the marker over the enemy's head while it winds up and strikes (bullets carry their own)
func _update_marker(phase):
	if phase == "tele" or phase == "strike" or phase == "fakeout" or phase == "channel":
		var a = attacks[anim_i]
		var key = "%s_%s" % [kind_of(a), a.dir]
		if key != marker_key:
			_clear_marker()
			marker_key = key
			marker = make_marker(a)
			if marker:
				marker.z_index = 5
				add_child(marker)
		if marker:
			marker.position = enemy.position + MARKER_OFFSET
	else:
		_clear_marker()


func _clear_marker():
	if marker:
		marker.queue_free()
	marker = null
	marker_key = ""


# ---- bullets ----------------------------------------------------------------
# A bullet is just a position computed from the song clock:
#   position = lerp(muzzle, player, (song_time - fire_time) / travel_time)
# so it can never drift out of sync with the music.

func spawn_bullet(i):
	var a = attacks[i]
	var from = enemy_home + muzzle[a.dir]
	var to = player.position + aim[a.dir]

	var node = Node2D.new()          # moves; never rotates, so the marker stays upright
	node.z_index = 1
	var body = Node2D.new()          # rotated toward the player
	body.rotation = (to - from).angle()
	node.add_child(body)
	var trail = Polygon2D.new()
	trail.polygon = PoolVector2Array([Vector2(-70, 0), Vector2(-6, -5), Vector2(4, 0), Vector2(-6, 5)])
	trail.color = attack_color(a)
	body.add_child(trail)
	var head = Polygon2D.new()
	head.polygon = _circle(6.0)
	head.color = Color(1, 1, 1)
	body.add_child(head)
	var mk = make_marker(a)
	if mk:
		mk.position = Vector2(0, -26)
		node.add_child(mk)
	node.position = from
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


# ---- player animation ---------------------------------------------------------
# pose shown instantly -> held for `hold` seconds -> recovery frames -> idle

func set_player(pose, hold, t):
	player_pose = pose
	player_hold = hold
	player_start = t


func _update_player(t):
	var e = t - player_start
	if player_pose == "idle" or e < 0.0:
		player.texture = p_tex[FightKit.idle_key(t + 0.4, cfg)]
	elif e < player_hold:
		player.texture = p_tex[player_pose]
	elif e < player_hold + PLAYER_REC_TIME:
		var idx = int(clamp(int((e - player_hold) / PLAYER_REC_TIME * REC_FRAMES), 0, REC_FRAMES - 1))
		player.texture = p_tex["rec_%s_%d" % [player_pose, idx]]
	else:
		player.texture = p_tex[FightKit.idle_key(t + 0.4, cfg)]


# ---- feedback -----------------------------------------------------------------

# Log how early/late a press was relative to its attack (ms, negative = early).
# Only presses aimed at an attack count, so random mashing doesn't pollute the average.
func record_error(delta):
	if meter and abs(delta) <= ATTEMPT_RADIUS:
		meter.add(delta * 1000.0)


func show_msg(text, dur = MSG_TIME):
	label.text = text
	label_clear_at = song_time() + dur


func play_sfx(n):
	var sp = sfx[n]
	sp.pitch_scale = 1.0 + rand_range(-SFX_PITCH_VARIATION, SFX_PITCH_VARIATION)
	sp.play()


# ---- input / outcomes -------------------------------------------------------

func _unhandled_input(event):
	if ended:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.scancode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_R]:
				get_tree().reload_current_scene()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode == KEY_F3 and meter:
			meter.visible = not meter.visible
		elif event.scancode == KEY_F4:
			get_tree().change_scene(CALIBRATION_SCENE)
		elif event.scancode == KEY_F5 and cue_player:
			cues_on = not cues_on
			cue_player.volume_db = CUE_VOLUME_DB if cues_on else -80.0
			GameSettings.set_cues(cues_on)
			show_msg("CUES ON" if cues_on else "CUES OFF")
	if event.is_action_pressed(DODGE_ACTION) and not event.is_echo():
		try_dodge()
		return
	for action in keys:
		if event.is_action_pressed(action) and not event.is_echo():
			try_parry(keys[action])
			return


func try_parry(dir):
	var t = song_time()
	if input_i < attacks.size():
		var j = attacks[input_i]
		if dir == j.dir and not is_fake(j):
			record_error(t - j.t)
		if dir == j.dir and abs(t - j.t) <= WINDOW:
			var idx = input_i
			input_i += 1
			if is_fake(j):
				on_miss(idx, t, "FEINT!")            # it was a bluff: you fell for it
			elif kind_of(j) == "dodge":
				on_miss(idx, t, "CAN'T PARRY!")      # dodge-only: parrying it fails
			elif FightKit.hold_len(j) > 0.0:
				start_hold(idx, "parry")             # a hold note: now keep the key down
			else:
				on_parry_success(idx)
			return
		# wrong direction, or right direction at the wrong time
		if dir != j.dir:
			show_msg("WRONG")
		elif t < j.t:
			show_msg("EARLY")
		else:
			show_msg("LATE")
	# The swing still happens, so the input visibly registers even when it fails.
	set_player("strike_" + dir, PLAYER_POSE_TIME * 0.8, t)
	play_sfx("whiff")


func on_parry_success(idx):
	var t = song_time()
	var dir = attacks[idx].dir
	show_msg("PARRY!")
	play_sfx("parry")
	_remove_bullet_for(idx)
	hit_dir = dir
	hit_until = t + HIT_TIME
	stagger_until = hit_until + STAGGER_TIME
	set_player("strike_" + dir, PLAYER_POSE_TIME, t)
	knock = KNOCKBACK
	stats.parries += 1
	_log_timing(t - attacks[idx].t)
	_change_rhythm(-parry_weight(attacks[idx]))   # a parry takes a unit of the enemy's rhythm


# One button, any direction. The pose played is chosen from the incoming attack.
func try_dodge():
	var t = song_time()
	if t < dodge_locked_until:
		return
	var dir = "side"
	if input_i < attacks.size():
		var j = attacks[input_i]
		dir = j.dir
		if not is_fake(j):
			record_error(t - j.t)
		if abs(t - j.t) <= DODGE_WINDOW:
			var idx = input_i
			input_i += 1
			if is_fake(j):
				on_miss(idx, t, "FEINT!")
			elif kind_of(j) == "parry":
				on_miss(idx, t, "CAN'T DODGE!")      # parry-only: dodging it fails
			elif FightKit.hold_len(j) > 0.0:
				start_hold(idx, "dodge")             # a hold note: stay evaded until it ends
			else:
				on_dodge_success(idx)
			return
	# mistimed: you still move, but the key locks out briefly
	show_msg("WHIFF")
	play_sfx("whiff")
	dodge_locked_until = t + DODGE_LOCKOUT
	set_player("dodge_" + dir, DODGE_POSE_TIME, t)


# Unlike a parry, a dodge doesn't hurt the enemy: no stagger, the bullet flies on past.
func on_dodge_success(idx):
	var t = song_time()
	show_msg("DODGE!")
	play_sfx("dodge")
	stats.dodges += 1
	_log_timing(t - attacks[idx].t)
	for b in bullets:
		if b.idx == idx:
			b.dodged = true
	set_player("dodge_" + attacks[idx].dir, DODGE_POSE_TIME, t)


func on_miss(idx, t, msg = "MISS"):
	stats.hits += 1
	if FightKit.hold_len(attacks[idx]) > 0.0:
		hold_outcome[idx] = "hit"
	if msg == "FEINT!":
		stats.feints += 1
	_change_rhythm(REGAIN_ON_HIT)  # a mistake lets the enemy recover
	show_msg(msg)
	play_sfx("hit")
	_remove_bullet_for(idx)
	set_player("hit_" + attacks[idx].dir, PLAYER_POSE_TIME + 0.05, t)


func _on_Timer_timeout():
	music.play()
	if cue_player:
		cue_player.play()                       # same frame as the song, so they stay in step
	show_msg("GO!", 1.0)


# ---- enemy rhythm / ending ------------------------------------------------------

func _change_rhythm(units):
	if broken:
		return
	rhythm_left = clamp(rhythm_left + units, 0.0, rhythm_total)
	if rhythm_meter:
		rhythm_meter.set_value(rhythm_left / rhythm_total)
	if rhythm_left <= 0.0001:
		_break_rhythm()


# The enemy loses the beat: it collapses, nothing more is thrown at you, the music fades out.
func _break_rhythm():
	broken = true
	attacks.resize(input_i)                  # cancel every attack that hasn't happened yet
	holding = null
	if cue_player:
		cue_player.stop()                       # its remaining cues are for cancelled attacks
	for b in bullets.duplicate():
		_remove_bullet(b)
	var t = song_time()
	hit_until = t + 0.6                      # one last big hit reaction, then it stays slumped
	result_at = t + RESULT_DELAY
	show_msg("RHYTHM BROKEN!", RESULT_DELAY)


func _on_song_finished():
	if not ended:
		_show_results()


func _log_timing(delta):
	timing_sum += delta * 1000.0
	timing_abs += abs(delta) * 1000.0
	timing_n += 1


func _signed(ms):
	return ("+" if ms >= 0 else "") + str(int(round(ms)))


func _show_results():
	ended = true
	var size = get_viewport_rect().size

	var layer = CanvasLayer.new()            # drawn above everything else
	layer.layer = 20
	add_child(layer)
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.rect_size = size
	layer.add_child(dim)

	var left = int(round(rhythm_left / rhythm_total * 100.0))
	var title = "RHYTHM BROKEN" if broken else "SURVIVED"
	var timing = "no timed presses"
	if timing_n > 0:
		timing = "timing %s ms on average, %d ms typical error" % [
			_signed(timing_sum / timing_n), int(round(timing_abs / timing_n))]

	var lbl = Label.new()
	lbl.text = "%s\n\nParries %d    Dodges %d    Holds %d    Hit %d (feints %d)\nEnemy rhythm left: %d%%\n%s\n\nPress ENTER to play again" % [
		title, stats.parries, stats.dodges, stats.holds, stats.hits, stats.feints, left, timing]
	lbl.align = Label.ALIGN_CENTER
	lbl.autowrap = true
	lbl.rect_scale = Vector2(2, 2)           # the default font is small
	lbl.rect_size = Vector2(size.x * 0.5, size.y * 0.4)
	lbl.rect_position = Vector2(0, size.y * 0.25)
	lbl.add_color_override("font_color", Color("ffd23f") if broken else Color(1, 1, 1))
	layer.add_child(lbl)


# ---- hold notes ---------------------------------------------------------------------
# The press at "t" starts the hold (judged like any other press). From then on the key must STAY
# down until the attack ends: let go early and the rest of it lands (DROPPED!). Holding through
# the last HOLD_END_WINDOW counts as success; you can let go any time after that.

# how much of the enemy's rhythm a parry of this attack is worth
func parry_weight(a):
	return 1.0 + FightKit.hold_len(a) * HOLD_WEIGHT_PER_SEC


func _action_for(dir):
	for action in keys:
		if keys[action] == dir:
			return action
	return ""


func _is_held(h):
	if h.mode == "dodge":
		return Input.is_action_pressed(DODGE_ACTION)
	return Input.is_action_pressed(_action_for(h.dir))


func start_hold(idx, mode):
	var a = attacks[idx]
	var t = song_time()
	holding = {"idx": idx, "mode": mode, "dir": a.dir,
		"end": a.t + FightKit.hold_len(a), "credited": false}
	hold_outcome[idx] = mode
	_log_timing(t - a.t)
	show_msg("HOLD...", FightKit.hold_len(a))
	play_sfx("parry" if mode == "parry" else "dodge")


func _update_holding(t):
	if holding == null:
		return
	var h = holding
	var still = _is_held(h)
	var pose = ("dodge_" if h.mode == "dodge" else "strike_") + h.dir
	if t < h.end - HOLD_END_WINDOW:
		if not still:
			_drop_hold(t)                       # let go too early
			return
		set_player(pose, 0.2, t)                # keep the pose up while the key stays down
		return
	if not h.credited:
		h.credited = true
		_complete_hold(h, t)
		if holding == null:
			return                              # completing it broke the enemy's rhythm
	if still and t <= h.end + HOLD_END_WINDOW:
		set_player(pose, 0.2, t)
	else:
		holding = null                          # released: the pose now relaxes back to idle


func _complete_hold(h, t):
	var a = attacks[h.idx]
	stats.holds += 1
	show_msg("HELD!")
	if h.mode == "parry":
		stats.parries += 1
		play_sfx("parry")
		hit_dir = a.dir
		hit_until = t + HIT_TIME
		stagger_until = hit_until + STAGGER_TIME
		knock = KNOCKBACK
		_change_rhythm(-parry_weight(a))        # a long hold takes a lot of the enemy's rhythm
	else:
		stats.dodges += 1
		play_sfx("dodge")


func _drop_hold(t):
	var h = holding
	holding = null
	hold_outcome[h.idx] = "hit"
	on_miss(h.idx, t, "DROPPED!")


# The beam: a bar between two points on the muzzle -> player line. Its head reaches you at the
# note's time and its tail at the note's time + hold, so the beam running out IS the cue to let
# go. A blocked beam stops at you and sparks; a dodged one flies on past.
func _update_beams(t):
	var used = 0
	if ranged:
		for i in range(attacks.size()):
			var a = attacks[i]
			if FightKit.hold_len(a) <= 0.0:
				continue
			if anim_time(a) > t:
				break                           # sorted: nothing later has been fired yet
			var flies = (hold_outcome.get(i, "") == "dodge")
			var r = FightKit.beam_range(a, t, cfg, flies)
			if r.empty():
				continue
			while beam_pool.size() <= used:
				beam_pool.append(_make_beam())
			var from = enemy_home + muzzle[a.dir]
			var to = player.position + aim[a.dir]
			var slot = beam_pool[used]
			var p0 = from.linear_interpolate(to, r[0])
			var p1 = from.linear_interpolate(to, r[1])
			var nrm = (to - from).normalized().tangent()
			var col = attack_color(a)
			col.a = 0.75
			slot.outer.color = col
			slot.outer.polygon = PoolVector2Array([p0 + nrm * 9.0, p1 + nrm * 9.0, p1 - nrm * 9.0, p0 - nrm * 9.0])
			slot.core.polygon = PoolVector2Array([p0 + nrm * 3.0, p1 + nrm * 3.0, p1 - nrm * 3.0, p0 - nrm * 3.0])
			slot.node.visible = true
			used += 1
	for k in range(used, beam_pool.size()):
		beam_pool[k].node.visible = false


func _make_beam():
	var n = Node2D.new()
	n.z_index = 2
	n.visible = false
	var outer = Polygon2D.new()
	var core = Polygon2D.new()
	core.color = Color(1, 1, 1, 0.9)
	n.add_child(outer)
	n.add_child(core)
	add_child(n)
	return {"node": n, "outer": outer, "core": core}


func _star(radius, points):
	var pts = PoolVector2Array()
	for i in range(points * 2):
		var rr = radius if i % 2 == 0 else radius * 0.4
		var ang = TAU * i / (points * 2.0)
		pts.append(Vector2(cos(ang), sin(ang)) * rr)
	return pts


# sparks at the player while a held block is taking the beam / barrage
func _update_sparks(t):
	if holding != null and holding.mode == "parry":
		var a = attacks[holding.idx]
		if t >= a.t - 0.05:
			spark.position = player.position + aim[a.dir]
			spark.polygon = _star(14.0 + 7.0 * sin(t * 60.0), 6)
			spark.visible = true
			return
	spark.visible = false


# The bar above the player's head: how long the hold is and how much is left. It appears just
# before the note, dim; once you are holding, it is bright and drains. Let go when it is empty.
func _update_hold_bar(t):
	var a = null
	var progress = 0.0
	var armed = false
	if holding != null:
		a = attacks[holding.idx]
		progress = clamp((t - a.t) / FightKit.hold_len(a), 0.0, 1.0)
		armed = true
	elif input_i < attacks.size() and FightKit.hold_len(attacks[input_i]) > 0.0 \
			and t > attacks[input_i].t - HOLD_BAR_LEAD:
		a = attacks[input_i]
	if a == null:
		hold_bar_bg.visible = false
		hold_bar_fill.visible = false
		return
	var width = clamp(FightKit.hold_len(a) * HOLD_BAR_PX_PER_SEC, 40.0, 420.0)
	var x0 = player.position.x - width * 0.5
	var y0 = player.position.y - 360.0
	hold_bar_bg.polygon = PoolVector2Array([Vector2(x0 - 3, y0 - 3), Vector2(x0 + width + 3, y0 - 3),
		Vector2(x0 + width + 3, y0 + HOLD_BAR_H + 3), Vector2(x0 - 3, y0 + HOLD_BAR_H + 3)])
	hold_bar_bg.visible = true
	var col = attack_color(a)
	col.a = 1.0 if armed else 0.35
	hold_bar_fill.color = col
	var w = width * (1.0 - progress)
	if w < 1.0:
		hold_bar_fill.visible = false
		return
	hold_bar_fill.polygon = PoolVector2Array([Vector2(x0, y0), Vector2(x0 + w, y0),
		Vector2(x0 + w, y0 + HOLD_BAR_H), Vector2(x0, y0 + HOLD_BAR_H)])
	hold_bar_fill.visible = true

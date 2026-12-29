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

# ---- characters ---------------------------------------------------------------
# Each fighter is a DATA PACKAGE: a character.json plus its frames, made by fighters.py (or by an
# importer for other sources). The package says whether the fighter is ranged (fires bullets and
# beams at you) or melee (lunges in), how long its wind-up should be readable for, and describes
# every move as frames with durations. The scheduler (move_kit.gd) plays those moves on the beat.
# Copy a generated fighter's folder (character.json + poses/) into the project, for example
# res://characters/gunman/ . Frames of your own characters can be PNGs.
const ENEMY_PACK = "res://characters/kfm/character.json"
const PLAYER_PACK = "res://characters/kfm/character.json"

# ---- timing -----------------------------------------------------------------
const WINDOW = 0.12            # +/- seconds around "t" for a successful parry
const TELEGRAPH_OVERRIDE = 0.0 # seconds the wind-up should be readable for; 0 = the character's own
const BULLET_TRAVEL = 0.5      # seconds the bullet flies; total warning = telegraph + travel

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
const DODGE_ACTION = "fight_dodge"  # Space / Enter / pad A by default; rebound in Settings > Controls
const DODGE_WINDOW = 0.12         # +/- seconds around "t" for a successful dodge
const DODGE_LOCKOUT = 0.5         # a mistimed dodge locks the key out this long (stops mashing)

# ---- player animation -------------------------------------------------------
# The pose appears INSTANTLY on input (no lag), is held briefly, then eases back to idle
# through recovery frames.
const PLAYER_POSE_TIME = 0.12         # strike / hit pose hold
const DODGE_POSE_TIME = 0.2           # dodge pose hold
const PLAYER_REC_TIME = 0.25     # time spent easing back to idle
# seconds per breathing cycle; 0 = the character's own. Set it to a beat length to bob in time
const IDLE_PERIOD = 0.0

# ---- feedback ---------------------------------------------------------------
const MSG_TIME = 0.6             # how long label messages stay up (seconds)
var sfx_db = {"parry": 0.0, "whiff": -8.0, "dodge": -4.0, "hit": -2.0}
const SFX_PITCH_VARIATION = 0.06  # +/- random pitch so repeats don't sound identical

# ---- ghosts -----------------------------------------------------------------
const GHOST_MAX_ALPHA = 0.8
const NEXT_GHOSTS = 2
const NEXT_GHOST_ALPHA = 0.4

# ---- rhythm variety -----------------------------------------------------------
const TELE_MIN = 0.12            # shortest wind-up when attacks are packed tightly (doubles)
const COMBO_GAP = 0.6            # an attack this close behind another is previewed by a ghost
const INSTANT_ATTACKS = true       # true: attacks are instant and the ghost trail shows what is coming (ghost_kit.gd). false: the original telegraphed wind-up
const FOLLOW_GHOST_ALPHA = 0.4
const DELAY_GHOST_ALPHA = 0.25    # delayed strikes: faint, steady ghost while the enemy waits
const FAKE_RETRACT = 0.3         # how long a feint takes to pull back
const FLICKER_HZ = 14.0          # a feint's ghost flickers: its rhythm is wavering

var offset = 0.0               # seconds; loaded from the saved calibration in _ready
var _last_time = 0.0           # keeps the song clock from ever running backwards
var _time_override = -1.0      # test hook (see song_time)

# ---- enemy rhythm (the win condition) -----------------------------------------------
const BREAK_RATIO = 0.8          # parry this share of the parry-able attacks to break the enemy
const REGAIN_ON_HIT = 0.5        # a mistake gives the enemy back this many parries' worth
const ENEMY_MIN_ALPHA = 0.45     # the enemy fades toward this as its rhythm runs out
const RESULT_DELAY = 1.6         # seconds between the break and the results screen
const SHOW_RHYTHM_METER = true

# ---- audio cues ------------------------------------------------------------------------
const CUE_VOLUME_DB = -6.0         # relative to the song; F5 toggles them

# ---- hold notes ------------------------------------------------------------------------
const RESULTS_AFTER = 4.0          # seconds after the last note before the results show
const HOLD_END_WINDOW = 0.15       # letting go this close to the end counts as holding all the way
const HOLD_WEIGHT_PER_SEC = 0.75   # a blocked hold drains this much extra rhythm per second
const HOLD_BAR_LEAD = 1.0          # the hold bar appears this long before the note
const HOLD_BAR_PX_PER_SEC = 140.0
const HOLD_BAR_H = 12.0

# ---- timing diagnostics -----------------------------------------------------
const SHOW_HIT_METER = true             # F3 toggles it while playing
const ATTEMPT_RADIUS = 0.35             # presses this close to an attack count as attempts at it
const CALIBRATION_SCENE = "res://Calibration.tscn"   # F4 opens it
const MENU_SCENE = "res://Menu.tscn"                 # Esc goes back to the select screen

const MAP_DIR = "res://songs/test/"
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
var telegraph = 0.8
var enemy_pack = null            # CharacterPack of the enemy
var player_pack = null
var p_cfg = {}                   # the player's idle / recovery settings (from its pack)
var e_tex = {}
var p_tex = {}
var keys = {"fight_up": "up", "fight_down": "down", "fight_side": "side"}

var enemy_home = Vector2.ZERO
var player_home = Vector2.ZERO    # where the player stands in neutral (the player steps off it: see ChoreoKit)
var enemy_stand = Vector2.ZERO    # where the enemy stands now, before knockback and tremble (shots leave from here)
var lunge_dist = 0.0
var choreo = {}                   # ChoreoKit's tunables (defaults, plus user://choreo.json)
var hitstop_pending = 0           # ms of freeze asked for; it starts on the next frame, after the hit pose is up
var hitstop_until = 0             # OS ticks (ms) the fighters' pictures stay frozen until
var motion = {}                  # ChoreoKit.motion() of the last unfrozen frame (the actors pick walk / run frames from it)
var last_state = null             # the enemy's MoveKit state from the last unfrozen frame
var cfg = {}                     # settings handed to FightKit (the shared timeline code)
var knock = 0.0

# the camera (camera_kit.gd): a Camera2D framed by CameraKit every frame. The HUD, pause and results are on their own CanvasLayers,
# so it only moves the fight. F6 switches it off and on.
var cam = null
var cam_tune = {}
var camera_on = true
var phrases = []                 # the chart's phrases (phrase_kit.gd)
var ghost_tune = {}               # the ghost trail's tunables (ghost_kit.gd, user://ghost.json)
var cam_kick = 0.0               # a hit or a connected parry shakes the camera a little; it fades

# reactions, all in song time
var hit_until = 0.0
var hit_dir = "side"
var stagger_until = 0.0
var label_clear_at = 0.0
var sfx = {}
var meter = null
var rhythm_total = 1.0           # rhythm units the enemy starts with
var rhythm_left = 1.0
var rhythm_meter = null
var broken = false
var broken_at = 0.0               # song time the rhythm broke, for the stagger animation
var ended = false
var result_at = 0.0
var stats = {"parries": 0, "dodges": 0, "holds": 0, "hits": 0, "feints": 0}
var score = BattleScore.new()    # grades, combo, points, timing per note (battle_score.gd)
const TimingRing = preload("res://timing_ring.gd")
var ring = null                  # when to press (timing_ring.gd)
var ring_mode = "full"           # assist level (Settings)
var count_in = true              # the lead-in ticks (Settings)
var markers = true               # direction arrows and kind markers (Settings)
const Glint = preload("res://glint.gd")
const SongFx = preload("res://song_fx.gd")
const FxView = preload("res://fx_view.gd")
var fx = null                    # auras and song events (fx_view.gd)
var fx_events = []
var fx_state = null
var flashes = true
var counter_hits_only = true     # (Settings) a plain parry does not make the enemy flinch
var counter_zoom = 1.0
var drain = true                 # (Settings) off: rhythm is never drained, the song plays to its end
var trail_mode = "full"          # ghost copies: "full" | "strike" | "off"
var trail_other = 0.35           # full mode: visibility of the wind-up and recovery copies
var endless_counter = true       # (Settings) a counter lasts until you slip
var push_scale = 0.7             # counter push strength (Settings)
var custom_bonus = 0.0           # the player's own score multiplier, 0 = by assist settings
var offense = 0.0                # 0..1: how far the camera has swung to your attack
var counter_ghosts = true        # (Settings) ghost copies show during counters too
const InspectOverlay = preload("res://inspect_overlay.gd")
var inspecting = false           # F8: frozen; "." steps one frame
var overlay = null
var finish_until = 0.0           # speed lines after a phrase's last parry
var footwork_share = 0.4         # (Settings) how much you step with the choreography
var dodge_share = 0.7            # (Settings) how far dodges carry you back
var warn_follow = true           # quick follow-ups: the second blow is shown early and bright
var spacing = true               # chained attacks land a step apart
var arena = Rect2()              # the whole stage; wider than the screen, the camera slides along it
var cam_x = null
var pinning = true               # (Settings) cornered enemies stay pinned; timing costs ground
var autoplay = false             # a perfect fighter plays (menu, or F7)
var autoplay_used = false        # such a run is not saved
const GroundDraw = preload("res://ground_draw.gd")
var counter_zoom_until = 0.0
var hud = null                   # the HUD on its own layer (battle_hud.gd)
var timing_sum = 0.0             # signed, ms (+ = late)
var timing_abs = 0.0
var timing_n = 0
var cue_player = null            # plays the baked cue track alongside the song
var cues_on = true
var holding = null               # a hold note in progress: {"idx", "mode", "dir", "end", "credited"}
var hold_outcome = {}            # attack index -> "parry" | "dodge" | "hit": how a hold was answered

onready var music = $Music
onready var enemy = $Enemy
onready var player = $Player
onready var ghost = $Ghost      # contact-pose ghost
onready var label = $Label
onready var timer = $Timer

# the parts of the fight, each in its own script (they share the state above through `host`)
var actors = null                # enemy / player rendering: frames, lunge, ghosts, marker, player animation
var projectiles = null           # bullets, beams, sparks, hold bar
var judge = null                 # input and judgement: parry, dodge, holds, rhythm, score
var pauser = null                # the pause menu (Esc)


func _ready():
	var size = get_viewport_rect().size
	offset = GameSettings.get_offset()
	GameSettings.apply_binds()
	pinning = GameSettings.get_pinning()
	drain = GameSettings.get_drain()
	trail_mode = GameSettings.get_trail_mode()
	trail_other = GameSettings.get_trail_other()
	spacing = GameSettings.get_spacing()
	warn_follow = GameSettings.get_warn_follow()
	footwork_share = GameSettings.get_footwork()
	dodge_share = GameSettings.get_dodge_share()
	counter_ghosts = GameSettings.get_counter_ghosts()
	push_scale = GameSettings.get_push_scale()
	endless_counter = GameSettings.get_endless_counter()
	custom_bonus = GameSettings.get_custom_bonus()
	_update_bonus()
	var wide = size.x * GameSettings.get_stage_width()
	arena = Rect2((size.x - wide) * 0.5, 0.0, wide, size.y)
	autoplay = Engine.has_meta("autoplay") and bool(Engine.get_meta("autoplay"))
	autoplay_used = autoplay
	actors = BattleActors.new(self)
	projectiles = BattleProjectiles.new(self)
	judge = BattleJudge.new(self)
	pauser = BattlePause.new()
	pauser.setup(self)
	add_child(pauser)

	# the two fighters, loaded from their packages
	enemy_pack = CharacterPack.new()
	player_pack = CharacterPack.new()
	if not enemy_pack.load_from(GameSettings.get_pick("enemy", ENEMY_PACK)):
		push_error("Enemy character: " + enemy_pack.error)
		set_process(false)
		return
	if not player_pack.load_from(GameSettings.get_pick("player", PLAYER_PACK)):
		push_error("Player character: " + player_pack.error)
		set_process(false)
		return
	e_tex = enemy_pack.textures
	p_tex = player_pack.textures
	ranged = (enemy_pack.style == "ranged")
	telegraph = TELEGRAPH_OVERRIDE if TELEGRAPH_OVERRIDE > 0.0 else enemy_pack.telegraph
	if not enemy_pack.muzzle.empty():
		muzzle = enemy_pack.muzzle_for("left")      # mirrored if the pack faces the other way
	p_cfg = {"idle_frames": player_pack.idle_frames, "idle_period": player_pack.idle_period,
		"rec_frames": player_pack.rec_frames}

	# anchor sprites at their feet (each package says where its feet are inside its frames)
	enemy.centered = false
	player.centered = false
	ghost.centered = false
	# fighters are mirrored here if they face the wrong way: the enemy looks left, the player right
	player.offset = player_pack.sprite_offset_for("right")
	enemy.offset = enemy_pack.sprite_offset_for("left")
	player.flip_h = player_pack.wants_flip("right")
	enemy.flip_h = enemy_pack.wants_flip("left")
	ghost.offset = enemy.offset
	ghost.flip_h = enemy.flip_h
	choreo = ChoreoKit.load_tune()
	cam_tune = CameraKit.load_tune()
	camera_on = cam_tune.enabled
	cam = Camera2D.new()
	cam.name = "Camera"
	cam.position = size * 0.5
	add_child(cam)
	cam.current = true
	# the homes, pushed apart around the middle by the `spread` tunable so there is room to walk (1 = as it always was)
	var mid_x = size.x * 0.5
	var px = clamp(mid_x + (size.x * PLAYER_X - mid_x) * choreo.spread, size.x * 0.08, size.x * 0.92)
	var ex = clamp(mid_x + (size.x * ENEMY_X - mid_x) * choreo.spread, size.x * 0.08, size.x * 0.92)
	player.position = Vector2(px, size.y * GROUND_Y)
	enemy.position = Vector2(ex, size.y * GROUND_Y)
	enemy_home = enemy.position
	player_home = player.position
	enemy_stand = enemy_home
	ghost.position = enemy.position
	if pinning or wide > size.x:
		var floor_draw = GroundDraw.new()
		add_child(floor_draw)
		floor_draw.setup(arena.position.x + size.x * 0.03, arena.end.x - size.x * 0.03, player.position.y)

	# melee enemies close the gap so the blow lands at striking range
	var any_melee = false                       # a character can mix ranged and melee moves
	for mid in enemy_pack.moves:
		if not FightKit.move_is_ranged(enemy_pack.moves[mid], ranged):
			any_melee = true
	if any_melee:
		lunge_dist = max(0.0, (enemy_home.x - player.position.x) - MELEE_REACH)

	# ghosts are drawn behind the enemy and tinted by a shader
	var tint_shader = load("res://silhouette_tint.shader")
	ghost_tune = GhostKit.load_tune()
	ghost.z_index = -1
	ghost.visible = false
	ghost.material = _make_tint_material(tint_shader)
	actors.setup(tint_shader)

	# chart + song
	var song_file = GameSettings.get_pick("song", MAP_DIR + MAP_FILE)     # the select screen's pick
	var from_recorder = song_file.get_extension() == "json"
	var chart = null if from_recorder else ChartLoader.load_osu(song_file, MIN_GAP, START_AFTER)
	attacks = ChartLoader.load_json(song_file) if from_recorder else chart.attacks
	# phrases (phrase_kit.gd): the author's, from <map>.direction.json next to the chart, else detected; each note is tagged with its phrase's style
	var pcfg = PhraseKit.load_config()
	phrases = PhraseKit.for_chart(song_file, attacks, pcfg)
	if pcfg.enabled:
		attacks = PhraseKit.tagged(attacks, phrases)
	if not from_recorder:
		attacks = preload("res://variety.gd").spread(attacks, enemy_pack)
	music.stream = SongLibrary.load_audio(SongLibrary.audio_for(song_file) if from_recorder else song_file.get_base_dir() + "/" + chart.audio)
	# or, from the tap recorder:
	# attacks = ChartLoader.load_json("user://chart.json")
	cfg = MoveKit.default_cfg(enemy_pack, lunge_dist)
	cfg["loco"] = ChoreoKit.make_loco(enemy_pack, choreo)        # the walking / running speeds the planner moves at
	cfg["styles"] = pcfg.styles
	cfg["movement"] = preload("res://move_director.gd").load_settings(song_file)   # <map>.movement.json over user://movement.json
	choreo["director"] = cfg.movement.enabled
	cfg["instant"] = INSTANT_ATTACKS
	var windup = GameSettings.get_windup()
	if windup > 0.0:
		cfg["instant_min"] = windup
		cfg["instant_max"] = windup
		cfg["instant_floor"] = 0.05          # ... but never longer than the room there is
	# where the fighters meet: from their hitboxes (MoveKit.contact_close). Without the data in the characters the fixed MELEE_REACH above is used.
	cfg["home_gap"] = enemy_home.x - player_home.x
	cfg["p_front"] = player_pack.body_front
	cfg["e_front"] = enemy_pack.body_front
	cfg["p_reach"] = {"up": player_pack.strike_reach("up"), "side": player_pack.strike_reach("side"), "down": player_pack.strike_reach("down")}
	cfg["telegraph"] = telegraph
	cfg["travel"] = BULLET_TRAVEL
	cfg["tele_min"] = TELE_MIN
	cfg["fake_retract"] = FAKE_RETRACT
	cfg["lunge_start"] = LUNGE_START
	if IDLE_PERIOD > 0.0:
		cfg["idle_period"] = IDLE_PERIOD
		p_cfg["idle_period"] = IDLE_PERIOD
	cfg["ghost_max"] = GHOST_MAX_ALPHA
	cfg["delay_ghost"] = DELAY_GHOST_ALPHA
	cfg["follow_ghost"] = FOLLOW_GHOST_ALPHA
	cfg["next_ghost"] = NEXT_GHOST_ALPHA
	cfg["combo_gap"] = COMBO_GAP
	_prepare_attacks()

	# the enemy's rhythm: enough for BREAK_RATIO of the attacks that can be parried
	var parryable = 0.0
	for a in attacks:
		if not is_fake(a) and kind_of(a) != "dodge":
			parryable += parry_weight(a)          # a hold note is worth more than a single parry
	rhythm_total = max(1.0, parryable * BREAK_RATIO)
	rhythm_left = rhythm_total
	flashes = GameSettings.get_flashes()
	counter_hits_only = GameSettings.get_counter_hits_only()
	if GameSettings.get_song_fx():
		fx_events = SongFx.events_for(song_file)
		var layer = CanvasLayer.new()                 # under the HUD (added after it), over the fighters
		add_child(layer)
		var font = DynamicFont.new()
		font.font_data = load("res://Orbitron.ttf")
		font.size = 44
		fx = FxView.new(self, layer, get_viewport_rect().size, font)
		fx.add_fighter("enemy", enemy, enemy_pack, "left")
		fx.add_fighter("player", player, player_pack, "right")

	hud = BattleHud.new()
	hud.setup(self)
	add_child(hud)
	ring_mode = GameSettings.get_ring()
	cues_on = GameSettings.get_cues()
	count_in = GameSettings.get_count_in()
	markers = GameSettings.get_markers()
	_update_bonus()
	if ring_mode == "off":
		var glint = Glint.new()
		glint.setup(self)
		add_child(glint)
	ring = TimingRing.new()
	ring.setup(self)
	hud.add_child(ring)
	hud.adopt_label(label)
	if SHOW_RHYTHM_METER and drain:
		rhythm_meter = load("res://rhythm_meter.gd").new()
		hud.mount_top(rhythm_meter)
	music.connect("finished", self, "_on_song_finished")
	_stop_looping(music.stream)                  # a looping song never "finishes", so the results would never show

	# audio cues: baked into ONE track, so they are sample-accurate against the song. Always baked,
	# so F5 can switch them on later even if they started off.
	cfg["count_in"] = count_in
	cfg["beat_sounds"] = GameSettings.get_beat_sounds()
	if music.stream != null:
		cue_player = AudioStreamPlayer.new()
		cue_player.stream = AudioCues.new().bake(attacks, cfg, music.stream.get_length())
		cue_player.volume_db = cue_db()
		add_child(cue_player)

	projectiles.setup()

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
		meter.window_ms = WINDOW * 1000.0
		hud.mount_bottom(meter)

	timer.start()
	if Engine.has_meta("render") and bool(Engine.get_meta("render")):
		Engine.set_meta("render", false)
		timer.stop()
		call_deferred("_render_video")


func _make_tint_material(shader):
	var m = ShaderMaterial.new()
	m.shader = shader
	return m


# Godot reports the audio position in chunks, and the latency terms can wobble, so the raw
# value can occasionally step backwards. Never let the game clock do that.
func song_time():
	if _time_override >= 0.0:                    # test hook: tests set this to drive the clock by hand
		return _time_override
	var t = music.get_playback_position() \
		+ AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency() + offset
	_last_time = max(t, _last_time)
	return _last_time


# When the enemy's strike pose appears. Ranged: the moment the gun fires, which is
# BULLET_TRAVEL before the chart time. Melee: the chart time itself.
# where this attack's shot leaves the enemy (relative to its feet): its move's own muzzle if it has one,
# else the character's muzzle for the direction
func muzzle_of(a):
	var m = enemy_pack.move_muzzle(a.mv, "left")
	if m != null:
		return m
	return muzzle[a.dir]


# the moment this attack's shot leaves the muzzle (ranged) or the blow lands (melee)
func fire_time(a):
	return FightKit.fire_time(a, cfg)


# seconds a shot takes to reach the player
func travel():
	return cfg.travel


func anim_time(a):
	return FightKit.anim_time(a, cfg)


func is_fake(a):
	return a.get("fake", false)


# Works out how each attack's animation is laid out in time:
#   tele : length of the wind-up (normally TELEGRAPH, squeezed when attacks are packed tightly)
#   delay : extra seconds the enemy waits at the wind-up keyframe before striking (delayed strike)
#   show : how long the strike (or a feint's pull-back) stays up, capped so quick follow-ups fit
func _prepare_attacks():
	preload("res://shot_pieces.gd").describe(enemy_pack, cfg)
	var unarmed = preload("res://shot_pieces.gd").unarmed(enemy_pack, cfg)
	if not unarmed.empty():
		push_warning("No projectile art for ranged move(s) %s: they strike up close" % PoolStringArray(unarmed).join(", "))
	attacks = MoveKit.prepare(attacks, enemy_pack, cfg)


# ---- rendering a video (fight menu) ------------------------------------------------------------------------
# A perfect fight drawn one picture at a time, however long each takes, so a slow computer still gives a smooth video.
# The pictures, the cue sounds and a make_video.bat (needs ffmpeg) land in user://video/.
const RENDER_FPS = 30.0


func _render_video():
	var song_path = GameSettings.get_pick("song", MAP_DIR + MAP_FILE)
	var audio = SongLibrary.audio_for(song_path)
	var dir = "user://video/%d" % OS.get_unix_time()
	Directory.new().make_dir_recursive(dir)
	autoplay = true
	autoplay_used = true
	offset = 0.0                                   # calibration is for your ears and hands, not for a file
	_on_Timer_timeout()
	set_inspecting(true)
	if overlay != null:
		toggle_overlay()
	label.text = ""
	_time_override = 0.0
	var finish = 5.0
	if not attacks.empty():
		finish = attacks.back().t + FightKit.hold_len(attacks.back()) + 3.0
	var frame = 0
	while frame / RENDER_FPS <= finish and not Input.is_key_pressed(KEY_ESCAPE):
		_time_override = frame / RENDER_FPS
		hitstop_until = 0
		_advance(1.0 / RENDER_FPS)
		yield(VisualServer, "frame_post_draw")
		var img = get_viewport().get_texture().get_data()
		img.flip_y()
		img.save_png("%s/f%06d.png" % [dir, frame])
		frame += 1
		OS.set_window_title("Rendering %d%%  (Esc stops)" % int(100.0 * frame / RENDER_FPS / finish))
		yield(get_tree(), "idle_frame")
	_write_video_script(dir, audio)
	OS.set_window_title("Render finished")
	OS.shell_open(ProjectSettings.globalize_path(dir))
	get_tree().change_scene("res://Menu.tscn")


func _write_video_script(dir, audio):
	var inputs = "-framerate %d -i f%%06d.png" % int(RENDER_FPS)
	var sounds = 0
	if audio != "" and File.new().file_exists(audio):
		inputs += " -i \"%s\"" % ProjectSettings.globalize_path(audio)
		sounds += 1
	if cue_player != null and cue_player.stream is AudioStreamSample:
		cue_player.stream.save_to_wav(dir + "/cues.wav")
		inputs += " -i cues.wav"
		sounds += 1
	var mix = ""
	if sounds == 2:
		mix = " -filter_complex \"[1:a][2:a]amix=inputs=2:duration=longest[a]\" -map 0:v -map \"[a]\""
	var f = File.new()
	if f.open(dir + "/make_video.bat", File.WRITE) == OK:
		f.store_string("ffmpeg %s%s -c:v libx264 -preset veryfast -pix_fmt yuv420p -shortest video.mp4\r\npause\r\n" % [inputs.replace("%", "%%"), mix])
		f.close()


# ---- inspecting a fight ----------------------------------------------------------------------------------
func toggle_overlay():
	if overlay == null:
		overlay = InspectOverlay.new()
		overlay.setup(self)
		add_child(overlay)
	else:
		overlay.queue_free()
		overlay = null


func set_inspecting(on):
	if on == inspecting:
		return
	if on:
		if ended or not timer.is_stopped():
			return
		var now = song_time()
		inspecting = true
		autoplay_used = true              # a run that was frozen is not saved
		_time_override = now
		if overlay == null:
			toggle_overlay()
		show_msg("FROZEN   .  next frame     F8 resume     (run not saved)")
	else:
		inspecting = false
		var resume = _time_override
		_time_override = -1.0
		_last_time = resume
		var at = max(resume - offset, 0.0)
		if music.stream != null:
			music.seek(at)
		if cue_player:
			cue_player.seek(at)
		label.text = ""
	music.stream_paused = on
	if cue_player:
		cue_player.stream_paused = on


func inspect_step():
	if not inspecting:
		return
	_time_override += 1.0 / 60.0
	hitstop_until = 0
	_advance(1.0 / 60.0)


func _process(delta):
	if inspecting:
		return
	_advance(delta)


func _advance(delta):
	# countdown label while the timer is running
	if not timer.is_stopped():
		label.text = str(int(ceil(timer.time_left)))
		return
	var t = song_time()

	# messages fade after MSG_TIME instead of staying forever
	if label.text != "" and t > label_clear_at:
		label.text = ""

	if autoplay:
		_play_perfectly(t, delta)

	# 1. judging: did the player let the current attack land? (a feint nobody fell for is fine)
	judge.update_judging(t)

	# 2. a hold note the player is in the middle of: is the key still down?
	judge._update_holding(t)

	# 3. ranged enemies fire a bullet at their firing moment (hold notes use a beam instead)
	projectiles.fire_due(t)

	# 4-7. what the enemy is doing, where both fighters stand and which frames they show.
	# A hit freezes both pictures for a few milliseconds (hitstop); the song, the judging and the shots go on.
	var st = last_state
	if st == null or OS.get_ticks_msec() >= hitstop_until:
		st = actors.update_enemy(t, delta)
		actors._update_player(t)
		last_state = st
		actors.update_trails(true)
		if hitstop_pending > 0:
			hitstop_until = OS.get_ticks_msec() + hitstop_pending
			hitstop_pending = 0
	else:
		actors.update_trails(false)

	# the enemy fades as its rhythm runs out; once it breaks, the music fades and results follow
	enemy.modulate = Color(1, 1, 1, lerp(1.0, ENEMY_MIN_ALPHA, 1.0 - rhythm_left / rhythm_total))
	if broken and not ended:
		music.volume_db = lerp(music.volume_db, -30.0, min(1.0, 1.2 * delta))
		if t > result_at:
			_show_results()

	if not ended and not broken and _chart_done(t):
		_show_results()

	actors._update_ghosts(t, st)
	actors._update_marker(st.phase)
	_update_fx(t)
	_update_camera(t, delta)
	projectiles._update_bullets(t)
	projectiles._update_beams(t)
	projectiles._update_sparks(t)
	projectiles.draw_art(t)
	projectiles._update_hold_bar(t)



# the song's events, plus the auras the fight itself earns
func _update_fx(t):
	if fx == null:
		return
	fx_state = SongFx.state_at([] if ended else fx_events, t)
	if not ended:
		if score.combo >= 10:                         # your streak lights you up, brighter from 25
			SongFx.add_aura(fx_state.auras, "player", Color("ffd23a"), 0.9 if score.combo >= 25 else 0.55)
		if not broken and rhythm_left < rhythm_total * 0.25:          # the enemy's last stand
			SongFx.add_aura(fx_state.auras, "enemy", Color("ff3030"), 0.7)
	fx_state.bars = max(fx_state.bars, 0.7 * offense)          # black bars close in while you are on the attack
	if t < finish_until:
		fx_state.lines = Color(1, 1, 1, 0.8 * clamp((finish_until - t) / 0.3, 0.0, 1.0))
	if not flashes:
		fx_state.flash.a = 0.0
		fx_state.shake = 0.0
	fx.update(fx_state, t)


# the perfect fighter: presses on the beat, dodges what must be dodged, ignores feints
func _play_perfectly(t, delta):
	if ended or broken or holding != null or input_i >= attacks.size():
		return
	var a = attacks[input_i]
	if is_fake(a) or t < a.t - delta * 0.5:
		return
	if kind_of(a) == "dodge":
		judge.try_dodge()
	else:
		judge.try_parry(a.dir)


# Ask for a visual freeze of `ms` milliseconds (it starts once the frame with the hit pose has been drawn)
func hitstop(ms):
	if ms > 0:
		hitstop_pending = max(hitstop_pending, int(ms))
		cam_kick = max(cam_kick, float(ms) / 55.0)      # the camera feels the impact too


# Frames the fight (camera_kit.gd): where the camera looks and how far in, from the chart and the clock, plus the kick of a hit.
func _update_camera(t, delta):
	if cam == null:
		return
	# the camera's window is one screen of the stage, sliding after the two fighters a step behind them
	var screen = get_viewport_rect().size
	var mid = (player.position.x + enemy_stand.x) * 0.5
	var want = clamp(mid - screen.x * 0.5, arena.position.x, arena.end.x - screen.x)
	cam_x = want if cam_x == null else lerp(cam_x, want, min(1.0, 4.0 * delta))
	# never so late that a fighter leaves the picture
	var edge = screen.x * 0.08
	cam_x = clamp(cam_x, max(enemy_stand.x - screen.x + edge, arena.position.x), max(min(player.position.x - edge, arena.end.x - screen.x), arena.position.x))
	var bounds = Rect2(Vector2(cam_x, 0.0), screen)
	if not camera_on or ended:
		cam.rotation = 0.0
		CameraKit.apply_to_camera2d(cam, {"center": bounds.position + bounds.size * 0.5, "zoom": 1.0})
		return
	cam_kick = lerp(cam_kick, 0.0, min(1.0, 7.0 * delta))
	var shot = CameraKit.add_kick(CameraKit.shot_at(attacks, t, cfg, cam_tune, motion), cam_kick, t, cam_tune)
	var h = enemy_pack.height if enemy_pack.height > 0.0 else 160.0
	var view = CameraKit.view(shot, player.position, enemy_stand, h, bounds, cam_tune)
	var countering = judge.in_counter(input_i) or t < counter_zoom_until
	offense = lerp(offense, 1.0 if countering else 0.0, min(1.0, 7.0 * delta))
	counter_zoom = lerp(counter_zoom, 1.12 if countering else 1.0, min(1.0, 8.0 * delta))
	view.zoom *= counter_zoom
	view.center.x += (enemy_stand.x - view.center.x) * 0.35 * offense          # lean in toward the one you are beating back
	if fx_state != null:
		view.zoom *= fx_state.zoom
		view.center += Vector2(sin(t * 71.0), cos(t * 93.0)) * 16.0 * fx_state.shake
	CameraKit.apply_to_camera2d(cam, view)
	cam.rotating = true
	cam.rotation = -0.03 * offense                                             # and tip the picture a little


func kind_of(a):
	return a.get("kind", "either")     # charts without a kind are "either"


func attack_color(a):
	if kind_of(a) == "dodge":
		return dodge_color
	return dir_colors[a.dir]


func make_marker(a):
	return FightKit.make_marker(a) if markers else null


func _bar(angle_deg, half_len, half_w):
	var r = deg2rad(angle_deg)
	var pts = PoolVector2Array()
	for c in [Vector2(-half_len, -half_w), Vector2(half_len, -half_w),
			Vector2(half_len, half_w), Vector2(-half_len, half_w)]:
		pts.append(c.rotated(r))
	return pts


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
			elif event.scancode == KEY_ESCAPE:
				get_tree().change_scene(MENU_SCENE)
		return
	if inspecting and event is InputEventKey and event.pressed and event.scancode == KEY_PERIOD:
		inspect_step()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.scancode == KEY_F3 and meter:
			meter.visible = not meter.visible
		elif event.scancode == KEY_ESCAPE:
			if pauser != null:
				pauser.open_menu()
			else:
				get_tree().change_scene(MENU_SCENE)
		elif event.scancode == KEY_F8:
			set_inspecting(not inspecting)
		elif event.scancode == KEY_F9:
			toggle_overlay()
		elif event.scancode == KEY_F4:
			get_tree().change_scene(CALIBRATION_SCENE)
		elif event.scancode == KEY_F5 and cue_player:
			cues_on = not cues_on
			cue_player.volume_db = cue_db()
			_update_bonus()
			GameSettings.set_cues(cues_on)
			show_msg("CUES ON" if cues_on else "CUES OFF")
		elif event.scancode == KEY_F6:
			camera_on = not camera_on
			show_msg("CAMERA ON" if camera_on else "CAMERA OFF")
		elif event.scancode == KEY_F7:
			autoplay = not autoplay
			autoplay_used = autoplay_used or autoplay
			show_msg("AUTOPLAY ON (this run is not saved)" if autoplay else "AUTOPLAY OFF")
	if autoplay:
		return
	if event.is_action_pressed(DODGE_ACTION) and not event.is_echo():
		judge.try_dodge()
		return
	for action in keys:
		if event.is_action_pressed(action) and not event.is_echo():
			judge.try_parry(keys[action])
			return


func _on_Timer_timeout():
	music.play()
	if cue_player:
		cue_player.play()                       # same frame as the song, so they stay in step
	var missing = []             # counters play your ATTACK animations: say so when there is none for a direction
	for d in DIRS:
		if player_pack.moves_by_dir.get(d, []).empty():
			missing.append(d)
	if missing.empty():
		show_msg("GO!", 1.0)
	else:
		var text = "No %s attack mapped: counters will show the parry there" % PoolStringArray(missing).join(" / ")
		push_warning(text)
		show_msg("GO!  " + text, 3.0)


func cue_db():
	var volume = GameSettings.get_cue_volume()
	if not cues_on or volume <= 0.0:
		return -80.0
	return CUE_VOLUME_DB + linear2db(volume)


func _update_bonus():
	if custom_bonus > 0.0:
		score.bonus = custom_bonus
		return
	score.bonus = BattleScore.assist_bonus(ring_mode, cues_on and count_in and GameSettings.get_cue_volume() > 0.0, markers)


# ---- enemy rhythm / ending ------------------------------------------------------


# Godot imports songs with Loop on
func _stop_looping(stream):
	if stream is AudioStreamSample:
		stream.loop_mode = AudioStreamSample.LOOP_DISABLED
	elif stream != null:
		stream.set("loop", false)


# every note has been answered and the last one is RESULTS_AFTER seconds behind: don't wait for the rest of the song
func _chart_done(t):
	if attacks.empty() or input_i < attacks.size() or holding != null:
		return false
	var last = attacks[attacks.size() - 1]
	return t > last.t + FightKit.hold_len(last) + RESULTS_AFTER


func _on_song_finished():
	if not ended:
		_show_results()


func _signed(ms):
	return ("+" if ms >= 0 else "") + str(int(round(ms)))


func _show_results():
	ended = true
	BattleResults.show(self)


# ---- hold notes ---------------------------------------------------------------------
# The press at "t" starts the hold (judged like any other press). From then on the key must STAY
# down until the attack ends: let go early and the rest of it lands (DROPPED!). Holding through
# the last HOLD_END_WINDOW counts as success; you can let go any time after that.


# how much of the enemy's rhythm a parry of this attack is worth
func parry_weight(a):
	return 1.0 + FightKit.hold_len(a) * HOLD_WEIGHT_PER_SEC


# ---- the parts (compatibility: the names tests and tools have always called) -----------------------

func set_player(pose, hold, t):
	actors.set_player(pose, hold, t)


func hold_player(pose, hold, t):
	actors.hold_player(pose, hold, t)


func _update_player(t):
	actors._update_player(t)


func try_parry(dir):
	judge.try_parry(dir)


func try_dodge():
	judge.try_dodge()

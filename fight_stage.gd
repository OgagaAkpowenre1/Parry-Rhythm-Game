extends Node2D
# A small stage that draws the fight at ANY moment you give it: show_time(t).
# It has no memory of previous frames, so it works while playing, paused or scrubbing.
# Used by tap_recorder.gd as the live preview; it can also be reused in other tools.
#
#   setup(rect, enemy_pack, player_pack)             once, at start (two loaded CharacterPacks)
#   set_chart(taps)                                  whenever the chart changes
#   show_time(t)                                     every frame
#   autoplay = true   a perfect player responds: parries what can be parried, dodges the rest,
#                     and holds the key through every hold note
#
# Frames come from the characters' packages (character.json), so any character works; it also
# needs res://silhouette_tint.shader for the ghosts.

const Pieces = preload("res://shot_pieces.gd")
const Director = preload("res://move_director.gd")
var move_label = null
const View = preload("res://shot_view.gd")


var view = null

const STAGE_W = 1000.0           # stage units; setup() scales it to fit the rect you give it
const STAGE_H = 520.0
const GROUND_Y = 450.0
const PLAYER_X = 350.0
const ENEMY_X = 650.0
const MELEE_REACH = 210.0

const PLAYER_POSE_TIME = 0.12
const DODGE_POSE_TIME = 0.2
const PLAYER_REC_TIME = 0.25
const HIT_TIME = 0.14
const STAGGER_TIME = 0.18
const KNOCKBACK = 30.0
const BULLET_FLY_ON = 0.5        # a dodged bullet keeps flying this long past the player
const DIRS = ["up", "down", "side"]

# same eyeballed values as battle.gd
var muzzle = {"up": Vector2(-50, -310), "side": Vector2(-120, -200), "down": Vector2(-70, -100)}
var aim = {"up": Vector2(0, -260), "side": Vector2(0, -190), "down": Vector2(0, -70)}

var autoplay = true
var cfg = {}
var entries = []                 # the chart laid out by MoveKit.prepare (a copy; the chart is untouched)
var pack = null                  # the enemy's CharacterPack
var p_pack = null                # the player's CharacterPack (for its role animations)
var p_cfg = {}                   # the player's idle / recovery settings (from its pack)

var enemy
var player
var ghosts = {}                  # slot name -> Sprite (the legacy wind-up ghosts)
var trail = []                   # the ghost trail's sprites (ghost_kit.gd), made once
var ghost_tune = {}
var e_tex = {}
var p_tex = {}
var marker = null
var marker_key = ""
var bullet_pool = []             # [{"node", "key"}]
var beam_pool = []               # [{"node", "outer", "core"}] one per beam on screen
var spark = null                 # flashes where a held parry blocks the beam / barrage
var enemy_home = Vector2(ENEMY_X, GROUND_Y)
var player_home = Vector2(PLAYER_X, GROUND_Y)
var enemy_stand = Vector2(ENEMY_X, GROUND_Y)    # where each fighter stands now (ChoreoKit), before knockback and tremble
var player_stand = Vector2(PLAYER_X, GROUND_Y)
var motion = {}                  # ChoreoKit.motion() of the moment shown
var tune = {}                    # ChoreoKit's tunables: the same ones the game uses
var world = null                 # every fighter, ghost, shot and effect is a child of this; the camera moves it (camera_kit.gd)
var camera_on = true             # false: the whole stage, always (the camera is a pure function, so this is just a switch)
var cam_tune = {}                # CameraKit's tunables (user://camera.json)
var fighter_h = 160.0            # the enemy's height in px, for where the camera looks
var last_shot = null             # the camera's last shot (CameraKit.shot_at), for tools and tests


func setup(rect, enemy_pack, player_pack):
	pack = enemy_pack
	var ranged = (enemy_pack.style == "ranged")
	var any_melee = false                       # a character can mix ranged and melee moves
	for mid in enemy_pack.moves:
		if not FightKit.move_is_ranged(enemy_pack.moves[mid], ranged):
			any_melee = true
	tune = ChoreoKit.load_tune()
	# the homes, pushed apart around the middle by the `spread` tunable (the same as the fight does)
	var mid = STAGE_W * 0.5
	enemy_home = Vector2(clamp(mid + (ENEMY_X - mid) * tune.spread, STAGE_W * 0.08, STAGE_W * 0.92), GROUND_Y)
	player_home = Vector2(clamp(mid + (PLAYER_X - mid) * tune.spread, STAGE_W * 0.08, STAGE_W * 0.92), GROUND_Y)
	enemy_stand = enemy_home
	player_stand = player_home
	cfg = MoveKit.default_cfg(enemy_pack, max(0.0, (enemy_home.x - player_home.x) - MELEE_REACH) if any_melee else 0.0)
	cfg["loco"] = ChoreoKit.make_loco(enemy_pack, tune)
	set_movement(Director.load_settings())
	cfg["styles"] = PhraseKit.load_config().styles          # the phrase styles (phrase_kit.gd); the chart's notes may carry a "style"
	# where the fighters meet: from their boxes (see MoveKit.contact_close); without the data the fixed MELEE_REACH is used
	cfg["home_gap"] = enemy_home.x - player_home.x
	cfg["p_front"] = player_pack.body_front
	cfg["e_front"] = enemy_pack.body_front
	cfg["p_reach"] = {"up": player_pack.strike_reach("up"), "side": player_pack.strike_reach("side"), "down": player_pack.strike_reach("down")}
	ghost_tune = GhostKit.load_tune()
	p_pack = player_pack
	p_cfg = {"idle_frames": player_pack.idle_frames, "idle_period": player_pack.idle_period,
		"rec_frames": player_pack.rec_frames}
	e_tex = enemy_pack.textures
	p_tex = player_pack.textures
	if not enemy_pack.muzzle.empty():
		muzzle = enemy_pack.muzzle_for("left")

	# fit the stage into the rect
	var sc = min(rect.size.x / STAGE_W, rect.size.y / STAGE_H)
	scale = Vector2(sc, sc)
	position = rect.position + (rect.size - Vector2(STAGE_W, STAGE_H) * sc) * 0.5
	z_index = -10                                # behind the editor's UI
	# the camera: everything below is a child of `world`, which the camera moves and zooms; the stage clips to its own frame so a
	# zoomed picture never spills over the editor
	cam_tune = CameraKit.load_tune()
	fighter_h = enemy_pack.height if enemy_pack.height > 0.0 else 160.0
	world = Node2D.new()
	world.name = "World"
	add_child(world)
	world.add_child(Backdrop.new())
	view = View.new(world, enemy_pack, e_tex)
	VisualServer.canvas_item_set_clip(get_canvas_item(), true)
	VisualServer.canvas_item_set_custom_rect(get_canvas_item(), true, Rect2(0, 0, STAGE_W, STAGE_H))

	# sprites, anchored at the feet (each pack says where its feet are inside its frames)
	enemy = _make_sprite(enemy_pack.sprite_offset_for("left"), enemy_home, enemy_pack.wants_flip("left"))
	player = _make_sprite(player_pack.sprite_offset_for("right"), player_home, player_pack.wants_flip("right"))
	player.z_index = 1
	var tint = load("res://silhouette_tint.shader")
	for slot in ["contact", "follow", "next0", "next1"]:
		var g = _make_sprite(enemy_pack.sprite_offset_for("left"), enemy_home, enemy_pack.wants_flip("left"))
		g.z_index = -1
		g.visible = false
		var m = ShaderMaterial.new()
		m.shader = tint
		g.material = m
		ghosts[slot] = g

	for k in range(GhostKit.max_samples(ghost_tune) + 1):        # the ghost trail: one sprite per copy, drawn behind the enemy
		var g2 = _make_sprite(enemy_pack.sprite_offset_for("left"), enemy_home, enemy_pack.wants_flip("left"))
		g2.z_index = -2
		g2.visible = false
		var m2 = ShaderMaterial.new()
		m2.shader = tint
		g2.material = m2
		trail.append(g2)

	spark = Polygon2D.new()
	spark.color = Color(1, 1, 1, 0.9)
	spark.z_index = 6
	spark.visible = false
	world.add_child(spark)
	update()


func _make_sprite(offset, pos, flip = false):
	var s = Sprite.new()
	s.centered = false
	s.flip_h = flip
	s.offset = offset
	s.position = pos
	world.add_child(s)
	return s


# the chart changed: lay the attacks out again
func set_movement(settings):
	cfg["movement"] = settings
	tune["director"] = settings.enabled
	cfg.erase("movebook")


const SongFx = preload("res://song_fx.gd")
const FxView = preload("res://fx_view.gd")
var fx = null
var fx_events = []
var fx_state = null


# the song events of the chart being edited
func set_events(chart_path):
	if not GameSettings.get_song_fx():
		return
	fx_events = SongFx.events_for(chart_path)
	if fx == null:
		var c = Control.new()
		var font = c.get_font("font")
		c.free()
		fx = FxView.new(world, self, Vector2(STAGE_W, STAGE_H), font)
		fx.add_fighter("enemy", enemy, pack, "left")
		fx.add_fighter("player", player, p_pack, "right")


func set_chart(taps):
	if cfg.empty():
		return
	cfg.erase("movebook")
	cfg.erase("phrased")                          # ChoreoKit works out again whether this chart has phrase styles
	entries = MoveKit.prepare(taps, pack, cfg)


# the wall and the floor: a child of `world`, so the camera moves it along with the fighters
class Backdrop extends Node2D:
	func _init():
		z_index = -20

	func _draw():
		draw_rect(Rect2(0, 0, 1000.0, 520.0), Color(0.91, 0.89, 0.85))
		draw_line(Vector2(0, 450.0), Vector2(1000.0, 450.0), Color(0.72, 0.69, 0.61), 2.0)


# ---- the main entry point ---------------------------------------------------------------------

func show_time(t):
	if enemy == null:
		return
	var st = MoveKit.state_at(entries, t, cfg)
	var rx = _reaction(t) if autoplay else {}

	# enemy pose: forced hit reaction > wind-up / strike > stagger > idle
	var e_key = FightKit.idle_key(t, cfg)
	if rx.has("enemy_hit"):
		e_key = "hit_" + rx.dir
	elif st.phase != "idle":
		e_key = st.frame
	elif rx.has("enemy_stagger"):
		e_key = FightKit.rec_key("hit_" + rx.dir, rx.enemy_elapsed - HIT_TIME, STAGGER_TIME, cfg)

	var off = ChoreoKit.motion(entries, t, cfg, st, tune)
	motion = off
	if e_key == FightKit.idle_key(t, cfg):                     # nothing else is showing: stance / walk / run
		e_key = _neutral_key(pack, t, false, e_key)
	enemy.texture = e_tex.get(e_key)
	var knock = rx.get("knock", 0.0)
	enemy_stand = enemy_home + Vector2(-off.enemy, -off.lift)
	player_stand = player_home + Vector2(off.player, 0)
	enemy.position = enemy_stand + Vector2(knock, 0) + MoveKit.shake_at(entries, st, t, cfg)
	var dodge = ChoreoKit.dodge_motion(p_pack, rx.get("player_pose", ""), rx.get("player_elapsed", -1.0), rx.get("player_hold", 0.0))
	var move = {}
	if not (rx.has("enemy_hit")):
		move = Director.at(entries, t, cfg, pack, p_pack)
	if not move.empty():
		var base_gap = enemy_stand.x - player_stand.x
		enemy_stand += move.enemy
		player_stand += move.player
		var apart = Director.keep_apart(player_stand.x, enemy_stand.x, base_gap, pack.height * 0.45)
		enemy_stand.x = clamp(enemy_stand.x + apart, 50.0, 950.0)
		player_stand.x = clamp(player_stand.x - apart, 50.0, 950.0)
		enemy.position = enemy_stand + Vector2(knock, 0) + MoveKit.shake_at(entries, st, t, cfg)
		if st.phase == "idle" and e_tex.has(move.enemy_frame):
			enemy.texture = e_tex[move.enemy_frame]
	if move_label == null:
		move_label = Label.new()
		move_label.modulate = Color(0.25, 0.25, 0.25)
		move_label.rect_position = Vector2(12, 10)
		world.get_parent().add_child(move_label)
	move_label.text = str(move.get("name", "")).replace("_", " ")
	player.position = player_stand + Vector2(-dodge.x, -dodge.y)

	# player
	if rx.has("player_pose"):
		player.texture = _player_tex(rx.player_pose, rx.player_elapsed, rx.player_hold, t, rx.player_window)
	else:
		player.texture = p_tex.get(_neutral_key(p_pack, t, true, FightKit.idle_key(t + 0.4, p_cfg)))
		if not move.empty() and p_tex.has(move.player_frame):
			player.texture = p_tex[move.player_frame]

	_update_ghosts(st, t, rx)
	_update_trails()
	_update_marker(st)
	_update_bullets(t)
	_update_beams(t, rx)
	_update_art(t)
	fx_state = SongFx.state_at(fx_events, t)
	if not GameSettings.get_flashes():
		fx_state.flash.a = 0.0
		fx_state.shake = 0.0
	if fx != null:
		fx.update(fx_state, t)
	_update_camera(t)


# the camera: a pure function of the chart and the moment (camera_kit.gd), applied to `world`
func _update_camera(t):
	if world == null:
		return
	if not camera_on or not cam_tune.enabled:
		world.position = Vector2.ZERO
		world.scale = Vector2.ONE
		last_shot = null
		return
	var bounds = Rect2(0, 0, STAGE_W, STAGE_H)
	var shot = CameraKit.shot_at(entries, t, cfg, cam_tune, motion)
	var v = CameraKit.view(shot, player_stand, enemy_stand, fighter_h, bounds, cam_tune)
	if fx_state != null:
		v.zoom *= fx_state.zoom
		v.center += Vector2(sin(t * 71.0), cos(t * 93.0)) * 16.0 * fx_state.shake
	world.scale = Vector2(v.zoom, v.zoom)
	world.position = bounds.size * 0.5 - v.center * v.zoom
	last_shot = shot


# ---- what a perfect player does ---------------------------------------------------------------
# Looks at the most recent attack whose contact moment has passed and works out the reactions.
func _reaction(t):
	var j = -1
	for i in range(entries.size()):
		if entries[i].t <= t:
			j = i
		else:
			break
	if j < 0:
		return {}
	var a = entries[j]
	var length = FightKit.hold_len(a)             # a hold note keeps the player's key down this long
	var e = t - a.t
	if e > length + 0.8 or FightKit.is_fake(a):
		return {}                                  # a perfect player ignores a feint
	var ee = e - length                            # time since the attack (and its hold) ended
	var rx = {"dir": a.dir}
	if FightKit.kind_of(a) == "dodge":
		rx["player_pose"] = p_pack.resolve_pose("dodge_" + a.dir, a)
		rx["player_hold"] = DODGE_POSE_TIME + length
		rx["player_window"] = DODGE_POSE_TIME + PLAYER_REC_TIME
	else:                                          # "either" and "parry-only": parry it
		rx["player_pose"] = p_pack.resolve_pose("strike_" + a.dir, a)
		rx["player_hold"] = PLAYER_POSE_TIME + length
		rx["player_window"] = PLAYER_POSE_TIME + PLAYER_REC_TIME
		if ee >= 0.0 and not GameSettings.get_counter_hits_only():
			rx["knock"] = KNOCKBACK * exp(-12.0 * ee)
			if ee < HIT_TIME:
				rx["enemy_hit"] = true
			elif ee < HIT_TIME + STAGGER_TIME:
				rx["enemy_stagger"] = true
		elif ee < 0.0:
			rx["blocking"] = true                  # a held parry in progress: sparks fly
	rx["player_elapsed"] = e
	rx["enemy_elapsed"] = ee
	return rx


# pose shown instantly, held, then the recovery frames, then idle (same as the game). A pack with an
# animation for the pose plays that instead (rules in fight_kit.gd): `window` is the time it fits into and
# `hold` how long a held key keeps it up.
func _player_tex(pose, e, hold, t, window = 0.0):
	if e >= 0.0 and e < hold and ChoreoKit.dodge_is_move_only(p_pack, pose):
		return p_tex.get(_neutral_key(p_pack, t, true, FightKit.idle_key(t + 0.4, p_cfg)))          # only moving away: in its stance
	if p_pack.has_role(pose):
		var af = FightKit.player_anim_at(p_pack, pose, e, window, hold)
		if af != "":
			return p_tex.get(af)
		return p_tex.get(_neutral_key(p_pack, t, true, FightKit.idle_key(t + 0.4, p_cfg)))
	if e < hold:
		return p_tex.get(pose)
	elif e < hold + PLAYER_REC_TIME:
		var rf = p_cfg.rec_frames
		var idx = int(clamp(int((e - hold) / PLAYER_REC_TIME * rf), 0, rf - 1))
		return p_tex.get("rec_%s_%d" % [pose, idx])
	return p_tex.get(_neutral_key(p_pack, t, true, FightKit.idle_key(t + 0.4, p_cfg)))


# afterimages behind a fighter that moves fast (see afterimage.gd)
var enemy_trail = null
var player_trail = null


func _update_trails():
	if enemy_trail == null:
		enemy_trail = _make_trail(enemy, Color(1.0, 0.62, 0.5))
		player_trail = _make_trail(player, Color(0.6, 0.8, 1.0))
	var v = abs(motion.get("v", 0.0))
	enemy_trail.follow(enemy, v * (1.0 - tune.player_share), tune)
	player_trail.follow(player, v * tune.player_share, tune)


func _make_trail(sprite, color):
	var trail = load("res://afterimage.gd").new()
	world.add_child(trail)
	world.move_child(trail, sprite.get_index())
	trail.setup(color)
	return trail


# the frame a fighter shows when it is neither attacking nor reacting: its stance / walk / run animation, else `idle_key`
func _neutral_key(pack_, t, is_player, idle_key):
	var fw = ChoreoKit.footwork(pack_, motion, t, tune, is_player)
	if not fw.empty():
		var fid = pack_.anim_frame(fw.id, fw.t)
		if fid != "":
			return fid
	return idle_key


# ---- ghosts / marker / bullets ------------------------------------------------------------------

func _update_ghosts(st, t, rx = {}):
	for slot in ghosts:
		ghosts[slot].visible = false
	if cfg.get("instant", false) and ghost_tune.enabled:
		_update_trail(t, rx)                                    # instant attacks: the trail shows what is coming
		return
	for g0 in trail:
		g0.visible = false
	for spec in MoveKit.ghost_specs(entries, st, t, cfg):
		if not ghosts.has(spec.slot):
			continue
		var g = ghosts[spec.slot]
		g.texture = e_tex.get(spec.tex)
		g.position = enemy_home + Vector2(-ChoreoKit.ghost_dx(spec, entries, cfg, tune), -ChoreoKit.ghost_dy(spec, entries, cfg, tune))
		g.material.set_shader_param("tint", spec.color)
		g.visible = true


# the ghost trail: copies of the enemy running ahead of it along its planned path (ghost_kit.gd); hidden while it reacts to a hit
func _update_trail(t, rx):
	var show = not (rx.has("enemy_hit") or rx.has("enemy_stagger"))
	var samples = GhostKit.samples(entries, t, cfg, tune, pack, ghost_tune) if show else []
	for k in range(trail.size()):
		var g = trail[k]
		if k >= samples.size():
			g.visible = false
			continue
		var s = samples[k]
		g.texture = e_tex.get(s.frame)
		g.position = enemy_home + Vector2(-s.dx, -s.dy)
		g.material.set_shader_param("tint", s.color)
		g.visible = g.texture != null


func _update_marker(st):
	if st.phase == "idle":
		_clear_marker()
		return
	var a = entries[st.i]
	var key = "%s_%s_%s" % [FightKit.kind_of(a), a.dir, st.i]
	if key != marker_key:
		_clear_marker()
		marker_key = key
		marker = FightKit.make_marker(a)
		if marker:
			marker.z_index = 5
			world.add_child(marker)
	if marker:
		marker.position = enemy.position + Vector2(-20, -320)


func _clear_marker():
	if marker:
		marker.queue_free()
	marker = null
	marker_key = ""


# where this attack's shot leaves the enemy: its move's own muzzle if it has one, else the character's
func _muzzle_of(a):
	var m = pack.move_muzzle(a.mv, "left")
	if m != null:
		return m
	return muzzle[a.dir]


func _update_bullets(t):
	var used = 0
	if true:                                          # (is_ranged says per attack whether it fires)
		for i in range(entries.size()):
			var a = entries[i]
			if not FightKit.is_ranged(a, cfg):
				continue
			if FightKit.is_fake(a) or FightKit.hold_len(a) > 0.0:
				continue                              # feints fire nothing; holds fire a beam
			var p = FightKit.bullet_progress(a, t, cfg)
			if p < 0.0:
				continue                              # not fired yet
			var dodged = autoplay and FightKit.kind_of(a) == "dodge"
			var alive_until = 1.0                     # without a player action it stops at the target
			if autoplay:
				alive_until = 1.0 + (BULLET_FLY_ON / cfg.travel if dodged else 0.0)
			if p > alive_until:
				continue
			if not dodged:
				p = min(p, 1.0)
			var from = enemy_stand + _muzzle_of(a)
			var to = player_stand + aim[a.dir]
			var slot = _bullet_slot(used, a)
			slot.node.position = from.linear_interpolate(to, p)
			slot.node.visible = true
			used += 1
	for k in range(used, bullet_pool.size()):
		bullet_pool[k].node.visible = false


# ---- projectile art: a pure function of the moment, like everything else here ----------------------

func _proj_of(a):
	var id = str(a.mv.get("projectile", ""))
	return pack.projectile(id) if id != "" else null


func _update_art(t):
	view.begin()
	for i in range(entries.size()):
		var a = entries[i]
		if not FightKit.is_ranged(a, cfg) or FightKit.is_fake(a):
			continue
		var proj = _proj_of(a)
		if not Pieces.has_art(pack, proj):
			continue
		var outcome = "hit"
		if autoplay and FightKit.kind_of(a) == "dodge":
			outcome = "dodge"
		var c = {"pack": pack, "from": enemy_stand + _muzzle_of(a), "feet": enemy_stand, "target": player_stand + aim[a.dir],
			"target_feet": player_stand, "travel": cfg.travel, "t_hit": a.t, "hold": FightKit.hold_len(a),
			"outcome": outcome, "outcome_t": a.t}
		view.show(proj, c, t, i, a)
	view.finish()


# ---- beams (ranged hold notes) and block sparks -----------------------------------------------
# The beam is a bar between two points on the muzzle -> player line: its head reaches the player
# at the note's time, its tail at the note's time + hold. So the beam running out IS the cue to
# let go. A dodged beam flies on past; a blocked one stops at the player and sparks.

func _update_beams(t, rx):
	var used = 0
	if true:                                          # (beam_range says per attack whether it is ranged)
		for i in range(entries.size()):
			var a = entries[i]
			if a.t - cfg.travel > t:
				break                                 # sorted by time: nothing later has been fired yet
			if FightKit.hold_len(a) <= 0.0:
				continue
			var flies = autoplay and FightKit.kind_of(a) == "dodge"
			var r = FightKit.beam_range(a, t, cfg, flies)
			if r.empty():
				continue
			while beam_pool.size() <= used:
				beam_pool.append(_make_beam())
			var from = enemy_stand + _muzzle_of(a)
			var to = player_stand + aim[a.dir]
			if Pieces.has_art(pack, _proj_of(a)):
				continue                              # drawn with its art by _update_art
			var slot = beam_pool[used]
			var p0 = from.linear_interpolate(to, r[0])
			var p1 = from.linear_interpolate(to, r[1])
			var nrm = (to - from).normalized().tangent()
			slot.outer.polygon = PoolVector2Array([p0 + nrm * 9.0, p1 + nrm * 9.0, p1 - nrm * 9.0, p0 - nrm * 9.0])
			slot.outer.color = Color(FightKit.attack_color(a).r, FightKit.attack_color(a).g,
				FightKit.attack_color(a).b, 0.75)
			slot.core.polygon = PoolVector2Array([p0 + nrm * 3.0, p1 + nrm * 3.0, p1 - nrm * 3.0, p0 - nrm * 3.0])
			slot.node.visible = true
			used += 1
	for k in range(used, beam_pool.size()):
		beam_pool[k].node.visible = false

	# sparks where a held parry is blocking (a beam, or the barrage of a melee enemy)
	if rx.has("blocking"):
		spark.position = player_stand + aim[rx.dir]
		spark.polygon = _star(14.0 + 7.0 * sin(t * 60.0), 6)
		spark.visible = true
	else:
		spark.visible = false


func _make_beam():
	var n = Node2D.new()
	n.z_index = 2
	n.visible = false
	var outer = Polygon2D.new()
	var core = Polygon2D.new()
	core.color = Color(1, 1, 1, 0.9)
	n.add_child(outer)
	n.add_child(core)
	world.add_child(n)
	return {"node": n, "outer": outer, "core": core}


func _star(radius, points):
	var pts = PoolVector2Array()
	for i in range(points * 2):
		var rr = radius if i % 2 == 0 else radius * 0.4
		var ang = TAU * i / (points * 2.0)
		pts.append(Vector2(cos(ang), sin(ang)) * rr)
	return pts


# bullet nodes are pooled; one is rebuilt only when it has to look different
func _bullet_slot(k, a):
	while bullet_pool.size() <= k:
		var n = Node2D.new()
		n.z_index = 1
		n.visible = false
		world.add_child(n)
		bullet_pool.append({"node": n, "key": ""})
	var slot = bullet_pool[k]
	var drawn = Pieces.has_art(pack, _proj_of(a))          # it has its own art (see _update_art): only the marker here
	var key = "%s_%s_%s" % [FightKit.kind_of(a), a.dir, drawn]
	if slot.key != key:
		for c in slot.node.get_children():
			c.queue_free()
		slot.key = key
		var from = enemy_stand + _muzzle_of(a)
		var to = player_stand + aim[a.dir]
		var body = Node2D.new()
		body.rotation = (to - from).angle()
		slot.node.add_child(body)
		var trail = Polygon2D.new()
		trail.polygon = PoolVector2Array([Vector2(-70, 0), Vector2(-6, -5), Vector2(4, 0), Vector2(-6, 5)])
		trail.color = FightKit.attack_color(a)
		trail.visible = not drawn
		body.add_child(trail)
		var head = Polygon2D.new()
		head.polygon = _circle(6.0)
		head.color = Color(1, 1, 1)
		head.visible = not drawn
		body.add_child(head)
		var mk = FightKit.make_marker(a)
		if mk and not drawn:
			mk.position = Vector2(0, -26)
			slot.node.add_child(mk)
	return slot


func _circle(radius, steps = 12):
	var pts = PoolVector2Array()
	for i in range(steps):
		var ang = TAU * i / steps
		pts.append(Vector2(cos(ang), sin(ang)) * radius)
	return pts

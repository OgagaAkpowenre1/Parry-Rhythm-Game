extends Node2D
# A small stage that draws the fight at ANY moment you give it: show_time(t).
# It has no memory of previous frames, so it works while playing, paused or scrubbing.
# Used by tap_recorder.gd as the live preview; it can also be reused in other tools.
#
#   setup(rect, enemy_kind, enemy_dir, player_dir)   once, at start
#   set_chart(taps)                                  whenever the chart changes
#   show_time(t)                                     every frame
#   autoplay = true   a perfect player responds: parries what can be parried, dodges the rest
#
# Needs the same sprites as the game (res://enemy/..., res://player/...) and
# res://silhouette_tint.shader for the ghosts.

const STAGE_W = 1000.0           # stage units; setup() scales it to fit the rect you give it
const STAGE_H = 520.0
const GROUND_Y = 450.0
const PLAYER_X = 350.0
const ENEMY_X = 650.0
const MELEE_REACH = 210.0

const SEQ_LEN = 12               # must match fighters.py / battle.gd
const REC_FRAMES = 4
const IDLE_FRAMES = 8
const PLAYER_HOLD = 0.12
const DODGE_HOLD = 0.2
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
var entries = []                 # the chart laid out by FightKit.prepare (a copy; the chart is untouched)

var enemy
var player
var ghosts = {}                  # slot name -> Sprite
var e_tex = {}
var p_tex = {}
var marker = null
var marker_key = ""
var bullet_pool = []             # [{"node", "key"}]
var missing = []
var enemy_home = Vector2(ENEMY_X, GROUND_Y)
var player_home = Vector2(PLAYER_X, GROUND_Y)


func setup(rect, enemy_kind, enemy_dir, player_dir):
	var ranged = (enemy_kind == "ranged")
	cfg = {
		"ranged": ranged,
		"telegraph": 0.5 if ranged else 0.8,   # same defaults as battle.gd
		"travel": 0.5,
		"seq_len": SEQ_LEN,
		"strike_show": 0.2,
		"fake_retract": 0.3,
		"tele_min": 0.12,
		"lunge_dist": 0.0 if ranged else max(0.0, (ENEMY_X - PLAYER_X) - MELEE_REACH),
		"lunge_start": 0.4,
		"idle_frames": IDLE_FRAMES,
		"idle_period": 1.0,
		"rec_frames": REC_FRAMES,
	}

	# fit the stage into the rect
	var sc = min(rect.size.x / STAGE_W, rect.size.y / STAGE_H)
	scale = Vector2(sc, sc)
	position = rect.position + (rect.size - Vector2(STAGE_W, STAGE_H) * sc) * 0.5
	z_index = -10                                # behind the editor's UI

	# sprites, anchored at the feet like in the game (enemy generated facing left)
	enemy = _make_sprite(Vector2(-360, -420), enemy_home)
	player = _make_sprite(Vector2(-200, -420), player_home)
	player.z_index = 1
	var tint = load("res://silhouette_tint.shader")
	for slot in ["contact", "follow", "next0", "next1"]:
		var g = _make_sprite(Vector2(-360, -420), enemy_home)
		g.z_index = -1
		g.visible = false
		var m = ShaderMaterial.new()
		m.shader = tint
		g.material = m
		ghosts[slot] = g

	_load_textures(enemy_dir, player_dir)
	if missing.size() > 0:
		push_warning("fight_stage: %d sprite(s) not found, first: %s" % [missing.size(), missing[0]])
	update()


func _make_sprite(offset, pos):
	var s = Sprite.new()
	s.centered = false
	s.offset = offset
	s.position = pos
	add_child(s)
	return s


func _tex(dir_prefix, key):
	var path = dir_prefix + key + ".svg"
	if ResourceLoader.exists(path):
		return load(path)
	missing.append(path)
	return null


func _load_textures(enemy_dir, player_dir):
	for k in ["idle", "stagger"]:
		e_tex[k] = _tex(enemy_dir, k)
	for i in range(IDLE_FRAMES):
		var ik = "idle_%02d" % i
		e_tex[ik] = _tex(enemy_dir, ik)
		p_tex[ik] = _tex(player_dir, ik)
	for d in DIRS:
		for kind in ["strike_", "strike_dodge_", "hit_", "ghost_"]:
			e_tex[kind + d] = _tex(enemy_dir, kind + d)
		for kind in ["strike_", "hit_"]:
			for i in range(REC_FRAMES):
				var rk = "rec_%s%s_%d" % [kind, d, i]
				e_tex[rk] = _tex(enemy_dir, rk)
		for i in range(SEQ_LEN):
			var key = "seq_%s_%02d" % [d, i]
			e_tex[key] = _tex(enemy_dir, key)
	p_tex["idle"] = _tex(player_dir, "idle")
	for d in DIRS:
		for kind in ["strike_", "hit_", "dodge_"]:
			p_tex[kind + d] = _tex(player_dir, kind + d)
			for i in range(REC_FRAMES):
				var key = "rec_%s%s_%d" % [kind, d, i]
				p_tex[key] = _tex(player_dir, key)


# the chart changed: lay the attacks out again
func set_chart(taps):
	if cfg.empty():
		return
	entries = FightKit.prepare(taps, cfg)


func _draw():
	draw_rect(Rect2(0, 0, STAGE_W, STAGE_H), Color(0.91, 0.89, 0.85))
	draw_line(Vector2(0, GROUND_Y), Vector2(STAGE_W, GROUND_Y), Color(0.72, 0.69, 0.61), 2.0)


# ---- the main entry point ---------------------------------------------------------------------

func show_time(t):
	if enemy == null:
		return
	var st = FightKit.state_at(entries, t, cfg)
	var rx = _reaction(t) if autoplay else {}

	# enemy pose: forced hit reaction > wind-up / strike > stagger > idle
	var e_key = FightKit.idle_key(t, cfg)
	if rx.has("enemy_hit"):
		e_key = "hit_" + rx.dir
	elif st.pose != "idle":
		e_key = st.pose
	elif rx.has("enemy_stagger"):
		e_key = FightKit.rec_key("hit_" + rx.dir, rx.player_elapsed - HIT_TIME, STAGGER_TIME, cfg)
	enemy.texture = e_tex.get(e_key)

	var lunge = FightKit.lunge_at(entries, t, cfg, st)
	var knock = rx.get("knock", 0.0)
	enemy.position = enemy_home + Vector2(-lunge + knock, 0) + FightKit.shake_at(entries, st, t, cfg)

	# player
	if rx.has("player_pose"):
		player.texture = _player_tex(rx.player_pose, rx.player_elapsed, rx.player_hold, t)
	else:
		player.texture = p_tex.get(FightKit.idle_key(t + 0.4, cfg))

	_update_ghosts(st, t)
	_update_marker(st)
	_update_bullets(t)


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
	var e = t - a.t
	if e > 0.8 or FightKit.is_fake(a):
		return {}                                  # a perfect player ignores a feint
	var rx = {"dir": a.dir}
	if FightKit.kind_of(a) == "dodge":
		rx["player_pose"] = "dodge_" + a.dir
		rx["player_hold"] = DODGE_HOLD
	else:                                          # "either" and "parry-only": parry it
		rx["player_pose"] = "strike_" + a.dir
		rx["player_hold"] = PLAYER_HOLD
		rx["knock"] = KNOCKBACK * exp(-12.0 * e)
		if e < HIT_TIME:
			rx["enemy_hit"] = true
		elif e < HIT_TIME + STAGGER_TIME:
			rx["enemy_stagger"] = true
	rx["player_elapsed"] = e
	return rx


# pose shown instantly, held, then the recovery frames, then idle (same as the game)
func _player_tex(pose, e, hold, t):
	if e < hold:
		return p_tex.get(pose)
	elif e < hold + PLAYER_REC_TIME:
		var idx = int(clamp(int((e - hold) / PLAYER_REC_TIME * REC_FRAMES), 0, REC_FRAMES - 1))
		return p_tex.get("rec_%s_%d" % [pose, idx])
	return p_tex.get(FightKit.idle_key(t + 0.4, cfg))


# ---- ghosts / marker / bullets ------------------------------------------------------------------

func _update_ghosts(st, t):
	for slot in ghosts:
		ghosts[slot].visible = false
	for spec in FightKit.ghost_specs(entries, st, t, cfg):
		if not ghosts.has(spec.slot):
			continue
		var g = ghosts[spec.slot]
		g.texture = e_tex.get(spec.tex)
		g.position = enemy_home + Vector2(-spec.lunge, 0)
		g.material.set_shader_param("tint", spec.color)
		g.visible = true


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
			add_child(marker)
	if marker:
		marker.position = enemy.position + Vector2(-20, -320)


func _clear_marker():
	if marker:
		marker.queue_free()
	marker = null
	marker_key = ""


func _update_bullets(t):
	var used = 0
	if cfg.ranged:
		for i in range(entries.size()):
			var a = entries[i]
			if FightKit.is_fake(a):
				continue
			var p = FightKit.bullet_progress(a, t, cfg)
			if p < 0.0:
				break                                 # sorted: nothing later has been fired yet
			var dodged = autoplay and FightKit.kind_of(a) == "dodge"
			var alive_until = 1.0                     # without a player action it stops at the target
			if autoplay:
				alive_until = 1.0 + (BULLET_FLY_ON / cfg.travel if dodged else 0.0)
			if p > alive_until:
				continue
			if not dodged:
				p = min(p, 1.0)
			var from = enemy_home + muzzle[a.dir]
			var to = player_home + aim[a.dir]
			var slot = _bullet_slot(used, a)
			slot.node.position = from.linear_interpolate(to, p)
			slot.node.visible = true
			used += 1
	for k in range(used, bullet_pool.size()):
		bullet_pool[k].node.visible = false


# bullet nodes are pooled; one is rebuilt only when it has to look different
func _bullet_slot(k, a):
	while bullet_pool.size() <= k:
		var n = Node2D.new()
		n.z_index = 1
		n.visible = false
		add_child(n)
		bullet_pool.append({"node": n, "key": ""})
	var slot = bullet_pool[k]
	var key = "%s_%s" % [FightKit.kind_of(a), a.dir]
	if slot.key != key:
		for c in slot.node.get_children():
			c.queue_free()
		slot.key = key
		var from = enemy_home + muzzle[a.dir]
		var to = player_home + aim[a.dir]
		var body = Node2D.new()
		body.rotation = (to - from).angle()
		slot.node.add_child(body)
		var trail = Polygon2D.new()
		trail.polygon = PoolVector2Array([Vector2(-70, 0), Vector2(-6, -5), Vector2(4, 0), Vector2(-6, 5)])
		trail.color = FightKit.attack_color(a)
		body.add_child(trail)
		var head = Polygon2D.new()
		head.polygon = _circle(6.0)
		head.color = Color(1, 1, 1)
		body.add_child(head)
		var mk = FightKit.make_marker(a)
		if mk:
			mk.position = Vector2(0, -26)
			slot.node.add_child(mk)
	return slot


func _circle(radius, steps = 12):
	var pts = PoolVector2Array()
	for i in range(steps):
		var ang = TAU * i / steps
		pts.append(Vector2(cos(ang), sin(ang)) * radius)
	return pts

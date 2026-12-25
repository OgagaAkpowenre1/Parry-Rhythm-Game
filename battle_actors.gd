class_name BattleActors
extends Reference
# The enemy and the player as seen on screen: which frame each shows, where the enemy stands, the contact
# ghosts and the attack marker, and the player's strike / dodge / hit animation.
# Reads and writes the match state held by battle.gd (`host`).

var host

var next_ghosts = []             # one ghost per upcoming attack (the legacy wind-up ghosts)
var trail = []                   # the ghost trail (ghost_kit.gd): copies of the enemy running ahead of it
var follow_ghost = null          # previews the next attack when it follows closely
var marker = null                # the kind marker over the enemy's head
var marker_key = ""
var player_pose = "idle"         # what the player is doing: "strike_up", "dodge_side", "hit_down" ...
var player_start = -999.0
var player_hold = 0.0
var player_held_until = 0.0          # song time a held key keeps its animation up until (0 = not held)


func _init(h):
	host = h


# the extra ghosts: one for each upcoming attack, and one for a follow-up that comes right behind
func setup(tint_shader):
	for i in range(host.NEXT_GHOSTS):
		var g = Sprite.new()
		g.centered = false
		g.offset = host.enemy.offset
		g.flip_h = host.enemy.flip_h
		g.z_index = -2
		g.visible = false
		g.material = host._make_tint_material(tint_shader)
		host.add_child(g)
		next_ghosts.append(g)
	follow_ghost = Sprite.new()      # previews the NEXT attack when it follows closely (doubles)
	follow_ghost.centered = false
	follow_ghost.offset = host.enemy.offset
	follow_ghost.flip_h = host.enemy.flip_h
	follow_ghost.z_index = -3
	follow_ghost.visible = false
	follow_ghost.material = host._make_tint_material(tint_shader)
	host.add_child(follow_ghost)
	for k in range(GhostKit.max_samples(host.ghost_tune) + 1):
		var tg = Sprite.new()
		tg.centered = false
		tg.offset = host.enemy.offset
		tg.flip_h = host.enemy.flip_h
		tg.z_index = -2
		tg.visible = false
		tg.material = host._make_tint_material(tint_shader)
		host.add_child(tg)
		trail.append(tg)


# ---- breathing space between blows -----------------------------------------------------------------
# After a hit or a parry the two are pushed apart and close in again, arriving exactly on the next note. It is only drawn: no timing changes.
const Pieces = preload("res://shot_pieces.gd")
const Director = preload("res://move_director.gd")
var move = {}                   # this frame's move (move_director.gd), {} = none
const HIT_ANIM_GAP = 1.0        # a next note this close (seconds) skips the hit animation (not in a finisher phrase)
const PUSH_SHARE = 0.45         # how far the loser of the exchange is pushed, as a share of its height
const PUSH_OTHER = 0.5          # the winner steps back this share of that
const PUSH_OUT = 0.07           # seconds to be pushed out
const PUSH_MAX_TIME = 0.8       # the longest it takes to close in again

const ClashSpark = preload("res://clash_spark.gd")
var spark_node = null
var pushes = {}                 # "player" / "enemy" -> {"t0", "t1", "from", "to"}
var flashes = {}                # "player" / "enemy" -> song time of the blow


# px "player" or "enemy" stands further back than usual at song time T
func push_at(who, T):
	var q = pushes.get(who, null)
	if q == null or T < q.t0 or T >= q.t1:
		return 0.0
	var out = min(PUSH_OUT, (q.t1 - q.t0) * 0.3)
	if T < q.t0 + out:
		var u = (T - q.t0) / out
		return lerp(q.from, q.to, u * (2.0 - u))
	var v = (T - q.t0 - out) / (q.t1 - q.t0 - out)
	return q.to * (1.0 - v * v)


func _push(who, px, t, t1):
	pushes[who] = {"t0": t, "t1": t1, "from": push_at(who, t), "to": px}


# note `idx` was just answered at time t and `loser` ("player" or "enemy") took the blow. Pushes the two apart and says
# whether there is room for the loser's full hit animation.
func exchange(idx, loser, t, contact = true, counter = false, finish = false):
	var has_next = idx + 1 < host.attacks.size()
	var gap = host.attacks[idx + 1].t - t if has_next else 1.0e9
	var full = gap > HIT_ANIM_GAP or str(host.attacks[idx].get("style", "")) == "finisher"
	var force = 1.0
	if loser == "enemy":
		full = counter or gap > HIT_ANIM_GAP
		force = 2.0 if finish else (1.4 if counter else (1.0 if full else 0.4))      # a clash barely moves it
	if contact:
		var t1 = t + min(gap, PUSH_MAX_TIME)
		var room = t1 - t
		if room > 0.05:
			var scale = clamp((room - 0.1) / 0.6, 0.25, 1.0)       # very close notes get only a nudge
			for who in ["player", "enemy"]:
				var pack = host.player_pack if who == "player" else host.enemy_pack
				var h = pack.height if pack.height > 0.0 else 160.0
				_push(who, h * PUSH_SHARE * scale * force * (1.0 if who == loser else PUSH_OTHER), t, t1)
		if full or loser == "player":
			flashes[loser] = t
		back_off(idx, t)
	return full


func clash():
	if spark_node == null:
		spark_node = ClashSpark.new()
		host.add_child(spark_node)
	var h = host.enemy_pack.height if host.enemy_pack.height > 0.0 else 160.0
	spark_node.clash((host.player.position + host.enemy.position) * 0.5 + Vector2(0, -h * 0.6))


# a burst on the ground pushes the player clear of it, whether it was parried, dodged or taken
func back_off(idx, t):
	var shots = host.projectiles
	var a = host.attacks[idx]
	if not FightKit.is_ranged(a, host.cfg):
		return
	var proj = shots._proj_of(a)
	if not shots._has_art(proj):
		return
	var px = Pieces.backoff(host.enemy_pack, proj, shots.shot_context(idx), host.player_pack.body_front)
	if px <= 0.0:
		return
	var gap = PUSH_MAX_TIME
	if idx + 1 < host.attacks.size():
		gap = min(gap, host.attacks[idx + 1].t - t)
	if gap > 0.05:
		var cur = pushes.get("player", null)
		if cur != null and cur.t0 == t:
			px = max(px, cur.to)
		_push("player", px, t, t + gap)


func _flash(who, t):
	var k = clamp(1.0 - (t - flashes.get(who, -1.0e9)) / 0.14, 0.0, 1.0)
	return Color(1.0, 1.0 - 0.6 * k, 1.0 - 0.6 * k)


# in a quick run only the strike pose of the next attack is shown: the walking copies would pile up on the fighter
func _thin_trail(samples, t):
	if samples.empty():
		return samples
	for i in range(1, host.attacks.size()):
		if host.attacks[i].t >= t:
			var last = samples.back()
			if host.attacks[i].t - host.attacks[i - 1].t <= HIT_ANIM_GAP and last.T >= FightKit.anim_time(host.attacks[i], host.cfg) - 0.01:
				return [last]
			break
	return samples


# Steps 4-6 of the frame: what the enemy is doing (MoveKit, shared with the editor preview), where it
# stands (lunge in, tremble, knockback after a parry) and which frame it shows.
# Returns the MoveKit state, which the ghosts and the marker are drawn from.
func update_enemy(t, delta):
	var st = MoveKit.state_at(host.attacks, t, host.cfg)
	var phase = st.phase
	var ff = st.ff
	var cur = null
	if st.i >= 0:
		cur = host.attacks[st.i]
		host.anim_i = st.i

	# 5. where the two fighters stand: ChoreoKit (stance, approach, retreat, sway; the player steps in too),
	# plus the tremble of a delayed strike and the knockback after a parry
	var off = ChoreoKit.motion(host.attacks, t, host.cfg, st, host.choreo, host.broken)
	host.motion = off
	host.knock = lerp(host.knock, 0.0, min(1.0, host.KNOCK_RETURN * delta))
	var shake = MoveKit.shake_at(host.attacks, st, t, host.cfg)
	host.enemy_stand = Vector2(min(host.enemy_home.x - off.enemy + push_at("enemy", t), host.get_viewport_rect().size.x * 0.95), host.enemy_home.y - off.lift)
	host.enemy.position = host.enemy_stand + Vector2(host.knock, 0) + shake
	var dodge = ChoreoKit.dodge_motion(host.player_pack, player_pose, t - player_start, _pose_total())
	host.player.position = Vector2(max(host.player_home.x + off.player - dodge.x - push_at("player", t), host.get_viewport_rect().size.x * 0.05), host.player_home.y - dodge.y)
	move = director_at(t)
	if not move.empty():
		var base_gap = host.enemy_stand.x - host.player.position.x
		host.enemy_stand += move.enemy
		host.player.position += move.player
		var apart = Director.keep_apart(host.player.position.x, host.enemy_stand.x, base_gap, host.enemy_pack.height * 0.45)
		var w = host.get_viewport_rect().size.x
		host.enemy_stand.x = clamp(host.enemy_stand.x + apart, w * 0.05, w * 0.95)
		host.player.position.x = clamp(host.player.position.x - apart, w * 0.05, w * 0.95)
		host.enemy.position = host.enemy_stand + Vector2(host.knock, 0) + shake
	host.player.self_modulate = _flash("player", t)
	host.enemy.self_modulate = _flash("enemy", t)

	# 6. enemy texture: forced hit pose > telegraph / strike / hold > stagger > idle
	if t < host.hit_until:
		host.enemy.texture = host.e_tex["hit_" + host.hit_dir]
	elif phase != "idle":
		host.enemy.texture = host.e_tex[st.frame]
	elif host.broken:
		host.enemy.texture = host.e_tex[host.enemy_pack.stagger_frame(max(t - host.hit_until, 0.0))]   # a broken enemy stays down: its stagger animation
	elif t < host.stagger_until:
		host.enemy.texture = host.e_tex[FightKit.rec_key("hit_" + host.hit_dir, t - host.hit_until, host.STAGGER_TIME, host.cfg)]
	else:
		host.enemy.texture = _neutral_tex(host.enemy_pack, host.e_tex, host.cfg, t, false)
	if host.judge.in_counter(host.input_i) and not host.broken and t >= host.hit_until and t >= host.stagger_until:
		host.enemy.texture = _neutral_tex(host.enemy_pack, host.e_tex, host.cfg, t, false)
	if not move.empty() and phase == "idle" and t >= host.hit_until and t >= host.stagger_until and host.e_tex.has(move.enemy_frame):
		host.enemy.texture = host.e_tex[move.enemy_frame]
	return st



# a feint's ghost flickers (its rhythm is wavering); everything else is steady
func _flicker(t, a):
	if host.is_fake(a):
		return 0.55 + 0.45 * sin(t * TAU * host.FLICKER_HZ)
	return 1.0


func _update_ghosts(t, st):
	host.ghost.visible = false
	follow_ghost.visible = false
	for g in next_ghosts:
		g.visible = false
	if host.cfg.get("instant", false) and host.ghost_tune.enabled:
		_update_trail(t)                                        # instant attacks: the trail shows what is coming
		return
	for tg in trail:
		tg.visible = false
	for spec in MoveKit.ghost_specs(host.attacks, st, t, host.cfg, host.NEXT_GHOSTS):
		var g = null
		if spec.slot == "contact":
			g = host.ghost
		elif spec.slot == "follow":
			g = follow_ghost
		else:
			var k = int(spec.slot.substr(4))          # "next0", "next1", ...
			if k < next_ghosts.size():
				g = next_ghosts[k]
		if g != null:
			_show_ghost(g, host.e_tex[spec.tex], spec.color, Vector2(host.enemy_home.x - ChoreoKit.ghost_dx(spec, host.attacks, host.cfg, host.choreo), host.enemy_home.y - ChoreoKit.ghost_dy(spec, host.attacks, host.cfg, host.choreo)))


# the ghost trail (ghost_kit.gd): copies of the enemy at where it WILL be and in the frame it WILL show, faint while it moves around, clearer
# as an attack nears. Hidden while the enemy is reacting to a hit or broken.
func _update_trail(t):
	var show = not (host.broken or t < host.hit_until or t < host.stagger_until or host.judge.in_counter(host.input_i))
	var samples = GhostKit.samples(host.attacks, t, host.cfg, host.choreo, host.enemy_pack, host.ghost_tune) if show else []
	samples = _thin_trail(samples, t)
	for k in range(trail.size()):
		var g = trail[k]
		if k >= samples.size():
			g.visible = false
			continue
		var s = samples[k]
		var tex = host.e_tex.get(s.frame)
		if tex == null:
			g.visible = false
			continue
		_show_ghost(g, tex, s.color, Vector2(host.enemy_home.x - s.dx + push_at("enemy", s.T) + director_at(s.T).get("enemy", Vector2()).x, host.enemy_home.y - s.dy + director_at(s.T).get("enemy", Vector2()).y))


func _show_ghost(g, texture, color, pos):
	g.texture = texture
	g.position = pos
	g.material.set_shader_param("tint", color)
	g.visible = true


# ---- attack kinds -------------------------------------------------------------
# Colour alone isn't enough (colour-blind players), so each kind also has a shape.


# the marker over the enemy's head while it winds up and strikes (bullets carry their own)
func _update_marker(phase):
	if phase == "tele" or phase == "strike" or phase == "fakeout" or phase == "channel":
		var a = host.attacks[host.anim_i]
		var key = "%s_%s" % [host.kind_of(a), a.dir]
		if key != marker_key:
			_clear_marker()
			marker_key = key
			marker = host.make_marker(a)
			if marker:
				marker.z_index = 5
				host.add_child(marker)
		if marker:
			marker.position = host.enemy.position + host.MARKER_OFFSET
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


# A new input: the pose restarts from the beginning (its animation, if the pack has one for it).
func set_player(pose, hold, t):
	player_pose = pose
	player_hold = hold
	player_start = t
	player_held_until = 0.0


# Called every frame while a key is held. A pack with an animation for the pose keeps it playing (it holds
# its last frame, or loops) and returns to idle `hold` seconds after the last call; the animation is NOT
# restarted. Without one this is just set_player, as before.
# what a fighter shows when it is neither attacking nor reacting: its stance / walk / run animation (ChoreoKit.footwork), else
# the idle frames (the player's idle is offset in time so the two fighters do not bob together)
func _neutral_tex(pack, tex, cfg, t, is_player):
	var fw = ChoreoKit.footwork(pack, host.motion, t, host.choreo, is_player)
	if not fw.empty():
		var fid = pack.anim_frame(fw.id, fw.t)
		if tex.has(fid):
			return tex[fid]
	return tex[FightKit.idle_key(t + (0.4 if is_player else 0.0), cfg)]


# Afterimages behind a fighter that moves fast. `spawn` false (a frozen hitstop frame) only lets the old copies fade.
var enemy_trail = null
var player_trail = null


func update_trails(spawn):
	if enemy_trail == null:
		enemy_trail = _make_trail(host.enemy, Color(1.0, 0.62, 0.5))
		player_trail = _make_trail(host.player, Color(0.6, 0.8, 1.0))
	var v = abs(host.motion.get("v", 0.0)) if spawn else 0.0
	var share = host.choreo.player_share
	enemy_trail.follow(host.enemy, v * (1.0 - share), host.choreo)
	player_trail.follow(host.player, v * share, host.choreo)


func _make_trail(sprite, color):
	var trail = load("res://afterimage.gd").new()
	host.add_child(trail)
	host.move_child(trail, sprite.get_index())          # drawn just behind the fighter
	trail.setup(color)
	return trail


func hold_player(pose, hold, t):
	if host.player_pack.has_role(pose) and player_pose == pose and _player_anim_frame(t) != "":
		player_held_until = t + hold
	else:
		set_player(pose, hold, t)
		player_held_until = t + hold


# the frame of the player's role animation now, or "" (no animation for this pose, or it is over)
func _player_anim_frame(t):
	if player_pose == "idle" or not host.player_pack.has_role(player_pose):
		return ""
	return FightKit.player_anim_at(host.player_pack, player_pose, t - player_start,
			player_hold + host.PLAYER_REC_TIME, max(player_held_until - player_start, 0.0))


# how long the player's current pose lasts: its hold time, or longer while a held key keeps it up
func _pose_total():
	if player_held_until > 0.0:
		return max(player_hold, player_held_until - player_start)
	return player_hold


# nothing moves about during a counter, while someone is reacting, or once the rhythm has broken
func director_at(t):
	if host.broken or t < host.hit_until or host.holding != null or host.judge.in_counter(host.input_i):
		return {}
	return Director.at(host.attacks, t, host.cfg, host.enemy_pack, host.player_pack)


func _update_player(t):
	_player_texture(t)
	if player_pose == "idle" or t - player_start >= _pose_total():
		if not move.empty() and host.p_tex.has(move.player_frame):
			host.player.texture = host.p_tex[move.player_frame]


func _player_texture(t):
	var e = t - player_start
	if player_pose != "idle" and e >= 0.0 and e < _pose_total() and ChoreoKit.dodge_is_move_only(host.player_pack, player_pose):
		host.player.texture = _neutral_tex(host.player_pack, host.p_tex, host.p_cfg, t, true)       # only moving away: in its stance
		return
	if player_pose != "idle" and e >= 0.0 and host.player_pack.has_role(player_pose):
		var af = _player_anim_frame(t)
		if af != "":
			host.player.texture = host.p_tex[af]
		else:
			host.player.texture = _neutral_tex(host.player_pack, host.p_tex, host.p_cfg, t, true)
		return
	if player_pose == "idle" or e < 0.0:
		host.player.texture = _neutral_tex(host.player_pack, host.p_tex, host.p_cfg, t, true)
	elif e < player_hold:
		host.player.texture = host.p_tex[player_pose]
	elif e < player_hold + host.PLAYER_REC_TIME:
		var idx = int(clamp(int((e - player_hold) / host.PLAYER_REC_TIME * host.p_cfg.rec_frames), 0, host.p_cfg.rec_frames - 1))
		host.player.texture = host.p_tex["rec_%s_%d" % [player_pose, idx]]
	else:
		host.player.texture = _neutral_tex(host.player_pack, host.p_tex, host.p_cfg, t, true)


# ---- feedback -----------------------------------------------------------------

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
# ======== PUSH TUNING: change these. Ground is a share of the enemy's height and STAYS; knock is a jolt that springs back ========
const COUNTER_GROUND = 0.3       # ground each counter hit wins
const FINISH_GROUND = 0.7        # ground the finisher wins
const COUNTER_KNOCK = 2.0        # jolt of a counter hit
const FINISH_KNOCK = 3.0         # jolt of the finisher
const LOSE_GROUND = 0.25         # ground you lose for a parry at the very edge of the timing window (perfect = 0)
const PERFECT_GROUND = 0.12      # ground a perfect parry wins back
const HIT_GROUND = 0.5           # how far a blow knocks you back; you stay there and the enemy comes after you
const BARRAGE_NOTES = 4          # attacks a cornered enemy turns into dodge-only ones
# =====================================================================================================================

const Keep = preload("res://dodge_keep.gd")
# the ground your counters have won: the enemy is driven back and you step in after it. It stays.
var drive_from = 0.0
var drive_to = 0.0
var drive_t = -1.0e9
const DRIVE_TIME = 0.14
const DRIVE_FOLLOW = 0.18        # you follow this long after
var keep = null                 # after a dodge (dodge_keep.gd)
var keep_idx = -1               # the note that was dodged
var keep_off = {}               # where the choreography had both fighters at the dodge
var player_pose = "idle"         # what the player is doing: "strike_up", "dodge_side", "hit_down" ...
var player_start = -999.0
var player_hold = 0.0
var player_held_until = 0.0          # song time a held key keeps its animation up until (0 = not held)

# a counter plays one of the player's own ATTACKS (pose "atk:<move id>"), from its strike on: an input has no wind-up
const COUNTER_MIN = 0.25
const COUNTER_MAX = 0.7
var counter_n = 0               # counters so far: the direction's attacks take turns
var attack_idx = -1             # the note the current attack answers
var attack_frames = []          # its contact then recovery frames [{"f", "d"}]
var attack_contact = 0.0        # seconds of contact frames
var attack_speed = 1.0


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
		force = FINISH_KNOCK * host.push_scale if finish else (COUNTER_KNOCK * host.push_scale if counter else (1.0 if full else 0.4))      # a clash barely moves it
	if contact and loser == "player":
		# no jolt that springs back: you are knocked away and stay there
		flashes[loser] = t
		dodge_keep(idx, t, (host.player_pack.height if host.player_pack.height > 0.0 else 160.0) * HIT_GROUND)
	elif contact:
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


const EVADE_LEAD = 0.25        # the jump starts this long before the hit (a projectile may set "backoff_lead")
const EVADE_TIME = 0.18
var evade = null               # {"idx", "px", "t0", "t1"}
var evaded = {}


func _evade_x(t):
	return 0.0 if evade == null else evade.px * smoothstep(0.0, 1.0, (t - evade.t0) / EVADE_TIME)


func _update_evade(t):
	if evade != null:
		if t >= evade.t1:                       # over: you stay there, and the enemy comes after you
			var i = evade.idx
			var now = Keep.at(keep, t)
			var p = evade.px + max(now.p - now.e, 0.0)
			drive_from -= now.e
			drive_to -= now.e
			var live = _live_off()
			var t_next = host.attacks[i + 1].t if i + 1 < host.attacks.size() else -1.0
			keep = Keep.plan(t, p, 0.0, 0.0, t_next, true)
			keep.p = p
			keep.e1 = p
			keep["knock"] = true
			keep_idx = i
			keep_off = live
			evade = null
		return
	for i in range(max(host.input_i - 1, 0), host.attacks.size()):
		var a = host.attacks[i]
		if a.t > t + 1.0:
			break
		if evaded.has(i) or not FightKit.is_ranged(a, host.cfg) or host.is_fake(a) or host.judge.in_counter(i):
			continue
		var proj = host.projectiles._proj_of(a)
		if not host.projectiles._has_art(proj):
			continue
		var start = a.t - float(proj.get("backoff_lead", EVADE_LEAD))
		if t < start or t > a.t + 0.1:
			continue
		var ctx = host.projectiles.shot_context(i)
		var px = Pieces.backoff(host.enemy_pack, proj, ctx, host.player_pack.body_front)
		px = min(px, max(drive_at(t) - ground_min(), 0.0))
		evaded[i] = true
		if px <= 0.0:
			continue
		if str(Pieces.opt(Pieces.hit_piece(Pieces.pieces_of(proj)), "move")) == "stay":
			host.projectiles.frozen[i] = ctx.target_feet          # a burst goes off where you were, not where you jump to
		evade = {"idx": i, "px": px, "t0": t, "t1": a.t + FightKit.hold_len(a) + 0.35}
		return


# (the old springing push away from a ground burst: the jump back above replaces it), whether it was parried, dodged or taken
func back_off(_idx, _t):
	pass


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
# note `idx` was dodged (a held one: it is over): stay out, and let the enemy come after you
# dist < 0: the distance of your dodge. dist >= 0: knocked back that far by a blow (same rule: you stay, the enemy follows)
func dodge_keep(idx, t, dist_in = -1.0):
	if evade != null and evade.idx == idx:
		return                          # already jumping clear of this one
	var a = host.attacks[idx]
	var total = 1.0
	var dist = ChoreoKit.dodge_motion(host.player_pack, "dodge_" + a.dir, total * 0.5, total).x * host.dodge_share if dist_in < 0.0 else dist_in
	var held = ChoreoKit.dodge_motion(host.player_pack, player_pose, t - player_start, _pose_total()).x * host.dodge_share if dist_in < 0.0 else 0.0
	var now = Keep.at(keep, t)
	var left = max(now.p - now.e, 0.0)          # what the enemy had not yet followed of the last dodge
	drive_from -= now.e                          # ... and what it had is ground already
	drive_to -= now.e
	var room = max(drive_at(t) - ground_min(), 0.0)          # your own wall
	var target = max(min(left + dist, room), held)
	var t_next = host.attacks[idx + 1].t if idx + 1 < host.attacks.size() else -1.0
	if host.input_i == idx and a.t > t:          # a whiffed dodge: that note is still coming
		t_next = a.t
	var live = _live_off()
	keep = Keep.plan(t, max(left, held), 0.0, 0.0, t_next, true)
	keep.p = target
	keep.e1 = target                             # the enemy follows the whole way, ranged ones too: the gap ends up as before
	keep["knock"] = dist_in >= 0.0
	keep_idx = idx
	keep_off = live


# the choreography's offsets as they are on screen now (still partly frozen if an earlier dodge is being closed)
func _live_off():
	var m = host.motion
	return {"enemy": m.get("enemy", 0.0), "player": m.get("player", 0.0)}


func drive_at(T, lag = 0.0):
	return lerp(drive_from, drive_to, smoothstep(0.0, 1.0, (T - drive_t - lag) / DRIVE_TIME))


# how far the ground can move: + pins the enemy against the right wall, - you against the left
func ground_max():
	return max(host.arena.end.x - host.get_viewport_rect().size.x * 0.08 - host.enemy_home.x, 0.0)


func ground_min():
	return -max(host.player_home.x - host.arena.position.x - host.get_viewport_rect().size.x * 0.08, 0.0)


func ground_move(px, t):
	drive_from = drive_at(t)
	if px >= 0.0:
		drive_to = min(drive_from + px, max(ground_max(), drive_from))
	else:
		drive_to = max(drive_from + px, min(ground_min(), drive_from))
	drive_t = t


func _enemy_h():
	return host.enemy_pack.height if host.enemy_pack.height > 0.0 else 160.0


func counter_push(t, finish):
	ground_move(_enemy_h() * (FINISH_GROUND if finish else COUNTER_GROUND) * host.push_scale, t)


func lose_ground(share, t):
	if host.pinning:
		ground_move(-_enemy_h() * share, t)


func cornered():
	return ground_max() - drive_to < _enemy_h() * 0.25


var barrage_done = false         # one barrage each time the enemy is cornered


# a cornered enemy fights its way out, even in the middle of your counter: the next few attacks can only be dodged, and every dodge gives ground
func _barrage(t):
	if not host.pinning or host.broken:
		return
	if ground_max() - drive_to > _enemy_h() * 0.8:
		barrage_done = false
	if barrage_done or not cornered() or host.holding != null:
		return
	var changed = 0
	for i in range(host.input_i, host.attacks.size()):
		var a = host.attacks[i]
		if a.t < t + 1.0 or host.is_fake(a) or FightKit.hold_len(a) > 0.0:
			continue
		a["kind"] = "dodge"
		a["barrage"] = true
		changed += 1
		if changed >= BARRAGE_NOTES:
			break
	if changed > 0:
		barrage_done = true
		host.show_msg("CORNERED!  DODGE!")


# a finished dodge becomes plain ground: nobody drifts back
func _settle(t):
	if keep == null:
		return
	var end = max(keep.c1, keep.t + Keep.OUT)
	if t < end:
		return
	var e = Keep.at(keep, end).e
	drive_from -= e
	drive_to -= e
	keep = null


# without pinning: against the wall, both walk back toward the middle during the enemy's turn
func _ease_drive(t, delta):
	if host.pinning:
		return
	var room = ground_max() - drive_to
	if room < _enemy_h() * 0.5 and drive_to > 0.0 and t > drive_t + 1.5 and not host.judge.in_counter(host.input_i):
		var back = min(_enemy_h() * 0.35 * delta, drive_to)
		drive_to -= back
		drive_from = drive_to


# px the enemy has followed the player at time T
func followed(T):
	return Keep.at(keep, T).e


# the enemy's picture while it cuts its attack short and dashes in, or null
func _chase_texture(t, st):
	if keep == null or t < keep.t + Keep.CUT or t >= keep.c1:
		return null
	if keep.get("knock", false) and t < keep.c0:          # it landed its blow: let it finish before coming after you
		return null
	if not (st.phase == "idle" or st.i == keep_idx):
		return null                                   # the next attack has begun: it shows
	if t >= keep.c0 and keep.e1 > keep.e0 + 1.0:
		for role in ["dash_in", "run", "walk_fwd"]:
			var id = host.enemy_pack.role_anim(role)
			if id != "":
				var speed = max(host.enemy_pack.anim_length(id) / max(keep.c1 - keep.c0, 0.05), 1.0) if role == "dash_in" else 1.0
				var fid = host.enemy_pack.anim_frame(id, t - keep.c0, speed)
				if host.e_tex.has(fid):
					return host.e_tex[fid]
	return host.e_tex[FightKit.idle_key(t, host.cfg)]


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
	_update_evade(t)
	_settle(t)
	_retreat(t, delta)
	shift_weight = move_toward(shift_weight, 0.0 if host.judge.in_counter(host.input_i) else 1.0, 6.0 * delta)
	_ease_drive(t, delta)
	_barrage(t)
	var after = Keep.at(keep, t)
	if after.blend < 1.0:            # no backing off and rushing in again: both stay put until the dash
		off = off.duplicate()
		off.enemy = lerp(keep_off.enemy, off.enemy, after.blend)
		off.player = lerp(keep_off.player, off.player, after.blend)
	off = off.duplicate()
	off.player *= host.footwork_share
	host.motion = off
	host.knock = lerp(host.knock, 0.0, min(1.0, host.KNOCK_RETURN * delta))
	var shake = MoveKit.shake_at(host.attacks, st, t, host.cfg)
	host.enemy_stand = Vector2(min(host.enemy_home.x - off.enemy + push_at("enemy", t) - after.e + drive_at(t) - spread_at(t), host.arena.end.x - host.get_viewport_rect().size.x * 0.05), host.enemy_home.y - off.lift)
	host.enemy.position = host.enemy_stand + Vector2(host.knock, 0) + shake
	var dodge = ChoreoKit.dodge_motion(host.player_pack, player_pose, t - player_start, _pose_total())
	host.player.position = Vector2(max(host.player_home.x + off.player - max(dodge.x * host.dodge_share - _evade_x(t), after.p) - _evade_x(t) - push_at("player", t) + drive_at(t, DRIVE_FOLLOW) - spread_at(t), host.arena.position.x + host.get_viewport_rect().size.x * 0.05), host.player_home.y - dodge.y)
	move = director_at(t)
	if not move.empty():
		var base_gap = host.enemy_stand.x - host.player.position.x
		host.enemy_stand += move.enemy
		host.player.position += move.player
		var apart = Director.keep_apart(host.player.position.x, host.enemy_stand.x, base_gap, host.enemy_pack.height * 0.45)
		var w = host.get_viewport_rect().size.x
		var lo = host.arena.position.x + w * 0.05          # the STAGE's ends, not the screen's
		var hi = host.arena.end.x - w * 0.05
		host.enemy_stand.x = clamp(host.enemy_stand.x + apart, lo, hi)
		host.player.position.x = clamp(host.player.position.x - apart, lo, hi)
		host.enemy.position = host.enemy_stand + Vector2(host.knock, 0) + shake
	_update_engage(t, delta)
	_keep_apart()
	if phase != "idle" and st.i >= 0 and host.enemy.texture == host.e_tex.get(st.frame):
		_effects().trigger("enemy", host.attacks[st.i].get("mv", {}), st.frame, st.i, host.enemy, host.enemy_pack, "left", t)
	if fx != null:
		fx.update(t)
	track_gaits(t, delta)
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
	var chase = _chase_texture(t, st)
	if chase != null and t >= host.hit_until and t >= host.stagger_until and not host.broken:
		host.enemy.texture = chase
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
	_update_warning(t)
	if host.trail_mode == "off":
		for tg in trail:
			tg.visible = false
		return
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


# ---- chained attacks spread out ------------------------------------------------------------------------
# In a chain each hit lands a step further along (both fighters move, so the gap is unchanged), which gives every strike copy
# its own spot. After the chain they are back. It is not ground won or lost.
const CHAIN_GAP = 0.65        # attacks this close together are one chain
const CHAIN_STEP = 0.45       # of the enemy's height, per hit
const CHAIN_MAX = 4
# ---- your counters CONNECT ------------------------------------------------------------------------------
# While you counter, you stand where the attack you are about to play (its attack box) just reaches the enemy's body.
const AttackFx = preload("res://attack_fx.gd")
var fx = null


func _effects():
	if fx == null:
		fx = AttackFx.new(host.enemy.get_parent())
	return fx


# ---- a counter's wind-up: the next move is known, so it is drawn back just before its note ----------------
const WINDUP_MIN = 0.08
const WINDUP_MAX = 0.22


# the frame to show, or "": the last moments before a note you are countering
func _counter_windup(t):
	if host.broken or host.ended or host.holding != null or not host.judge.in_counter(host.input_i) or host.input_i >= host.attacks.size():
		return ""
	var note = host.attacks[host.input_i]
	var left = note.t - t
	if left > WINDUP_MAX or left < -0.03:
		return ""
	if player_pose.begins_with("atk:") and max(t - player_start, 0.0) * attack_speed < attack_contact:
		return ""                                  # the last blow is still landing
	var id = host.player_pack.counter_move(note.dir, note, counter_n)
	if id == "":
		return ""
	var frames = host.player_pack.moves[id].get("startup", [])
	var total = 0.0
	for s in frames:
		total += float(s["d"])
	var lead = clamp(total, WINDUP_MIN, WINDUP_MAX)
	if frames.empty() or left > lead:
		return ""
	var x = clamp(1.0 - left / lead, 0.0, 0.999) * total
	var acc = 0.0
	for s in frames:
		acc += float(s["d"])
		if x < acc:
			return str(s["f"])
	return str(frames.back()["f"])


var engage = 0.0              # px you have stepped in (or back) for it
var attack_id = ""            # the counter move now playing
const ENGAGE_OVERLAP = 8.0


# you never end up level with the enemy or behind it
func _keep_apart():
	var h = host.player_pack.height if host.player_pack.height > 0.0 else 160.0
	var pf = float(host.cfg.get("p_front", -1.0))
	var ef = float(host.cfg.get("e_front", -1.0))
	var least = max(pf + ef - ENGAGE_OVERLAP, h * 0.2) if pf >= 0.0 and ef >= 0.0 else h * 0.3
	if host.enemy_stand.x - host.player.position.x >= least:
		return
	var wall = host.arena.position.x + host.get_viewport_rect().size.x * 0.05
	host.player.position.x = max(host.enemy_stand.x - least, wall)
	var short = least - (host.enemy_stand.x - host.player.position.x)
	if short > 0.0:                                   # your back is to the wall: the enemy gives way instead
		host.enemy_stand.x += short
		host.enemy.position.x += short


func _update_engage(t, delta):
	var countering = host.judge.in_counter(host.input_i) and not host.broken
	var playing = player_pose.begins_with("atk:") and t - player_start < _pose_total()
	var want = 0.0
	var rate = 6.0
	var time_left = -1.0             # > 0: step in over the time there is, rather than snap there
	# a dodge in the middle of a counter run: stay as you are; the step in comes after it
	if not countering and not playing and host.judge.counter_phrase >= 0 and host.input_i < host.attacks.size() and not host.broken:
		want = engage
	if countering or playing:
		var id = attack_id
		var dir = ""
		# once the last blow has landed, take up the distance for the next one
		if countering and (not playing or t - player_start > _pose_total() * 0.5):
			var note = host.attacks[host.input_i]
			dir = note.dir
			id = host.player_pack.counter_move(note.dir, note, counter_n)
			time_left = note.t - t - 0.03
		if id != "" and host.player_pack.moves.has(id):
			var mv = host.player_pack.moves[id]
			var reach = float(mv.get("reach", -1.0))
			if reach < 0.0:
				reach = float(host.cfg.get("p_reach", {}).get(dir if dir != "" else str(mv.get("dir", "")), -1.0))
			var front = float(host.cfg.get("e_front", -1.0))
			if reach >= 0.0 and front >= 0.0:              # no boxes to go by: stay where you are
				var gap = host.enemy_stand.x - host.player.position.x
				want = gap - max(reach + front - ENGAGE_OVERLAP, 1.0)
				rate = 22.0
	var h = host.player_pack.height if host.player_pack.height > 0.0 else 160.0
	if time_left > -1.0 and abs(want - engage) > h * 0.25:
		# a long way to go: cover it evenly until the note (the walk / dash animation follows from the movement)
		var speed = abs(want - engage) / clamp(time_left, 0.12, 0.7)
		engage = move_toward(engage, want, speed * delta)
	else:
		engage = lerp(engage, want, min(1.0, rate * delta))
	var w = host.get_viewport_rect().size.x
	host.player.position.x = clamp(host.player.position.x + engage, host.arena.position.x + w * 0.05, host.arena.end.x - w * 0.05)


# every other phrase of a counter, the enemy tries to get away: it backs off at a walk, and you come after it
func _retreat(t, delta):
	if host.broken or host.holding != null or t < host.hit_until or not host.judge.in_counter(host.input_i):
		return
	if host.judge.phrase_of(host.input_i) % 2 == 0:
		return
	var step = min(max(host.choreo.walk_speed * 2.0, _enemy_h() * 0.35) * delta, max(ground_max() - drive_to, 0.0))
	if step > 0.0:
		drive_from += step
		drive_to += step
		host.stagger_until = min(host.stagger_until, t)          # it walks, rather than standing dazed


var shift_weight = 1.0        # 0 while you counter (you are the one advancing then)


func chain_shift(T):
	if not host.spacing:
		return 0.0
	var list = host.attacks
	var lo = 0
	var hi = list.size()
	while lo < hi:                       # the first attack after T
		var mid = (lo + hi) / 2
		if list[mid].t <= T:
			lo = mid + 1
		else:
			hi = mid
	var i = lo - 1
	if i < 0:
		return 0.0
	var step = _enemy_h() * CHAIN_STEP
	var here = _chain_pos(i) * step
	if lo < list.size() and list[lo].t - list[i].t <= CHAIN_GAP:
		var lead = min(0.2, list[lo].t - list[i].t)
		return lerp(here, _chain_pos(lo) * step, smoothstep(0.0, 1.0, (T - (list[lo].t - lead)) / lead))
	return here * (1.0 - smoothstep(0.0, 1.0, (T - list[i].t - 0.25) / 0.6))


func _chain_pos(i):
	var k = 0
	while k < CHAIN_MAX and i - k > 0 and host.attacks[i - k].t - host.attacks[i - k - 1].t <= CHAIN_GAP:
		k += 1
	return k


# the shift as applied: never past your own wall
func spread_at(T):
	return min(chain_shift(T) * shift_weight, max(drive_at(T) - ground_min(), 0.0))


# "strike" trails: one copy per coming attack, in the pose and at the spot where it will have to be met; the next one brightest
const STRIKE_ALPHA = [0.9, 0.5, 0.32, 0.22]
const STRIKE_AHEAD = 1.6


func _strike_samples(t):
	var out = []
	var tune = host.ghost_tune
	if not host.cfg.has("phrased"):
		host.cfg["phrased"] = PhraseKit.any_style(host.attacks)
	for i in range(max(host.input_i - 1, 0), host.attacks.size()):
		var a = host.attacks[i]
		var ta = FightKit.anim_time(a, host.cfg)
		if ta > t + STRIKE_AHEAD or out.size() >= STRIKE_ALPHA.size():
			break
		if ta < t - 0.02 or i < host.input_i:
			continue
		var p = GhostKit._pose(GhostKit.window(host.attacks, ta, host.cfg, tune), ta, host.cfg, host.choreo, host.enemy_pack)
		var col = FightKit.attack_color(a)
		col.a = STRIKE_ALPHA[out.size()] * FightKit.flicker(t, a)
		var frame = a.ghost if float(a.get("delay_chart", 0.0)) > 0.0 else p.frame
		out.append({"T": ta, "frame": frame, "dx": p.mo.enemy, "dy": p.mo.lift, "color": col, "strike": true})
	out.invert()                       # later sprites draw on top: the next strike last
	return out


# the ghost trail (ghost_kit.gd): copies of the enemy at where it WILL be and in the frame it WILL show, faint while it moves around, clearer
# as an attack nears. Hidden while the enemy is reacting to a hit or broken.
func _update_trail(t):
	var countering = host.judge.in_counter(host.input_i)
	var show = not (host.broken or t < host.hit_until or t < host.stagger_until or countering)
	if countering and host.counter_ghosts:          # the enemy is reeling most of the time then: show them regardless
		show = not host.broken
	var samples = []
	if show and host.trail_mode == "strike":
		samples = _strike_samples(t)
	elif show and host.trail_mode == "full":
		samples = _thin_trail(GhostKit.samples(host.attacks, t, host.cfg, host.choreo, host.enemy_pack, host.ghost_tune), t)
		for s in samples:                  # the frame to press on stands out; wind-up and recovery copies are dimmed
			if s.get("strike", false):
				s.color.a = min(1.0, max(s.color.a * 1.5, 0.55))
			else:
				s.color.a *= host.trail_other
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
		_show_ghost(g, tex, s.color, Vector2(host.enemy_home.x - s.dx - followed(s.T) - spread_at(s.T) + drive_at(s.T) + push_at("enemy", s.T) + director_at(s.T).get("enemy", Vector2()).x, host.enemy_home.y - s.dy + director_at(s.T).get("enemy", Vector2()).y))


# two blows in quick succession are hard to read: while the first comes in, the SECOND already stands there, bright
const FOLLOW_GAP = 0.5        # seconds between two blows that counts as quick
const WARN_AHEAD = 0.45       # the warning appears this long before the first
var warn_ghost = null


func _quick_pair(t):
	for i in range(max(host.input_i - 1, 0), host.attacks.size() - 1):
		var a = host.attacks[i]
		if a.t - WARN_AHEAD > t:
			break
		var b = host.attacks[i + 1]
		if b.t - a.t <= FOLLOW_GAP and t < b.t - 0.02 and host.input_i <= i + 1 and not host.is_fake(a) and not host.is_fake(b):
			return i + 1
	return -1


func _update_warning(t):
	var i = -1
	if host.warn_follow and not (host.broken or host.ended or (host.judge.in_counter(host.input_i) and not host.counter_ghosts)):
		i = _quick_pair(t)
	if i < 0:
		if warn_ghost:
			warn_ghost.visible = false
		return
	if warn_ghost == null:
		warn_ghost = Sprite.new()
		var like = trail[0]
		warn_ghost.centered = like.centered
		warn_ghost.offset = like.offset
		warn_ghost.flip_h = like.flip_h
		warn_ghost.scale = like.scale
		warn_ghost.z_index = like.z_index
		warn_ghost.material = like.material.duplicate()
		like.get_parent().add_child(warn_ghost)
	var b = host.attacks[i]
	var ta = FightKit.anim_time(b, host.cfg)
	if not host.cfg.has("phrased"):
		host.cfg["phrased"] = PhraseKit.any_style(host.attacks)
	var p = GhostKit._pose(GhostKit.window(host.attacks, ta, host.cfg, host.ghost_tune), ta, host.cfg, host.choreo, host.enemy_pack)
	var tex = host.e_tex.get(p.frame)
	if tex == null:
		warn_ghost.visible = false
		return
	warn_ghost.offset = host.enemy.offset
	warn_ghost.flip_h = host.enemy.flip_h
	var col = FightKit.attack_color(b).lightened(0.35)
	col.a = 0.85 + 0.15 * sin(t * 30.0)
	var x = host.enemy_home.x - p.mo.enemy - followed(ta) - spread_at(ta) + drive_at(ta) + push_at("enemy", ta)
	_show_ghost(warn_ghost, tex, col, Vector2(x, host.enemy_home.y - p.mo.lift))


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


# how long a parry's swing stays up: long enough to see its whole animation (from the strike on)
const SWING_MIN = 0.22
const SWING_MAX = 0.5


func swing_time(pose):
	var pack = host.player_pack
	var anim = pack.role_anim(pose) if pack.has_role(pose) else ""
	if anim == "":
		return SWING_MIN
	return clamp(pack.anim_length(anim) - pack.anim_skip(anim) - host.PLAYER_REC_TIME, SWING_MIN, SWING_MAX)


# Answer note `idx` with an attack. False when the player has none for its direction.
func play_attack(idx, t):
	var note = host.attacks[idx]
	var id = host.player_pack.counter_move(note.dir, note, counter_n)
	if id == "":
		return false
	var mv = host.player_pack.moves[id]
	var frames = mv.get("contact", []) + mv.get("recovery", [])
	if frames.empty():
		return false
	var length = 0.0
	for s in frames:
		length += float(s["d"])
	var hold = clamp(length, COUNTER_MIN, COUNTER_MAX)
	if idx + 1 < host.attacks.size():
		hold = min(hold, max(host.attacks[idx + 1].t - t, 0.18))
	set_player("atk:" + id, hold, t)
	attack_id = id
	counter_n += 1
	attack_idx = idx
	attack_frames = frames
	attack_contact = 0.0
	for s in mv.get("contact", []):
		attack_contact += float(s["d"])
	attack_speed = FightKit.anim_fit_speed(length, hold)
	return true


# the same while a counter's HOLD note is down: the attack is not restarted and stays on its strike
func hold_attack(idx, hold, t):
	if not (player_pose.begins_with("atk:") and attack_idx == idx) and not play_attack(idx, t):
		return false
	player_held_until = t + hold
	return true


func _attack_frame(t):
	var x = max(t - player_start, 0.0) * attack_speed
	if t < player_held_until:
		x = min(x, max(attack_contact - 0.001, 0.0))
	var acc = 0.0
	for s in attack_frames:
		acc += float(s["d"])
		if x < acc:
			return str(s["f"])
	return str(attack_frames.back()["f"])


# Called every frame while a key is held. A pack with an animation for the pose keeps it playing (it holds
# its last frame, or loops) and returns to idle `hold` seconds after the last call; the animation is NOT
# restarted. Without one this is just set_player, as before.
# what a fighter shows when it is neither attacking nor reacting: its stance / walk / run animation (ChoreoKit.footwork), else
# the idle frames (the player's idle is offset in time so the two fighters do not bob together)
func _neutral_tex(pack, tex, cfg, t, is_player):
	var gait = _gait(pack, t, is_player)
	if gait != "" and tex.has(gait):
		return tex[gait]
	# standing: the stance (never a walk or run that goes nowhere)
	var fw = ChoreoKit.footwork(pack, {"v": 0.0, "peak": 0.0, "c": 0.0}, t, host.choreo, is_player)
	if not fw.empty():
		var fid = pack.anim_frame(fw.id, fw.t)
		if tex.has(fid):
			return tex[fid]
	return tex[FightKit.idle_key(t + (0.4 if is_player else 0.0), cfg)]


# ---- walking and running follow what is really ON SCREEN ------------------------------------------------
# Pushes, ground won or lost and dodges all move the fighters, so the animation is chosen from how fast each one is actually
# moving, and its cycle advances with the ground covered.
const GAITS = {
	"walk_toward": ["walk_fwd", "run", "dash_in"],
	"run_toward": ["run", "dash_in", "walk_fwd", "jump"],
	"walk_away": ["walk_back", "dash_back", "run_back"],
	"run_away": ["dash_back", "run_back", "walk_back", "jump"],
}
const GAIT_HOLD = 0.12       # a gait is kept at least this long, so it does not flicker
var gait_state = [{"x": null, "v": 0.0, "kind": "", "since": -9.0, "dist": 0.0}, {"x": null, "v": 0.0, "kind": "", "since": -9.0, "dist": 0.0}]


func track_gaits(t, delta):
	var xs = [host.enemy_stand.x, host.player.position.x]
	for i in range(2):
		var g = gait_state[i]
		if g.x != null and delta > 0.0:
			var dx = xs[i] - g.x
			g.v = lerp(g.v, dx / delta, 0.35)
			g.dist += abs(dx)
		g.x = xs[i]
		var speed = abs(g.v)
		var kind = ""
		if speed >= host.choreo.walk_speed:
			var toward = g.v < 0.0 if i == 0 else g.v > 0.0
			kind = ("run_" if speed >= host.choreo.run_speed else "walk_") + ("toward" if toward else "away")
		if kind != g.kind and t - g.since >= GAIT_HOLD:
			g.kind = kind
			g.since = t
			g.dist = 0.0


# the frame of the walk / run for this fighter now, "" when standing (or it has no animation for it)
func _gait(pack, t, is_player):
	var g = gait_state[1 if is_player else 0]
	if g.kind == "" or not host.choreo.footwork:
		return ""
	for role in GAITS[g.kind]:
		var id = pack.role_anim(role)
		if id == "":
			continue
		var length = pack.anim_length(id)
		if length <= 0.0:
			continue
		var h = pack.height if pack.height > 0.0 else 160.0
		var stride = h * (host.choreo.run_stride if g.kind.begins_with("run") else host.choreo.stride)
		var u = fposmod(g.dist / max(stride * host.choreo.stride_scale, 8.0), 1.0)
		return pack.anim_frame(id, u * length)
	return ""


# Afterimages behind a fighter that moves fast. `spawn` false (a frozen hitstop frame) only lets the old copies fade.
var enemy_trail = null
var player_trail = null


func update_trails(spawn):
	if enemy_trail == null:
		enemy_trail = _make_trail(host.enemy, Color(1.0, 0.62, 0.5))
		player_trail = _make_trail(host.player, Color(0.6, 0.8, 1.0))
	var v = abs(host.motion.get("v", 0.0)) if spawn and host.trail_mode == "full" else 0.0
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
	if host.broken or t < host.hit_until or host.holding != null or host.judge.in_counter(host.input_i) or (keep != null and t < keep.c1):
		return {}
	return Director.at(host.attacks, t, host.cfg, host.enemy_pack, host.player_pack)


func _update_player(t):
	_player_texture(t)
	if player_pose == "idle" or t - player_start >= _pose_total():
		if not move.empty() and host.p_tex.has(move.player_frame):
			host.player.texture = host.p_tex[move.player_frame]


func _player_texture(t):
	var e = t - player_start
	var wind = _counter_windup(t)
	if wind != "" and host.p_tex.has(wind):
		host.player.texture = host.p_tex[wind]
		var next = host.attacks[host.input_i]
		var wid = host.player_pack.counter_move(next.dir, next, counter_n)
		_effects().trigger("player", host.player_pack.moves[wid], wind, host.input_i, host.player, host.player_pack, "right", t)
		return
	if player_pose.begins_with("atk:"):
		var fid = _attack_frame(t)
		if e >= 0.0 and e < _pose_total() and host.player_pack.moves.has(attack_id):
			_effects().trigger("player", host.player_pack.moves[attack_id], fid, attack_idx, host.player, host.player_pack, "right", t)
		if e >= 0.0 and e < _pose_total() and host.p_tex.has(fid):
			host.player.texture = host.p_tex[fid]
		else:
			host.player.texture = _neutral_tex(host.player_pack, host.p_tex, host.p_cfg, t, true)
		return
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

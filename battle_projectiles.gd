class_name BattleProjectiles
extends Reference
# Bullets, beams, block sparks and the hold bar. Every position is computed from the song clock, so
# nothing can drift out of sync with the music. Reads the match state held by battle.gd (`host`).
#
# A move that names a projectile (character.json v2: the move's "projectile", the pack's "projectiles")
# is drawn with that projectile's art; a move without one keeps the simple shapes.
#   bullet   the "fly" animation on a sprite, rotated toward the player. A "spawn" animation plays once at
#            the muzzle when it is fired, and an "impact" animation where it lands when it is hit or parried.
#   beam     (a held note) drawn as a tail, a body and a head along the muzzle -> player line:
#              tail  = the "spawn" animation, at the end nearest the muzzle
#              body  = the "fly" animation, tiled (one canvas width per tile) from tail to head
#              head  = the "impact" animation, at the end nearest the player
#            Without "spawn" there is no tail cap, without "impact" no head.
# Animations are looked up by the song clock (time since the shot was fired), so nothing drifts.

var host

var bullets = []                 # [{"node", "from", "to", "t0", "t1", "idx", "dodged"}]
var beam_pool = []               # [{"node", "outer", "core"}]
var spark = null                 # flashes where a held block is taking the beam / barrage
var hold_bar_bg = null
var hold_bar_fill = null
var _fired = {}                  # attack indexes whose firing moment has passed (ahead of next_fire)
const MAX_BEAM_TILES = 48


const Pieces = preload("res://shot_pieces.gd")
const View = preload("res://shot_view.gd")

var view = null
var outcomes = {}                 # attack index -> [outcome, song time]


func _init(h):
	host = h


# block sparks and the hold bar (drawn in code)
func setup():
	spark = Polygon2D.new()
	spark.color = Color(1, 1, 1, 0.9)
	spark.z_index = 6
	spark.visible = false
	host.add_child(spark)
	hold_bar_bg = Polygon2D.new()
	hold_bar_bg.color = Color(0, 0, 0, 0.55)
	hold_bar_bg.z_index = 8
	hold_bar_bg.visible = false
	host.add_child(hold_bar_bg)
	hold_bar_fill = Polygon2D.new()
	hold_bar_fill.z_index = 9
	hold_bar_fill.visible = false
	host.add_child(hold_bar_fill)


# Step 3 of the frame: ranged enemies fire a bullet at their firing moment (hold notes use a beam instead)
func fire_due(t):
	# a mixed ranged / melee fighter can have a later attack fire before an earlier one, so look a little
	# ahead and remember which have fired
	var j = host.next_fire
	while j < host.attacks.size() and host.attacks[j].t - host.cfg.travel <= t:
		var shot = host.attacks[j]
		if not _fired.has(j) and t >= host.fire_time(shot):
			_fired[j] = true
			if FightKit.is_ranged(shot, host.cfg) and not host.is_fake(shot) and FightKit.hold_len(shot) <= 0.0:
				spawn_bullet(j)
		j += 1
	while _fired.has(host.next_fire):
		_fired.erase(host.next_fire)
		host.next_fire += 1


# the projectile description a move names, or null (the character's "projectiles" entry)
func _proj_of(a):
	var id = str(a.mv.get("projectile", ""))
	if id == "":
		return null
	return host.enemy_pack.projectile(id)


# a projectile with animations is drawn by shot_view.gd; one without keeps the simple shapes
func _has_art(proj):
	return Pieces.has_art(host.enemy_pack, proj)


# what shot_pieces.gd needs to know about attack i now
func shot_context(i):
	var a = host.attacks[i]
	var home = host.player.position + Vector2(host.actors.push_at("player", host.song_time()), 0) - host.actors.move.get("player", Vector2())
	var o = outcomes.get(i, ["", 0.0])
	if FightKit.hold_len(a) > 0.0:
		o = [("dodge" if host.hold_outcome.get(i, "") == "dodge" else ""), 0.0]
	return {"pack": host.enemy_pack, "from": host.enemy_stand + host.muzzle_of(a), "feet": host.enemy_stand,
		"target": home + host.aim[a.dir], "target_feet": home, "travel": host.cfg.travel, "t_hit": a.t,
		"hold": FightKit.hold_len(a), "outcome": o[0], "outcome_t": o[1]}


func draw_art(t):
	if view == null:
		view = View.new(host, host.enemy_pack, host.e_tex)
	view.begin()
	for i in range(host.attacks.size()):
		var a = host.attacks[i]
		if a.t > t + 3.0:
			break
		if a.t < t - 4.0 or not FightKit.is_ranged(a, host.cfg) or host.is_fake(a) or host.judge.in_counter(i):
			continue
		var proj = _proj_of(a)
		if _has_art(proj):
			view.show(proj, shot_context(i), t, i, a)
	view.finish()


# a bullet the player dodged flies on past instead of stopping at the player
func mark_dodged(idx):
	outcomes[idx] = ["dodge", host.song_time()]
	for b in bullets:
		if b.idx == idx:
			b.dodged = true


func clear_bullets():
	for b in bullets.duplicate():
		_remove_bullet(b)



func spawn_bullet(i):
	var a = host.attacks[i]
	if _has_art(_proj_of(a)) or host.judge.in_counter(i):
		return                              # drawn by draw_art
	var from = host.enemy_stand + host.muzzle_of(a)
	var to = host.player.position + host.aim[a.dir] + Vector2(host.actors.push_at("player", host.song_time()), 0) - host.actors.move.get("player", Vector2())
	var node = Node2D.new()          # moves; never rotates, so the marker stays upright
	node.z_index = 1
	var body = Node2D.new()          # rotated toward the player
	body.rotation = (to - from).angle()
	node.add_child(body)
	var trail = Polygon2D.new()
	trail.polygon = PoolVector2Array([Vector2(-70, 0), Vector2(-6, -5), Vector2(4, 0), Vector2(-6, 5)])
	trail.color = host.attack_color(a)
	body.add_child(trail)
	var head = Polygon2D.new()
	head.polygon = _circle(6.0)
	head.color = Color(1, 1, 1)
	body.add_child(head)
	var mk = host.make_marker(a)
	if mk:
		mk.position = Vector2(0, -26)
		node.add_child(mk)
	node.position = from
	host.add_child(node)
	bullets.append({"node": node, "from": from, "to": to, "t0": host.fire_time(a), "t1": a.t, "idx": i, "dodged": false})


func _update_bullets(t):
	for b in bullets.duplicate():
		var p = (t - b.t0) / (b.t1 - b.t0)
		if not b.dodged:
			p = clamp(p, 0.0, 1.0)         # stops at the player until parried or missed
		b.node.position = b.from.linear_interpolate(b.to, p)   # dodged: flies on past
		var limit = 0.5 if b.dodged else max(host.WINDOW, host.DODGE_WINDOW) + 0.05
		if t > b.t1 + limit:               # safety net / cleanup of dodged bullets
			_remove_bullet(b)


func _remove_bullet(b):
	b.node.queue_free()
	bullets.erase(b)


func _remove_bullet_for(idx):
	outcomes[idx] = ["hit", host.song_time()]          # parried or landed: a shot stops here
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


# The beam: a bar between two points on the muzzle -> player line. Its head reaches you at the
# note's time and its tail at the note's time + hold, so the beam running out IS the cue to let
# go. A blocked beam stops at you and sparks; a dodged one flies on past.
func _update_beams(t):
	var used = 0
	if true:                                    # (beam_range says per attack whether it is ranged)
		for i in range(host.attacks.size()):
			var a = host.attacks[i]
			if a.t - host.cfg.travel > t:
				break                           # sorted by time: nothing later has been fired yet
			if FightKit.hold_len(a) <= 0.0:
				continue
			var flies = (host.hold_outcome.get(i, "") == "dodge")
			var r = FightKit.beam_range(a, t, host.cfg, flies)
			if r.empty():
				continue
			var from = host.enemy_stand + host.muzzle_of(a)
			var to = host.player.position + host.aim[a.dir]
			if _has_art(_proj_of(a)):
				continue                            # drawn by draw_art
			while beam_pool.size() <= used:
				beam_pool.append(_make_beam())
			var slot = beam_pool[used]
			var p0 = from.linear_interpolate(to, r[0])
			var p1 = from.linear_interpolate(to, r[1])
			var nrm = (to - from).normalized().tangent()
			var col = host.attack_color(a)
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
	host.add_child(n)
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
	if host.holding != null and host.holding.mode == "parry":
		var a = host.attacks[host.holding.idx]
		var bp = _proj_of(a)
		if _has_art(bp) and bp.kind == "beam":              # its own art shows where it lands
			spark.visible = false
			return
		if t >= a.t - 0.05:
			spark.position = host.player.position + host.aim[a.dir]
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
	if host.holding != null:
		a = host.attacks[host.holding.idx]
		progress = clamp((t - a.t) / FightKit.hold_len(a), 0.0, 1.0)
		armed = true
	elif host.input_i < host.attacks.size() and FightKit.hold_len(host.attacks[host.input_i]) > 0.0 \
			and t > host.attacks[host.input_i].t - host.HOLD_BAR_LEAD:
		a = host.attacks[host.input_i]
	if a == null:
		hold_bar_bg.visible = false
		hold_bar_fill.visible = false
		return
	var width = clamp(FightKit.hold_len(a) * host.HOLD_BAR_PX_PER_SEC, 40.0, 420.0)
	var x0 = host.player.position.x - width * 0.5
	var y0 = host.player.position.y - 360.0
	hold_bar_bg.polygon = PoolVector2Array([Vector2(x0 - 3, y0 - 3), Vector2(x0 + width + 3, y0 - 3),
		Vector2(x0 + width + 3, y0 + host.HOLD_BAR_H + 3), Vector2(x0 - 3, y0 + host.HOLD_BAR_H + 3)])
	hold_bar_bg.visible = true
	var col = host.attack_color(a)
	col.a = 1.0 if armed else 0.35
	hold_bar_fill.color = col
	var w = width * (1.0 - progress)
	if w < 1.0:
		hold_bar_fill.visible = false
		return
	hold_bar_fill.polygon = PoolVector2Array([Vector2(x0, y0), Vector2(x0 + w, y0),
		Vector2(x0 + w, y0 + host.HOLD_BAR_H), Vector2(x0, y0 + host.HOLD_BAR_H)])
	hold_bar_fill.visible = true

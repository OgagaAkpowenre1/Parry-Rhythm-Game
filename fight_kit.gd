class_name FightKit
# Small shared helpers for the fight: attack fields, colours, the beam and bullet geometry, the
# kind / hold marker, and idle / recovery frame names.
#
# The enemy's SCHEDULING (wind-up, delay, contact, hold, recovery, feints) used to live here. It is
# now data-driven and lives in move_kit.gd, which plays moves from a character package
# (character_pack.gd). What stays here is independent of which character is playing.
#
# Attack fields (chart):
#   t      moment of contact (ranged: when the beam / bullet reaches the player)
#   dir    "up" | "down" | "side"
#   kind   "either" | "parry" | "dodge"
#   fake   true for a feint
#   delay  seconds the enemy waits, trembling, at the wind-up before striking (delayed strike)
#   hold   seconds the attack LASTS (a hold note): a ranged enemy fires a beam for that long, a
#          melee enemy keeps up a barrage. The player holds the answer key throughout.
#   move   (optional) the id of the move to use; otherwise the character picks one for the direction


static func is_fake(a):
	return a.get("fake", false)


static func kind_of(a):
	return a.get("kind", "either")


# how long this attack lasts as a hold note (0 for a normal attack; a feint is never a hold)
static func hold_len(a):
	if is_fake(a):
		return 0.0
	return float(a.get("hold", 0.0))


static func dir_color(dir):
	match dir:
		"up":
			return Color("3ec6ff")
		"down":
			return Color("ff5c8a")
	return Color("ffd23f")


static func attack_color(a):
	if kind_of(a) == "dodge":
		return Color("ff3b3b")
	return dir_color(a.dir)


# Whether THIS attack is ranged. A move can say so itself ("style": "melee" | "ranged", which
# MoveKit.prepare copies onto the attack as a["ranged"]); otherwise the character's setting decides.
static func is_ranged(a, cfg):
	return a.get("ranged", cfg.ranged)


# seconds from the release of a ranged attack to its hit (MoveKit.prepare sets a["travel"] from cfg.travels)
static func travel_of(a, cfg):
	return float(a.get("travel", cfg.travel))


# a move's style, with `default` (the character's setting) for a move that does not say
static func move_is_ranged(mv, default):
	return str(mv.get("style", "ranged" if default else "melee")) == "ranged"


# the moment the shot leaves the muzzle (ranged: `travel` seconds before the hit) or the blow lands (melee)
static func fire_time(a, cfg):
	return a.t - (travel_of(a, cfg) if is_ranged(a, cfg) else 0.0)


# when the enemy's strike pose appears: the firing moment, or earlier when the move fires on a later
# frame than its first strike frame (MoveKit.prepare sets a["fire_lead"] from the move's fire_frame)
static func anim_time(a, cfg):
	return fire_time(a, cfg) - a.get("fire_lead", 0.0)


# which idle frame to show at time t (the enemy and player use different offsets so they
# don't breathe in lockstep). Set cfg.idle_period to a beat length to bob in time.
static func idle_key(t, cfg):
	var n = cfg.get("idle_frames", 8)
	var period = cfg.get("idle_period", 1.0)
	return "idle_%02d" % int(fposmod(t / period, 1.0) * n)


# frame of the recovery for `pose` (e.g. "hit_up"): e seconds into a recovery lasting `duration`
static func rec_key(pose, e, duration, cfg):
	var rf = cfg.get("rec_frames", 4)
	return "rec_%s_%d" % [pose, int(clamp(e / duration * rf, 0, rf - 1))]


# bullet progress: 0 at the muzzle, 1 at the player (not clamped; >1 = flew on past)
static func bullet_progress(a, t, cfg):
	var t0 = fire_time(a, cfg)
	return (t - t0) / (a.t - t0)


# The beam a ranged enemy fires for a hold note. Its head leaves the muzzle at fire time and
# reaches the player at "t"; its tail leaves when the firing stops and reaches the player at
# t + hold. Returns [tail, head] as positions along the muzzle -> player line (0 = muzzle,
# 1 = player, above 1 = flew on past a dodging player), or [] when there is no beam.
static func beam_range(a, t, cfg, flies_on = false):
	var length = hold_len(a)
	if length <= 0.0 or not is_ranged(a, cfg):
		return []
	var t0 = fire_time(a, cfg)
	var head = (t - t0) / travel_of(a, cfg)
	var tail = (t - (t0 + length)) / travel_of(a, cfg)
	var limit = 1.6 if flies_on else 1.0
	if head <= 0.0 or tail >= limit:
		return []
	return [max(tail, 0.0), min(head, limit)]


# a feint's ghost flickers (its rhythm is wavering); everything else is steady
static func flicker(t, a):
	if is_fake(a):
		return 0.55 + 0.45 * sin(t * TAU * 14.0)
	return 1.0


# ---- attack-kind marker -------------------------------------------------------------------------
# Colour alone isn't enough (colour-blind players), so each kind also has a shape:
#   parry-only: ringed diamond    dodge-only: red X    either: none
# A hold note also gets a bar underneath, so it reads as "keep holding" at a glance (an "either"
# hold is just the bar).
static func make_marker(a):
	var kind = kind_of(a)
	var is_hold = hold_len(a) > 0.0
	if kind == "either" and not is_hold:
		return null
	var node = Node2D.new()
	var col = attack_color(a)
	if kind == "parry":
		var outer = Polygon2D.new()
		outer.polygon = PoolVector2Array([Vector2(0, -15), Vector2(13, 0), Vector2(0, 15), Vector2(-13, 0)])
		outer.color = col
		node.add_child(outer)
		var inner = Polygon2D.new()
		inner.polygon = PoolVector2Array([Vector2(0, -7), Vector2(6, 0), Vector2(0, 7), Vector2(-6, 0)])
		inner.color = Color(0.05, 0.05, 0.08)
		node.add_child(inner)
	elif kind == "dodge":
		for ang in [45.0, -45.0]:
			var bar = Polygon2D.new()
			bar.polygon = _bar(ang, 15.0, 3.5)
			bar.color = col
			node.add_child(bar)
	if is_hold:
		var tail = Polygon2D.new()
		tail.polygon = PoolVector2Array([Vector2(-16, 19), Vector2(16, 19), Vector2(16, 25), Vector2(-16, 25)])
		tail.color = col
		node.add_child(tail)
	return node


static func _bar(angle_deg, half_len, half_w):
	var r = deg2rad(angle_deg)
	var pts = PoolVector2Array()
	for c in [Vector2(-half_len, -half_w), Vector2(half_len, -half_w),
			Vector2(half_len, half_w), Vector2(-half_len, half_w)]:
		pts.append(c.rotated(r))
	return pts


# ---- player animations: strike_* / dodge_* / hit_* ---------------------------------------------------
# One set of timing rules, used by battle.gd and by fight_stage.gd:
#   1. A pose plays its role animation when the pack has one (pack.has_role(pose)); otherwise the old
#      single pose + rec_* recovery frames are used, exactly as before.
#   2. Every new input restarts the animation from its first frame (from its first contact frame when the
#      character.json marks a wind-up: see CharacterPack.anim_skip).
#   3. The animation gets a window of (hold + recovery) seconds, the same total the old pose + recovery
#      took. A longer animation is sped up to fit, never beyond ANIM_MAX_SPEEDUP (past that it simply runs
#      a little longer than the window); a shorter one plays at its own speed, then the player goes
#      back to idle.
#   4. While a key is held the animation holds its last frame (or keeps looping, if it loops), and the
#      player returns to idle when the hold ends.

const ANIM_MAX_SPEEDUP = 3.0


# the playback speed that fits an animation of `length` seconds into `window` seconds
static func anim_fit_speed(length, window):
	if window <= 0.0 or length <= window:
		return 1.0
	return min(length / window, ANIM_MAX_SPEEDUP)


# The frame id of the pack's animation for `pose` ("strike_up", "dodge_side", "hit_down" ...), `e` seconds
# after the input, or "" once it is over (back to idle). `window`: the time it should fit into.
# `held_for`: seconds a held key keeps it up, counted from the input (0 for a tap).
# Check pack.has_role(pose) first: with no animation this also returns "".
static func player_anim_at(pack, pose, e, window, held_for = 0.0):
	var anim = pack.role_anim(pose)
	if anim == "" or e < 0.0:
		return ""
	var skip = pack.anim_skip(anim)              # the player has no lead time: a strike starts at its first contact frame
	var length = pack.anim_length(anim) - skip
	var speed = anim_fit_speed(length, window)
	if e >= max(length / speed, held_for):
		return ""
	return pack.anim_frame(anim, e + skip / speed, speed)

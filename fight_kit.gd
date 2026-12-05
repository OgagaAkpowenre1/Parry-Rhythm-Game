class_name FightKit
# The fight's timing, in ONE place, shared by battle.gd (the game) and fight_stage.gd (the
# editor preview) so they can never disagree.
#
# Everything here is a pure function of (chart, time): no memory of previous frames. That is
# what lets the editor show the fight at any moment you scrub to.
#
# cfg is a Dictionary:
#   ranged        true: the enemy fires a bullet that lands at "t"; false: melee
#   telegraph     seconds of wind-up (ranged: ends when the gun fires)
#   travel        bullet flight time
#   seq_len       frames in the wind-up sequence (must match fighters.py)
#   strike_show   how long the strike pose stays up
#   fake_retract  how long a feint takes to pull back
#   tele_min      shortest wind-up when attacks are packed tightly
#   lunge_dist    px a melee enemy closes in by contact (0 for ranged)
#   lunge_start   0-1, how far into the wind-up the lunge begins
#   (optional) idle_frames, idle_period   the idle breathing loop: frames, seconds per cycle
#   (optional) rec_frames                  frames easing a strike / hit pose back to idle
#   (optional) strike_hold                 share (0-1) of the strike display held before it relaxes
# optional: lunge_return, combo_gap, ghost_max, hold_ghost, follow_ghost, next_ghost


# ---- small helpers -------------------------------------------------------------

static func is_fake(a):
	return a.get("fake", false)


static func kind_of(a):
	return a.get("kind", "either")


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


# when the enemy's strike pose appears (ranged: the moment it fires)
static func anim_time(a, cfg):
	return a.t - (cfg.travel if cfg.ranged else 0.0)


# ---- idle loop and recoveries -----------------------------------------------------------------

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


# The strike pose is held briefly (with its effects), then relaxes through the recovery frames.
static func strike_pose(a, t, cfg):
	var e = (t - anim_time(a, cfg)) / a.show
	var hold = cfg.get("strike_hold", 0.45)
	if e < hold:
		return ("strike_dodge_" if kind_of(a) == "dodge" else "strike_") + a.dir
	return rec_key("strike_" + a.dir, e - hold, 1.0 - hold, cfg)


# ---- laying out the timeline ---------------------------------------------------------

# Returns a NEW list (the chart is left untouched) where every attack also has:
#   tele : wind-up length (squeezed when attacks are packed tightly, e.g. doubles)
#   hold : seconds waited at the wind-up keyframe (trimmed if there isn't room)
#   show : how long the strike (or a feint's pull-back) stays up
#   hold_chart : the hold the chart asked for, before trimming
static func prepare(source, cfg):
	var out = []
	var prev_end = -1000.0
	for i in range(source.size()):
		var a = source[i].duplicate()
		var ta = anim_time(a, cfg)

		var show = cfg.fake_retract if is_fake(a) else cfg.strike_show
		if i + 1 < source.size():
			var gap = anim_time(source[i + 1], cfg) - ta
			show = min(show, max(0.08, gap * 0.6))

		var hold = 0.0 if is_fake(a) else float(a.get("hold", 0.0))
		var tele = cfg.telegraph
		var avail = ta - prev_end
		if avail >= cfg.telegraph + hold:
			pass
		elif avail >= cfg.telegraph:
			hold = avail - cfg.telegraph
		else:
			hold = 0.0
			tele = max(avail, cfg.tele_min)

		a["tele"] = tele
		a["hold"] = hold
		a["show"] = show
		a["hold_chart"] = float(source[i].get("hold", 0.0))
		out.append(a)
		prev_end = ta + show
	return out


# ---- the wind-up sequence ----------------------------------------------------------------
# seq_len frames at an equal time step. Frame 8 of 12 is the wind-up keyframe, where a delayed
# strike waits. With hold = 0 the mapping is uniform.

static func hold_idx(cfg):
	return int(cfg.seq_len * 2.0 / 3.0)


# [when the hold starts, when it ends]
static func hold_times(a, ta, cfg):
	var h = float(hold_idx(cfg))
	var t_start = ta - a.tele - a.hold
	var t_hold_start = t_start + a.tele * (h / cfg.seq_len)
	return [t_hold_start, t_hold_start + a.hold]


# position in the sequence, in frames (0 .. seq_len), at song time t
static func frame_float(t, ta, a, cfg):
	var h = float(hold_idx(cfg))
	var ht = hold_times(a, ta, cfg)
	var t_start = ta - a.tele - a.hold
	if t < ht[0]:
		return (t - t_start) / (a.tele * (h / cfg.seq_len)) * h
	elif t < ht[1]:
		return h
	return h + (t - ht[1]) / (ta - ht[1]) * (cfg.seq_len - h)


# 0 .. seq_len-1
static func frame_index(ff, cfg):
	return int(clamp(int(ff), 0, cfg.seq_len - 1))


# how far a melee enemy has lunged at sequence progress p (0-1; eases in toward contact)
static func lunge_curve(p, cfg):
	if cfg.lunge_dist <= 0.0 or p <= cfg.lunge_start:
		return 0.0
	var u = clamp((p - cfg.lunge_start) / (1.0 - cfg.lunge_start), 0.0, 1.0)
	return cfg.lunge_dist * u * u


# ---- the enemy at time t -------------------------------------------------------------------

# The first attack that hasn't finished animating decides what the enemy is doing.
# Returns {"phase": idle|tele|strike|fakeout, "i": attack index (-1 when idle),
#          "ff": position in the sequence, "pose": sprite key}
static func state_at(entries, t, cfg):
	var st = {"phase": "idle", "i": -1, "ff": 0.0, "pose": "idle"}
	var n = cfg.seq_len
	for i in range(entries.size()):
		var a = entries[i]
		var ta = anim_time(a, cfg)
		if t >= ta + a.show:
			continue                                    # already finished
		if t >= ta:
			st.i = i
			if is_fake(a):
				st.phase = "fakeout"                    # the wind-up played backwards: a bluff
				st.ff = (n - 1) * (1.0 - (t - ta) / a.show)
				st.pose = "seq_%s_%02d" % [a.dir, frame_index(st.ff, cfg)]
			else:
				st.phase = "strike"
				st.ff = float(n)
				st.pose = strike_pose(a, t, cfg)
		elif t > ta - a.tele - a.hold:
			st.i = i
			st.phase = "tele"
			st.ff = frame_float(t, ta, a, cfg)
			st.pose = "seq_%s_%02d" % [a.dir, frame_index(st.ff, cfg)]
		return st
	return st


# px the enemy has lunged toward the player (melee). The retreat afterwards is a fixed curve
# here; the game eases back with a slightly different curve, so this is close, not identical.
static func lunge_at(entries, t, cfg, st):
	var d = cfg.lunge_dist
	if d <= 0.0:
		return 0.0
	var base = 0.0
	if st.phase == "tele" or st.phase == "fakeout":
		base = lunge_curve(st.ff / cfg.seq_len, cfg)
	elif st.phase == "strike":
		base = d

	# retreating after the previous attack
	var prev = st.i - 1
	if st.i == -1:
		prev = entries.size() - 1
		for i in range(entries.size()):
			if t < anim_time(entries[i], cfg) + entries[i].show:
				prev = i - 1
				break
	var back = 0.0
	if prev >= 0 and not is_fake(entries[prev]):
		var p = entries[prev]
		var u = (t - (anim_time(p, cfg) + p.show)) / cfg.get("lunge_return", 0.25)
		if u >= 0.0 and u < 1.0:
			back = d * (1.0 - u) * (1.0 - u)
	return max(base, back)


# a delayed strike's tremble while it waits
static func shake_at(entries, st, t, cfg):
	if st.phase != "tele":
		return Vector2.ZERO
	var a = entries[st.i]
	if a.hold <= 0.0:
		return Vector2.ZERO
	var ht = hold_times(a, anim_time(a, cfg), cfg)
	if t >= ht[0] and t < ht[1]:
		return Vector2(sin(t * 95.0) * 2.5, cos(t * 83.0) * 1.5)
	return Vector2.ZERO


# bullet progress: 0 at the muzzle, 1 at the player (not clamped; >1 = flew on past)
static func bullet_progress(a, t, cfg):
	var t0 = anim_time(a, cfg)
	return (t - t0) / (a.t - t0)


# ---- ghosts ------------------------------------------------------------------------------------

# a feint's ghost flickers (its rhythm is wavering); everything else is steady
static func flicker(t, a):
	if is_fake(a):
		return 0.55 + 0.45 * sin(t * TAU * 14.0)
	return 1.0


# What ghosts to draw: [{"slot", "tex", "color", "lunge"}]. slot is "contact", "follow",
# "next0", "next1"... and lunge is how far toward the player that ghost stands.
static func ghost_specs(entries, st, t, cfg, next_ghosts = 2, stride = 2):
	var out = []
	if st.phase != "tele" and st.phase != "strike":
		return out
	var a = entries[st.i]
	var n = cfg.seq_len
	var rest = cfg.lunge_dist
	var g_max = cfg.get("ghost_max", 0.8)
	var g_hold = cfg.get("hold_ghost", 0.25)

	# combo preview: an attack right behind this one gets its own ghost, so doubles can be read
	if st.i + 1 < entries.size():
		var nx = entries[st.i + 1]
		if nx.t - a.t <= cfg.get("combo_gap", 0.6):
			var cc = attack_color(nx)
			cc.a = cfg.get("follow_ghost", 0.4) * flicker(t, nx)
			out.append({"slot": "follow", "tex": "ghost_" + nx.dir, "color": cc, "lunge": rest})

	if st.phase != "tele":
		return out
	var ta = anim_time(a, cfg)
	var idx = frame_index(st.ff, cfg)
	var p = st.ff / n

	# contact ghost: brightens toward contact; steady and faint during a hold (a rising ghost
	# would give away when the strike comes)
	var in_hold = false
	var alpha = g_max * p * p
	if a.hold > 0.0:
		var ht = hold_times(a, ta, cfg)
		if t < ht[0]:
			alpha = g_hold * (st.ff / float(hold_idx(cfg)))
		elif t < ht[1]:
			in_hold = true
			alpha = g_hold
		else:
			var q = (t - ht[1]) / (ta - ht[1])
			alpha = lerp(g_hold, g_max, q * q)
	var base = attack_color(a)
	var c = base
	c.a = alpha * flicker(t, a)
	out.append({"slot": "contact", "tex": "ghost_" + a.dir, "color": c, "lunge": rest})

	if in_hold:
		return out
	for k in range(next_ghosts):
		var fi = idx + (k + 1) * stride
		if fi >= n:
			break
		var fc = base
		fc.a = cfg.get("next_ghost", 0.4) / float(k + 1)
		out.append({"slot": "next%d" % k, "tex": "seq_%s_%02d" % [a.dir, fi],
			"color": fc, "lunge": lunge_curve(float(fi) / n, cfg)})
	return out


# ---- attack-kind marker -------------------------------------------------------------------------
# Colour alone isn't enough (colour-blind players), so each kind also has a shape:
#   parry-only: ringed diamond    dodge-only: red X    either: none
static func make_marker(a):
	var kind = kind_of(a)
	if kind == "either":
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
	else:
		for ang in [45.0, -45.0]:
			var bar = Polygon2D.new()
			bar.polygon = _bar(ang, 15.0, 3.5)
			bar.color = col
			node.add_child(bar)
	return node


static func _bar(angle_deg, half_len, half_w):
	var r = deg2rad(angle_deg)
	var pts = PoolVector2Array()
	for c in [Vector2(-half_len, -half_w), Vector2(half_len, -half_w),
			Vector2(half_len, half_w), Vector2(-half_len, half_w)]:
		pts.append(c.rotated(r))
	return pts

class_name FightKit
# The fight's timing, in ONE place, shared by battle.gd (the game) and fight_stage.gd (the
# editor preview) so they can never disagree.
#
# Everything here is a pure function of (chart, time): no memory of previous frames. That is
# what lets the editor show the fight at any moment you scrub to.
#
# Attack fields (chart):
#   t      moment of contact (ranged: when the beam / bullet reaches the player)
#   dir    "up" | "down" | "side"
#   kind   "either" | "parry" | "dodge"
#   fake   true for a feint
#   delay  seconds the enemy waits, trembling, at the wind-up before striking (delayed strike)
#   hold   seconds the attack LASTS (a hold note): a ranged enemy fires a beam for that long, a
#          melee enemy keeps up a barrage. The player holds the answer key throughout.
#
# cfg is a Dictionary:
#   ranged        true: the enemy fires at the player from a distance; false: melee
#   telegraph     seconds of wind-up (ranged: ends when the gun fires)
#   travel        bullet / beam flight time
#   seq_len       frames in the wind-up sequence (must match fighters.py)
#   strike_show   how long the strike pose stays up
#   fake_retract  how long a feint takes to pull back
#   tele_min      shortest wind-up when attacks are packed tightly
#   lunge_dist    px a melee enemy closes in by contact (0 for ranged)
#   lunge_start   0-1, how far into the wind-up the lunge begins
#   (optional) idle_frames, idle_period   the idle breathing loop: frames, seconds per cycle
#   (optional) rec_frames                  frames easing a strike / hit pose back to idle
#   (optional) strike_hold                 share (0-1) of the strike display held before it relaxes
#   (optional) flurry_hz                   melee barrage: hits per second during a hold
# optional: lunge_return, combo_gap, ghost_max, delay_ghost, follow_ghost, next_ghost


# The default settings the editor preview (and cue baking without a preview) uses. They match the
# constants at the top of battle.gd, so what you hear and see while mapping is what the game does.
static func default_cfg(ranged, lunge_dist = 0.0):
	return {
		"ranged": ranged,
		"telegraph": 0.5 if ranged else 0.8,
		"travel": 0.5,
		"seq_len": 12,
		"strike_show": 0.2,
		"fake_retract": 0.3,
		"tele_min": 0.12,
		"lunge_dist": lunge_dist,
		"lunge_start": 0.4,
		"flurry_hz": 7.0,
		"idle_frames": 8,
		"idle_period": 1.0,
		"rec_frames": 4,
	}


# ---- small helpers -------------------------------------------------------------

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
# After a hold (the barrage / beam) there is nothing to hold: it relaxes straight away.
static func strike_pose(a, t, cfg):
	var e = (t - anim_time(a, cfg) - a.chan) / a.show
	var held = cfg.get("strike_hold", 0.45) if a.chan <= 0.0 else 0.0
	if e < held:
		return ("strike_dodge_" if kind_of(a) == "dodge" else "strike_") + a.dir
	return rec_key("strike_" + a.dir, e - held, 1.0 - held, cfg)


# What the enemy does while a hold note is active.
#   ranged: the firing pose (the strike with its baked-in effects removed); the beam itself is
#           drawn in code, so it can be as long as the hold.
#   melee : a barrage. Strike, pull back, wind up, over and over, all in the same direction.
#           (A real game would use several different attack animations so it flows like one
#           long combo.)
static func channel_pose(a, t, cfg):
	if cfg.ranged:
		return "ghost_" + a.dir
	var u = fposmod((t - anim_time(a, cfg)) * cfg.get("flurry_hz", 7.0), 1.0)
	if u < 0.3:
		return ("strike_dodge_" if kind_of(a) == "dodge" else "strike_") + a.dir
	if u < 0.6:
		return "rec_strike_%s_%d" % [a.dir, min(1, cfg.get("rec_frames", 4) - 1)]
	return "seq_%s_%02d" % [a.dir, delay_idx(cfg)]


# ---- laying out the timeline ---------------------------------------------------------

# Returns a NEW list (the chart is left untouched) where every attack also has:
#   tele  : wind-up length (squeezed when attacks are packed tightly, e.g. doubles)
#   delay : seconds waited at the wind-up keyframe (trimmed if there isn't room)
#   chan  : seconds the hold lasts (0 for a normal attack)
#   show  : how long the strike (or a feint's pull-back) stays up after the hold
#   delay_chart : the delay the chart asked for, before trimming
static func prepare(source, cfg):
	var out = []
	var prev_end = -1000.0
	for i in range(source.size()):
		var a = source[i].duplicate()
		var ta = anim_time(a, cfg)
		var chan = hold_len(a)

		var show = cfg.fake_retract if is_fake(a) else cfg.strike_show
		if i + 1 < source.size():
			var gap = anim_time(source[i + 1], cfg) - ta - chan
			show = min(show, max(0.08, gap * 0.6))

		var delay = 0.0 if is_fake(a) else float(a.get("delay", 0.0))
		var tele = cfg.telegraph
		var avail = ta - prev_end
		if avail >= cfg.telegraph + delay:
			pass
		elif avail >= cfg.telegraph:
			delay = avail - cfg.telegraph
		else:
			delay = 0.0
			tele = max(avail, cfg.tele_min)

		a["tele"] = tele
		a["delay"] = delay
		a["chan"] = chan
		a["show"] = show
		a["delay_chart"] = float(source[i].get("delay", 0.0))
		out.append(a)
		prev_end = ta + chan + show
	return out


# ---- the wind-up sequence ----------------------------------------------------------------
# seq_len frames at an equal time step. Frame 8 of 12 is the wind-up keyframe, where a delayed
# strike waits. With delay = 0 the mapping is uniform.

static func delay_idx(cfg):
	return int(cfg.seq_len * 2.0 / 3.0)


# [when the delay starts, when it ends]
static func delay_times(a, ta, cfg):
	var h = float(delay_idx(cfg))
	var t_start = ta - a.tele - a.delay
	var t_delay_start = t_start + a.tele * (h / cfg.seq_len)
	return [t_delay_start, t_delay_start + a.delay]


# position in the sequence, in frames (0 .. seq_len), at song time t
static func frame_float(t, ta, a, cfg):
	var h = float(delay_idx(cfg))
	var dt = delay_times(a, ta, cfg)
	var t_start = ta - a.tele - a.delay
	if t < dt[0]:
		return (t - t_start) / (a.tele * (h / cfg.seq_len)) * h
	elif t < dt[1]:
		return h
	return h + (t - dt[1]) / (ta - dt[1]) * (cfg.seq_len - h)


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
# Returns {"phase": idle|tele|channel|strike|fakeout, "i": attack index (-1 when idle),
#          "ff": position in the sequence, "pose": sprite key}
#   channel = a hold note is active (beam / barrage); strike = the strike and its recovery
static func state_at(entries, t, cfg):
	var st = {"phase": "idle", "i": -1, "ff": 0.0, "pose": "idle"}
	var n = cfg.seq_len
	for i in range(entries.size()):
		var a = entries[i]
		var ta = anim_time(a, cfg)
		if t >= ta + a.chan + a.show:
			continue                                    # already finished
		if t >= ta:
			st.i = i
			if is_fake(a):
				st.phase = "fakeout"                    # the wind-up played backwards: a bluff
				st.ff = (n - 1) * (1.0 - (t - ta) / a.show)
				st.pose = "seq_%s_%02d" % [a.dir, frame_index(st.ff, cfg)]
			elif t < ta + a.chan:
				st.phase = "channel"
				st.ff = float(n)
				st.pose = channel_pose(a, t, cfg)
			else:
				st.phase = "strike"
				st.ff = float(n)
				st.pose = strike_pose(a, t, cfg)
		elif t > ta - a.tele - a.delay:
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
	elif st.phase == "strike" or st.phase == "channel":
		base = d

	# retreating after the previous attack
	var prev = st.i - 1
	if st.i == -1:
		prev = entries.size() - 1
		for i in range(entries.size()):
			if t < anim_time(entries[i], cfg) + entries[i].chan + entries[i].show:
				prev = i - 1
				break
	var back = 0.0
	if prev >= 0 and not is_fake(entries[prev]):
		var p = entries[prev]
		var u = (t - (anim_time(p, cfg) + p.chan + p.show)) / cfg.get("lunge_return", 0.25)
		if u >= 0.0 and u < 1.0:
			back = d * (1.0 - u) * (1.0 - u)
	return max(base, back)


# A delayed strike trembles while it waits; a ranged enemy's gun shakes while it holds the beam.
static func shake_at(entries, st, t, cfg):
	if st.phase == "channel":
		if cfg.ranged:
			return Vector2(sin(t * 120.0) * 2.0, cos(t * 97.0) * 1.2)
		return Vector2.ZERO
	if st.phase != "tele":
		return Vector2.ZERO
	var a = entries[st.i]
	if a.delay <= 0.0:
		return Vector2.ZERO
	var dt = delay_times(a, anim_time(a, cfg), cfg)
	if t >= dt[0] and t < dt[1]:
		return Vector2(sin(t * 95.0) * 2.5, cos(t * 83.0) * 1.5)
	return Vector2.ZERO


# bullet progress: 0 at the muzzle, 1 at the player (not clamped; >1 = flew on past)
static func bullet_progress(a, t, cfg):
	var t0 = anim_time(a, cfg)
	return (t - t0) / (a.t - t0)


# The beam a ranged enemy fires for a hold note. Its head leaves the muzzle at fire time and
# reaches the player at "t"; its tail leaves when the firing stops and reaches the player at
# t + hold. Returns [tail, head] as positions along the muzzle -> player line (0 = muzzle,
# 1 = player, above 1 = flew on past a dodging player), or [] when there is no beam.
static func beam_range(a, t, cfg, flies_on = false):
	var length = hold_len(a)
	if length <= 0.0 or not cfg.ranged:
		return []
	var t0 = anim_time(a, cfg)
	var head = (t - t0) / cfg.travel
	var tail = (t - (t0 + length)) / cfg.travel
	var limit = 1.6 if flies_on else 1.0
	if head <= 0.0 or tail >= limit:
		return []
	return [max(tail, 0.0), min(head, limit)]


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
	var g_delay = cfg.get("delay_ghost", 0.25)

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

	# contact ghost: brightens toward contact; steady and faint during a delay (a rising ghost
	# would give away when the strike comes)
	var in_delay = false
	var alpha = g_max * p * p
	if a.delay > 0.0:
		var dt = delay_times(a, ta, cfg)
		if t < dt[0]:
			alpha = g_delay * (st.ff / float(delay_idx(cfg)))
		elif t < dt[1]:
			in_delay = true
			alpha = g_delay
		else:
			var q = (t - dt[1]) / (ta - dt[1])
			alpha = lerp(g_delay, g_max, q * q)
	var base = attack_color(a)
	var c = base
	c.a = alpha * flicker(t, a)
	out.append({"slot": "contact", "tex": "ghost_" + a.dir, "color": c, "lunge": rest})

	if in_delay:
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

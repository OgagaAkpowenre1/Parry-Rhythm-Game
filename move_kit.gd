class_name MoveKit
# The move scheduler. Given a chart and a character (CharacterPack), it works out for any moment
# in the song which frame the enemy shows. It replaces the old fixed 12-frame wind-up engine and
# generalises it: moves are DATA (frames with durations), so a move may have any number of
# frames, any speed, and any source (generated rig poses, a converted MUGEN character, ...).
#
# Like FightKit before it, everything here is a pure function of (chart, time): no memory of
# previous frames, so the game and the editor preview (and scrubbing) always agree.
#
# THE IDEA. The music decides when CONTACT happens. The engine counts back from it:
#   startup    the move's wind-up frames, scheduled to END at contact. The time available is
#              the readable window (cfg.telegraph) unless the previous attack is too close.
#                - too LONG for the window: frames flagged "skip" are dropped from the front,
#                  then what remains is sped up evenly. The last frames before contact are never
#                  skipped, so the strike still lands on the beat.
#                - too SHORT for the window (e.g. a fast MUGEN move): the extra time is spent
#                  HOLDING the anticipation frame, so the wind-up stays readable.
#   delay      the chart can add more waiting on the anticipation frame (a delayed strike)
#   contact    shown on the beat; then recovery relaxes back to neutral. If the next attack is
#              close, recovery is cut short (a "cancel"), like a fighting-game chain.
#   channel    for hold notes: frames that loop while the attack lasts (a barrage, or a ranged
#              enemy's firing pose; the beam itself is drawn by code)
#   feint      the startup played backwards: a bluff
#
# cfg (Dictionary):
#   ranged, telegraph, travel, tele_min, fake_retract, lunge_dist, lunge_start
#   (optional) idle_frames, idle_period, rec_frames, combo_gap, ghost_max, delay_ghost,
#              follow_ghost, next_ghost, ghost_lead, lunge_return


# ---- config ------------------------------------------------------------------------------------

# the settings the game uses by default for a character (battle.gd overrides some from its constants)
static func default_cfg(pack, lunge_dist = 0.0):
	return {
		"ranged": pack.style == "ranged",
		"telegraph": pack.telegraph,
		"travel": 0.5,
		"tele_min": 0.12,
		"fake_retract": 0.3,
		"lunge_dist": lunge_dist,
		"lunge_start": 0.4,
		"idle_frames": pack.idle_frames,
		"idle_period": pack.idle_period,
		"rec_frames": pack.rec_frames,
	}


static func anim_time(a, cfg):
	return FightKit.anim_time(a, cfg)


# ---- choosing and laying out moves ------------------------------------------------------------------

# which move an attack uses: the chart's "move" if it names one, otherwise one of the character's
# moves for that direction (rotating through them, so a character with several variants varies)
static func move_for(a, index, pack):
	var id = a.get("move", "")
	if id != "" and pack.moves.has(id):
		return id
	var list = pack.moves_by_dir.get(a.dir, [])
	if list.empty():
		list = pack.moves.keys()
	return list[index % list.size()]


static func _total(frames):
	var s = 0.0
	for f in frames:
		s += float(f.d)
	return s


# Fits a move's authored startup into `tele` seconds. Returns
#   frames  the frame ids that will play      dur    their durations after fitting
#   anti    index of the anticipation frame   extra  spare seconds to hold it (0 if it was squeezed)
static func startup_plan(mv, tele):
	var fr = mv.startup
	if fr.empty():
		return {"frames": ["idle"], "dur": [0.01], "anti": 0, "extra": max(0.0, tele - 0.01)}
	var anti = int(mv.get("anticipation", int(fr.size() * 2.0 / 3.0)))
	var length = _total(fr)
	var removed = {}
	var k = 0
	while length > tele + 0.000000001 and k < anti:
		if fr[k].get("skip", false):
			length -= float(fr[k].d)
			removed[k] = true
		k += 1
	var frames = []
	var durs = []
	var kept = 0.0
	for i in range(fr.size()):
		if not removed.has(i):
			frames.append(fr[i].f)
			durs.append(float(fr[i].d))
			kept += float(fr[i].d)
	anti = int(clamp(anti - removed.size(), 0, frames.size() - 1))
	var c = 1.0
	if kept > 0.0:
		c = min(1.0, tele / kept)
	var scaled = 0.0
	for i in range(durs.size()):
		durs[i] = durs[i] * c
		scaled += durs[i]
	return {"frames": frames, "dur": durs, "anti": anti, "extra": max(0.0, tele - scaled)}


# Returns a NEW list (the chart is left untouched) where every attack also has:
#   move   the move id it uses                mv     that move (a reference into the character)
#   tele   seconds of startup before contact  delay  seconds of chart-requested waiting (trimmed to fit)
#   chan   seconds a hold note lasts          show   seconds of contact + recovery after it
#   plan   the fitted startup (see startup_plan)   ghost  the frame id for the contact ghost
#   delay_chart  the delay the chart asked for, before trimming
static func prepare(source, pack, cfg):
	var out = []
	var prev_end = -1000.0
	for i in range(source.size()):
		var a = source[i].duplicate()
		var mid = move_for(a, i, pack)
		var mv = pack.moves[mid]
		var ta = anim_time(a, cfg)
		var chan = FightKit.hold_len(a)

		var show = cfg.fake_retract if FightKit.is_fake(a) else _total(mv.contact) + _total(mv.recovery)
		if i + 1 < source.size():
			var gap = anim_time(source[i + 1], cfg) - ta - chan
			show = min(show, max(0.08, gap * 0.6))

		var delay = 0.0 if FightKit.is_fake(a) else float(a.get("delay", 0.0))
		var tele = cfg.telegraph
		var avail = ta - prev_end
		if avail >= cfg.telegraph + delay:
			pass
		elif avail >= cfg.telegraph:
			delay = avail - cfg.telegraph
		else:
			delay = 0.0
			tele = max(avail, cfg.tele_min)

		a["move"] = mid
		a["mv"] = mv
		a["tele"] = tele
		a["delay"] = delay
		a["chan"] = chan
		a["show"] = show
		a["delay_chart"] = float(source[i].get("delay", 0.0))
		a["plan"] = startup_plan(mv, tele)
		a["ghost"] = mv.get("ghost", mv.contact[0].f)
		out.append(a)
		prev_end = ta + chan + show
	return out


# ---- frames ----------------------------------------------------------------------------------------

# [index, fraction] of the frame playing `x` seconds into durs[lo .. hi-1]
static func _walk(durs, lo, hi, x):
	var acc = 0.0
	for k in range(lo, hi):
		if x < acc + durs[k] or k == hi - 1:
			var frac = 0.0
			if durs[k] > 0.0:
				frac = (x - acc) / durs[k]
			return [k, clamp(frac, 0.0, 0.999999)]
		acc += durs[k]
	return [lo, 0.0]


# [position in the startup in frames (e.g. 3.4 = 40% through frame 3), frame id] at time t
static func startup_at(a, t, ta):
	var p = a.plan
	var tau = t - (ta - a.tele - a.delay)
	var n = p.frames.size()
	var anti = p.anti
	var pre = 0.0
	for j in range(anti):
		pre += p.dur[j]
	var hold = p.extra + a.delay
	var r = [anti, 0.0]
	if tau < pre:
		r = _walk(p.dur, 0, max(anti, 1), tau)
	elif tau >= pre + hold:
		r = _walk(p.dur, anti, n, tau - pre - hold)
	return [r[0] + r[1], p.frames[min(r[0], n - 1)]]


# the frame `x` seconds into a list of {f, d}
static func _pick(frames, x):
	var acc = 0.0
	for f in frames:
		if x < acc + f.d:
			return f.f
		acc += f.d
	return frames[frames.size() - 1].f


# a hold note's looping frames (dodge-only attacks may have their own set)
static func _channel_frame(mv, a, x):
	var fr = mv.channel
	if FightKit.kind_of(a) == "dodge" and mv.has("channel_alt"):
		fr = mv.channel_alt
	return _pick(fr, fposmod(x, _total(fr)))


# contact then recovery, stretched / squeezed to fill `show`. After a hold there is no contact
# frame to hold: it goes straight into recovery.
static func _strike_frame(mv, a, e, after_channel):
	var contact = mv.contact
	if FightKit.kind_of(a) == "dodge" and mv.has("contact_alt"):
		contact = mv.contact_alt
	var seq = mv.recovery
	if not after_channel:
		seq = contact + mv.recovery
	return _pick(seq, clamp(e, 0.0, 0.999999) * _total(seq))


# ---- the enemy at time t ------------------------------------------------------------------------------

# The first attack that hasn't finished animating decides what the enemy is doing.
# Returns {"phase": idle | tele | channel | strike | fakeout,
#          "i": attack index (-1 when idle), "frame": frame id to show,
#          "ff": position in the startup in frames, "p": startup progress 0-1 (drives the lunge)}
static func state_at(entries, t, cfg):
	var st = {"phase": "idle", "i": -1, "ff": 0.0, "p": 0.0, "frame": "idle"}
	for i in range(entries.size()):
		var a = entries[i]
		var ta = anim_time(a, cfg)
		if t >= ta + a.chan + a.show:
			continue                                    # already finished
		var n = a.plan.frames.size()
		if t >= ta:
			st.i = i
			if FightKit.is_fake(a):
				var ff = (n - 1) * (1.0 - (t - ta) / a.show)   # the startup played backwards
				st.phase = "fakeout"
				st.ff = ff
				st.p = ff / n
				st.frame = a.plan.frames[int(clamp(int(ff), 0, n - 1))]
			elif t < ta + a.chan:
				st.phase = "channel"
				st.ff = float(n)
				st.p = 1.0
				st.frame = _channel_frame(a.mv, a, t - ta)
			else:
				st.phase = "strike"
				st.ff = float(n)
				st.p = 1.0
				st.frame = _strike_frame(a.mv, a, (t - ta - a.chan) / a.show, a.chan > 0.0)
		elif t > ta - a.tele - a.delay:
			var r = startup_at(a, t, ta)
			st.i = i
			st.phase = "tele"
			st.ff = r[0]
			st.p = r[0] / n
			st.frame = r[1]
		return st
	return st


# [when the chart's delay starts, when it ends]: the enemy waiting on the anticipation frame
static func delay_window(a, cfg):
	var ta = anim_time(a, cfg)
	var pre = 0.0
	for j in range(a.plan.anti):
		pre += a.plan.dur[j]
	var start = (ta - a.tele - a.delay) + pre + a.plan.extra
	return [start, start + a.delay]


# how far a melee enemy has lunged at startup progress p (0-1; eases in toward contact)
static func lunge_curve(p, cfg):
	if cfg.lunge_dist <= 0.0 or p <= cfg.lunge_start:
		return 0.0
	var u = clamp((p - cfg.lunge_start) / (1.0 - cfg.lunge_start), 0.0, 1.0)
	return cfg.lunge_dist * u * u


# px the enemy has lunged toward the player (melee). The retreat afterwards is a fixed curve here;
# the game eases back with a slightly different curve, so this is close, not identical.
static func lunge_at(entries, t, cfg, st):
	var d = cfg.lunge_dist
	if d <= 0.0:
		return 0.0
	var base = 0.0
	if st.phase == "tele" or st.phase == "fakeout":
		base = lunge_curve(st.p, cfg)
	elif st.phase == "strike" or st.phase == "channel":
		base = d

	var prev = st.i - 1                                  # retreating after the previous attack
	if st.i == -1:
		prev = entries.size() - 1
		for i in range(entries.size()):
			if t < anim_time(entries[i], cfg) + entries[i].chan + entries[i].show:
				prev = i - 1
				break
	var back = 0.0
	if prev >= 0 and not FightKit.is_fake(entries[prev]):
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
	var w = delay_window(a, cfg)
	if t >= w[0] and t < w[1]:
		return Vector2(sin(t * 95.0) * 2.5, cos(t * 83.0) * 1.5)
	return Vector2.ZERO


# ---- ghosts ----------------------------------------------------------------------------------------------

# What ghosts to draw: [{"slot", "tex" (a frame id), "color", "lunge"}]. slot is "contact",
# "follow", "next0", "next1"... and lunge is how far toward the player that ghost stands.
# The upcoming-frame ghosts look ahead in TIME (ghost_lead seconds each), so they work for any
# move, however many frames it has.
static func ghost_specs(entries, st, t, cfg, next_ghosts = 2):
	var out = []
	if st.phase != "tele" and st.phase != "strike":
		return out
	var a = entries[st.i]
	var rest = cfg.lunge_dist
	var g_max = cfg.get("ghost_max", 0.8)
	var g_delay = cfg.get("delay_ghost", 0.25)

	# combo preview: an attack right behind this one gets its own ghost, so doubles can be read
	if st.i + 1 < entries.size():
		var nx = entries[st.i + 1]
		if nx.t - a.t <= cfg.get("combo_gap", 0.6):
			var cc = FightKit.attack_color(nx)
			cc.a = cfg.get("follow_ghost", 0.4) * FightKit.flicker(t, nx)
			out.append({"slot": "follow", "tex": nx.ghost, "color": cc, "lunge": rest})

	if st.phase != "tele":
		return out
	var ta = anim_time(a, cfg)
	var n = a.plan.frames.size()

	# contact ghost: brightens toward contact; steady and faint during a delay (a rising ghost
	# would give away when the strike comes)
	var in_delay = false
	var alpha = g_max * st.p * st.p
	if a.delay > 0.0:
		var w = delay_window(a, cfg)
		if t < w[0]:
			alpha = g_delay * min(1.0, st.ff / max(1.0, float(a.plan.anti)))
		elif t < w[1]:
			in_delay = true
			alpha = g_delay
		else:
			var q = (t - w[1]) / (ta - w[1])
			alpha = lerp(g_delay, g_max, q * q)
	var base = FightKit.attack_color(a)
	var c = base
	c.a = alpha * FightKit.flicker(t, a)
	out.append({"slot": "contact", "tex": a.ghost, "color": c, "lunge": rest})

	if in_delay:
		return out
	var lead = cfg.get("ghost_lead", a.tele / 6.0)
	for k in range(next_ghosts):
		var tk = t + (k + 1) * lead
		if tk >= ta:
			break
		var r = startup_at(a, tk, ta)
		var fc = base
		fc.a = cfg.get("next_ghost", 0.4) / float(k + 1)
		out.append({"slot": "next%d" % k, "tex": r[1], "color": fc, "lunge": lunge_curve(r[0] / n, cfg)})
	return out

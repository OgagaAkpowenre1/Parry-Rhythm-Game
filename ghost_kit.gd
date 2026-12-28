class_name GhostKit
extends Reference
# The ghost trail: a PREVIEW of where the enemy is going and what it is about to do.
#
# Attacks are instant: the enemy does not wind up or hold a pose, so nothing on the enemy itself says "now". Instead a trail of ghost copies
# runs AHEAD of it along its planned path, like an afterimage trail drawn into the future: each copy shows the enemy where it WILL be and in the
# frame it WILL show at that moment (walking in, dashing, a taunt, the strike pose). The copies are very faint while the enemy is just moving
# around (far from its next attack) and grow clearer as the attack nears, the last copy being the strike pose at the moment of contact.
#
#   samples(entries, t, cfg, choreo_tune, pack, tune) -> [{"T", "frame", "dx", "dy", "alpha", "color"}, ...]
#
# `dx` / `dy` are how far the enemy has moved from its home (ChoreoKit's motion: toward the player, and up). The caller draws a sprite of
# `frame` at home - (dx, dy) tinted `color` with `alpha`. Like everything in the cinematic layer it is a PURE function of (chart, time): it asks
# MoveKit and ChoreoKit what the enemy would be doing at t + 0.1, t + 0.2 ..., so the ghosts can never disagree with what then happens.
#
# A delayed strike (a chart "delay") has no wind-up to wait in either: its ghost sits steady and faint on the strike pose for the length of the
# delay (a ghost that brightened would give away when the strike comes), then brightens in the last `delay_ramp` seconds.
#
# Tunables: default_tune(), overridden by an optional user://ghost.json (same rules as user://choreo.json).
# Dependencies: GhostKit -> ChoreoKit, MoveKit, FightKit. None of them calls GhostKit.

const TUNE_FILE = "user://ghost.json"


static func default_tune():
	return {
		"enabled": true,
		"horizon": 0.8,           # how far ahead (seconds) the trail reaches
		"step": 0.1,              # seconds between two copies
		"alpha_min": 0.07,        # how faint a copy is when the next attack is far away
		"alpha_max": 0.6,         # how clear the strike pose is at the moment of contact
		"far": 1.6,               # an attack this many seconds away is "far": the trail is at its faintest
		"power": 2.0,             # how sharply the trail strengthens as the attack nears (1 = steadily, 3 = only at the very end)
		"delay_alpha": 0.25,      # the steady ghost of a delayed strike
		"delay_ramp": 0.25,       # ... brightens over this many seconds before contact
		"neutral": "#b8c8ff",     # the colour of the trail while no attack is near (it blends to the attack's colour as it nears)
		"near_entries": 4,        # how many upcoming attacks are looked at (the rest cannot matter within the horizon)
		"min_gap": 3.0,           # a copy that stands within this many px of the real enemy in the same frame is not drawn
	}


static func load_tune():
	var f = File.new()
	if not f.file_exists(TUNE_FILE):
		return default_tune()
	if f.open(TUNE_FILE, File.READ) != OK:
		push_warning("GhostKit: cannot read %s: using the defaults" % TUNE_FILE)
		return default_tune()
	var text = f.get_as_text()
	f.close()
	return parse_tune(text)


static func parse_tune(text):
	var tune = default_tune()
	var r = JSON.parse(text)
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("GhostKit: the tunables are not a JSON object: using the defaults")
		return tune
	for k in r.result:
		if not tune.has(k):
			push_warning("GhostKit: unknown tunable '%s' ignored" % str(k))
			continue
		var v = r.result[k]
		if typeof(tune[k]) == TYPE_BOOL:
			if typeof(v) == TYPE_BOOL:
				tune[k] = v
		elif typeof(tune[k]) == TYPE_STRING:
			if typeof(v) == TYPE_STRING:
				tune[k] = v
		elif typeof(v) == TYPE_REAL or typeof(v) == TYPE_INT:
			tune[k] = float(v)
	return sanitize(tune)


static func sanitize(t):
	t.horizon = clamp(float(t.horizon), 0.1, 3.0)
	t.step = clamp(float(t.step), 0.03, 1.0)
	t.alpha_min = clamp(float(t.alpha_min), 0.0, 1.0)
	t.alpha_max = clamp(float(t.alpha_max), t.alpha_min, 1.0)
	t.far = clamp(float(t.far), 0.2, 10.0)
	t.power = clamp(float(t.power), 0.5, 6.0)
	t.delay_alpha = clamp(float(t.delay_alpha), 0.0, 1.0)
	t.delay_ramp = clamp(float(t.delay_ramp), 0.02, 2.0)
	t.near_entries = int(clamp(float(t.near_entries), 1.0, 20.0))
	t.min_gap = clamp(float(t.min_gap), 0.0, 100.0)
	return t


# the most copies samples() can return, so a caller can make its sprites once
static func max_samples(tune):
	return int(ceil(tune.horizon / tune.step)) + 2


# how clear the trail is when the attack is `tau` seconds away
static func alpha_at(tau, tune):
	var u = 1.0 - clamp(tau / tune.far, 0.0, 1.0)
	return tune.alpha_min + (tune.alpha_max - tune.alpha_min) * pow(u, tune.power)


# the entries around t (one already finished, the next few), so the planners do not scan the whole chart for every copy
static func window(entries, t, cfg, tune):
	var lo = 0
	var hi = entries.size()
	while lo < hi:                                         # the first entry that has not finished by t (entries are sorted)
		var mid = (lo + hi) / 2
		if ChoreoKit.end_of(entries[mid], cfg) <= t:
			lo = mid + 1
		else:
			hi = mid
	var i0 = max(lo - 1, 0)
	var i1 = min(lo + int(tune.near_entries), entries.size() - 1)
	return entries.slice(i0, i1)


# the frame a fighter shows while it is neither attacking nor reacting: its stance / walk / run animation, else the idle frame
static func neutral_frame(pack, mo, T, choreo_tune, cfg):
	var fw = ChoreoKit.footwork(pack, mo, T, choreo_tune, false)
	if not fw.empty():
		var fid = pack.anim_frame(fw.id, fw.t)
		if fid != "":
			return fid
	return FightKit.idle_key(T, cfg)


static func _pose(win, T, cfg, choreo_tune, pack):
	var st = MoveKit.state_at(win, T, cfg)
	var mo = ChoreoKit.motion(win, T, cfg, st, choreo_tune)
	var frame = st.frame if st.phase != "idle" else neutral_frame(pack, mo, T, choreo_tune, cfg)
	return {"st": st, "mo": mo, "frame": frame}


static func samples(entries, t, cfg, choreo_tune, pack, tune):
	var out = []
	if not tune.enabled or entries.empty():
		return out
	if not cfg.has("phrased"):
		cfg["phrased"] = PhraseKit.any_style(entries)       # worked out on the whole chart, before any slice of it is used
	var win = window(entries, t, cfg, tune)
	var now = _pose(win, t, cfg, choreo_tune, pack)
	var cur = -1                                            # the move the enemy is playing right now (it is its own pose, not a preview)
	if now.st.phase == "strike" or now.st.phase == "channel" or now.st.phase == "fakeout":
		cur = now.st.i

	# the attack the trail heads for: the first whose strike pose has not begun yet
	var nx = -1
	for i in range(win.size()):
		if FightKit.anim_time(win[i], cfg) >= t - 0.0005 and i != cur:
			nx = i
			break
	var neutral = Color(str(tune.neutral))
	var a1 = win[nx] if nx >= 0 else null
	var ta1 = FightKit.anim_time(a1, cfg) if a1 != null else 1.0e9
	var kind_col = FightKit.attack_color(a1) if a1 != null else neutral
	var flick = FightKit.flicker(t, a1) if a1 != null else 1.0
	var delay = float(a1.get("delay_chart", 0.0)) if a1 != null else 0.0
	if a1 != null and FightKit.is_fake(a1):
		delay = 0.0
	var delay_start = ta1 - delay                           # while t_copy is inside [delay_start, ta1) the ghost is one steady strike pose

	var T = t + tune.step
	var last = t + tune.horizon
	var steady_done = false
	while T <= last + 0.0005:
		if T >= ta1 - 0.0005:
			break                                           # the strike pose itself comes last
		if delay > 0.0 and T >= delay_start:
			break                                           # the rest is the steady ghost of the delayed strike
		var p = _pose(win, T, cfg, choreo_tune, pack)
		if p.st.i != cur or cur < 0:
			var tau = ta1 - T
			var m = 1.0 - clamp(tau / tune.far, 0.0, 1.0)
			var col = neutral.linear_interpolate(kind_col, m)
			col.a = alpha_at(tau, tune) * flick
			out.append({"T": T, "frame": p.frame, "dx": p.mo.enemy, "dy": p.mo.lift, "alpha": col.a, "color": col})
		T += tune.step

	# the strike pose at the moment of contact (for a delayed strike: the steady ghost that waits for it)
	if a1 != null and ta1 <= last + 0.0005 or (a1 != null and delay > 0.0 and delay_start <= last):
		var pc = _pose(win, ta1, cfg, choreo_tune, pack)
		var tau_now = ta1 - t
		var alpha = alpha_at(0.0, tune)
		if delay > 0.0 and tau_now > tune.delay_ramp:
			alpha = tune.delay_alpha
		elif delay > 0.0:
			alpha = lerp(tune.delay_alpha, tune.alpha_max, pow(1.0 - tau_now / tune.delay_ramp, tune.power))
		var col2 = kind_col
		col2.a = alpha * flick
		out.append({"T": ta1, "frame": a1.ghost if delay > 0.0 else pc.frame, "dx": pc.mo.enemy, "dy": pc.mo.lift, "alpha": col2.a, "color": col2, "strike": true})

	# a copy that is under the real enemy adds nothing
	var kept = []
	for s in out:
		if s.frame == now.frame and abs(s.dx - now.mo.enemy) < tune.min_gap and abs(s.dy - now.mo.lift) < tune.min_gap:
			continue
		kept.append(s)
	return kept

class_name ChoreoKit
extends Reference
# Where the two fighters stand: the choreography layer over the rhythm.
#
# The chart decides WHEN contact happens (MoveKit counts back from it). This file decides how far apart the
# fighters are at every moment, so the fight keeps moving between blows instead of waiting in place.
# Like MoveKit it is a pure function of (chart, time): the game, the editor preview and scrubbing agree.
#
# The picture, for a melee enemy. D = cfg.lunge_dist, the distance the fighters must close to be at striking range.
#   stance    in neutral the fighters hover `stance * D` closer than their homes, not at the far end of the arena
#   approach  during the whole wind-up the gap closes from the stance to striking range, by TIME (not by frame number),
#             so the enemy glides in instead of snapping forward in the last frames; `approach_power` shapes it
#   contact   at the strike the gap is exactly D closed, so the blow still lands at MELEE_REACH
#   retreat   after the blow the fighters back off to the stance over `retreat_time` seconds ...
#   dense     ... unless the next wind-up starts within `dense_gap` seconds: then they stay at striking range
#   drift     between exchanges the gap sways gently (`drift_amp` px, `drift_period` s), fading out as a move nears
# The closing distance is shared: the enemy covers (1 - player_share) of it, the player steps in the rest.
# The player's steps are cosmetic: they are planned from the chart and never read the keyboard.
#
# An aerial move (the move's "air": {peak, land}, see mugen_builder.gd) also lifts the enemy off the ground: `lift`. It rises to `peak`
# px during the wind-up, is `land` px up at the strike, and comes down afterwards. It never changes WHEN contact happens.
#
# Which frames the fighters show while they move about (walk, run, stance) is chosen here too: `footwork`. The walk cycle is driven
# by the DISTANCE covered, not by time (one stride = `stride` x the fighter's height), so the feet never slide faster or slower
# than the body moves, and a fighter that slows down slows its steps. Roles: neutral, walk_fwd, walk_back, run, run_back
# (all optional, see MOVE_ROLES in mugen_builder.gd; a missing one falls back, see _resolve).
#
# Everything is tunable. Defaults live in default_tune(); a file user://choreo.json may override any of them
# (see load_tune). "enabled": false gives the old behaviour (the enemy lunges, the player stands still).

const TUNE_FILE = "user://choreo.json"


static func default_tune():
	return {
		"enabled": true,
		"locomotion": true,       # the fighters really walk and run between blows (needs a melee character); off: the old glide and sway
		"spread": 1.6,            # pushes the two homes apart by this factor, so there is room to walk (1 = as before)
		"speed_scale": 1.0,       # scales the fighters' walking and running speeds (lower = slower)
		"windup_travel": 0.4,     # share of the way to striking range covered DURING the wind-up (the rest is walked beforehand)
		"ranged_station": 0.3,    # where the enemy stands, as a share of the closing distance, for a shot
		"pace_speed": 0.6,        # speed of the back-and-forth pacing in long gaps, as a share of the walking speed
		"pace_pause": 0.25,       # seconds the fighters stand still at the end of each pacing step
		"pace_depth": 0.8,        # how far the pacing goes toward the next blow's start position (a share of the distance)
		"min_loco_gap": 0.4,      # a gap shorter than this goes straight to the next position (no run back)
		"stance": 0.2,            # share of D the fighters are already closer in neutral (0 = at their homes)
		"approach_power": 1.7,    # shape of the approach: 1 = steady, higher = slower at first and quicker into the blow
		"retreat_time": 0.3,      # seconds the fighters take to back off after a blow
		"dense_gap": 0.5,         # next wind-up starts within this many seconds of the blow: stay at striking range
		"drift_amp": 14.0,        # px the gap sways in neutral (0 = still)
		"drift_period": 1.8,      # seconds per sway
		"drift_fade": 0.25,       # the sway fades out this many seconds before a wind-up and back in after a retreat
		"player_share": 0.3,      # share of the closing distance the player steps (0 = the player stands still)
		"footwork": true,         # play the stance / walk / run animations while moving (off: the idle frames slide)
		"walk_speed": 20.0,       # px/s a fighter must move at before it walks (slower: the stance)
		"run_speed": 260.0,       # px/s at which walking becomes running (a retreat after a blow is a run when its peak is this fast)
		"authored_stride": true,    # pace the steps by the fighter's real walk / run speed (its .cns) when the character has it
		"stride_scale": 1.0,       # makes every stride longer (>1: slower steps) or shorter (<1: quicker steps)
		"stride": 0.7,            # one walk cycle covers this many fighter-heights of ground (when there is no real speed)
		"run_stride": 1.4,        # the same for a run cycle
		"trail": true,            # faded copies behind a fighter that moves fast (afterimage.gd)
		"trail_speed": 150.0,     # px/s a fighter must move at to leave a trail
		"trail_dist": 16.0,       # px between two copies
		"trail_life_ms": 220,     # how long a copy lasts
		"trail_alpha": 0.35,      # how strong a fresh copy is (0-1)
		"hitstop_ms": 55,         # visual freeze when a parry connects (real milliseconds; the music runs on)
		"hitstop_hit_ms": 35,     # the same when the player gets hit
		"hitstop_min_gap": 0.3,   # no freeze when the next attack is closer than this (seconds)
		"director": false,        # move_director.gd stages the moves; the rulebook then only sets the spacing
		"rulebook": true,         # the gap rulebook (gap_kit.gd) decides what the fighters do between blows (off: the old run back / pace / walk in)
		"gap_chain": 0.4,         # a gap shorter than this: the blows are chained, straight to the next start position
		"gap_short": 0.9,         # shorter than this: hold ground (a quick step, then stand ready)
		"gap_mid": 2.2,           # shorter than this: reset and face off; longer: a breather (taunt, pace)
		"reset_depth": 0.7,       # how far back a long reset goes (share of the way to the homes)
		"face_off": 0.18,         # seconds kept free for standing and facing off before the approach
		"taunt_pause": 0.25,      # seconds of stillness before and after a taunt
		"taunt_every": 5.0,       # seconds of a breather before the next taunt
		"hop_lift": 0.0,          # px a fighter rises during a hop back (0 = stays on the ground; a jump-back animation looks better with ~60)
		"dash_chance": 0.34,      # share of resets that end in a dash in (only a fighter with a dash_in or run animation)
	}


# the tunables the game uses: the defaults with whatever user://choreo.json changes
static func load_tune():
	var f = File.new()
	if not f.file_exists(TUNE_FILE):
		return default_tune()
	if f.open(TUNE_FILE, File.READ) != OK:
		push_warning("ChoreoKit: cannot read %s: using the defaults" % TUNE_FILE)
		return default_tune()
	var text = f.get_as_text()
	f.close()
	return parse_tune(text)


# `text` is JSON: {"drift_amp": 20, ...}. Unknown keys are ignored, a value of the wrong type or out of range is
# pulled back into range, bad JSON gives the defaults (with a warning). Never fails.
static func parse_tune(text):
	var tune = default_tune()
	var r = JSON.parse(text)
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("ChoreoKit: the tunables are not a JSON object: using the defaults")
		return tune
	for k in r.result:
		if not tune.has(k):
			push_warning("ChoreoKit: unknown tunable '%s' ignored" % str(k))
			continue
		var v = r.result[k]
		if typeof(tune[k]) == TYPE_BOOL:
			if typeof(v) == TYPE_BOOL:
				tune[k] = v
		elif typeof(v) == TYPE_REAL or typeof(v) == TYPE_INT:
			tune[k] = float(v)
	return sanitize(tune)


static func sanitize(t):
	t.stance = clamp(float(t.stance), -0.5, 1.0)
	t.spread = clamp(float(t.spread), 0.6, 3.0)
	t.speed_scale = clamp(float(t.speed_scale), 0.1, 4.0)
	t.windup_travel = clamp(float(t.windup_travel), 0.05, 1.0)
	t.ranged_station = clamp(float(t.ranged_station), 0.0, 1.0)
	t.pace_speed = clamp(float(t.pace_speed), 0.2, 1.5)
	t.pace_pause = clamp(float(t.pace_pause), 0.0, 3.0)
	t.pace_depth = clamp(float(t.pace_depth), 0.1, 1.0)
	t.min_loco_gap = clamp(float(t.min_loco_gap), 0.0, 3.0)
	t.approach_power = clamp(float(t.approach_power), 1.0, 4.0)
	t.retreat_time = clamp(float(t.retreat_time), 0.05, 3.0)
	t.dense_gap = clamp(float(t.dense_gap), 0.0, 3.0)
	t.drift_amp = clamp(float(t.drift_amp), 0.0, 200.0)
	t.drift_period = clamp(float(t.drift_period), 0.2, 20.0)
	t.drift_fade = clamp(float(t.drift_fade), 0.01, 3.0)
	t.player_share = clamp(float(t.player_share), 0.0, 1.0)
	t.walk_speed = clamp(float(t.walk_speed), 1.0, 1000.0)
	t.run_speed = clamp(float(t.run_speed), t.walk_speed, 5000.0)
	t.stride = clamp(float(t.stride), 0.1, 5.0)
	t.stride_scale = clamp(float(t.stride_scale), 0.1, 10.0)
	t.run_stride = clamp(float(t.run_stride), 0.1, 8.0)
	t.trail_speed = clamp(float(t.trail_speed), 1.0, 5000.0)
	t.trail_dist = clamp(float(t.trail_dist), 2.0, 500.0)
	t.trail_life_ms = int(clamp(float(t.trail_life_ms), 20.0, 2000.0))
	t.trail_alpha = clamp(float(t.trail_alpha), 0.0, 1.0)
	t.hitstop_ms = int(clamp(float(t.hitstop_ms), 0.0, 250.0))
	t.hitstop_hit_ms = int(clamp(float(t.hitstop_hit_ms), 0.0, 250.0))
	t.hitstop_min_gap = clamp(float(t.hitstop_min_gap), 0.0, 3.0)
	t.gap_chain = clamp(float(t.gap_chain), 0.0, 3.0)
	t.gap_short = clamp(float(t.gap_short), t.gap_chain, 5.0)
	t.gap_mid = clamp(float(t.gap_mid), t.gap_short, 20.0)
	t.reset_depth = clamp(float(t.reset_depth), 0.1, 1.0)
	t.face_off = clamp(float(t.face_off), 0.0, 2.0)
	t.taunt_pause = clamp(float(t.taunt_pause), 0.0, 2.0)
	t.taunt_every = clamp(float(t.taunt_every), 0.5, 60.0)
	t.hop_lift = clamp(float(t.hop_lift), 0.0, 400.0)
	t.dash_chance = clamp(float(t.dash_chance), 0.0, 1.0)
	return t


# ---- the attack's time marks ------------------------------------------------------------------------------

# when the move's wind-up begins (delay included)
static func start_of(a, cfg):
	return FightKit.anim_time(a, cfg) - a.tele - a.delay


# when the move is completely over (contact, hold and recovery shown)
static func end_of(a, cfg):
	return FightKit.anim_time(a, cfg) + a.chan + a.show


static func _closes(a, cfg):
	return not FightKit.is_ranged(a, cfg)                  # a feint closes in too, then pulls back


# how far through its approach the move is at time t (0-1): the wind-up time that has passed, not counting a
# delayed strike's wait (the enemy hovers where it is while it trembles, then finishes closing in)
static func _approach_q(a, t, cfg):
	if a.tele <= 0.0:
		return 1.0
	var elapsed = t - start_of(a, cfg)
	if a.delay > 0.0:
		elapsed -= clamp(t - _delay_start(a, cfg), 0.0, a.delay)
	return clamp(elapsed / a.tele, 0.0, 1.0)


# when the chart's delay starts (the enemy waiting, trembling, on the anticipation frame)
static func _delay_start(a, cfg):
	var pre = 0.0
	for j in range(a.plan.anti):
		pre += a.plan.dur[j]
	return start_of(a, cfg) + pre + a.plan.extra


# the closing distance at which move `a` meets the opponent: its own ("close", from the boxes, see MoveKit.contact_close) else the fixed one
static func _d(a, cfg):
	return float(a.get("close", cfg.get("lunge_dist", 0.0)))


# px closed at time t while move `a` winds up: from the stance to D
static func approach_at(a, t, cfg, tune):
	var d = _d(a, cfg)
	var base = tune.stance * d
	return base + (d - base) * pow(_approach_q(a, t, cfg), tune.approach_power)


# ---- phrases: the style of the phrase the fight is in (phrase_kit.gd) -------------------------------------------------------
# A note may carry a "style" (PhraseKit.tagged). While that note is the current or the next move, its style's overrides are laid over the
# tunables, so a Pressure phrase retreats less and a Zoning phrase backs off further. A chart with no styles costs nothing: cfg["phrased"]
# (worked out once per chart, FightStage.set_chart clears it) is false and the tunables are returned as they came.
static func _tune(entries, t, cfg, tune):
	if entries.empty():
		return tune
	if not cfg.has("phrased"):
		cfg["phrased"] = PhraseKit.any_style(entries)
	if not cfg["phrased"]:
		return tune
	var i = min(_first_unfinished(entries, t, cfg), entries.size() - 1)
	var m = PhraseKit.tune_for(tune, str(entries[i].get("style", "duel")), cfg)
	if m.has("_style"):
		sanitize(m)
	return m


# ---- where they stand ------------------------------------------------------------------------------------------

# How many px the fighters have closed on each other at time t (both together). `st` is MoveKit.state_at(...)
# for the same t. `calm`: no sway (the enemy is slumped after its rhythm broke).
static func closing(entries, t, cfg, st, tune, calm = false):
	tune = _tune(entries, t, cfg, tune)
	var d = float(cfg.get("lunge_dist", 0.0))
	if _loco_on(cfg, tune):
		if calm:
			return d * tune.ranged_station                  # a slumped enemy stands still
		return plan_at(entries, t, cfg, tune).c
	var base = tune.stance * d

	# the attack in progress
	var cur = base
	if st.i >= 0 and _closes(entries[st.i], cfg):
		var a = entries[st.i]
		if st.phase == "tele":
			cur = approach_at(a, t, cfg, tune)
		elif st.phase == "fakeout":                         # a bluff: it closed in, now it pulls back over `show`
			var q = clamp(1.0 - (t - FightKit.anim_time(a, cfg)) / a.show, 0.0, 1.0)
			cur = base + (d - base) * pow(q, tune.approach_power)
		elif st.phase == "strike" or st.phase == "channel":
			cur = d

	# backing off after the previous blow (the first attack that has not finished is the current or next one)
	var nxt = _first_unfinished(entries, t, cfg)
	var back = base
	var prev = nxt - 1
	if prev >= 0 and _closes(entries[prev], cfg) and not FightKit.is_fake(entries[prev]):
		var done = end_of(entries[prev], cfg)
		var dense = false
		if nxt < entries.size() and _closes(entries[nxt], cfg):
			dense = _stays(entries[prev], entries[nxt], cfg, tune)
		if dense:
			back = d                                       # another blow is right behind: stay at striking range
		else:
			var u = clamp((t - done) / tune.retreat_time, 0.0, 1.0)
			back = base + (d - base) * (1.0 - u) * (1.0 - u)

	var total = max(cur, back)
	if not calm and tune.drift_amp > 0.0:
		total += tune.drift_amp * _sway(entries, t, cfg, tune)
	return total


# index of the first attack that is not over at time t (entries.size() when all are)
static func _first_unfinished(entries, t, cfg):
	for i in range(entries.size()):
		if t < end_of(entries[i], cfg):
			return i
	return entries.size()


# the sway at time t: a slow sine, faded out around the moves so it never fights a lunge or a retreat
static func _sway(entries, t, cfg, tune):
	tune = _tune(entries, t, cfg, tune)
	var dist = 1000000.0
	for a in entries:
		var w0 = start_of(a, cfg)
		var w1 = end_of(a, cfg) + tune.retreat_time
		if w0 - t > tune.drift_fade:
			break                                          # sorted by time: nothing later is near
		if t < w0:
			dist = min(dist, w0 - t)
		elif t > w1:
			dist = min(dist, t - w1)
		else:
			dist = 0.0
			break
	var e = clamp(dist / tune.drift_fade, 0.0, 1.0)
	e = e * e * (3.0 - 2.0 * e)
	return e * sin(TAU * t / tune.drift_period)


# {"enemy": px the enemy has moved toward the player, "player": px the player has moved toward the enemy}
static func offsets(entries, t, cfg, st, tune, calm = false):
	tune = _tune(entries, t, cfg, tune)
	if not tune.enabled:
		return {"enemy": legacy_lunge(entries, t, cfg, st), "player": 0.0}
	var c = closing(entries, t, cfg, st, tune, calm)
	return {"enemy": c * (1.0 - tune.player_share), "player": c * tune.player_share}


# Everything the actors need about this moment, worked out once per frame: the offsets (see offsets), the closing speed `v`
# (px/s, both fighters together, + = closing in) and, while the fighters are backing off after a blow, that retreat's peak
# speed `peak` (0 otherwise). `st` is MoveKit.state_at(...) for t.
static func motion(entries, t, cfg, st, tune, calm = false):
	tune = _tune(entries, t, cfg, tune)
	var off = offsets(entries, t, cfg, st, tune, calm)
	var out = {"enemy": off.enemy, "player": off.player, "c": off.enemy + off.player, "v": 0.0, "peak": 0.0, "lift": 0.0}
	if not tune.enabled:
		return out
	out.lift = lift(entries, t, cfg, st, tune)
	var h = 1.0 / 60.0
	out.v = (closing(entries, t + h, cfg, st, tune, calm) - closing(entries, t - h, cfg, st, tune, calm)) / (2.0 * h)
	if _loco_on(cfg, tune):
		var p = plan_at(entries, t, cfg, tune)
		out["role"] = "neutral" if calm else p.role
		out["d"] = p.d
		out["win_role"] = "neutral" if calm else p.get("win_role", "neutral")
		out["u"] = p.get("u", 0.0)                         # progress through the leg (0-1), seconds into it, the camera hint (see camera_kit.gd)
		out["e"] = p.get("e", 0.0)
		out["cam"] = {} if calm else p.get("cam", {})
		out.lift = max(out.lift, float(p.get("lift", 0.0)))   # a hop back may leave the ground
		out["leg"] = int(p.get("leg", 0))
		return out
	var ret = _retreat(entries, t, cfg, tune)
	if ret != null:
		out.peak = ret.peak
	return out


# {"peak": px/s} while the fighters are backing off after a blow (not when another blow is right behind), else null
static func _retreat(entries, t, cfg, tune):
	var nxt = _first_unfinished(entries, t, cfg)
	var prev = nxt - 1
	if prev < 0 or not _closes(entries[prev], cfg) or FightKit.is_fake(entries[prev]):
		return null
	var done = end_of(entries[prev], cfg)
	if nxt < entries.size() and _closes(entries[nxt], cfg) and _stays(entries[prev], entries[nxt], cfg, tune):
		return null
	var e = t - done
	if e < 0.0 or e >= tune.retreat_time:
		return null
	var d = float(cfg.get("lunge_dist", 0.0))
	return {"peak": 2.0 * (1.0 - tune.stance) * d / tune.retreat_time}


# The animation a fighter shows while it is not attacking or reacting: {"id": animation, "t": seconds into it}, or {} when the
# fighter has nothing for the moment (the caller then shows its idle frames, which slide). `mo` is motion() for this frame.
# Walking and running forward is toward the opponent; the player's share of the movement is the player's own.
static func footwork(pack, mo, t, tune, is_player):
	if pack == null or mo.empty() or not tune.enabled or not tune.footwork:
		return {}
	var share = tune.player_share if is_player else 1.0 - tune.player_share
	if mo.has("role"):
		return _footwork_leg(pack, mo, t, tune, is_player, share)
	var v = mo.v * share
	var role = "neutral"
	if mo.peak > 0.0:
		role = "run_back" if mo.peak * share >= tune.run_speed else "walk_back"
	elif v >= tune.run_speed:
		role = "run"
	elif v >= tune.walk_speed:
		role = "walk_fwd"
	elif v <= -tune.walk_speed:
		role = "walk_back"
	var res = _resolve(pack, role)
	if res.empty():
		return {}
	if role == "neutral":
		return {"id": res.id, "t": t + (0.4 if is_player else 0.0)}     # a stance loops with time
	var length = pack.anim_length(res.id)
	if length <= 0.0:
		return {}
	var stride_px = _stride_px(pack, res, length, tune)
	var x = mo.c * share
	var u = x / stride_px if res.fwd else -x / stride_px              # one cycle per stride of ground
	return {"id": res.id, "t": fposmod(u, 1.0) * length}


# A slot with variants (several walks, several stances) plays the next one on every new leg: leg 0 the default, leg 1 the first
# variant, and round again. `res` is a _resolve() result; the variant keeps the role's speed.
static func _with_variant(pack, res, leg):
	var names = pack.variant_names.get(res.role, [])
	if names.empty():
		return res
	var k = int(abs(leg)) % (names.size() + 1)
	if k == 0:
		return res
	var vid = pack.role_anim("%s@%s" % [res.role, names[k - 1]])
	if vid == "":
		return res
	var out = res.duplicate()
	out["id"] = vid
	return out


# the ground one cycle of the animation `res` (see _resolve) covers, game px
static func _stride_px(pack, res, length, tune):
	var height = pack.height if pack.height > 0.0 else 160.0
	var stride_px = height * (tune.run_stride if res.kind == "run" else tune.stride)
	var real = pack.footwork_speed(res.role) if tune.authored_stride else 0.0
	if real > 0.0:
		stride_px = real * length                          # the ground the real fighter covers in one cycle
	return max(stride_px * tune.stride_scale, 8.0)


# footwork() for a planned leg: the animation of the leg's role, its cycle counted from the leg's start
static func _footwork_leg(pack, mo, t, tune, is_player, share):
	var role = str(mo.role)
	if role == "window":
		if not is_player:
			return {}                                         # the enemy shows its own move's frames
		role = str(mo.get("win_role", "neutral"))
	if role == "taunt" and is_player:
		role = "neutral"                                        # only the enemy shows off
	var res = _resolve(pack, role)
	if res.empty():
		return {}
	res = _with_variant(pack, res, int(mo.get("leg", 0)))
	if role == "neutral":
		return {"id": res.id, "t": t + (0.4 if is_player else 0.0)}
	var length = pack.anim_length(res.id)
	if length <= 0.0:
		return {}
	if res.role == role and (role == "taunt" or role == "hop_back" or role == "dash_in"):
		if role == "taunt":
			return {"id": res.id, "t": min(float(mo.get("e", 0.0)), length - 0.001)}    # a taunt plays in real time, once
		return {"id": res.id, "t": clamp(float(mo.get("u", 0.0)), 0.0, 1.0) * length}   # a hop / dash plays once over the leg
	var u = float(mo.d) * share / _stride_px(pack, res, length, tune)
	if (role == "walk_back" or role == "run_back") and res.fwd:
		return {"id": res.id, "t": (1.0 - fposmod(u, 1.0)) * length}      # a forward walk played backwards from its last frame
	return {"id": res.id, "t": u * length}


# which of the fighter's animations plays `role`: {"id", "fwd" (does the cycle advance when the fighter moves toward the
# opponent), "kind" ("walk" or "run": the stride to use)}, {} for none. A missing role falls back: walk back plays the forward
# walk in reverse, run uses the walk; a fighter with no walk at all returns {} and slides its idle.
static func _resolve(pack, role):
	var order = {
		"neutral": [["neutral", true, "walk"]],
		"walk_fwd": [["walk_fwd", true, "walk"]],
		"walk_back": [["walk_back", false, "walk"], ["walk_fwd", true, "walk"]],
		"run": [["run", true, "run"], ["walk_fwd", true, "walk"]],
		"run_back": [["run_back", false, "run"], ["walk_back", false, "walk"], ["run", true, "run"], ["walk_fwd", true, "walk"]],
		# the optional roles of the gap rulebook (gap_kit.gd); each falls back to what the fighter does have
		"taunt": [["taunt", true, "walk"]],
		"hop_back": [["hop_back", false, "run"], ["run_back", false, "run"], ["walk_back", false, "walk"], ["run", true, "run"], ["walk_fwd", true, "walk"]],
		"dash_in": [["dash_in", true, "run"], ["run", true, "run"], ["walk_fwd", true, "walk"]],
	}
	for c in order[role]:
		if pack.has_role(c[0]):
			return {"id": pack.role_anim(c[0]), "fwd": c[1], "kind": c[2], "role": c[0]}
	return {}


# ---- locomotion: the fighters really walk and run ------------------------------------------------------------------
# With `cfg.loco` (see make_loco) and a melee character the closing distance follows a PLAN built from the chart:
#   a gap between two blows: run back after the blow, pace back and forth (walking, standing a moment at each end) while
#   there is time, then walk in so as to arrive at the next wind-up's start exactly when it begins;
#   a wind-up: the last part of the way (windup_travel) is closed with the attack's own frames; the blow: striking range.
# Every leg has one role (walk_fwd / walk_back / run / run_back / neutral) and the steps are counted from the leg's own start,
# so a walk always begins on its first frame and never flickers between roles. A pure function of time, like the rest.

static func _loco_on(cfg, tune):
	return tune.locomotion and cfg.has("loco") and float(cfg.get("lunge_dist", 0.0)) > 0.0


# The walking / running speeds in CLOSING px/s (what the planner moves at: the enemy covers its share of it), from the
# character's real speeds (the .cns) when it has them, else from its height (a walk of 1.5 heights a second).
static func make_loco(pack, tune):
	var share = max(1.0 - tune.player_share, 0.05)
	var h = pack.height if pack != null and pack.height > 0.0 else 160.0
	var out = {}
	for pair in [["walk", "walk_fwd", 1.5], ["back", "walk_back", 1.4], ["run", "run", 3.0], ["runback", "run_back", 2.9]]:
		var v = pack.footwork_speed(pair[1]) if pack != null else 0.0
		if v <= 0.0:
			v = h * pair[2]
		out[pair[0]] = max(v * tune.speed_scale / share, 20.0)
	out["hop"] = out.runback * 1.1                         # a hop back / a dash in are a little quicker than a run
	out["dash"] = out.run * 1.15
	var caps = {"taunt": false, "hop_back": false, "dash_in": false, "taunt_len": 0.0}      # the optional roles this fighter has (gap_kit.gd)
	if pack != null:
		for r in ["taunt", "hop_back", "dash_in"]:
			caps[r] = pack.has_role(r)
		if caps.taunt:
			caps["taunt_len"] = pack.anim_length(pack.role_anim("taunt"))
			for v in pack.variant_names.get("taunt", []):
				caps["taunt_len"] = max(caps["taunt_len"], pack.anim_length(pack.role_anim("taunt@%s" % v)))
	out["caps"] = caps
	return out


# where the fighters stand when a wind-up begins (closing px): striking range when the blow is right behind another one
static func _arrival(a, cfg, tune, dense):
	var d = _d(a, cfg)
	if not _closes(a, cfg):
		return d * tune.ranged_station
	if dense or cfg.get("instant", false):
		return d                                              # an instant attack starts when the fighters are already in range: nothing is left to close
	return d * (1.0 - tune.windup_travel)


# where they stand when a move is over
static func _departure(a, cfg, tune):
	var d = _d(a, cfg)
	if _closes(a, cfg) and not FightKit.is_fake(a):
		return d
	return _arrival(a, cfg, tune, false)


static func _dense_prev(entries, i, cfg, tune):
	if i <= 0:
		return false
	var a = entries[i]
	var p = entries[i - 1]
	return _closes(a, cfg) and _closes(p, cfg) and not FightKit.is_fake(p) \
			and _stays(p, a, cfg, tune)


# {"c": closing px, "role": "walk_fwd" / "walk_back" / "run" / "run_back" / "neutral" / "window", "d": px covered since the leg
# began, "win": inside a move's own time, "win_role": what the PLAYER does meanwhile} at time t
static func plan_at(entries, t, cfg, tune):
	tune = _tune(entries, t, cfg, tune)
	var d = float(cfg.get("lunge_dist", 0.0))
	var loco = cfg["loco"]
	var n = entries.size()
	var nxt = _first_unfinished(entries, t, cfg)
	if nxt < n and t >= start_of(entries[nxt], cfg):
		return _window(entries, nxt, t, cfg, tune)
	var t0 = 0.0
	var c0 = 0.0
	if nxt > 0:
		t0 = end_of(entries[nxt - 1], cfg)
		var tp = tune                                          # where the previous blow ended is set by ITS phrase's style
		if cfg.get("phrased", false):
			tp = PhraseKit.tune_for(tune, str(entries[nxt - 1].get("style", "duel")), cfg)
			if tp.has("_style"):
				sanitize(tp)
		c0 = _departure(entries[nxt - 1], cfg, tp)
	if nxt >= n:
		return _eval_open(t0, c0, t, loco, tune, d)
	var dense = _dense_prev(entries, nxt, cfg, tune)
	if dense:
		return {"c": c0, "role": "neutral", "d": 0.0, "win": false}
	var ctx = {"prev": entries[nxt - 1] if nxt > 0 else null, "next": entries[nxt]}
	var legs = _legs(t0, c0, start_of(entries[nxt], cfg), _arrival(entries[nxt], cfg, tune, false), loco, tune, ctx)
	return _eval(legs, t)


static func _window(entries, i, t, cfg, tune):
	var a = entries[i]
	var d = _d(a, cfg)
	var ca = _arrival(a, cfg, tune, _dense_prev(entries, i, cfg, tune))
	if not _closes(a, cfg):
		return {"c": ca, "role": "window", "d": 0.0, "win": true, "win_role": "neutral", "leg": 500000 + i}
	var ta = FightKit.anim_time(a, cfg)
	if t < ta:
		var q = _approach_q(a, t, cfg)
		var c = ca + (d - ca) * pow(q, tune.approach_power)
		return {"c": c, "role": "window", "d": c - ca, "win": true, "win_role": "walk_fwd" if (d - ca) > 1.0 and q < 1.0 else "neutral"}
	if FightKit.is_fake(a):                                  # a bluff: it closed in, now it pulls back
		var q2 = clamp(1.0 - (t - ta) / max(a.show, 0.001), 0.0, 1.0)
		var c2 = ca + (d - ca) * pow(q2, tune.approach_power)
		return {"c": c2, "role": "window", "d": d - c2, "win": true, "win_role": "walk_back" if q2 > 0.0 else "neutral"}
	return {"c": d, "role": "window", "d": 0.0, "win": true, "win_role": "neutral"}


static func _leg(t0, dur, c0, c1, role):
	return {"t0": t0, "t1": t0 + dur, "dur": max(dur, 0.000001), "c0": c0, "c1": c1, "role": role}


# the role of a leg that moves dc (signed, closing is positive) in dur seconds
static func _move_role(dc, dur, loco):
	if abs(dc) < 0.5:
		return "neutral"
	var v = abs(dc) / max(dur, 0.000001)
	if dc > 0.0:
		return "run" if v >= 0.5 * (loco.walk + loco.run) else "walk_fwd"
	return "run_back" if v >= 0.5 * (loco.back + loco.runback) else "walk_back"


# one pacing round trip: stand, walk in by `amp`, stand, walk back. Appends its legs, returns the time it ends.
static func _cycle(legs, t, lo, amp, vp, vb, pause):
	legs.append(_leg(t, pause, lo, lo, "neutral"))
	t += pause
	legs.append(_leg(t, amp / vp, lo, lo + amp, "walk_fwd"))
	t += amp / vp
	legs.append(_leg(t, pause, lo + amp, lo + amp, "neutral"))
	t += pause
	legs.append(_leg(t, amp / vb, lo + amp, lo, "walk_back"))
	return t + amp / vb


# The legs that take the fighters from closing c0 at time t0 to c1 at time t1, exactly on time.
static func _legs(t0, c0, t1, c1, loco, tune, ctx = {}):
	if tune.get("rulebook", true) and loco.has("caps"):     # the gap rulebook (gap_kit.gd); off: the original legs below
		return GapKit.legs(t0, c0, t1, c1, loco, tune, ctx)
	var T = t1 - t0
	if T <= 0.001:
		return [_leg(t0, 0.001, c1, c1, "neutral")]
	var lo = 0.0                                           # the homes: as far apart as they get
	var back_dist = max(c0 - lo, 0.0)
	var min_t = back_dist / loco.runback + max(c1 - lo, 0.0) / loco.run
	if T < max(tune.min_loco_gap, min_t):                  # no room for a round trip: go straight there
		return [_leg(t0, T, c0, c1, _move_role(c1 - c0, T, loco))]
	var legs = []
	var cur_t = t0
	if back_dist > 1.0:                                    # run back after the blow
		var dur = back_dist / loco.runback
		legs.append(_leg(cur_t, dur, c0, lo, _move_role(lo - c0, dur, loco)))
		cur_t += dur
	var t_walk = max(c1 - lo, 0.0) / loco.walk
	var spare = (t1 - cur_t) - t_walk
	if spare < 0.0:                                        # too little time to walk in: run in
		var rest = t1 - cur_t
		legs.append(_leg(cur_t, rest, lo, c1, _move_role(c1 - lo, rest, loco)))
		return legs
	var amp = max(c1 * tune.pace_depth, 0.0)
	var vp = max(loco.walk * tune.pace_speed, 1.0)
	var vb = max(loco.back * tune.pace_speed, 1.0)
	var pause = tune.pace_pause
	if amp >= 20.0:
		var cycle = amp / vp + amp / vb + 2.0 * pause
		var rounds = int(floor(spare / cycle))
		for k in range(rounds):
			cur_t = _cycle(legs, cur_t, lo, amp, vp, vb, pause)
		spare -= rounds * cycle
		var a2 = (spare - 2.0 * pause) * vp * vb / (vp + vb)   # one smaller round trip uses the rest of the time
		if a2 >= 20.0:
			cur_t = _cycle(legs, cur_t, lo, a2, vp, vb, pause)
			spare = 0.0
	if spare > 0.0005:
		legs.append(_leg(cur_t, spare, lo, lo, "neutral"))
		cur_t += spare
	legs.append(_leg(cur_t, t_walk, lo, c1, _move_role(c1 - lo, t_walk, loco)))
	return legs


# after the last move: run back, then pace for ever
static func _eval_open(t0, c0, t, loco, tune, d):
	var lo = 0.0
	var e = max(t - t0, 0.0)
	var back_dist = max(c0 - lo, 0.0)
	var t_ret = back_dist / loco.runback if back_dist > 1.0 else 0.0
	if e < t_ret:
		return _at_leg(_leg(t0, t_ret, c0, lo, _move_role(lo - c0, t_ret, loco)), t0 + e)
	var amp = tune.pace_depth * d * (1.0 - tune.windup_travel)
	if amp < 20.0:
		return {"c": lo, "role": "neutral", "d": 0.0, "win": false}
	var cyc = []
	var period = _cycle(cyc, 0.0, lo, amp, max(loco.walk * tune.pace_speed, 1.0), max(loco.back * tune.pace_speed, 1.0), tune.pace_pause)
	var local = fposmod(e - t_ret, period)
	var out = _eval(cyc, local)
	out["leg"] = 1000000 + int(floor((e - t_ret) / period)) * 8 + int(out["leg"]) % 8      # a different number for every leg, for ever
	return out


static func _smooth(u):
	return 0.5 * u + 0.5 * u * u * (3.0 - 2.0 * u)         # eases the start and the stop of a leg a little


static func _at_leg(leg, t):
	var u = clamp((t - leg.t0) / leg.dur, 0.0, 1.0)
	var s = _smooth(u)
	var dc = leg.c1 - leg.c0
	return {"c": leg.c0 + dc * s, "role": leg.role, "d": abs(dc) * s, "win": false, "u": u, "e": max(t - leg.t0, 0.0),
		"cam": leg.get("cam", {}), "lift": float(leg.get("lift_peak", 0.0)) * 4.0 * u * (1.0 - u), "leg": int(floor(leg.t0 * 10.0))}


static func _eval(legs, t):
	for leg in legs:
		if t < leg.t1:
			return _at_leg(leg, max(t, leg.t0))
	return _at_leg(legs[legs.size() - 1], legs[legs.size() - 1].t1)


# ---- dodging: the player moves away --------------------------------------------------------------------------------
# A dodge always moves the player away from the enemy (and up, for a low attack, when the fighter hops). With the fighter's
# setting "move_anim" the dodge animation plays as well; with "move" the fighter just slides back in its stance. When the
# fighter has no dodge animation for that attack, or only moves, the movement is more pronounced (x1.6) so it still reads.

static func _dodge_slot(pose):
	return str(pose).split("@")[0]


# true when the player should stand in its stance (not play a dodge animation) while dodging
static func dodge_is_move_only(pack, pose):
	return _dodge_slot(pose).begins_with("dodge_") and pack != null and pack.dodge_settings().mode == "move"


# {x: px away from the enemy, y: px up} at `e` seconds into a dodge that lasts `total`; (0, 0) outside a dodge
static func dodge_motion(pack, pose, e, total):
	var slot = _dodge_slot(pose)
	if pack == null or not slot.begins_with("dodge_") or e < 0.0 or total <= 0.0 or e > total:
		return Vector2.ZERO
	var ds = pack.dodge_settings()
	var animated = ds.mode == "move_anim" and (pack.has_role(slot) or pack.textures.has(slot))      # an animation, or the single pose
	var dist = ds.distance * (1.0 if animated else 1.6)
	var hop = 0.0
	if slot == "dodge_down":
		hop = ds.hop
		if hop <= 0.0 and not animated:
			hop = 0.3 * (pack.height if pack.height > 0.0 else 160.0)
	var ramp = min(0.15, total * 0.5)
	var u = clamp(min(e, total - e) / max(ramp, 0.001), 0.0, 1.0)
	var f = u * u * (3.0 - 2.0 * u)
	return Vector2(dist * f, hop * f)


# ---- aerial moves ---------------------------------------------------------------------------------------------

# the move's "air" dictionary {"peak", "land"} (px, already scaled), or null
static func _air_of(a):
	var air = a.mv.get("air", null) if a.has("mv") else null
	return air if typeof(air) == TYPE_DICTIONARY else null


# px above the ground at progress q (0-1) of the wind-up: 0 at the start, `land` at q = 1, the highest point (about `peak`) in between
static func _air_height(air, q):
	return float(air.peak) * 4.0 * q * (1.0 - q) + float(air.land) * q * q


# ---- the leap, tied to the animation (optional: an `air` with "takeoff" and / or "apex") --------------------------------
# Without them the rise is a curve over the TIME of the wind-up (above). With them it follows the startup FRAMES, so the fighter leaves
# the ground on the frame where the jump animation does and is highest on the frame where it hangs in the air:
#   air.takeoff  the startup frame where the feet leave the ground (default 0); on the frames before it the fighter stays down (the crouch)
#   air.apex     the startup frame where it is highest (default: the anticipation frame, the one the wind-up holds, so a delayed strike hovers)
#   air.descend  true: after the strike the fighter comes down across the RECOVERY frames (the landing), instead of staying up through them
# `x` is the position in the startup in frames (2.5 = halfway through frame 2); `n` the number of startup frames; `anti` the anticipation frame.
static func air_uses_frames(air):
	return air.has("takeoff") or air.has("apex")


static func air_height_at_frame(air, x, n, anti):
	var land = float(air.land)
	var peak = max(float(air.peak), land)
	var take = float(air.get("takeoff", 0))
	var apex = float(air.get("apex", anti))
	apex = clamp(apex, take + 0.5, max(float(n) - 0.01, take + 0.5))
	if x <= take:
		return 0.0
	if x < apex:
		var s = (x - take) / (apex - take)
		return peak * (1.0 - (1.0 - s) * (1.0 - s))                 # rises quickly, then eases into the top
	if x >= n:
		return land
	var s2 = (x - apex) / max(float(n) - apex, 0.001)
	return peak + (land - peak) * s2 * s2                          # falls from the top, faster toward the end


# the same for the time based curve (q = 0-1 through the wind-up)
static func air_height_q(air, q):
	return _air_height(air, q)


# after the strike, with air.descend: the height at fraction u (0-1) of the recovery, `land` at the start and 0 on touching down
static func air_descent(air, u):
	var land = float(air.land)
	u = clamp(u, 0.0, 1.0)
	var g = float(air.get("ground_u", 1.0))          # the point of the landing frames where the feet are down
	if u >= g:
		return 0.0
	return land * (1.0 - (u / g) * (u / g))


# the height during the wind-up of entry `a` at time t: the frame based profile when it has one, else the time based curve
static func _air_wind_height(a, air, t, cfg):
	if air_uses_frames(air):
		var n = a.plan.frames.size()
		var x = MoveKit.startup_at(a, t, FightKit.anim_time(a, cfg))[0]
		return air_height_at_frame(air, x, n, int(a.plan.anti))
	return _air_height(air, _approach_q(a, t, cfg))


# at the strike (and a hold), and in the recovery: `land`, or coming down across the landing frames when air.descend is set
static func _air_strike_height(a, air, st, t, cfg):
	if not air.get("descend", false) or st.phase != "strike":
		return float(air.land)
	var e = (t - FightKit.anim_time(a, cfg) - a.chan) / max(float(a.show), 0.001)      # 0-1 through contact + recovery
	var e0 = 0.0
	if a.chan <= 0.0:
		var tc = MoveKit._total(a.mv.contact)
		var tr = MoveKit._total(a.mv.recovery)
		e0 = tc / max(tc + tr, 0.001)                              # the recovery (the landing) starts here
	return air_descent(air, (e - e0) / max(1.0 - e0, 0.001))


# do these two notes belong to the same chain (a "chain" id on both: a combo the author stamped as a chain)?
static func _chained(p, a):
	var ch = str(a.get("chain", ""))
	return ch != "" and ch == str(p.get("chain", ""))


# does the enemy stay at striking range between blow `p` and move `a`? Yes when the next one starts within dense_gap, and always inside a chain.
static func _stays(p, a, cfg, tune):
	return _chained(p, a) or start_of(a, cfg) - end_of(p, cfg) <= tune.dense_gap


# How far the enemy is lifted off the ground at time t (px, up is positive). Pure, like closing().
static func lift(entries, t, cfg, st, tune):
	tune = _tune(entries, t, cfg, tune)
	if not tune.enabled:
		return 0.0
	var cur = 0.0
	if st.i >= 0:
		var a = entries[st.i]
		var air = _air_of(a)
		if air != null:
			if st.phase == "tele":
				cur = _air_wind_height(a, air, t, cfg)
			elif st.phase == "fakeout":
				if air_uses_frames(air):
					cur = air_height_at_frame(air, st.ff, a.plan.frames.size(), int(a.plan.anti))     # the startup played backwards
				else:
					cur = _air_height(air, clamp(1.0 - (t - FightKit.anim_time(a, cfg)) / a.show, 0.0, 1.0))
			elif st.phase == "strike" or st.phase == "channel":
				cur = _air_strike_height(a, air, st, t, cfg)
	var nxt = _first_unfinished(entries, t, cfg)
	var back = 0.0
	var prev = nxt - 1
	if prev >= 0 and not FightKit.is_fake(entries[prev]):
		var pair = _air_of(entries[prev])
		if pair != null and pair.get("descend", false):
			pair = null                                          # it already touched down during its recovery
		if pair != null:
			var done = end_of(entries[prev], cfg)
			if nxt < entries.size() and _stays(entries[prev], entries[nxt], cfg, tune):
				back = float(pair.land)                        # another move is right behind: stay up
			else:
				var u = clamp((t - done) / tune.retreat_time, 0.0, 1.0)
				back = float(pair.land) * (1.0 - u) * (1.0 - u)
	return max(cur, back)


# how far above the ground a MoveKit ghost stands (see ghost_dx)
static func ghost_dy(spec, entries, cfg, tune):
	if not tune.enabled or not spec.has("i") or spec.i < 0 or spec.i >= entries.size():
		return 0.0
	var air = _air_of(entries[spec.i])
	if air == null:
		return 0.0
	if spec.has("t"):
		return _air_wind_height(entries[spec.i], air, spec.t, cfg)
	return float(air.land)


# where a MoveKit ghost (see MoveKit.ghost_specs) stands: how far toward the player. Its "lunge" is the old frame-based
# closing distance (D at a blow, 0 for a move that does not close in). With the planner on, a coming-frame ghost is
# placed from its own moment instead, nothing stands behind the stance, and the enemy covers its share of the distance.
static func ghost_dx(spec, entries, cfg, tune):
	if spec.has("t"):
		tune = _tune(entries, spec.t, cfg, tune)
	if not tune.enabled:
		return spec.lunge
	var d = float(cfg.get("lunge_dist", 0.0))
	if _loco_on(cfg, tune):
		var xl = spec.lunge
		if spec.has("t"):
			xl = plan_at(entries, spec.t, cfg, tune).c
		elif xl <= 0.0:
			xl = d * tune.ranged_station
		return xl * (1.0 - tune.player_share)
	var x = spec.lunge
	if spec.has("t") and x > 0.0 and spec.i >= 0 and spec.i < entries.size():
		x = approach_at(entries[spec.i], spec.t, cfg, tune)
	return max(x, tune.stance * d) * (1.0 - tune.player_share)


# The enemy's lunge as the scheduler has always drawn it (switched off: "enabled": false). Same rules as
# MoveKit.lunge_at, kept here so this file does not depend on MoveKit.
static func legacy_lunge(entries, t, cfg, st):
	var d = float(cfg.get("lunge_dist", 0.0))
	if d <= 0.0:
		return 0.0
	var base = 0.0
	if st.i >= 0 and not FightKit.is_ranged(entries[st.i], cfg):
		if st.phase == "tele" or st.phase == "fakeout":
			var ls = cfg.get("lunge_start", 0.4)
			if st.p > ls:
				var u = clamp((st.p - ls) / (1.0 - ls), 0.0, 1.0)
				base = d * u * u
		elif st.phase == "strike" or st.phase == "channel":
			base = d
	var prev = st.i - 1
	if st.i == -1:
		prev = entries.size() - 1
		for i in range(entries.size()):
			if t < end_of(entries[i], cfg):
				prev = i - 1
				break
	var back = 0.0
	if prev >= 0 and not FightKit.is_fake(entries[prev]) and not FightKit.is_ranged(entries[prev], cfg):
		var u2 = (t - end_of(entries[prev], cfg)) / cfg.get("lunge_return", 0.25)
		if u2 >= 0.0 and u2 < 1.0:
			back = d * (1.0 - u2) * (1.0 - u2)
	return max(base, back)


# ---- hitstop --------------------------------------------------------------------------------------------------------

# Milliseconds to freeze the fighters' pictures when note `idx` has been answered (0: none). The freeze is only
# visual (the song clock and the judging never stop), and it is skipped when the next attack is too close.
static func hitstop_for(entries, idx, tune, was_hit = false):
	var ms = tune.hitstop_hit_ms if was_hit else tune.hitstop_ms
	if ms <= 0 or idx < 0 or idx >= entries.size():
		return 0
	if idx + 1 < entries.size() and float(entries[idx + 1].t) - float(entries[idx].t) < tune.hitstop_min_gap:
		return 0
	return int(ms)

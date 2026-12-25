class_name GapKit
extends Reference
# The gap rulebook: what the fighters do in the time between two blows.
#
# choreo_kit.gd plans WHERE the fighters stand as a list of "legs" (see ChoreoKit.plan_at). For the gap between two blows it used to
# run back, pace to and fro and walk in. This file replaces that with a small rulebook that picks what to do by the LENGTH of the gap
# and by what the fighter can do (its optional roles: taunt, hop_back, dash_in), the way a director blocks a scene:
#
#   chain       gap < gap_chain          straight to the next wind-up (the blows are chained)
#   hold ground gap < gap_short          a quick step to the next start position at a natural pace, then stand
#   reset       gap < gap_mid            back off (a hop if it has one) by an amount that grows with the gap, stand and face off,
#                                        then walk in, or dash in sometimes, arriving exactly when the wind-up starts
#   breather    longer                   back off, then taunt (if it can) and pace in turns, face off, approach
#
# Like everything in ChoreoKit it is a PURE function: the same chart gives the same legs. Every choice between alternatives is made from a
# hash of the chart time, never from a random number generator.
#
# A leg is {"t0", "t1", "dur", "c0", "c1", "role"} plus optional "cam" (a hint for CameraKit: {"kind": "taunt" | "travel"}) and "lift_peak"
# (px the fighter rises during the leg). c is the closing distance in px (more = the fighters are closer). The legs tile [t0, t1]
# exactly and c is continuous: it starts at c0 and ends at c1.
#
# This file must not call ChoreoKit (Godot 3 cannot load two static classes that refer to each other): ChoreoKit calls this.

const LO = 0.0                    # the homes: as far apart as the fighters get


# `loco`: ChoreoKit.make_loco() (speeds in closing px/s, and "caps": which optional roles the fighter has, "taunt_len" seconds).
# `ctx`: {"prev": the entry before the gap or null, "next": the entry after it} (used for choices only, never for timing).
static func legs(t0, c0, t1, c1, loco, tune, ctx = {}):
	var T = t1 - t0
	if T <= 0.001:
		return [_leg(t0, 0.001, c1, c1, "neutral")]
	var caps = loco.get("caps", {})
	if T < tune.gap_chain:
		return [_leg(t0, T, c0, c1, _move_role(c1 - c0, T, loco))]
	var h = _hash(t0)
	var out = []
	if tune.get("director", false):
		caps = {}                                   # move_director.gd does the hops, dashes and taunts
	if T < tune.gap_short:
		out = _hold_ground(t0, c0, t1, c1, loco, tune, caps)
	elif T < tune.gap_mid or tune.get("director", false):
		out = _reset(t0, c0, t1, c1, loco, tune, caps, h, false)
	else:
		out = _reset(t0, c0, t1, c1, loco, tune, caps, h, true)
	return _finish(out, t0, t1, c0, c1)


# ---- the three rules ---------------------------------------------------------------------------------------------------

# a short gap: get to the next start position at a natural pace, then stand there ready
static func _hold_ground(t0, c0, t1, c1, loco, tune, caps):
	var T = t1 - t0
	var dc = c1 - c0
	if abs(dc) < 0.5:
		return [_leg(t0, T, c0, c1, "neutral")]
	var v = _natural_speed(dc, T, loco)
	var dur = min(abs(dc) / v, T)
	var legs = [_leg(t0, dur, c0, c1, _move_role(dc, dur, loco))]
	if T - dur > 0.0005:
		legs.append(_leg(t0 + dur, T - dur, c1, c1, "neutral"))
	return legs


# a medium or a long gap: back off, (breather: taunt and pace), face off, approach
static func _reset(t0, c0, t1, c1, loco, tune, caps, h, breather):
	var T = t1 - t0
	var legs = []
	var vb = loco.runback
	var vf = loco.walk
	# 1. how far to back off: more for a longer gap, never more than the time allows
	var depth = clamp((T - tune.gap_short) / max(tune.gap_mid - tune.gap_short, 0.001), 0.0, 1.0)
	var share = lerp(0.35, tune.reset_depth, depth)
	var room = max(c0 - LO, 0.0)
	var b = room * share
	var dash = caps.get("dash_in", false) and (h % 100) < int(tune.dash_chance * 100.0)
	var hop = caps.get("hop_back", false)
	var v_in = loco.get("dash", loco.run) if dash else vf
	var avail = T - tune.face_off
	var net = c1 - c0                                         # + = the next position is closer than where the blow ended
	var denom = 1.0 / vb + 1.0 / v_in
	# time: back off b (b / vb) + the way in ((net + b) / v_in) + the face off must fit in T
	var b_min = max(-net, 0.0)                                # at least as far back as the next start position
	var b_max = (avail - net / v_in) / denom
	if avail <= 0.0 or b_max < b_min:
		return _hold_ground(t0, c0, t1, c1, loco, tune, caps)
	b = clamp(b, b_min, b_max)
	if b < 4.0:
		return _hold_ground(t0, c0, t1, c1, loco, tune, caps)
	var c_back = c0 - b
	var f = c1 - c_back                                       # the way in, from the back position
	if f < 0.0:                                               # the back position is already past the next one: just go there
		return _hold_ground(t0, c0, t1, c1, loco, tune, caps)
	var t = t0
	# back off
	var use_hop = hop and b >= 30.0
	var vb_use = loco.get("hop", vb) if use_hop else vb
	var tb = b / vb_use
	var back = _leg(t, tb, c0, c_back, "hop_back" if use_hop else _move_role(-b, tb, loco))
	if use_hop:
		back["cam"] = {"kind": "travel"}
		if tune.hop_lift > 0.0:
			back["lift_peak"] = tune.hop_lift
	legs.append(back)
	t += tb
	# the way in takes f / v_in; whatever is left over is spent standing back there (a breather) before it
	var t_in = f / v_in
	var spare = (t1 - t) - t_in
	if spare < 0.0:
		return _hold_ground(t0, c0, t1, c1, loco, tune, caps)
	if breather:
		spare = _fill(legs, t, c_back, spare, f, loco, tune, caps, h)
		t = legs[legs.size() - 1].t1
	if spare > 0.0005:
		legs.append(_leg(t, spare, c_back, c_back, "neutral"))
		t += spare
	var role_in = "dash_in" if dash else _move_role(f, t_in, loco)
	var inn = _leg(t, t_in, c_back, c1, role_in)
	if dash:
		inn["cam"] = {"kind": "travel"}
	legs.append(inn)
	return legs


# Fills `spare` seconds standing at `c` with taunts and pacing in turns (`way_in` = the distance still to cover afterwards, which a
# pacing step must stay inside). Returns the time left over (to stand still).
static func _fill(legs, t, c, spare, way_in, loco, tune, caps, h):
	var taunt_len = float(caps.get("taunt_len", 0.0))
	var can_taunt = caps.get("taunt", false) and taunt_len > 0.05
	var since = tune.taunt_every                              # time since the last taunt: the first chance is taken at once
	var k = 0
	var pause = tune.taunt_pause
	var cursor = t
	if legs.size() > 0:
		cursor = legs[legs.size() - 1].t1
	while spare > 0.3:
		if can_taunt and since >= tune.taunt_every and spare >= taunt_len + 2.0 * pause:
			if pause > 0.0005:
				legs.append(_leg(cursor, pause, c, c, "neutral"))
				cursor += pause
				spare -= pause
			var tl = _leg(cursor, taunt_len, c, c, "taunt")
			tl["cam"] = {"kind": "taunt"}
			legs.append(tl)
			cursor += taunt_len
			spare -= taunt_len
			if pause > 0.0005:
				legs.append(_leg(cursor, pause, c, c, "neutral"))
				cursor += pause
				spare -= pause
			since = 0.0
		else:
			# one pacing round trip toward the opponent and back, as long as it fits. Every round differs (how far, how long it stands at each
			# end) and a beat of stillness follows it, so a long gap does not read as the same loop over and over.
			var amp = loco.walk * 0.4 * tune.pace_depth * (0.8 + 0.2 * float((h >> (3 + k)) % 3))
			amp = clamp(amp, 0.0, max(way_in * 0.8, 0.0))
			var pz = tune.pace_pause * (1.0 + float((h >> (5 + k)) % 3))
			var vp = max(loco.walk * tune.pace_speed, 1.0)
			var vb = max(loco.back * tune.pace_speed, 1.0)
			var cyc = amp / vp + amp / vb + 2.0 * pz
			if spare - cyc < 0.0:
				amp = (spare - 2.0 * pz) * vp * vb / (vp + vb)
				cyc = spare
			if amp < 12.0:
				break
			cursor = _cycle(legs, cursor, c, amp, vp, vb, pz)
			spare -= cyc
			since += cyc
			var beat = 0.3 + 0.3 * float((h >> (7 + k)) % 4)
			if spare > beat + 0.3:
				legs.append(_leg(cursor, beat, c, c, "neutral"))
				cursor += beat
				spare -= beat
				since += beat
		k += 1
		if k > 64:                                             # safety: a gap of minutes never loops for ever
			break
	return max(spare, 0.0)


# ---- helpers -----------------------------------------------------------------------------------------------------------

static func _leg(t0, dur, c0, c1, role):
	return {"t0": t0, "t1": t0 + dur, "dur": max(dur, 0.000001), "c0": c0, "c1": c1, "role": role}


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


# the role of a leg that moves dc (signed, closing is positive) in dur seconds
static func _move_role(dc, dur, loco):
	if abs(dc) < 0.5:
		return "neutral"
	var v = abs(dc) / max(dur, 0.000001)
	if dc > 0.0:
		return "run" if v >= 0.5 * (loco.walk + loco.run) else "walk_fwd"
	return "run_back" if v >= 0.5 * (loco.back + loco.runback) else "walk_back"


# the speed a straight move of dc px should use when it has T seconds: a walk if that is quick enough, else a run
static func _natural_speed(dc, T, loco):
	var walk = loco.walk if dc > 0.0 else loco.back
	var run = loco.run if dc > 0.0 else loco.runback
	if abs(dc) / walk <= T * 0.7:
		return walk
	return run


# a stable pseudo-random number from a time: the same chart always makes the same choices
static func _hash(t):
	var s = int(round(float(t) * 1000.0)) + 7919
	s = (s * 2654435761) % 4294967296
	s = ((s >> 13) ^ s) % 4294967296
	return int(abs(s))


# makes the legs tile [t0, t1] exactly and end at c1 (rounding must never leave a hole)
static func _finish(legs, t0, t1, c0, c1):
	if legs.empty():
		return [_leg(t0, max(t1 - t0, 0.001), c1, c1, "neutral")]
	var last = legs[legs.size() - 1]
	last["t1"] = t1
	last["dur"] = max(t1 - last.t0, 0.000001)
	last["c1"] = c1
	return legs

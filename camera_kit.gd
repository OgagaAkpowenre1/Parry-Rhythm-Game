class_name CameraKit
extends Reference
# The virtual camera: how the fight is framed at any moment.
#
# Cinematic feel comes mostly from the camera, not from the footwork: a slow push-in while an attack winds up, a punch of zoom
# and a shake on contact, a held tight shot through a hold note, a pull back after the blow, a close-up on a taunt.
# This file is the camera as a PURE FUNCTION of (chart, time), like MoveKit and ChoreoKit, so the real fight, the editor preview and
# scrubbing agree.
#
#   shot_at(entries, t, cfg, tune, mo)   -> {"zoom" (1 = the whole stage), "bias" (0 = look at the player, 1 = at the enemy),
#                                            "rise" (how high to look, in fighter heights above the feet), "shake" (px)}
#   view(shot, player_pos, enemy_pos, fighter_h, bounds, tune) -> {"center": Vector2, "zoom": float}
#
# The camera never leaves `bounds` (the stage / the screen): at zoom 1 it is exactly the original static frame, and it can only push IN.
# So switching the camera on changes nothing until something happens, and it can never show what is outside the stage.
#
# `entries` is MoveKit.prepare(...) output, `cfg` the same dictionary MoveKit uses, `mo` is ChoreoKit.motion(...) of the moment (the
# camera reads the leg's "cam" hint and progress "u" from it: a taunt = close-up on the enemy, a hop / dash = pull out). Pass {} without.
# Tunables: default_tune(), overridden by an optional user://camera.json (same rules as user://choreo.json).
#
# Dependencies go one way: CameraKit -> ChoreoKit, MoveKit, FightKit. None of them calls CameraKit.

const TUNE_FILE = "user://camera.json"


static func default_tune():
	return {
		"enabled": true,
		"max_zoom": 1.5,          # never push in further than this (1.5 = the screen shows two thirds of the stage)
		"push": 0.10,             # zoom added over a wind-up (eased), toward the enemy
		"lead": 0.12,             # the push starts this many seconds before the wind-up does
		"min_push": 0.45,         # but never later than this many seconds before the strike (instant attacks have almost no wind-up)
		"punch": 0.07,            # extra zoom on contact, decaying
		"punch_decay": 0.16,      # seconds the punch takes to fade (time constant)
		"snap": 0.02,             # a tiny pull back in the 80 ms before contact, so the punch reads
		"shake_px": 7.0,          # px of shake on contact, along the attack's axis (side: sideways, up / down: vertical)
		"shake_hz": 34.0,
		"hold_shake": 2.5,        # px of steady shake through a hold note
		"delay_shake": 1.5,       # px of tremble while a delayed strike waits
		"release": 0.5,           # seconds to ease back to the wide shot after a blow
		"keep_gap": 0.6,          # the next wind-up starts within this many seconds of this blow's end: stay mostly pushed in
		"tension": 0.05,          # extra zoom in a dense passage (relaxes in a sparse one)
		"tension_window": 1.6,    # seconds either side that count as the passage
		"focus_bias": 0.25,       # how far toward the enemy the camera looks at full push (0 = the middle of the two)
		"rise": 0.5,              # where it looks vertically: this many fighter heights above their feet (0.5 = the chest)
		"focus_ramp": 0.06,       # the look-at point fades in over this much zoom (so the first bit of zoom never jumps)
		"taunt_zoom": 0.18,       # close-up on a taunt
		"hop_pull": 0.6,          # while a fighter hops back or dashes, the push / tension is reduced by this share
		"kick_zoom": 0.03,        # (the fight only) extra zoom per unit of "kick" (a hit or a connected parry), decaying
		"kick_px": 6.0,           # and extra shake
	}


static func load_tune():
	var f = File.new()
	if not f.file_exists(TUNE_FILE):
		return default_tune()
	if f.open(TUNE_FILE, File.READ) != OK:
		push_warning("CameraKit: cannot read %s: using the defaults" % TUNE_FILE)
		return default_tune()
	var text = f.get_as_text()
	f.close()
	return parse_tune(text)


# `text` is JSON: {"punch": 0.1, ...}. Unknown keys are ignored, a wrong type or out of range value is pulled back into range,
# bad JSON gives the defaults. Never fails.
static func parse_tune(text):
	var tune = default_tune()
	var r = JSON.parse(text)
	if r.error != OK or typeof(r.result) != TYPE_DICTIONARY:
		push_warning("CameraKit: the tunables are not a JSON object: using the defaults")
		return tune
	for k in r.result:
		if not tune.has(k):
			push_warning("CameraKit: unknown tunable '%s' ignored" % str(k))
			continue
		var v = r.result[k]
		if typeof(tune[k]) == TYPE_BOOL:
			if typeof(v) == TYPE_BOOL:
				tune[k] = v
		elif typeof(v) == TYPE_REAL or typeof(v) == TYPE_INT:
			tune[k] = float(v)
	return sanitize(tune)


static func sanitize(t):
	t.max_zoom = clamp(float(t.max_zoom), 1.0, 3.0)
	t.push = clamp(float(t.push), 0.0, 1.0)
	t.lead = clamp(float(t.lead), 0.0, 2.0)
	t.min_push = clamp(float(t.min_push), 0.0, 3.0)
	t.punch = clamp(float(t.punch), 0.0, 1.0)
	t.punch_decay = clamp(float(t.punch_decay), 0.02, 2.0)
	t.snap = clamp(float(t.snap), 0.0, 0.3)
	t.shake_px = clamp(float(t.shake_px), 0.0, 60.0)
	t.shake_hz = clamp(float(t.shake_hz), 1.0, 120.0)
	t.hold_shake = clamp(float(t.hold_shake), 0.0, 30.0)
	t.delay_shake = clamp(float(t.delay_shake), 0.0, 30.0)
	t.release = clamp(float(t.release), 0.05, 5.0)
	t.keep_gap = clamp(float(t.keep_gap), 0.0, 5.0)
	t.tension = clamp(float(t.tension), 0.0, 0.5)
	t.tension_window = clamp(float(t.tension_window), 0.2, 10.0)
	t.focus_bias = clamp(float(t.focus_bias), -0.5, 0.5)
	t.rise = clamp(float(t.rise), 0.0, 2.0)
	t.focus_ramp = clamp(float(t.focus_ramp), 0.005, 1.0)
	t.taunt_zoom = clamp(float(t.taunt_zoom), 0.0, 1.0)
	t.hop_pull = clamp(float(t.hop_pull), 0.0, 1.0)
	t.kick_zoom = clamp(float(t.kick_zoom), 0.0, 0.5)
	t.kick_px = clamp(float(t.kick_px), 0.0, 60.0)
	return t


# the camera at rest: the whole stage
static func rest():
	return {"zoom": 1.0, "bias": 0.5, "rise": 0.5, "shake": Vector2.ZERO}


static func _ease(q):
	q = clamp(q, 0.0, 1.0)
	return q * q * (3.0 - 2.0 * q)


# ---- the shot at a moment ----------------------------------------------------------------------------------------

static func shot_at(entries, t, cfg, tune, mo = {}):
	var shot = rest()
	if not tune.enabled:
		return shot
	var base_tune = tune                    # each note's phrase style (phrase_kit.gd) is laid over this while its part of the shot is worked out
	var base = 0.0              # tension + push (a hop or dash pulls these back out)
	var impact = 0.0            # snap and punch (never reduced)
	var extra = 0.0             # a taunt's close-up
	var level = 0.0             # 0-1: how far the push has got (also steers the look-at point)
	var shake = Vector2.ZERO
	var tension = 0.0
	var n = entries.size() if entries != null else 0
	var near_d = 1.0e9
	var near_style = "duel"
	for i in range(n):
		var a = entries[i]
		var tc = float(a.t)
		if tc < t - 8.0:
			continue
		if tc > t + 8.0:
			break                                              # sorted by time: nothing later is near
		var sty = str(a.get("style", "duel"))
		tune = PhraseKit.camera_for(base_tune, sty, cfg)
		if tune.has("_style"):
			sanitize(tune)
		if abs(tc - t) < near_d:
			near_d = abs(tc - t)
			near_style = sty
		# tension: how crowded the moments around t are (smooth, so the zoom never steps)
		var dist = abs(tc - t) / tune.tension_window
		if dist < 1.0:
			tension += 1.0 - _ease(dist)

		var fake = FightKit.is_fake(a)
		var kind = FightKit.kind_of(a)
		var ta = FightKit.anim_time(a, cfg)                    # the strike pose / the shot leaves
		var ts = min(ChoreoKit.start_of(a, cfg), ta - tune.min_push) - tune.lead        # where the push begins
		var chan = float(a.get("chan", 0.0))
		var te = ta + chan                                     # the end of a hold / channel
		var peak = 0.5 if fake else 1.0

		# the push: eased in over the wind-up, held through the strike and a hold, then released
		var lvl = 0.0
		if t >= ts and t < ta:
			var e = _ease((t - ts) / max(ta - ts, 0.001))
			if float(a.get("delay_chart", a.get("delay", 0.0))) > 0.0:
				e = pow(e, 0.6)                                # a delayed strike creeps in sooner and then lingers
			lvl = e * peak
		elif fake and t >= ta:
			lvl = peak * (1.0 - _ease((t - ta) / max(float(a.get("show", 0.3)), 0.05)))   # the bluff: it pulls back, so does the camera
		elif not fake and t >= ta and t < te:
			lvl = peak
		elif not fake and t >= te:
			var floor_ = 0.0
			if i + 1 < n:
				var nx = entries[i + 1]
				if ChoreoKit.start_of(nx, cfg) - te <= tune.keep_gap and t < FightKit.anim_time(nx, cfg):
					floor_ = 0.5 if FightKit.is_fake(nx) else 0.75   # another blow is right behind: stay mostly pushed in
			var u = clamp((t - te) / tune.release, 0.0, 1.0)
			lvl = floor_ + (1.0 - floor_) * (1.0 - u) * (1.0 - u)
		level = max(level, lvl)

		# contact: a tiny pull back, then a punch that fades, and a shake along the attack's axis
		var dt = t - tc
		if dt > -0.1 and dt < 4.0 * tune.punch_decay + 0.5:
			var ks = 1.0
			if fake:
				ks = 0.0
			elif kind == "dodge":
				ks = 0.6                                       # a dodge is a whoosh, not a clash
			elif chan > 0.0:
				ks = 0.7
			elif float(a.get("delay_chart", a.get("delay", 0.0))) > 0.0:
				ks = 1.25                                      # the long wait pays off
			if dt < 0.0:
				if dt > -0.08:
					impact -= tune.snap * ks * sin(PI * (dt + 0.08) / 0.08)
			else:
				impact += tune.punch * ks * smoothstep(0.0, 0.03, dt) * exp(-dt / tune.punch_decay)
				var amp = tune.shake_px * ks * smoothstep(0.0, 0.01, dt) * exp(-dt / (tune.punch_decay * 1.4))
				shake += _axis(a) * amp * sin(TAU * tune.shake_hz * dt)

		# a hold note: a steady, low shake for as long as it lasts
		var hold = FightKit.hold_len(a)
		if hold > 0.0 and t >= tc and t < tc + hold:
			shake += _axis(a) * tune.hold_shake * smoothstep(0.0, 0.1, t - tc) * sin(TAU * tune.shake_hz * 0.6 * t)

		# a delayed strike trembles while it waits
		if float(a.get("delay", 0.0)) > 0.0 and tune.delay_shake > 0.0:
			var dw = MoveKit.delay_window(a, cfg)
			if t >= dw[0] and t < dw[1]:
				shake += Vector2(sin(TAU * tune.shake_hz * t), cos(TAU * tune.shake_hz * 1.3 * t)) * tune.delay_shake

	tune = PhraseKit.camera_for(base_tune, near_style, cfg)    # the shot as a whole follows the phrase of the nearest note
	if tune.has("_style"):
		sanitize(tune)
	base += tune.tension * clamp(tension / 3.0, 0.0, 1.0)
	base += tune.push * level
	var bias_add = tune.focus_bias * level
	var rise_add = 0.0

	# what the fighters are doing between blows (ChoreoKit's legs may carry a camera hint)
	var cam = mo.get("cam", {}) if typeof(mo) == TYPE_DICTIONARY else {}
	if typeof(cam) == TYPE_DICTIONARY and not cam.empty():
		var u2 = float(mo.get("u", 0.0))
		var env = smoothstep(0.0, 0.25, u2) * (1.0 - smoothstep(0.75, 1.0, u2))
		match str(cam.get("kind", "")):
			"taunt":
				extra += tune.taunt_zoom * env
				bias_add += 0.35 * env                         # on the enemy's face
				rise_add += 0.25 * env
			"travel":
				base *= 1.0 - tune.hop_pull * env

	shot.zoom = clamp(1.0 + base + impact + extra, 1.0, tune.max_zoom)
	shot.bias = clamp(0.5 + bias_add, 0.0, 1.0)
	shot.rise = tune.rise + rise_add
	shot.shake = shake
	return shot


# the axis a blow shakes the screen along: sideways for a side attack, up and down for the others
static func _axis(a):
	if str(a.get("dir", "side")) == "side":
		return Vector2(1.0, 0.25)
	return Vector2(0.25, 1.0)


# a hit or a connected parry (the fight tells the camera): extra zoom and shake, `kick` 1 = full, decaying on the caller's side
static func add_kick(shot, kick, t, tune):
	if kick <= 0.001:
		return shot
	shot.zoom = clamp(shot.zoom + tune.kick_zoom * kick, 1.0, tune.max_zoom)
	shot.shake += Vector2(sin(t * 91.0), cos(t * 77.0)) * tune.kick_px * kick
	return shot


# ---- from a shot to a view -----------------------------------------------------------------------------------------

# Where the camera looks and how far in, for fighters standing at `p_pos` and `e_pos` (their feet), `fighter_h` px tall, inside `bounds`.
# At zoom 1 it is the middle of the bounds; as it pushes in the look-at point fades in, so nothing jumps.
static func view(shot, p_pos, e_pos, fighter_h, bounds, tune):
	var c0 = bounds.position + bounds.size * 0.5
	var zoom = max(float(shot.zoom), 1.0)
	var h = fighter_h if fighter_h > 0.0 else 160.0
	var k = smoothstep(0.0, tune.focus_ramp, zoom - 1.0)
	var mid = p_pos.linear_interpolate(e_pos, shot.bias)
	var focus = Vector2(mid.x, mid.y - h * shot.rise)
	var center = c0.linear_interpolate(focus, k) + shot.shake
	var half = bounds.size / (2.0 * zoom)
	center.x = clamp(center.x, bounds.position.x + half.x, bounds.position.x + bounds.size.x - half.x)
	center.y = clamp(center.y, bounds.position.y + half.y, bounds.position.y + bounds.size.y - half.y)
	return {"center": center, "zoom": zoom}


# puts a Camera2D where `view` says (Camera2D's zoom works the other way round: (0.5, 0.5) zooms IN twice, so it is 1 / zoom)
static func apply_to_camera2d(cam, v):
	cam.position = v.center
	cam.zoom = Vector2(1.0 / v.zoom, 1.0 / v.zoom)

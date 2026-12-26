class_name AudioCues
extends Reference
# The audio cue layer. It turns a chart into ONE audio buffer (the "cue track") with every cue
# placed at its exact sample, to be played alongside the song with the same start position.
# Because it is a single buffer on the audio timeline, cues can never jitter against the music.
#
#   var baker = AudioCues.new()                       # keep it: it caches the synthesized sounds
#   player.stream = baker.bake(entries, cfg, song_length)
#   player.play(position)                             # same position as the music, same frame
#
# `entries` is the chart AFTER MoveKit.prepare (it needs the laid-out delays). Cue times are
# chart times, which are positions on the music's own timeline (the same axis calibration.gd
# measured), so your saved calibration offset already applies. Nothing needs shifting.
#
# WHAT EACH SOUND TELLS YOU. The rule is that you can always tell what is coming by ear:
#   when       two lead-in ticks, 0.5 s and 0.25 s before contact, then the contact sound on the
#              beat you respond to. In a quick run (notes closer than RUN_GAP) only the first note
#              gets the ticks, so one note's count-in never mixes with the last one's sound. Always counted from the real contact time, so a delayed
#              strike never fools the ear.
#   direction  pitch: up high, side middle, down low
#   kind       sound: either = soft wooden tick, parry-only = metallic ping, dodge-only = airy
#              whoosh (the same split as the ringed diamond / red X you see)
#   feint      the same sound as the attack it imitates but wobbling (vibrato / flutter): the
#              ear's version of the flickering ghost
#   delay      a quiet rattle while the enemy waits
#   hold       a sustained sound for the whole hold: a steady hum for a ranged beam, pulsing at
#              the barrage rate for a melee enemy. It glides up a fifth over the last stretch
#              ("let go soon") and a bright tick marks the release.

const RATE = 22050                         # mono, 16-bit
const LEAD_OFFSETS = [0.5, 0.25]           # seconds before contact
const RUN_GAP = 0.7                        # a note this soon after the last one gets no count-in
const PITCH = {"up": 880.0, "side": 660.0, "down": 495.0}

const LEVEL_LEAD = 0.45
const LEVEL_CONTACT = 0.8
const LEVEL_RELEASE = 0.7
const LEVEL_HOLD = 0.4
const LEVEL_RATTLE = 0.22

var _cache = {}                            # synthesized sounds, reused between bakes
var _zeros = PoolByteArray()
var _track = PoolByteArray()               # (pool arrays are passed BY VALUE, so helpers use this)


func _init():
	_zeros.resize(8192)
	for i in range(8192):
		_zeros[i] = 0


# ---- baking ------------------------------------------------------------------------------

func bake(entries, cfg, song_length):
	var events = []
	var count_in = cfg.get("count_in", true)          # the two lead-in ticks
	var beats = cfg.get("beat_sounds", true)          # the sounds on the beat, holds and delays
	var flurry = cfg.get("flurry_hz", 7.0)
	var last_end = -100.0
	for a in entries:
		var d = a.dir
		var kind = FightKit.kind_of(a)
		var fake = FightKit.is_fake(a)
		var length = FightKit.hold_len(a)

		if count_in and a.t - last_end >= RUN_GAP:
			for off in LEAD_OFFSETS:
				_add(events, a.t - off, _voice(d, kind, fake, "lead"))
		last_end = a.t + length
		if not beats:
			continue
		if length > 0.0:
			_add(events, a.t, _hold_tone(d, kind, length, cfg.ranged, flurry))
			_add(events, a.t + length, _voice(d, kind, false, "release"))
		else:
			_add(events, a.t, _voice(d, kind, fake, "contact"))
		if a.get("delay", 0.0) > 0.0:
			var dt = MoveKit.delay_window(a, cfg)
			_add(events, dt[0], _rattle(a.delay))

	events.sort_custom(self, "_by_time")

	_track = PoolByteArray()
	for ev in events:
		var start = int(round(ev.t * RATE)) * 2
		if start >= _track.size():
			_append_zeros(start - _track.size())
			_track.append_array(ev.pcm)
		else:
			_mix(start, ev.pcm)                    # overlapping cues are summed
	var total = int((song_length + 1.0) * RATE) * 2
	if _track.size() < total:
		_append_zeros(total - _track.size())

	var s = AudioStreamSample.new()
	s.format = AudioStreamSample.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = _track
	return s


func _add(events, t, pcm):
	if t >= 0.0:
		events.append({"t": t, "pcm": pcm})


func _by_time(a, b):
	return a.t < b.t


func _append_zeros(n):
	while n > 0:
		var k = int(min(n, _zeros.size()))
		_track.append_array(_zeros.subarray(0, k - 1))
		n -= k


# add a sound on top of what is already in the track from `start` (a byte offset) onward
func _mix(start, pcm):
	var n = pcm.size()
	var track_end = _track.size()
	var overlap_end = int(min(start + n, track_end))
	var i = start
	var j = 0
	while i < overlap_end:
		var a = _track[i] | (_track[i + 1] << 8)
		if a >= 32768:
			a -= 65536
		var b = pcm[j] | (pcm[j + 1] << 8)
		if b >= 32768:
			b -= 65536
		var m = int(clamp(a + b, -32768, 32767))
		if m < 0:
			m += 65536
		_track[i] = m & 255
		_track[i + 1] = (m >> 8) & 255
		i += 2
		j += 2
	if start + n > track_end:
		_track.append_array(pcm.subarray(j, n - 1))


# ---- the sounds ------------------------------------------------------------------------------
# Each is synthesized once (per direction / kind / role) and cached. Every function writes its
# own samples inline: pool arrays are passed by value, so a helper could not fill them in.

# a short cue. role: "lead" (the counting ticks), "contact" (the beat you respond on),
# "release" (the end of a hold: brighter, a fifth higher)
func _voice(dir, kind, fake, role):
	var key = "v|%s|%s|%s|%s" % [dir, kind, str(fake), role]
	if _cache.has(key):
		return _cache[key]
	var f0 = PITCH[dir]
	var level = LEVEL_LEAD
	var dur = 0.10
	if role == "contact":
		level = LEVEL_CONTACT
		dur = 0.16
	elif role == "release":
		level = LEVEL_RELEASE
		f0 *= 1.5
		dur = 0.14
	if fake:
		level *= 0.8
	var n = int(dur * RATE)
	var out = PoolByteArray()
	out.resize(n * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(key)                           # the same noise every time
	var phase = 0.0
	var lp = 0.0
	for i in range(n):
		var t = float(i) / RATE
		var u = float(i) / n
		var f = f0
		if fake:
			f = f0 * (1.0 + 0.06 * sin(TAU * 12.0 * t))      # wobbling: this one is a bluff
		phase += TAU * f / RATE
		var v = 0.0
		if kind == "dodge":
			var k = 1.0 - exp(-TAU * (f0 * 2.5) / RATE)       # airy: lowpassed noise
			lp += k * (rng.randf_range(-1.0, 1.0) - lp)
			v = lp * 1.2 * pow(sin(PI * u), 1.3)
			if fake:
				v *= 0.6 + 0.4 * sin(TAU * 18.0 * t)
		elif kind == "parry":                                  # metallic: inharmonic partials
			v = (sin(phase) + 0.7 * sin(phase * 1.51) + 0.5 * sin(phase * 2.14)
				+ 0.3 * sin(phase * 2.83)) * exp(-t * 32.0) * 0.45
		else:                                                  # soft wooden tick
			v = (sin(phase) * exp(-t * 55.0) + 0.35 * sin(phase * 2.0) * exp(-t * 80.0)) * 0.9
		var s = int(clamp(v * level, -1.0, 1.0) * 32767.0)
		if s < 0:
			s += 65536
		out[i * 2] = s & 255
		out[i * 2 + 1] = (s >> 8) & 255
	_cache[key] = out
	return out


# the sustained sound of a hold note (see the header for what it means)
func _hold_tone(dir, kind, length, ranged, flurry):
	var L = max(0.1, stepify(length, 0.1))           # holds of similar length share one sound
	var key = "h|%s|%s|%s|%.2f" % [dir, kind, str(ranged), L]
	if _cache.has(key):
		return _cache[key]
	var f0 = PITCH[dir]
	var n = int(L * RATE)
	var out = PoolByteArray()
	out.resize(n * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(key)
	var sweep = min(0.4, L * 0.5)                   # the last stretch glides up: "let go soon"
	var phase = 0.0
	var lp = 0.0
	for i in range(n):
		var t = float(i) / RATE
		var left = L - t
		var glide = 0.0
		if left < sweep:
			glide = 1.0 - left / sweep
		var f = f0 * (1.0 + 0.5 * glide)                      # up a fifth by the end
		phase += TAU * f / RATE
		var env = min(1.0, t / 0.02) * (1.0 + 0.35 * glide)    # quick attack, swells at the end
		if left < 0.01:
			env *= left / 0.01                                 # no click at the cut-off
		var pulse = 0.9 + 0.1 * sin(TAU * 5.0 * t)            # a ranged beam: a steady hum
		if not ranged:                                         # a melee barrage: pulses with the hits
			pulse = 0.55 + 0.45 * pow(0.5 + 0.5 * sin(TAU * flurry * t), 2.0)
		var v = 0.0
		if kind == "dodge":
			var k = 1.0 - exp(-TAU * (f * 2.0) / RATE)
			lp += k * (rng.randf_range(-1.0, 1.0) - lp)
			v = lp * 1.4
		elif kind == "parry":
			v = (sin(phase) + 0.5 * sin(phase * 2.76)) * 0.5
		else:
			v = (sin(phase) + 0.25 * sin(phase * 2.0)) * 0.8
		var s = int(clamp(v * env * pulse * LEVEL_HOLD, -1.0, 1.0) * 32767.0)
		if s < 0:
			s += 65536
		out[i * 2] = s & 255
		out[i * 2 + 1] = (s >> 8) & 255
	_cache[key] = out
	return out


# the quiet rattle while a delayed strike waits
func _rattle(length):
	var L = max(0.05, stepify(length, 0.05))
	var key = "r|%.2f" % L
	if _cache.has(key):
		return _cache[key]
	var n = int(L * RATE)
	var out = PoolByteArray()
	out.resize(n * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(key)
	for i in range(n):
		var t = float(i) / RATE
		var burst = pow(0.5 + 0.5 * sin(TAU * 26.0 * t), 3.0)
		var fade = min(1.0, min(t / 0.02, (L - t) / 0.02))
		var v = rng.randf_range(-1.0, 1.0) * burst * fade * LEVEL_RATTLE
		var s = int(clamp(v, -1.0, 1.0) * 32767.0)
		if s < 0:
			s += 65536
		out[i * 2] = s & 255
		out[i * 2 + 1] = (s >> 8) & 255
	_cache[key] = out
	return out

extends Reference
# Attack effects (hit sparks, blasts): pictures that appear when a fighter SHOWS a given frame of an attack, at a chosen spot.
# A move carries mv.effects = [{anim, at, x, y, size, speed, opacity, loops, behind, follow, anchor, canvas}], mv.frame_no
# {frame id: action frame number} and mv.loop_from. Used by the fight and by the preview.

var live = []          # effects on screen
var seen = {}          # who -> [attack key, last action frame shown]
var pool = []
var parent = null
var _last_t = -1.0e9


func _init(p_parent):
	parent = p_parent


# `who` is showing frame `fid` of move `mv`; `key` names this particular attack
func trigger(who, mv, fid, key, sprite, pack, face, t):
	if not mv.has("effects") or not mv.get("frame_no", {}).has(fid):
		return
	var cur = int(mv.frame_no[fid])
	var st = seen.get(who, null)
	if st == null or st[0] != key:
		st = [key, -1]
		seen[who] = st
	var last = st[1]
	var due = []
	for fx in mv.effects:
		var at = int(fx.at)
		# reached (or passed, when frames are skipped), and again each time a hold's loop comes round to it
		if (last < at and cur >= at) or (cur < last and cur >= at and at >= int(mv.get("loop_from", 0))):
			due.append(fx)
	# several frames skipped at once (a strike that starts late in the animation): keep their spacing, one after another
	var times = mv.get("frame_t", [])
	var first = 1.0e9
	for fx in due:
		if int(fx.at) < times.size():
			first = min(first, float(times[int(fx.at)]))
	for fx in due:
		var wait = float(fx.get("delay", 0.0))
		if int(fx.at) < times.size() and first < 1.0e9:
			wait += float(times[int(fx.at)]) - first
		live.append({"t0": t + wait, "fx": fx, "pack": pack, "face": face, "sprite": sprite, "pos": sprite.position})
	st[1] = cur


func clear():
	live = []
	seen = {}
	for s in pool:
		s.visible = false


func update(t):
	if t < _last_t - 0.05:          # the clock went back (preview looping, a new fight)
		clear()
	_last_t = t
	var used = 0
	var keep = []
	for item in live:
		var fx = item.fx
		var pack = item.pack
		if t < item.t0:
			keep.append(item)
			continue
		var e = (t - item.t0) * max(float(fx.get("speed", 1.0)), 0.05)
		var length = pack.anim_length(fx.anim)
		if length <= 0.0 or e >= length * max(int(fx.get("loops", 1)), 1) - 0.0001:
			continue
		keep.append(item)
		var frame = pack.anim_frame(fx.anim, fmod(e, length))
		if not pack.textures.has(frame):
			continue
		if used >= pool.size():
			var fresh = Sprite.new()
			fresh.centered = false
			parent.add_child(fresh)
			pool.append(fresh)
		var s = pool[used]
		used += 1
		var flip = pack.wants_flip(item.face)
		var forward = 1.0 if item.face == "right" else -1.0
		var base = item.sprite.position if fx.get("follow", false) else item.pos
		var size = clamp(float(fx.get("size", 1.0)), 0.05, 10.0)
		s.texture = pack.textures[frame]
		s.flip_h = flip
		s.position = base + Vector2(float(fx.x) * forward, float(fx.y))
		s.offset = Vector2(-(float(fx.canvas[0]) - float(fx.anchor[0])) if flip else -float(fx.anchor[0]), -float(fx.anchor[1]))
		s.scale = Vector2(size, size)
		s.rotation = deg2rad(float(fx.get("angle", 0.0)) + float(fx.get("spin", 0.0)) * (t - item.t0)) * (-1.0 if flip else 1.0)
		s.modulate = Color(1, 1, 1, clamp(float(fx.get("opacity", 1.0)), 0.0, 1.0))
		s.z_index = -1 if fx.get("behind", false) else 6
		s.visible = true
	live = keep
	for i in range(used, pool.size()):
		pool[i].visible = false

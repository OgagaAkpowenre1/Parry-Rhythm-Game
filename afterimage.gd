extends Node2D
# Afterimages behind a fast-moving fighter: a few faded copies of the sprite that fade out quickly, so a lunge or a dash leaves a
# short trail instead of just appearing at its destination. Purely visual and cheap: a small pool of Sprites is reused, nothing
# is created while the fight runs. One trail per fighter, added to the fighter's parent just BEHIND its sprite.
#
#   var trail = load("res://afterimage.gd").new()
#   parent.add_child(trail); parent.move_child(trail, fighter_sprite.get_index())
#   trail.setup(Color(1.0, 0.6, 0.5))
#   every frame, after the fighter is placed:  trail.follow(fighter_sprite, speed_px_per_s, tune)
#
# `tune` is ChoreoKit's tunables: trail (on / off), trail_speed (px/s a fighter must move at to leave a trail), trail_dist (px
# between copies), trail_life_ms (how long a copy lasts), trail_alpha (how strong a fresh copy is).

const POOL = 8

var tint = Color(1, 1, 1)
var sprites = []
var born = []                # ms each sprite was spawned at, -1 when free
var last_pos = Vector2(-100000.0, -100000.0)
var spawned = 0              # copies made so far (tests and tuning)


func setup(color):
	tint = color
	for i in range(POOL):
		var s = Sprite.new()
		s.visible = false
		add_child(s)
		sprites.append(s)
		born.append(-1)


# fades the copies that exist, and makes a new one when `src` is moving fast and has moved far enough from the last copy
func follow(src, speed, tune, now = -1):
	if now < 0:
		now = OS.get_ticks_msec()
	var life = max(float(tune.trail_life_ms), 1.0)
	for i in range(POOL):
		if born[i] < 0:
			continue
		var age = float(now - born[i])
		if age >= life:
			sprites[i].visible = false
			born[i] = -1
		else:
			var k = 1.0 - age / life
			sprites[i].modulate = Color(tint.r, tint.g, tint.b, tune.trail_alpha * k * k)
	if not tune.trail or src == null or src.texture == null:
		return
	if abs(speed) < tune.trail_speed:
		return
	if src.position.distance_to(last_pos) < tune.trail_dist:
		return
	var slot = -1
	var oldest = 1 << 60
	for i in range(POOL):
		if born[i] < 0:
			slot = i
			break
		if born[i] < oldest:
			oldest = born[i]
			slot = i
	var s = sprites[slot]
	s.texture = src.texture
	s.position = src.position
	s.offset = src.offset
	s.centered = src.centered
	s.flip_h = src.flip_h
	s.scale = src.scale
	s.z_index = src.z_index
	s.modulate = Color(tint.r, tint.g, tint.b, tune.trail_alpha)
	s.visible = true
	born[slot] = now
	last_pos = src.position
	spawned += 1


# hides every copy (a restart, a seek)
func clear():
	for i in range(POOL):
		sprites[i].visible = false
		born[i] = -1
	last_pos = Vector2(-100000.0, -100000.0)

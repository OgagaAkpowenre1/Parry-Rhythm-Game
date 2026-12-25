extends Control
# Draws one frame of a MUGEN action: the sprite placed by its axis and offset, the fighter's origin
# (the yellow cross: where its feet are), and optionally the hitboxes
# (blue = hurtbox, where it can be hit; red = attack box, where it hits).
# If the feet slide around while an animation plays, the sprite axes were read wrongly.

var src = null
var frame_data = null     # one frame dictionary from fighter.json
var zoom = 3.0
var show_boxes = true

# JUMP VIEW (set by the mapper while an aerial attack is being set up): the frame is drawn RAISED by `lift_px` (sprite px) next to a copy of the
# fighter standing on the ground, so how high it goes is plain to see. Guide lines mark the heights that matter, and a height track at the right
# shows every frame of the attack at the height the game will lift it to.
var lift_mode = false
var lift_px = 0.0
var idle_frame = null       # a frame of the idle animation: the standing copy
var fighter_h = 160.0       # how tall the fighter stands (sprite px), for the "x its height" labels
var marks = []              # [{"h": px, "color": Color, "text": String}]
var track = []              # [{"i": frame number, "h": px, "color": Color}], one per frame of the attack
var cur_index = -1


func show_frame(source, fr):
	src = source
	frame_data = fr
	update()


func set_lift(on, lift, idle, height, p_marks, p_track, idx):
	lift_mode = on
	lift_px = lift
	idle_frame = idle
	fighter_h = max(height, 1.0)
	marks = p_marks
	track = p_track
	cur_index = idx
	update()


# the zoom at which something `need_h` sprite px tall fits above the ground line
func fit_zoom(need_h):
	return max((rect_size.y * 0.8 - 28.0) / max(need_h, 1.0), 0.15)


func _draw():
	var sz = rect_size
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.09, 0.09, 0.11))
	var origin = Vector2(sz.x * 0.5, sz.y * 0.8)
	draw_line(Vector2(0, origin.y), Vector2(sz.x, origin.y), Color(0.28, 0.28, 0.33))
	draw_line(origin + Vector2(-10, 0), origin + Vector2(10, 0), Color(1, 0.9, 0.2))
	draw_line(origin + Vector2(0, -10), origin + Vector2(0, 10), Color(1, 0.9, 0.2))
	if src == null or frame_data == null:
		return
	if lift_mode:
		_draw_jump(origin)
		return
	_draw_frame(origin, frame_data, 1.0, show_boxes, true)


# one frame placed by its axis at `origin`
func _draw_frame(origin, fr, alpha, boxes, complain = false):
	var r = src.frame_rect(fr)
	if r != null:
		var tex = src.texture_of(fr.sprite, str(fr.flip))
		if tex != null:
			draw_texture_rect(tex, Rect2(origin + r.position * zoom, r.size * zoom), false, Color(1, 1, 1, alpha))
		elif complain:
			draw_string(get_font("font", "Label"), Vector2(8, 20), "sprite " + str(fr.sprite) + " could not be loaded", Color(1, 0.3, 0.3))
	elif complain:
		draw_string(get_font("font", "Label"), Vector2(8, 20), "blank frame: its sprite could not be imported", Color(0.8, 0.6, 0.2))
	if boxes:
		for b in fr.clsn2:
			_box(origin, b, Color(0.25, 0.55, 1.0))
		for b in fr.clsn1:
			_box(origin, b, Color(1.0, 0.25, 0.2))


func _draw_jump(origin):
	var sz = rect_size
	var f = get_font("font", "Label")
	# guide lines: the heights that matter
	for m in marks:
		var y = origin.y - float(m["h"]) * zoom
		var x = 0.0
		while x < sz.x:
			draw_line(Vector2(x, y), Vector2(min(x + 6.0, sz.x), y), m["color"], 1.0)
			x += 11.0
		draw_string(f, Vector2(8, y - 4), str(m["text"]), m["color"])
	# the standing copy, to the left of the jumping one
	if idle_frame != null:
		var w = 60.0
		var r = src.frame_rect(idle_frame)
		if r != null:
			w = max(r.size.x, 40.0)
		var idle_origin = origin + Vector2(-(w * 1.1 + 20.0) * zoom, 0)
		_draw_frame(idle_origin, idle_frame, 0.7, false)
		draw_string(f, Vector2(idle_origin.x - 28.0, origin.y + 16.0), "standing", Color(0.7, 0.72, 0.78))
		# a ruler beside it: how tall it stands
		var rx = idle_origin.x + (w * 0.6) * zoom
		var top = origin.y - fighter_h * zoom
		draw_line(Vector2(rx, top), Vector2(rx, origin.y), Color(1, 1, 1, 0.3), 1.0)
		draw_line(Vector2(rx - 4.0, top), Vector2(rx + 4.0, top), Color(1, 1, 1, 0.3), 1.0)
		draw_string(f, Vector2(rx + 6.0, top + 12.0), "%d px" % int(round(fighter_h)), Color(1, 1, 1, 0.45))
	# the jumping frame, raised
	var up = Vector2(0, -lift_px * zoom)
	draw_line(origin, origin + up, Color(1, 1, 1, 0.35), 1.0)
	_draw_frame(origin + up, frame_data, 1.0, show_boxes, true)
	draw_string(f, Vector2(origin.x + 12.0, origin.y + up.y * 0.5), "+%d px  (%.2f x its height)" % [int(round(lift_px)), lift_px / fighter_h], Color(1, 0.9, 0.3))
	# the height track: every frame of the attack, at the height the game lifts it to
	var tx = sz.x - 46.0
	draw_line(Vector2(tx, origin.y), Vector2(tx, 12.0), Color(1, 1, 1, 0.12), 1.0)
	for e in track:
		var ty = origin.y - float(e["h"]) * zoom
		var cur = int(e["i"]) == cur_index
		draw_circle(Vector2(tx, ty), 5.0 if cur else 3.0, e["color"])
		if cur:
			draw_arc(Vector2(tx, ty), 8.0, 0.0, TAU, 20, Color.white, 1.5, true)
		draw_string(f, Vector2(tx + 10.0, ty + 4.0), str(e["i"]), Color(1, 1, 1, 0.9 if cur else 0.5))
	draw_string(f, Vector2(tx - 30.0, 12.0), "frames", Color(1, 1, 1, 0.5))


func _box(origin, b, col):
	var x1 = min(float(b[0]), float(b[2]))
	var x2 = max(float(b[0]), float(b[2]))
	var y1 = min(float(b[1]), float(b[3]))
	var y2 = max(float(b[1]), float(b[3]))
	draw_rect(Rect2(origin + Vector2(x1, y1) * zoom, Vector2(x2 - x1, y2 - y1) * zoom), col, false)

extends Control
# Draws one frame of a MUGEN action: the sprite placed by its axis and offset, the fighter's origin
# (the yellow cross: where its feet are), and optionally the hitboxes
# (blue = hurtbox, where it can be hit; red = attack box, where it hits).
# If the feet slide around while an animation plays, the sprite axes were read wrongly.

var src = null
var frame_data = null     # one frame dictionary from fighter.json
var zoom = 3.0
var show_boxes = true


func show_frame(source, fr):
	src = source
	frame_data = fr
	update()


func _draw():
	var sz = rect_size
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.09, 0.09, 0.11))
	var origin = Vector2(sz.x * 0.5, sz.y * 0.8)
	draw_line(Vector2(0, origin.y), Vector2(sz.x, origin.y), Color(0.28, 0.28, 0.33))
	draw_line(origin + Vector2(-10, 0), origin + Vector2(10, 0), Color(1, 0.9, 0.2))
	draw_line(origin + Vector2(0, -10), origin + Vector2(0, 10), Color(1, 0.9, 0.2))
	if src == null or frame_data == null:
		return
	var r = src.frame_rect(frame_data)
	if r != null:
		var tex = src.texture_of(frame_data.sprite, str(frame_data.flip))
		if tex != null:
			draw_texture_rect(tex, Rect2(origin + r.position * zoom, r.size * zoom), false)
		else:
			draw_string(get_font("font", "Label"), Vector2(8, 20), "sprite " + str(frame_data.sprite) + " could not be loaded", Color(1, 0.3, 0.3))
	if show_boxes:
		for b in frame_data.clsn2:
			_box(origin, b, Color(0.25, 0.55, 1.0))
		for b in frame_data.clsn1:
			_box(origin, b, Color(1.0, 0.25, 0.2))


func _box(origin, b, col):
	var x1 = min(float(b[0]), float(b[2]))
	var x2 = max(float(b[0]), float(b[2]))
	var y1 = min(float(b[1]), float(b[3]))
	var y2 = max(float(b[1]), float(b[3]))
	draw_rect(Rect2(origin + Vector2(x1, y1) * zoom, Vector2(x2 - x1, y2 - y1) * zoom), col, false)

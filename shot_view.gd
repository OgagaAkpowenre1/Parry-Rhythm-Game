extends Reference
# Draws projectile pieces (shot_pieces.gd) with pooled sprites. Each frame: begin(), show() per attack, finish().

const Pieces = preload("res://shot_pieces.gd")
const MAX_TILES = 40

var parent
var pack
var tex
var pool = []
var used = 0
var markers = {}


func _init(p, enemy_pack, textures):
	parent = p
	pack = enemy_pack
	tex = textures


func begin():
	used = 0
	for k in markers:
		markers[k].visible = false


func finish():
	for k in range(used, pool.size()):
		pool[k].visible = false


func _sprite(proj, item, pos):
	if used >= pool.size():
		var n = Sprite.new()
		n.centered = false
		parent.add_child(n)
		pool.append(n)
	var s = pool[used]
	used += 1
	s.texture = tex.get(pack.anim_frame(item.anim, max(item.e, 0.0)))
	s.flip_h = pack.wants_flip("left")
	s.region_enabled = false
	s.offset = pack.projectile_offset(proj, "left")
	s.position = pos
	var size = float(item.get("size", 1.0))
	s.scale = Vector2(size, size)                   # about its origin: offset scales with it
	s.modulate = Color(1, 1, 1, clamp(float(item.get("opacity", 1.0)), 0.0, 1.0))
	# turn and centre: positive is clockwise for art drawn facing right, mirrored with it
	s.rotation += deg2rad(float(item.get("angle", 0.0))) * (-1.0 if s.flip_h else 1.0)
	if item.get("center", false) and s.texture != null and not s.region_enabled:
		var mid = _middle(s.texture)
		s.offset = Vector2(-(s.texture.get_width() - mid.x) if s.flip_h else -mid.x, -mid.y)
	s.rotation = item.rot
	s.z_index = -1 if item.behind else 3
	s.visible = true
	return s


# `id` and `attack` place the parry / dodge marker over the hit piece until the beat
func show(proj, c, t, id, attack):
	for item in Pieces.draws(Pieces.pieces_of(proj), c, t):
		if item.has("p0"):
			_stretch(proj, item)
		else:
			_sprite(proj, item, item.pos)
		if item.get("main", false) and t <= c.t_hit:
			_mark(id, attack, item.pos)


# tiles the animation from p0 to the tip, cutting the last one to fit
func _stretch(proj, item):
	var length = item.p0.distance_to(item.pos)
	if length < 1.0:
		return
	var dir = (item.pos - item.p0) / length
	var size = float(item.get("size", 1.0))
	var pitch = max(proj.canvas.x * size, 1.0)
	for k in range(int(min(ceil(length / pitch), MAX_TILES))):
		var s = _sprite(proj, item, item.p0 + dir * (k * pitch))
		var rem = length - k * pitch
		if rem < pitch and s.texture != null:
			var px = max(1.0, min(floor(rem / size + proj.anchor.x), s.texture.get_width()))
			s.region_enabled = true
			s.region_rect = Rect2(0, 0, px, s.texture.get_height())
			if s.flip_h:
				s.offset = Vector2(-(px - proj.anchor.x), -proj.anchor.y)


func _mark(id, attack, pos):
	if not markers.has(id):
		var mk = FightKit.make_marker(attack)
		if not mk:
			return
		mk.z_index = 4
		parent.add_child(mk)
		markers[id] = mk
	markers[id].position = pos + Vector2(0, -26)
	markers[id].visible = true


func clear():
	begin()
	finish()


var _middles = {}


# the middle of what is actually drawn, wherever the artist's cross mark is
func _middle(tex):
	if not _middles.has(tex):
		var used = tex.get_data().get_used_rect()
		_middles[tex] = used.position + used.size * 0.5 if used.size != Vector2() else tex.get_size() * 0.5
	return _middles[tex]

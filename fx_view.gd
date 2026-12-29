extends Reference
# Draws SongFx.state_at(): the background wash and the auras live in the `world` the camera moves; flashes, bars, speed lines
# and words are drawn on `screen`, over the fighters. Used by the fight (battle.gd) and the recorder's preview (fight_stage.gd).

var fighters = {}          # who -> {"sprite", "pack", "face", "ghost", "outer", "spark", "art"}
var back
var over


func _init(world, screen, screen_size, font):
	back = Wash.new()
	back.z_index = -19
	world.add_child(back)
	over = Overlay.new()
	over.size = screen_size
	over.font = font
	over.z_index = 15
	screen.add_child(over)


func add_fighter(who, sprite, pack, face):
	var shader = load("res://aura.shader")
	var f = {"sprite": sprite, "pack": pack, "face": face}
	for part in ["outer", "ghost"]:                   # two silhouettes behind the fighter: a soft halo and a bright rim
		var s = Sprite.new()
		s.centered = false
		s.visible = false
		var m = ShaderMaterial.new()
		m.shader = shader
		s.material = m
		sprite.get_parent().add_child(s)
		f[part] = s
	var sparks = Sparks.new()
	sprite.get_parent().add_child(sparks)
	f["spark"] = sparks
	var art = Sprite.new()
	art.centered = false
	art.visible = false
	sprite.get_parent().add_child(art)
	f["art"] = art
	fighters[who] = f


func update(s, t):
	back.color = s.background
	back.update()
	over.state = s
	over.t = t
	over.update()
	for who in fighters:
		_aura(fighters[who], s.auras.get(who, null), t)


func _aura(f, a, t):
	var sprite = f.sprite
	var on = a != null and sprite.visible and sprite.texture != null
	for part in ["outer", "ghost"]:
		f[part].visible = on
	f.spark.visible = on
	f.art.visible = false
	if not on:
		return
	var pulse = 0.5 + 0.5 * sin(t * 17.0)
	for part in ["outer", "ghost"]:
		var g = f[part]
		var grow = (1.13 + 0.04 * pulse) if part == "outer" else (1.05 + 0.02 * (1.0 - pulse))
		g.texture = sprite.texture
		g.offset = sprite.offset
		g.flip_h = sprite.flip_h
		g.position = sprite.position                  # offsets put the feet at the origin, so it grows from the ground up
		g.scale = Vector2(grow, grow)
		g.z_index = sprite.z_index - 1
		var col = a.color if part == "outer" else a.color.lightened(0.45)
		col.a = a.power * (0.4 if part == "outer" else 0.75)
		g.material.set_shader_param("aura_color", col)
	var height = f.pack.height if f.pack.height > 0.0 else 160.0
	f.spark.position = sprite.position
	f.spark.z_index = sprite.z_index - 1
	f.spark.height = height
	f.spark.color = a.color
	f.spark.power = a.power
	f.spark.t = t
	f.spark.update()
	# optional sprite art: the hit animation of one of this fighter's projectiles, looping on it
	var proj = f.pack.projectile(a.art) if a.art != "" else null
	if proj == null:
		return
	var hit = ShotPieces.hit_piece(ShotPieces.pieces_of(proj))
	if hit == null or not f.pack.has_anim(hit.get("anim", "")):
		return
	var length = max(f.pack.anim_length(hit.anim), 0.05)
	var frame = f.pack.anim_frame(hit.anim, fmod(t, length))
	if not f.pack.textures.has(frame):
		return
	f.art.visible = true
	f.art.texture = f.pack.textures[frame]
	f.art.flip_h = f.pack.wants_flip(f.face)
	f.art.offset = f.pack.projectile_offset(proj, f.face)
	f.art.position = sprite.position + Vector2(0, -height * 0.45)
	f.art.z_index = sprite.z_index - 1
	f.art.modulate = Color(1, 1, 1, min(1.0, a.power * 1.5))


const ShotPieces = preload("res://shot_pieces.gd")


class Wash extends Node2D:
	var color = Color(0, 0, 0, 0)

	func _draw():
		if color.a > 0.0:
			draw_rect(Rect2(-3000, -3000, 8000, 8000), color)


class Sparks extends Node2D:
	var height = 160.0
	var color = Color(1, 1, 1)
	var power = 0.0
	var t = 0.0

	func _draw():
		for i in range(14):
			var u = fmod(t * (0.9 + 0.07 * (i % 5)) + i * 0.173, 1.0)          # rises and fades, forever
			var x = sin(i * 2.4) * height * 0.32 * (1.0 - 0.4 * u)
			var col = color.lightened(0.3)
			col.a = power * (1.0 - u)
			var p = Vector2(x, -u * height * 1.15)
			draw_line(p, p + Vector2(0, -height * 0.09 * (1.0 - u)), col, 3.0)


class Overlay extends Node2D:
	var size = Vector2(1000, 520)
	var font = null
	var state = null
	var t = 0.0

	# the other kinds of lines: rushing sideways, falling, slanting, bursting outward, or a few big cuts
	func _streaks(style, col):
		var centre = size * 0.5
		if style == "burst":
			for i in range(36):
				var dir = Vector2(cos(TAU * i / 36.0), sin(TAU * i / 36.0))
				var from = fmod(t * 1.8 + abs(sin(i * 12.9)), 1.0) * size.x * 0.5
				draw_line(centre + dir * from, centre + dir * (from + 110.0), col, 4.0)
			return
		if style == "slashes":
			var step = int(t * 8.0)
			for i in range(3):
				var mid = centre + Vector2(sin(step * 7.1 + i * 2.3) * size.x * 0.25, cos(step * 3.7 + i * 4.1) * size.y * 0.25)
				var d = Vector2(1, 0).rotated(sin(step * 5.3 + i) * 1.2) * size.x * 0.35
				var side = d.normalized().tangent() * 9.0
				draw_colored_polygon(PoolVector2Array([mid - d, mid + side, mid + d, mid - side]), col)
			return
		var along = Vector2(1, 0)
		if style == "falling":
			along = Vector2(0, 1)
		elif style == "diagonal":
			along = Vector2(1, 1).normalized()
		var across = along.tangent()
		var reach = size.length()
		for i in range(46):
			var lane = (fmod(abs(sin(i * 78.233)) * 43758.5, 1.0) - 0.5) * reach
			var run = fmod(t * (2.2 + fmod(i * 0.37, 1.0)) + fmod(i * 0.618, 1.0), 1.0)
			var length = reach * (0.08 + 0.14 * fmod(i * 0.77, 1.0))
			var head = centre + across * lane + along * (run * (reach + length) - reach * 0.5)
			draw_line(head - along * length, head, col, 2.0 + fmod(i * 1.3, 3.0))

	func _draw():
		if state == null:
			return
		if state.lines.a > 0.0 and state.get("lines_style", "impact") != "impact":
			_streaks(state.get("lines_style", "impact"), state.lines)
		elif state.lines.a > 0.0:
			var centre = size * 0.5
			var reach = size.length()
			var step = int(t * 24.0)
			for i in range(40):
				var ang = TAU * i / 40.0 + sin(i * 91.7 + step) * 0.06
				var dir = Vector2(cos(ang), sin(ang))
				var inner = 0.36 + 0.12 * abs(sin(i * 12.9 + step * 3.1))
				var tip = centre + Vector2(dir.x * size.x, dir.y * size.y) * inner
				var side = dir.tangent() * 7.0
				draw_colored_polygon(PoolVector2Array([tip, centre + dir * reach + side * 3.0, centre + dir * reach - side * 3.0]), state.lines)
		if state.bars > 0.0:
			var h = size.y * 0.11 * state.bars
			draw_rect(Rect2(0, 0, size.x, h), Color(0, 0, 0))
			draw_rect(Rect2(0, size.y - h, size.x, h), Color(0, 0, 0))
		if state.flash.a > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), state.flash)
		if font != null:
			var y = size.y * 0.3
			for item in state.texts:
				var col = item[2]
				col.a = item[1]
				var x = (size.x - font.get_string_size(item[0]).x) * 0.5
				draw_string(font, Vector2(x + 3, y + 3), item[0], Color(0, 0, 0, col.a))
				draw_string(font, Vector2(x, y), item[0], col)
				y += font.get_height() * 1.2

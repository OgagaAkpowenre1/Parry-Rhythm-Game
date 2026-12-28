extends Node2D
# The judging tool (F8 freeze, "." step one frame, F9 overlay alone). Draws what the game is working with: which animation
# frame each fighter shows, where each body's front is, and how far the current attack reaches. If a reach line meets the
# other body line, the game counts them as touching, whatever the pictures look like.

var host
var font


func setup(h):
	host = h
	z_index = 40
	var c = Control.new()
	font = c.get_font("font")
	c.free()


func _process(_delta):
	update()


# "up_1 strike frame 2" from a move's frame id, "action 610 frame 3" from an animation's
func describe(sprite, textures):
	for id in textures:
		if textures[id] == sprite.texture:
			var s = str(id).split("^")[0]
			var cut = s.find_last("_")
			if cut < 0:
				return s
			var head = s.substr(0, cut)
			var tail = s.substr(cut + 1, s.length())
			var phases = {"s": "wind-up", "c": "strike", "r": "recovery", "h": "hold loop"}
			if tail.length() == 3 and phases.has(tail.left(1)):
				return "%s %s frame %d" % [head, phases[tail.left(1)], int(tail.substr(1, 2))]
			if head.is_valid_integer() and tail.is_valid_integer():
				return "action %s frame %s" % [head, tail]
			return s
	return "?"


func _next_note():
	var t = host.song_time()
	for i in range(max(host.input_i - 1, 0), host.attacks.size()):
		if host.attacks[i].t >= t - 0.1:
			return i
	return -1


# [enemy attack reach, player attack reach], -1 when unknown
func reaches():
	var i = _next_note()
	var er = -1.0
	var dir = "side"
	if i >= 0:
		dir = host.attacks[i].dir
		er = float(host.attacks[i].get("mv", {}).get("reach", -1.0))
	var pr = float(host.cfg.get("p_reach", {}).get(dir, -1.0))
	var id = host.actors.attack_id
	if host.actors.player_pose.begins_with("atk:") and host.player_pack.moves.has(id):
		pr = float(host.player_pack.moves[id].get("reach", pr))
	return [er, pr]


func _line(x, y, to_x, color, text):
	draw_line(Vector2(x, y), Vector2(to_x, y), color, 2.0)
	draw_line(Vector2(to_x, y - 9), Vector2(to_x, y + 9), color, 2.0)
	draw_string(font, Vector2(min(x, to_x), y - 5), text, color)


func _body(x, y, h, color):
	draw_line(Vector2(x, y), Vector2(x, y - h), color, 2.0)


func _draw():
	if host == null:
		return
	var e = host.enemy.position
	var p = host.player.position
	var eh = host.enemy_pack.height if host.enemy_pack.height > 0.0 else 160.0
	var ph = host.player_pack.height if host.player_pack.height > 0.0 else 160.0
	var ef = float(host.cfg.get("e_front", -1.0))
	var pf = float(host.cfg.get("p_front", -1.0))
	var red = Color(1.0, 0.4, 0.35)
	var blue = Color(0.4, 0.75, 1.0)
	if ef >= 0.0:
		_body(e.x - ef, e.y, eh, red)
	if pf >= 0.0:
		_body(p.x + pf, p.y, ph, blue)
	var r = reaches()
	if r[0] >= 0.0:
		var short = (e.x - r[0]) - (p.x + max(pf, 0.0))
		_line(e.x, e.y - eh * 0.62, e.x - r[0], red, "enemy reach %d (%s)" % [r[0], "touches" if short <= 1.0 else "%d short" % short])
	if r[1] >= 0.0:
		var short2 = (e.x - max(ef, 0.0)) - (p.x + r[1])
		_line(p.x, p.y - ph * 0.45, p.x + r[1], blue, "your reach %d (%s)" % [r[1], "touches" if short2 <= 1.0 else "%d short" % short2])
	draw_string(font, e + Vector2(-70, -eh - 26), describe(host.enemy, host.e_tex), red)
	draw_string(font, p + Vector2(-70, -ph - 26), describe(host.player, host.p_tex), blue)
	var i = _next_note()
	if i >= 0:
		var away = host.attacks[i].t - host.song_time()
		draw_string(font, Vector2((e.x + p.x) * 0.5 - 60, p.y + 36), "note %s %+.3f s" % [host.attacks[i].dir, away], Color(1, 1, 1))

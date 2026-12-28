extends Node2D
# The only timing help when the ring is off (Settings): a star flashes on the enemy a FIXED time before each strike.
# Its colour is the attack's; a diamond inside means parry only, a cross dodge only; a feint's glint flickers.

const LEAD = 0.35            # seconds before the beat
const SHOW = 0.16            # how long it stays
const SIZE = 30.0

var host


func setup(h):
	host = h
	z_index = 8


func _process(_delta):
	var h = host.enemy_pack.height if host.enemy_pack.height > 0.0 else 160.0
	position = host.enemy.position + Vector2(0, -h * 0.75)
	visible = not host.ended
	update()


func _draw():
	var t = host.song_time()
	for i in range(host.input_i, host.attacks.size()):
		var a = host.attacks[i]
		var left = a.t - t
		if left > LEAD:
			break
		var age = LEAD - left
		if age >= SHOW or (FightKit.is_fake(a) and int(age / 0.03) % 2 == 1):
			continue
		var r = SIZE * (1.0 - 0.5 * age / SHOW)
		if i + 1 < host.attacks.size() and host.attacks[i + 1].t - a.t <= 0.5 and host.warn_follow:
			# a quick follow-up: a second, smaller star beside the first, in the second blow's colour
			var c2 = FightKit.attack_color(host.attacks[i + 1])
			draw_circle(Vector2(SIZE * 1.5, 0), r * 0.5, c2)
			draw_arc(Vector2(SIZE * 1.5, 0), r * 0.75, 0.0, TAU, 20, Color(1, 1, 1), 3.0, true)
		var pts = PoolVector2Array()
		for k in range(8):
			var rr = r if k % 2 == 0 else r * 0.28
			pts.append(Vector2(0, -rr).rotated(k * PI / 4.0))
		draw_colored_polygon(pts, FightKit.attack_color(a))
		draw_circle(Vector2.ZERO, r * 0.22, Color(1, 1, 1))
		var kind = FightKit.kind_of(a)
		if kind == "parry":
			draw_polyline(PoolVector2Array([Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0), Vector2(0, -r)]), Color(1, 1, 1), 3.0, true)
		elif kind == "dodge":
			draw_line(Vector2(-r, -r) * 0.6, Vector2(r, r) * 0.6, Color(1, 1, 1), 4.0, true)
			draw_line(Vector2(-r, r) * 0.6, Vector2(r, -r) * 0.6, Color(1, 1, 1), 4.0, true)

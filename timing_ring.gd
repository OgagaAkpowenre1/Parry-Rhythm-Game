extends Node2D
# WHEN to press. A ring closes onto one fixed spot, always over the same LEAD seconds, and you press as it meets the
# circle. The arrow is the direction, the colour and marker are the kind, a broken ring is a feint. On a hold note the
# circle's arc runs down: let go when it is empty. It reads the song clock itself, so a hit stop never freezes it.

const LEAD = 0.6              # seconds a ring takes to close (the same for every note)
const RADIUS = 34.0           # the circle to meet
const START = 110.0           # how far outside it the ring starts
const SPOT = Vector2(0.5, 0.3)    # where on screen (share of width and height)
const ON_TIME = 0.04          # a press this close (seconds) reads "ON TIME"
const SHOW_WORD = 0.45

var host
var word = ""
var word_at = -10.0
var font


func setup(h):
	host = h
	var c = Control.new()          # only to borrow the default font
	font = c.get_font("font")
	c.free()


# a press that counted, `off` seconds from the beat
func judged(off):
	word = "ON TIME" if abs(off) <= ON_TIME else ("EARLY" if off < 0 else "LATE")
	word_at = host.song_time()


func _process(_delta):
	position = get_viewport_rect().size * SPOT
	visible = not host.ended
	update()


func _draw():
	var t = host.song_time()
	var next = null
	var first = true
	for i in range(host.input_i, host.attacks.size()):
		var a = host.attacks[i]
		var left = a.t - t
		if left > LEAD:
			break
		if next == null:
			next = a
		var r = RADIUS + START * clamp(left / LEAD, 0.0, 1.0)
		var col = FightKit.attack_color(a)
		col.a = 1.0 if first else 0.4                  # the next note is solid, the ones after it faint
		if FightKit.is_fake(a):
			for k in range(8):
				draw_arc(Vector2.ZERO, r, k * PI / 4.0, k * PI / 4.0 + PI / 8.0, 6, col, 5.0, true)
		else:
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, col, 5.0, true)
		first = false

	var held = host.holding
	if next != null or held != null:
		draw_circle(Vector2.ZERO, RADIUS, Color(0, 0, 0, 0.55))
		draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 48, Color(1, 1, 1), 3.0, true)
	if held != null:
		var a = host.attacks[held.idx]
		var share = clamp((held.end - t) / max(FightKit.hold_len(a), 0.01), 0.0, 1.0)
		draw_arc(Vector2.ZERO, RADIUS + 7.0, -PI / 2.0, -PI / 2.0 + TAU * share, 48, FightKit.attack_color(a), 7.0, true)
		_arrow(a.dir, FightKit.attack_color(a))
	elif next != null:
		_arrow(next.dir, FightKit.attack_color(next))
		if FightKit.kind_of(next) != "either":
			var col = FightKit.attack_color(next)
			var at = Vector2(0, RADIUS + 20.0)
			if FightKit.kind_of(next) == "dodge":      # a cross: dodge only
				draw_line(at + Vector2(-9, -9), at + Vector2(9, 9), col, 5.0, true)
				draw_line(at + Vector2(-9, 9), at + Vector2(9, -9), col, 5.0, true)
			else:                                      # a diamond: parry only
				draw_colored_polygon(PoolVector2Array([at + Vector2(0, -11), at + Vector2(10, 0), at + Vector2(0, 11), at + Vector2(-10, 0)]), col)

	if next != null and host.judge.in_counter(host.input_i):
		var w = font.get_string_size("COUNTER")
		draw_string(font, Vector2(-w.x * 0.5, RADIUS + 48.0), "COUNTER", Color("ffd23f"))

	if t - word_at < SHOW_WORD:
		var size = font.get_string_size(word)
		draw_string(font, Vector2(-size.x * 0.5, -RADIUS - 14.0), word, Color(1, 1, 1) if word == "ON TIME" else Color("ffd23f"))


func _arrow(dir, col):
	var pts = [Vector2(0, -20), Vector2(17, 0), Vector2(7, 0), Vector2(7, 18), Vector2(-7, 18), Vector2(-7, 0), Vector2(-17, 0)]
	if dir == "side":                                  # left and right
		pts = [Vector2(-22, 0), Vector2(-7, -15), Vector2(-7, -6), Vector2(7, -6), Vector2(7, -15), Vector2(22, 0),
				Vector2(7, 15), Vector2(7, 6), Vector2(-7, 6), Vector2(-7, 15)]
	var out = PoolVector2Array()
	for p in pts:
		out.append(Vector2(p.x, -p.y) if dir == "down" else p)
	draw_colored_polygon(out, col)

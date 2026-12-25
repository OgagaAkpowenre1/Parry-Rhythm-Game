extends Node2D
# A parry that does not land a hit: a short burst of blades between the two, so it never reads as the enemy being struck.

const TIME = 0.14

var left = 0.0


func clash(at):
	position = at
	z_index = 8
	left = TIME
	update()


func _process(delta):
	if left > 0.0:
		left -= delta
		update()


func _draw():
	if left <= 0.0:
		return
	var k = left / TIME
	for i in range(8):
		var d = Vector2.RIGHT.rotated(i * TAU / 8.0 + 0.4)
		draw_line(d * (8.0 + 30.0 * (1.0 - k)), d * (20.0 + 46.0 * (1.0 - k)), Color(0.75, 0.9, 1.0, k), 4.0, true)

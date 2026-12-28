extends Node2D
# A floor and a post at each end of the fight area, so you can see where the two of you stand and when the enemy is cornered.

var left = 0.0
var right = 1000.0
var floor_y = 500.0


func setup(p_left, p_right, p_floor):
	left = p_left
	right = p_right
	floor_y = p_floor
	z_index = -15
	update()


func _draw():
	draw_line(Vector2(left - 2000, floor_y), Vector2(right + 2000, floor_y), Color(1, 1, 1, 0.22), 3.0)
	var x = left
	while x <= right:
		draw_line(Vector2(x, floor_y + 4), Vector2(x - 14, floor_y + 22), Color(1, 1, 1, 0.14), 2.0)
		x += 70.0
	var px = left + 210.0                     # far posts, so movement across a wide stage can be seen
	while px < right - 100.0:
		draw_line(Vector2(px, floor_y - 190), Vector2(px, floor_y), Color(1, 1, 1, 0.07), 6.0)
		px += 420.0
	for edge in [left, right]:
		draw_rect(Rect2(edge - 5, floor_y - 260, 10, 260), Color(1.0, 0.75, 0.3, 0.3))
		draw_line(Vector2(edge, floor_y - 260), Vector2(edge, floor_y), Color(1.0, 0.85, 0.45, 0.8), 2.0)

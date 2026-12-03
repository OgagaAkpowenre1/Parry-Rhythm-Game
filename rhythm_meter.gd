extends Node2D
# The enemy's rhythm bar.
#   cyan fill     = rhythm the enemy has left
#   orange trail  = what you just took from it (it catches up slowly, like a fighting-game life bar)
#   white flash   = a parry just landed
#
# battle.gd creates this in code and calls set_value(0.0 .. 1.0).

const WIDTH = 420.0
const HEIGHT = 14.0
const TRAIL_SPEED = 0.35     # how fast the orange trail catches up, in bar-lengths per second

var value = 1.0              # where the bar is going
var shown = 1.0              # the cyan fill, easing toward value
var trail = 1.0              # the orange trail
var flash = 0.0
var label


func _ready():
	label = Label.new()
	add_child(label)
	label.text = "ENEMY RHYTHM"
	label.rect_position = Vector2(-WIDTH * 0.5, -22)
	label.rect_size = Vector2(WIDTH, 16)
	label.align = Label.ALIGN_CENTER


func set_value(v, instant = false):
	v = clamp(v, 0.0, 1.0)
	if v < value:
		flash = 1.0
	value = v
	if instant:
		shown = v
		trail = v
	update()


func _process(delta):
	shown = lerp(shown, value, min(1.0, 18.0 * delta))
	if trail > shown:
		trail = max(shown, trail - TRAIL_SPEED * delta)
	else:
		trail = shown
	flash = max(0.0, flash - 4.0 * delta)
	update()


func _draw():
	var x0 = -WIDTH * 0.5
	draw_rect(Rect2(x0 - 3.0, -3.0, WIDTH + 6.0, HEIGHT + 6.0), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(x0, 0.0, WIDTH, HEIGHT), Color(0.15, 0.16, 0.20))
	draw_rect(Rect2(x0, 0.0, WIDTH * trail, HEIGHT), Color("ff9f43"))
	var fill = Color("63d8ff").linear_interpolate(Color(1, 1, 1), flash)
	draw_rect(Rect2(x0, 0.0, WIDTH * shown, HEIGHT), fill)
	for i in range(1, 10):                                   # a tick every 10 %
		var x = x0 + WIDTH * i / 10.0
		draw_line(Vector2(x, 0.0), Vector2(x, HEIGHT), Color(0, 0, 0, 0.35), 1.0)
	draw_rect(Rect2(x0, 0.0, WIDTH, HEIGHT), Color(1, 1, 1, 0.35), false, 1.5)

extends Node2D
# Hit-error meter, like the ones in osu!/Etterna.
#   centre line  = perfectly on the beat
#   shaded band  = your parry window
#   each tick    = one press; left (blue) = EARLY, right (orange) = LATE; recent ones are brighter
#   triangle     = average of your last AVG_COUNT presses
# If the triangle sits off-centre while your ticks are tightly grouped, that's latency (or a
# chart offset), not your timing. If the ticks are scattered, that's you.
#
# battle.gd creates this in code. Call add(milliseconds) with (press time - attack time) * 1000.

const HALF_WIDTH = 220.0
const RANGE_MS = 150.0       # the bar spans -RANGE_MS .. +RANGE_MS
const MAX_MARKS = 24
const AVG_COUNT = 10

var window_ms = 120.0        # set by battle.gd to match WINDOW
var errors = []              # milliseconds; negative = early, positive = late
var label


func _ready():
	label = Label.new()
	add_child(label)
	label.rect_position = Vector2(-HALF_WIDTH * 1.5, 32)
	label.rect_size = Vector2(HALF_WIDTH * 3.0, 40)
	label.align = Label.ALIGN_CENTER
	_refresh()


func add(ms):
	errors.append(ms)
	while errors.size() > MAX_MARKS:
		errors.pop_front()
	_refresh()
	update()


func average():
	var n = int(min(errors.size(), AVG_COUNT))
	if n == 0:
		return 0.0
	var total = 0.0
	for i in range(errors.size() - n, errors.size()):
		total += errors[i]
	return total / n


func _signed(ms):
	return ("+" if ms >= 0 else "") + str(int(round(ms)))


func _refresh():
	if errors.empty():
		label.text = "hit timing"
		return
	var avg = average()
	var text = "avg %s ms    last %s ms" % [_signed(avg), _signed(errors.back())]
	if errors.size() >= 8 and abs(avg) > 25.0:
		text += "\nyou tend to be %s (F4 to recalibrate)" % ("late" if avg > 0 else "early")
	label.text = text


func _draw():
	var win = clamp(window_ms / RANGE_MS, 0.0, 1.0) * HALF_WIDTH
	draw_rect(Rect2(-HALF_WIDTH, -4, HALF_WIDTH * 2.0, 8), Color(1, 1, 1, 0.08))
	draw_rect(Rect2(-win, -7, win * 2.0, 14), Color(1, 1, 1, 0.14))
	draw_line(Vector2(0, -16), Vector2(0, 16), Color(1, 1, 1, 0.9), 2.0)

	var count = errors.size()
	for i in range(count):
		var x = clamp(errors[i] / RANGE_MS, -1.0, 1.0) * HALF_WIDTH
		var a = 1.0 - 0.8 * float(count - 1 - i) / MAX_MARKS
		var col = Color(1.0, 0.62, 0.3, a) if errors[i] > 0 else Color(0.4, 0.8, 1.0, a)
		draw_line(Vector2(x, -11), Vector2(x, 11), col, 3.0)

	if count > 0:
		var ax = clamp(average() / RANGE_MS, -1.0, 1.0) * HALF_WIDTH
		draw_colored_polygon(PoolVector2Array(
			[Vector2(ax, 14), Vector2(ax - 6, 25), Vector2(ax + 6, 25)]), Color(1, 1, 1, 0.9))

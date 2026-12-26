extends Control
# The mapper's LEAP VIEW: how high an aerial attack goes, drawn against a reference figure of a height you choose.
#
# Setting a leap by typing pixel heights is guessing. This draws the attack as a filmstrip: every frame of the action at the height the
# game will lift it to on that frame (ChoreoKit.air_height_at_frame, the same function the fight uses), joined by a curve, with
#   - a ruler in the fighter's own sprite pixels,
#   - a reference figure of this fighter's own height,
#   - lines at the peak and at the strike, and (when it is on the chart) the top of the screen in the game,
#   - markers for where the feet leave the ground and where it is highest, and brackets for wind-up / strike / landing.
# It only draws; the mapper gives it the numbers.

const COL_BG = Color(0.08, 0.09, 0.11)
const COL_GRID = Color(1, 1, 1, 0.08)
const COL_TEXT = Color(0.72, 0.76, 0.82)
const COL_DIM = Color(0.5, 0.54, 0.6)
const COL_WIND = Color(0.45, 0.75, 1.0)
const COL_STRIKE = Color(1.0, 0.4, 0.35)
const COL_LAND = Color(0.5, 0.9, 0.55)
const COL_CURVE = Color(1.0, 0.85, 0.3)
const COL_REF = Color(0.62, 0.64, 0.7)
const COL_TOP = Color(1.0, 0.45, 0.45)

var src = null              # MugenSource: to draw the sprites
var action = null           # the action (or sequence) being set up
var parts = {"startup": [], "contact": [], "recovery": []}      # Builder.attack_parts: frame numbers
var air = {"peak": 0, "land": 0}                                 # the leap as it is being set (sprite px)
var anti = 0                # the anticipation frame (a startup frame)
var own_h = 0.0             # this fighter's own standing height (sprite px)
var ref_h = 0.0             # the reference figure's height (sprite px); 0 = the fighter's own
var jump_px = 0.0           # the fighter's own jump height from its .cns (sprite px), 0 = unknown
var stage_h = 0.0           # how high the game's screen is above the ground, in sprite px (0 = do not show)
var scale_game = 1.0        # sprite px -> game px, to show both
var profile = null          # heights by frame number, for the jumps of poses and movement (else the attack leap's own)
var cur_frame = -1          # the frame the mapper's scrubber is on


func _init():
	rect_min_size = Vector2(380, 250)
	rect_clip_content = true


func set_data(p_src, p_action, p_parts, p_air, p_anti, p_own_h, p_ref_h, p_jump, p_stage_h, p_scale, p_cur):
	src = p_src
	action = p_action
	parts = p_parts
	air = p_air
	anti = int(p_anti)
	own_h = float(p_own_h)
	ref_h = float(p_ref_h)
	jump_px = float(p_jump)
	stage_h = float(p_stage_h)
	scale_game = float(p_scale)
	cur_frame = int(p_cur)
	update()


# the height (sprite px) of frame i of the action: wind-up frames by the leap's profile, the strike at `land`, the landing coming
# down when air.descend is set
func height_of_frame(i):
	if profile != null:
		return float(profile[i]) if i < profile.size() else 0.0
	var n = parts["startup"].size()
	var peak = float(air.get("peak", 0))
	var land = float(air.get("land", 0))
	if peak <= 0.0 and land <= 0.0:
		return 0.0
	if i < n:
		if ChoreoKit.air_uses_frames(air):
			return ChoreoKit.air_height_at_frame(air, float(i), n, anti)
		return ChoreoKit.air_height_q(air, float(i) / max(float(n), 1.0))
	var rec = parts["recovery"]
	if air.get("descend", false) and rec.has(i):
		var k = rec.find(i)
		return ChoreoKit.air_descent(air, float(k + 1) / float(max(rec.size(), 1)))
	return land


func _draw():
	var sz = rect_size
	draw_rect(Rect2(Vector2.ZERO, sz), COL_BG)
	var f = get_font("font", "Label")
	if action == null or src == null:
		draw_string(f, Vector2(10, 22), "Select an attack to see its leap.", COL_DIM)
		return
	var n_all = action.frames.size()
	var peak = float(air.get("peak", 0))
	var land = float(air.get("land", 0))
	var rh = ref_h if ref_h > 0.0 else own_h
	var top = max(max(peak, land), max(rh, max(own_h, jump_px)))
	if top <= 0.0:
		top = 100.0
	var show_top = stage_h > 0.0 and stage_h <= top * 2.5
	if show_top:
		top = max(top, stage_h)
	top *= 1.1
	var ground = sz.y - 30.0
	var z = (ground - 16.0) / top                      # screen px per sprite px
	var left = 46.0                                    # the ruler's width

	# ruler and grid
	var step = 50.0
	if top > 600.0:
		step = 200.0
	elif top > 300.0:
		step = 100.0
	var v = 0.0
	while v <= top:
		var y = ground - v * z
		draw_line(Vector2(left, y), Vector2(sz.x - 4, y), COL_GRID if v > 0.0 else Color(0.35, 0.38, 0.44), 1.0)
		draw_string(f, Vector2(4, y + 4), str(int(v)), COL_DIM)
		v += step

	# the reference figure, a simple mannequin standing on the ground
	var rx = left + 26.0
	var rp = rh * z
	if rp > 4.0:
		var head = rp * 0.075
		draw_circle(Vector2(rx, ground - rp + head), head, COL_REF)
		draw_line(Vector2(rx, ground - rp + head * 2.0), Vector2(rx, ground - rp * 0.5), COL_REF, 3.0)
		draw_line(Vector2(rx, ground - rp * 0.5), Vector2(rx - rp * 0.1, ground), COL_REF, 3.0)
		draw_line(Vector2(rx, ground - rp * 0.5), Vector2(rx + rp * 0.1, ground), COL_REF, 3.0)
		draw_line(Vector2(rx - rp * 0.16, ground - rp * 0.78), Vector2(rx + rp * 0.16, ground - rp * 0.78), COL_REF, 3.0)
		draw_string(f, Vector2(rx - 22, ground + 16), "ref %d" % int(round(rh)), COL_REF)

	# lines for the peak, the strike height, the fighter's own jump and the top of the screen
	_hline(f, left + 56.0, sz.x - 4.0, ground - peak * z, COL_CURVE, "peak %d (%.1f x ref)" % [int(peak), peak / max(rh, 1.0)], peak > 0.0)
	if land > 0.0:
		_hline(f, left + 56.0, sz.x - 4.0, ground - land * z, COL_STRIKE, "strike %d" % int(land), true)
	if jump_px > 0.0:
		_hline(f, left + 56.0, sz.x - 4.0, ground - jump_px * z, COL_LAND, "its own jump %d" % int(jump_px), true, true)
	if show_top:
		_hline(f, left + 56.0, sz.x - 4.0, ground - stage_h * z, COL_TOP, "top of the screen %d" % int(stage_h), true, true)
	elif stage_h > 0.0:
		draw_string(f, Vector2(left + 60.0, 14), "the top of the screen is %d px up (off this chart)" % int(stage_h), COL_TOP)

	# the filmstrip
	var x0 = left + 70.0
	var x1 = sz.x - 20.0
	var dx = (x1 - x0) / float(max(n_all, 1))
	var pts = PoolVector2Array()
	var n_up = parts["startup"].size()
	var n_con = parts["contact"].size()
	for i in range(n_all):
		var cx = x0 + (float(i) + 0.5) * dx
		var h = height_of_frame(i)
		var fy = ground - h * z
		var fr = action.frames[i]
		var tint = COL_WIND
		if parts["contact"].has(i):
			tint = COL_STRIKE
		elif parts["recovery"].has(i):
			tint = COL_LAND
		var r = src.frame_rect(fr)
		var tex = src.texture_of(fr.sprite, str(fr.flip)) if r != null else null
		var alpha = 0.85 if i == cur_frame else 0.5
		if tex != null:
			var rect = Rect2(Vector2(cx, fy) + r.position * z, r.size * z)
			draw_texture_rect(tex, rect, false, Color(1, 1, 1, alpha))
		pts.append(Vector2(cx, fy))
		draw_circle(Vector2(cx, fy), 3.0 if i != cur_frame else 5.0, tint)
		draw_line(Vector2(cx, fy), Vector2(cx, ground), Color(tint.r, tint.g, tint.b, 0.18), 1.0)
	if pts.size() >= 2:
		draw_polyline(pts, COL_CURVE, 1.5, true)

	# where the feet leave the ground and where it is highest
	if peak > 0.0 or land > 0.0:
		if ChoreoKit.air_uses_frames(air):
			var tk = int(air.get("takeoff", 0))
			var ap = int(air.get("apex", anti))
			_vmark(f, x0 + float(tk) * dx, ground, "leaves", COL_WIND)
			_vmark(f, x0 + (float(ap) + 0.5) * dx, ground, "highest", COL_CURVE)
		else:
			draw_string(f, Vector2(x0, 14), "the rise follows the wind-up's time, not the frames", COL_DIM)

	# brackets under the ground: wind-up, strike, landing
	var yb = ground + 8.0
	_bracket(f, x0, dx, 0, n_up, yb, COL_WIND, "wind-up" if profile == null else "rise")
	_bracket(f, x0, dx, n_up, n_con, yb, COL_STRIKE, "strike")
	_bracket(f, x0, dx, n_up + n_con, n_all - n_up - n_con, yb, COL_LAND, "landing")

	# the frame the scrubber is on
	if cur_frame >= 0 and cur_frame < n_all:
		var hh = height_of_frame(cur_frame)
		var txt = "frame %d: %d px up" % [cur_frame, int(round(hh))]
		if rh > 0.0:
			txt += " (%.2f x ref, about %d px in the game)" % [hh / rh, int(round(hh * scale_game))]
		draw_string(f, Vector2(left + 60.0, sz.y - 2.0), txt, COL_TEXT)


func _hline(f, xa, xb, y, col, text, draw_it, dashed = false):
	if not draw_it:
		return
	if dashed:
		var x = xa
		while x < xb:
			draw_line(Vector2(x, y), Vector2(min(x + 6.0, xb), y), col, 1.0)
			x += 11.0
	else:
		draw_line(Vector2(xa, y), Vector2(xb, y), Color(col.r, col.g, col.b, 0.6), 1.0)
	draw_string(f, Vector2(xb - f.get_string_size(text).x - 2.0, y - 3.0), text, col)


func _vmark(f, x, ground, text, col):
	draw_line(Vector2(x, 20.0), Vector2(x, ground), Color(col.r, col.g, col.b, 0.35), 1.0)
	draw_string(f, Vector2(x + 3.0, 32.0), text, col)


func _bracket(f, x0, dx, first, count, y, col, text):
	if count <= 0:
		return
	var xa = x0 + float(first) * dx + 2.0
	var xb = x0 + float(first + count) * dx - 2.0
	draw_line(Vector2(xa, y), Vector2(xb, y), col, 2.0)
	draw_string(f, Vector2(xa, y + 14.0), text, col)

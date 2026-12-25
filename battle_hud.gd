class_name BattleHud
extends CanvasLayer
# The fight's HUD on a layer of its own, as Controls anchored to the screen: whatever the window size or shape, the rhythm bar
# hangs from the top edge, the hit-error meter sits above the bottom edge, the score is in the top-left corner and the combo in
# the top-right. The meters themselves (rhythm_meter.gd, hit_meter.gd) are unchanged; they are mounted in a slot that
# keeps them centred as the window changes.
#
#   hud = BattleHud.new(); hud.setup(self); add_child(hud)
#   hud.mount_top(rhythm_meter)        hud.mount_bottom(hit_meter)
#
# The score and combo come from host.score (battle_score.gd) and refresh when it changes.

const LAYER = 5
const SLOT_HEIGHT = 140.0
const TOP_Y = 44.0         # the rhythm bar's centre line, px below the top edge
const BOTTOM_UP = 76.0     # the hit meter's centre line, px above the bottom edge

var host = null
var root = null
var top_slot = null
var bottom_slot = null
var score_label = null
var combo_label = null
var _mounted = {}          # node -> its slot


func _font(size):
	if ResourceLoader.exists("res://Orbitron.ttf"):
		var f = DynamicFont.new()
		f.font_data = load("res://Orbitron.ttf")
		f.size = size
		return f
	return null


func setup(h):
	host = h
	layer = LAYER
	root = Control.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	top_slot = _slot(true)
	bottom_slot = _slot(false)
	score_label = _corner_label(true)
	combo_label = _corner_label(false)
	if host.score != null:
		host.score.connect("changed", self, "_on_score")
	_on_score()


func _slot(top):
	var s = Control.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.anchor_right = 1.0
	if top:
		s.margin_bottom = SLOT_HEIGHT
	else:
		s.anchor_top = 1.0
		s.anchor_bottom = 1.0
		s.margin_top = -SLOT_HEIGHT
	s.connect("resized", self, "_relayout")
	root.add_child(s)
	return s


func _corner_label(left):
	var l = Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.margin_top = 12
	l.margin_bottom = 52
	if left:
		l.margin_left = 16
		l.margin_right = 316
		l.align = Label.ALIGN_LEFT
	else:
		l.anchor_left = 1.0
		l.anchor_right = 1.0
		l.margin_left = -316
		l.margin_right = -16
		l.align = Label.ALIGN_RIGHT
	var f = _font(22 if left else 26)
	if f != null:
		l.add_font_override("font", f)
	root.add_child(l)
	return l


# The battle scene's message label (countdown, PARRY!, MISS ...) was placed with anchors under a Node2D, where anchors
# do nothing (they need a Control parent), so it sat at fixed pixels. Moved under the HUD it really is centred on the screen.
func adopt_label(label):
	var w = label.margin_right - label.margin_left
	var h = label.margin_bottom - label.margin_top
	if label.get_parent() != null:
		label.get_parent().remove_child(label)
	root.add_child(label)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 0.5
	label.anchor_bottom = 0.5
	label.margin_left = -w * 0.5
	label.margin_right = w * 0.5
	label.margin_top = -h * 0.5
	label.margin_bottom = h * 0.5
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH       # a text wider than the box grows both ways, so it stays centred
	label.grow_vertical = Control.GROW_DIRECTION_BOTH


# a node drawn around its own origin (the meters): hung from the top edge, centred
func mount_top(node):
	top_slot.add_child(node)
	_mounted[node] = top_slot
	_place(node)


# ... or standing above the bottom edge, centred
func mount_bottom(node):
	bottom_slot.add_child(node)
	_mounted[node] = bottom_slot
	_place(node)


func _place(node):
	var slot = _mounted[node]
	var y = TOP_Y if slot == top_slot else slot.rect_size.y - BOTTOM_UP
	node.position = Vector2(slot.rect_size.x * 0.5, y)


func _relayout():
	for n in _mounted:
		if is_instance_valid(n):
			_place(n)


static func commas(n):
	var s = str(int(n))
	var out = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3, 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


func _on_score():
	if host == null or host.score == null:
		return
	score_label.text = commas(host.score.points)
	if host.score.combo >= 2:
		combo_label.text = "%d COMBO  x%.2f" % [host.score.combo, host.score.multiplier()]
	else:
		combo_label.text = ""

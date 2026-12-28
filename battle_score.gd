class_name BattleScore
extends Reference
# What happened in a fight, note by note: grades, combo, points, timing, accuracy per direction. The judge feeds it
# (battle_judge.gd calls answer / hold_press / hold_done / miss); the HUD shows score and combo while it plays; the results
# screen (battle_results.gd) shows the summary; ScoreBook, at the bottom, keeps the best run of each song and fighter pair.
#
# Grades: a press within PERFECT_FRAC of the window is PERFECT, any other press that lands is GOOD. Points are 300 / 100
# (a held note adds 200) times a combo multiplier that grows 2 % per note in a row, up to x2. A miss, a feint fallen for,
# or a dropped hold breaks the combo. Accuracy counts perfect as 1 and good as 0.7, over the notes that were judged.
# The old counters in battle.gd (stats, timing_*) are untouched.

signal changed

const PATH = "user://scores.json"
const PERFECT_FRAC = 0.35
const POINTS_PERFECT = 300
const POINTS_GOOD = 100
const POINTS_HOLD = 200
const GOOD_WEIGHT = 0.7
const COMBO_STEP = 0.02
const COMBO_CAP = 50
const GRADE_COLORS = {"S": "ffd23f", "A": "7bed9f", "B": "63d8ff", "C": "ff9f43", "D": "ff6b6b", "-": "aaaaaa"}

var counts = {"perfect": 0, "good": 0, "missed": 0, "feints": 0, "dropped": 0, "held": 0, "parries": 0, "dodges": 0}
var by_dir = {"up": {"ok": 0, "total": 0}, "down": {"ok": 0, "total": 0}, "side": {"ok": 0, "total": 0}}
var deltas = []          # ms, signed (+ late), of every press that landed (a hold counts at its first press)
var strip = []           # one {"t", "r"} per judged note, in order: r is "perfect", "good" or "miss"
var bonus = 1.0          # harder assist settings score more (assist_bonus)
var combo = 0
var max_combo = 0
var points = 0
var pending = {}         # idx -> delta of a hold's first press, until the hold is completed
var done = {}            # idx -> true: a note is never counted twice


func _grade_of(delta, window):
	return "perfect" if abs(delta) <= window * PERFECT_FRAC else "good"


const RING_BONUS = {"full": 1.0, "fade_hit": 1.15, "fade_streak": 1.15, "off": 1.3, "none": 1.45}
const NO_COUNT_IN_BONUS = 1.1
const RING_NAMES = {"full": "Ring full", "fade_hit": "Ring fades before the hit", "fade_streak": "Ring fades with a streak", "off": "Ring off, glint", "none": "Ring off, no glint"}
const NO_MARKERS_BONUS = 1.1


static func assist_bonus(ring, count_in, markers = true):
	return RING_BONUS.get(ring, 1.0) * (1.0 if count_in else NO_COUNT_IN_BONUS) * (1.0 if markers else NO_MARKERS_BONUS)


func multiplier():
	return 1.0 + min(combo, COMBO_CAP) * COMBO_STEP


# a parry or dodge that landed. delta is seconds, + = late
func answer(idx, note, mode, delta, window):
	if done.has(idx):
		return
	done[idx] = true
	var g = _grade_of(delta, window)
	counts[g] += 1
	counts["parries" if mode == "parry" else "dodges"] += 1
	deltas.append(delta * 1000.0)
	points += int(round((POINTS_PERFECT if g == "perfect" else POINTS_GOOD) * multiplier() * bonus))   # the multiplier of the combo so far
	combo += 1
	max_combo = max(max_combo, combo)
	var d = by_dir.get(str(note.dir), null)
	if d != null:
		d["ok"] += 1
		d["total"] += 1
	strip.append({"t": float(note.t), "r": g})
	emit_signal("changed")


# the first press of a hold note: it is graded when the hold is completed
func hold_press(idx, delta):
	pending[idx] = delta


func hold_done(idx, note, mode, window):
	var delta = pending.get(idx, 0.0)
	pending.erase(idx)
	answer(idx, note, mode, delta, window)
	counts["held"] += 1
	points += int(round(POINTS_HOLD * multiplier() * bonus))
	emit_signal("changed")


# the note landed on the player (not answered, answered wrongly, a hold dropped) or a feint was fallen for
func miss(idx, note, msg):
	if done.has(idx):
		return
	done[idx] = true
	pending.erase(idx)
	combo = 0
	if msg == "FEINT!":
		counts["feints"] += 1                 # a bluff is not a scored note, but it breaks the combo
		emit_signal("changed")
		return
	if msg == "DROPPED!":
		counts["dropped"] += 1
	else:
		counts["missed"] += 1
	var d = by_dir.get(str(note.dir), null)
	if d != null:
		d["total"] += 1
	strip.append({"t": float(note.t), "r": "miss"})
	emit_signal("changed")


# notes that were judged
func judged():
	return counts["perfect"] + counts["good"] + counts["missed"] + counts["dropped"]


func accuracy():
	var n = judged()
	if n == 0:
		return 0.0
	return (counts["perfect"] + GOOD_WEIGHT * counts["good"]) / float(n)


# "S", "A", "B", "C", "D", or "-" when nothing was judged
func grade():
	if judged() == 0:
		return "-"
	var a = accuracy()
	if a >= 0.95 and counts["missed"] + counts["dropped"] == 0:
		return "S"
	if a >= 0.90:
		return "A"
	if a >= 0.80:
		return "B"
	if a >= 0.65:
		return "C"
	return "D"


func average_ms():
	if deltas.empty():
		return 0.0
	var s = 0.0
	for d in deltas:
		s += d
	return s / deltas.size()


func typical_error_ms():
	if deltas.empty():
		return 0.0
	var s = 0.0
	for d in deltas:
		s += abs(d)
	return s / deltas.size()


# everything the results screen and the saved bests need, as plain data
func summary(broken, rhythm_left_pct):
	return {"points": points, "grade": grade(), "accuracy": accuracy(), "max_combo": max_combo, "broken": broken,
			"rhythm_left": rhythm_left_pct, "perfect": counts["perfect"], "good": counts["good"],
			"missed": counts["missed"] + counts["dropped"], "judged": judged()}


# ---- the best run of each song and fighter pair, kept in user://scores.json ------------------------------------------

static func book_key(song, enemy, player, full = false, custom = false):
	# full songs, and runs with your own multiplier, keep their own bests
	return "%s|%s|%s" % [song, enemy, player] + ("|full" if full else "") + ("|custom" if custom else "")


static func load_book():
	var f = File.new()
	if not f.file_exists(PATH) or f.open(PATH, File.READ) != OK:
		return {}
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
		return parsed.result
	return {}


# Records a finished run. Returns {"new_best": bool, "previous": the old best's summary or null, "plays": how many times
# this song and pair have been played, this one included}. Only a higher score replaces the best.
static func submit(key, summary):
	var book = load_book()
	var entry = book.get(key, {})
	var previous = entry.get("best", null)
	var plays = int(entry.get("plays", 0)) + 1
	var better = previous == null or int(summary["points"]) > int(previous.get("points", 0))
	book[key] = {"best": summary if better else previous, "plays": plays}
	var f = File.new()
	if f.open(PATH, File.WRITE) == OK:
		f.store_string(JSON.print(book, "\t"))
		f.close()
	return {"new_best": better and previous != null, "first": previous == null, "previous": previous, "plays": plays}

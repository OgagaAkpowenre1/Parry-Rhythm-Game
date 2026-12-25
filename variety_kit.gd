class_name VarietyKit
extends Reference
# Spreads variety over a chart: which of the enemy's attacks each note uses ("move") and which animation the player answers
# with ("response"). Pure functions over the recorder's list of taps, so they can be tested without a window.
#
# A tap stores a choice only when it is not the default: a note with no "move" key uses the direction's first attack, a note
# with no "response" key uses the slot's default animation. So "choosing the default" erases the key.
#
# `options` maps a group to its choices, the default FIRST: for "move" the group is the note's direction and the choices are the
# attack ids; for "response" the group is the pose slot ("strike_up", "dodge_side" ...) and the choices are "" (the default)
# followed by the variant names. A group with fewer than two choices has nothing to vary and is left alone.


# the group a tap belongs to for this kind of choice
static func group_of(tap, key):
	if key == "move":
		return str(tap.dir)
	return ("dodge_" if tap.kind == "dodge" else "strike_") + str(tap.dir)


# Gives notes a choice. mode "cycle": each group's choices in order, over and over. mode "shuffle": a shuffled bag per group, so
# a choice is used as often as the others and is never repeated twice in a row (when there is more than one). `overwrite` false
# leaves notes that already have a choice alone. Returns how many notes were set.
static func assign(taps, key, options, mode, overwrite, rng):
	var set_count = 0
	var counter = {}
	var bags = {}
	var last = {}
	for tap in taps:
		var g = group_of(tap, key)
		var opts = options.get(g, [])
		if opts.size() < 2:
			continue
		if tap.has(key) and not overwrite:
			continue
		var pick
		if mode == "cycle":
			var n = counter.get(g, 0)
			pick = opts[n % opts.size()]
			counter[g] = n + 1
		else:
			var bag = bags.get(g, [])
			if bag.empty():
				bag = opts.duplicate()
				_shuffle(bag, rng)
				if last.has(g) and bag.size() > 1 and bag[bag.size() - 1] == last[g]:
					var swap = bag[0]                          # the next pick would repeat the last one
					bag[0] = bag[bag.size() - 1]
					bag[bag.size() - 1] = swap
			pick = bag.pop_back()
			bags[g] = bag
			last[g] = pick
		if pick == opts[0]:
			tap.erase(key)
		else:
			tap[key] = pick
		set_count += 1
	return set_count


static func _shuffle(a, rng):
	for i in range(a.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp


# removes the choice from every note; returns how many had one
static func clear(taps, key):
	var n = 0
	for tap in taps:
		if tap.has(key):
			tap.erase(key)
			n += 1
	return n


# a copy of every note's two choices, to put back with restore (one level of undo)
static func snapshot(taps):
	var out = []
	for tap in taps:
		out.append({"move": tap.get("move", null), "response": tap.get("response", null)})
	return out


static func restore(taps, snap):
	if snap.size() != taps.size():
		return false
	for i in range(taps.size()):
		for key in ["move", "response"]:
			if snap[i][key] == null:
				taps[i].erase(key)
			else:
				taps[i][key] = snap[i][key]
	return true


# how many notes use each choice, e.g. {"side_1": 12, "side_2": 9}: a quick look at the spread (default choices counted too)
static func spread(taps, key, options):
	var out = {}
	for tap in taps:
		var g = group_of(tap, key)
		var opts = options.get(g, [])
		if opts.size() < 2:
			continue
		var v = str(tap.get(key, opts[0]))
		var label = v if v != "" else "default"
		var name = "%s: %s" % [g, label]
		out[name] = out.get(name, 0) + 1
	return out

class_name MugenBuilder
extends Reference
# Turns a MUGEN fighter (MugenSource) plus the player's MAPPING into a normal character package
# (character.json + poses/*.png) that character_pack.gd / move_kit.gd / battle.gd already load.
#
# The mapping is a plain Dictionary, saved by the mapper as mapping.json (version 2):
#   {
#     "version": 2, "name": "kfm",
#     "use": "enemy" | "player" | "both",   which poses the game needs from it (the fight mirrors it as needed)
#     "scale": 2,                    how much the sprites are scaled; a whole number keeps pixel art crisp, any
#                                    number from 0.05 to 16 works (an HD fighter needs well under 1)
#     "filter": "auto",              optional: "nearest" (always pixel-crisp) or "smooth"; auto = crisp for whole
#                                    numbers, a crisp enlarge then a smooth shrink for other numbers above 1,
#                                    smooth below 1
#     "hold_seconds": 0.2,           how long a "-1 = hold forever" frame shows in an animation
#     "speed": 1.0, "speeds": {"200": 1.5},   overall animation speed, and per-action extra (x multiplied)
#     "roles": {                     what each ROLE plays: a range of frames of one MUGEN action
#         "idle":    {"action": "0",    "from": 0, "to": -1, "end": "loop"},
#         "stagger": {"action": "5000", "from": 0, "to": -1, "end": "hold" | "loop"},   enemy only
#         "hit_up":  {"action": "5000", "from": 0, "to": 0,  "end": "hold", "speed": 1.0}, ...
#     },                             "to": -1 means "through the last frame"; "speed" is optional (without it the
#                                    action's own entry in "speeds" applies). hit, strike and dodge roles may also
#                                    have "contact": [first, last] (action frame numbers): the frames that count as
#                                    the moment of impact. Without it the contact is the frames with attack boxes.
#     "attacks": [ {"action": "200", "dir": "side", "anticipation": 1}, ... ]
#                                    an attack may also be ranged: "style": "ranged", "projectile": "p1",
#                                    "fire_frame": 3 (a frame of the action), "muzzle": [x, y] (px from the feet,
#                                    y negative = up, before scaling)
#                                    every attack has a unique "name" (a-z, 0-9, _; made up when missing: up_1, side_2 ...).
#                                    It is the move's id in character.json, and a chart note can ask for it. Of all the
#                                    attacks of one direction the FIRST in this list is the default.
#                                    an attack may also fly or leap: "air": {"peak": px, "land": px} (before scaling): the enemy rises
#                                    to "peak" during the wind-up and is "land" px above the ground at the strike (0 = on it).
#                                    Optional, to tie the rise to the animation: "takeoff": the startup frame where the feet leave
#                                    the ground, "apex": the startup frame where it is highest; "descend": true = it comes down
#                                    across the recovery (landing) frames instead of staying up through them.
#                                    An attack may also have "strike": [first, last] (frame numbers of the action): the frames that
#                                    count as the strike. Without it they are the frames with attack boxes (Clsn1). It lets an
#                                    action with no attack boxes (a fireball throw, a sequence) be an attack.
#                                    "channel": "hold" | "loop"   what its frames do during a hold note (see set_attack_channel)
#     "dodge": {"mode": "move_anim" | "move", "distance": px, "hop": px}   how the player dodges (optional): it always moves away
#                                    from the enemy by `distance` (before scaling); "move_anim" also plays the dodge animation,
#                                    "move" only slides back in its stance; `hop` is how high a dodge of a LOW attack jumps
#     "sequences": {                 actions made of clips of other actions, see MugenSource.apply_sequences. They take part in
#         "jump_dive": {"id": 90001,  everything as an ordinary action with that id (attack, pose, movement role ...)
#                       "steps": [{"action": "40", "from": 0, "to": 2, "speed": 1.0}, ...],
#                       "elastic": 1}    the step whose last frame the wind-up holds when there is spare time (-1: none)
#     },
#     "variants": {                  more than one animation for a hit / strike / dodge slot: roles[slot] is the
#         "strike_up": [ {"name": "kick", "action": "210", "from": 0, "to": 4, "end": "hold", "contact": [1, 2]} ]
#     },                             default (the first assigned); these are the others, in order
#     "projectiles": {               each baked on its own canvas, apart from the character
#         "p1": {"kind": "bullet" | "beam",
#                "fly":    {"action": "700", "from": 0, "to": -1, "end": "loop"},   required
#                "spawn":  {...}, "impact": {...}}        optional parts, same shape
#     }
#   }
# A version 1 mapping (idle / stagger / poses as separate keys, one frame per pose) is upgraded on load
# by upgrade_mapping(); it builds exactly what it always did.
#
# NOTHING is guessed. Every slot the game needs must be assigned, or validate() says which is not,
# and build() refuses to write anything.
#
# How an attack action becomes a move (from its hitboxes, as MUGEN defines them):
#   startup  = frames before the first frame that has an attack box (Clsn1)
#   contact  = from the first to the last frame that has an attack box
#   recovery = frames after the last attack-box frame
# `anticipation` is the startup frame the enemy holds while the player reads the attack.

const ComboTime = preload("res://combo_time.gd")
const DIRS = ["up", "side", "down"]
const REC_FRAMES = 4
const IDLE_SLOTS_PER_SEC = 24.0
const RECOVERY_FALLBACK = 0.1      # seconds the last attack frame is held when an action has no frames after it
const POSE_SLOTS = ["hit_up", "hit_side", "hit_down", "strike_up", "strike_side",
		"strike_down", "dodge_up", "dodge_side", "dodge_down"]
# the slots that can hold more than one animation: the first assigned is the default, every other one assigned to the same slot is
# added as a variant by itself (see assign_animation). The player's hit / strike / dodge slots are chosen per note by the chart;
# the movement roles (taunt, hop back and dash in too) vary theirs from one leg to the next. "idle" and "stagger" keep a single animation.
const VARIANT_SLOTS = ["hit_up", "hit_side", "hit_down", "strike_up", "strike_side", "strike_down", "dodge_up", "dodge_side",
		"dodge_down", "neutral", "walk_fwd", "walk_back", "run", "run_back", "taunt", "hop_back", "dash_in", "jump", "crouch"]
const MAPPING_VERSION = 2
const DEFAULT_SCALE = 2.0        # what a normal (320-wide) MUGEN fighter gets
const FILTERS = ["auto", "nearest", "smooth"]
# the roles of a fighter that is moving about between blows (all optional; they loop, and the game plays them by how far the
# fighter has moved, see choreo_kit.gd): a stance, walking forward / backward (toward / away from the opponent), running forward
# and running or dashing backward. A missing one falls back: walk backward plays the forward walk in reverse, run uses the walk.
# three more, optional, used by the gap rulebook (gap_kit.gd) to stage the time between blows: a taunt (plays once, in real time), a hop
# back and a dash in (each plays once, stretched over its move). A sequence (e.g. jump_back) can be assigned to any of them.
const MOVE_ROLES = ["neutral", "walk_fwd", "walk_back", "run", "run_back", "taunt", "hop_back", "dash_in", "jump", "crouch"]
# every role a mapping can assign; each becomes an animation in the built package
const ALL_ROLES = ["idle", "stagger", "hit_up", "hit_side", "hit_down", "strike_up", "strike_side",
		"strike_down", "dodge_up", "dodge_side", "dodge_down", "neutral", "walk_fwd", "walk_back", "run", "run_back", "taunt", "hop_back", "dash_in", "jump", "crouch"]
# character.json already has a "roles" LIST (["enemy", "player"]) that menu.gd and song_library.gd read,
# so the role -> animation table is written under this key instead
const ROLE_ANIMS_KEY = "role_anims"
const Pieces = preload("res://shot_pieces.gd")
const PART_NAMES = ["fly", "spawn", "impact"]      # the parts of a projectile
const PROJ_KINDS = ["bullet", "beam"]
const PROJECTILE_ANIM_PREFIX = "proj_"


# ---- the mapping -----------------------------------------------------------------------------------

static func new_mapping(fighter_name):
	return {"version": MAPPING_VERSION, "name": fighter_name, "use": "enemy", "scale": 2, "hold_seconds": 0.2,
			"roles": {}, "attacks": [], "speed": 1.0, "speeds": {}, "projectiles": {}, "variants": {}, "sequences": {}}


# the pose slots battle.gd looks up for this use
static func required_slots(use):
	if use == "player" or use == "both":
		return ["hit_up", "hit_side", "hit_down", "strike_up", "strike_side", "strike_down",
				"dodge_up", "dodge_side", "dodge_down"]
	return ["hit_up", "hit_side", "hit_down"]


# Brings any older mapping up to version 2 and fills in anything it lacks. Safe to call again and again.
# Version 1 kept "idle", "stagger" and "poses" as separate keys, with one frame per pose; each becomes a role
# whose range is that one frame (idle and stagger: the whole action), so the built result does not change.
static func upgrade_mapping(m):
	if not m.has("speed"):
		m["speed"] = 1.0
	if not m.has("speeds"):
		m["speeds"] = {}
	if not m.has("attacks"):
		m["attacks"] = []
	if not m.has("roles") or typeof(m["roles"]) != TYPE_DICTIONARY:
		m["roles"] = {}
	if not m.has("projectiles") or typeof(m["projectiles"]) != TYPE_DICTIONARY:
		m["projectiles"] = {}
	var roles = m["roles"]
	if m.has("idle"):
		var iid = str(m["idle"])
		if iid != "" and not roles.has("idle"):
			roles["idle"] = {"action": iid, "from": 0, "to": -1, "end": "loop"}
		m.erase("idle")
	if m.has("stagger"):
		var st = m["stagger"]
		if typeof(st) == TYPE_DICTIONARY and not st.empty() and not roles.has("stagger"):
			roles["stagger"] = {"action": str(st["action"]), "from": 0, "to": -1, "end": str(st.get("end", "hold"))}
		m.erase("stagger")
	if m.has("poses"):
		var poses = m["poses"]
		if typeof(poses) == TYPE_DICTIONARY:
			for slot in poses:
				var p = poses[slot]
				if slot == "stagger":                     # the oldest format: a one-frame stagger pose
					if not roles.has("stagger"):
						roles["stagger"] = {"action": str(p["action"]), "from": 0, "to": -1, "end": "hold"}
				elif not roles.has(slot):
					roles[slot] = {"action": str(p["action"]), "from": int(p["frame"]), "to": int(p["frame"]), "end": "hold"}
		m.erase("poses")
	if not m.has("variants") or typeof(m["variants"]) != TYPE_DICTIONARY:
		m["variants"] = {}
	if not m.has("sequences") or typeof(m["sequences"]) != TYPE_DICTIONARY:
		m["sequences"] = {}
	for e in m["attacks"]:
		if not e.has("name") or str(e["name"]) == "":
			e["name"] = free_attack_name(m, str(e.get("dir", "side")))
	m["version"] = MAPPING_VERSION
	return m


# ---- height -------------------------------------------------------------------------------------------
# Any slot's animation (pose, movement, idle, defeated, a variant) may be raised: its entry carries "lift" (sprite px, before the
# scale) and "lift_shape": "jump" (up and down across the frames) or "held" (that high all the way). The builder moves the picture
# itself, so the fight, the previews and the ghosts all show it. (Attacks have their own leap, "air".)

# A jump described like an attack's leap: "lift" (peak px), "lift_take" (frame where the feet leave the ground),
# "lift_apex" (highest frame), "lift_from" (first landing frame), "lift_land" (px up when landing starts), "lift_down"
# (come down across the landing frames). Frame numbers are the action's. `last` is the slot's last frame.
static func jump_height(r, x, last):
	var peak = float(r.get("lift", 0.0))
	var land = float(r.get("lift_land", 0.0))
	peak = max(peak, land)
	if peak <= 0.0:
		return 0.0
	var take = float(r.get("lift_take", 0))
	var apex = max(float(r.get("lift_apex", take)), take)
	var from = max(float(r.get("lift_from", last + 1)), apex + 1.0)
	if x < apex:
		if x <= take:
			return 0.0
		var s = (x - take) / (apex - take)
		return peak * (1.0 - (1.0 - s) * (1.0 - s))
	if x < from:
		var s2 = (x - apex) / max(from - apex, 1.0)
		return peak + (land - peak) * s2 * s2
	if not bool(r.get("lift_down", false)):
		return land
	var ground = float(r.get("lift_ground", -1))
	if ground >= 0.0:
		if x >= ground:
			return 0.0
		last = max(ground - 1.0, from)
	var u = clamp((x - from + 1.0) / max(last - from + 1.0 + (1.0 if ground >= 0.0 else 0.0), 1.0), 0.0, 1.0)
	return land * (1.0 - u * u)


# px frame `i` of the `n` the slot plays is raised; `first` is the action frame number of its first one
static func lift_at(r, i, n, first = 0):
	if r.has("lift_take"):
		return jump_height(r, float(first + i), float(first + n - 1))
	var h = float(r.get("lift", 0.0))          # mappings saved before the frame controls
	if h <= 0.0:
		return 0.0
	if str(r.get("lift_shape", "jump")) == "held":
		return h
	var u = (i + 0.5) / max(float(n), 1.0)
	return h * 4.0 * u * (1.0 - u)


static func _raised(fr, h):
	if h < 0.5:
		return fr
	var up = fr.duplicate()
	up.y = int(round(fr.y - h))
	return up


# the height of a pose's still picture, action frame `i`
static func _pose_lift(r, a, rng, i):
	if not r.has("lift_take"):
		return float(r.get("lift", 0.0))
	var last = rng[1] if rng[1] > rng[0] else a.frames.size() - 1
	return jump_height(r, float(i), float(last))


# sets the height of the slot's entry that plays frames from_i..to_i of action aid, default or variant. `jump` holds the
# "lift..." keys (see jump_height); no height in it removes them.
const LIFT_KEYS = ["lift", "lift_shape", "lift_take", "lift_apex", "lift_from", "lift_land", "lift_down", "lift_ground"]


static func set_lift(m, slot, aid, from_i, to_i, jump):
	for r in [role_of(m, slot)] + Array(variants_of(m, slot)):
		if not _same_range(r, str(int(aid)), from_i, to_i):
			continue
		for k in LIFT_KEYS:
			r.erase(k)
		if float(jump.get("lift", 0.0)) > 0.0 or float(jump.get("lift_land", 0.0)) > 0.0:
			for k in jump:
				r[k] = jump[k]
		return true
	return false


# ---- roles -------------------------------------------------------------------------------------------

# the role's dictionary {"action", "from", "to", "end", optional "speed"}, or null when it is not assigned
static func role_of(m, role):
	return m["roles"].get(role, null)


# the action the idle loop plays, or "" when none is chosen
static func idle_id(m):
	var r = role_of(m, "idle")
	if r == null:
		return ""
	return str(r["action"])


# assigns a role a range of frames of one action. to = -1 means "through the last frame".
# speed is optional: left out, the action's own entry in "speeds" applies.
static func set_role(m, role, aid, from_i, to_i, end = "hold", speed = null):
	var r = {"action": str(int(aid)), "from": int(from_i), "to": int(to_i), "end": str(end)}
	if speed != null:
		r["speed"] = float(speed)
	m["roles"][role] = r


static func set_idle(m, aid):
	set_role(m, "idle", aid, 0, -1, "loop")


# the enemy's stagger plays the whole action; end is "hold" (stay on the last frame) or "loop"
static func set_stagger(m, aid, end):
	set_role(m, "stagger", aid, 0, -1, end)


# a pose slot (hit_up, strike_side ...) shown as one frame of an action
static func set_pose(m, slot, aid, frame):
	set_role(m, slot, aid, frame, frame, "hold")


# playback speed of an action: the overall speed times that action's own (1 = as drawn)
static func speed_of(m, aid):
	var s = float(m.get("speed", 1.0)) * float(m.get("speeds", {}).get(str(int(aid)), 1.0))
	return clamp(s, 0.1, 10.0)


static func set_speed(m, aid, v):
	var key = str(int(aid))
	if abs(v - 1.0) < 0.001:
		m["speeds"].erase(key)
	else:
		m["speeds"][key] = float(v)


# playback speed of a role: its own "speed" if it has one, else the speed of its action (see speed_of)
static func role_speed(m, role):
	return part_speed(m, role_of(m, role))


# the same for any {"action", "speed"?} dictionary: a role, or a part of a projectile
static func part_speed(m, r):
	if r.has("speed"):
		return clamp(float(m.get("speed", 1.0)) * float(r["speed"]), 0.1, 10.0)
	return speed_of(m, r["action"])


# [first, last] frame index a role plays inside its action ("to": -1 = the last frame), or null when the
# action does not exist. The numbers are NOT checked against the action here: validate() does that.
static func role_range(src, r):
	var a = src.action(r["action"])
	if a == null:
		return null
	var to_i = int(r.get("to", -1))
	if to_i < 0:
		to_i = a.frames.size() - 1
	return [int(r.get("from", 0)), to_i]


# The part of an action a role plays, shaped like an action so MugenSource's timing helpers
# (action_seconds, frame_index_at) work on it:
#   {"frames": [...], "loop_start": index inside the slice or null, "first": the action index of its first frame}
# The whole action gives back the action's own LoopStart.
static func slice_of(a, from_i, to_i):
	var frames = []
	for i in range(from_i, to_i + 1):
		frames.append(a.frames[i])
	var ls = null
	if a.loop_start != null and int(a.loop_start) >= from_i:
		ls = min(int(a.loop_start) - from_i, frames.size())
	return {"frames": frames, "loop_start": ls, "first": from_i}


static func set_attack(m, aid, dir, anticipation, name = ""):
	var key = str(int(aid))
	for e in m["attacks"]:
		if str(e["action"]) == key:
			e["dir"] = dir
			e["anticipation"] = int(anticipation)
			if name != "" and not attack_name_taken(m, name, key):
				e["name"] = name
			return
	var fresh = name if (name != "" and not attack_name_taken(m, name)) else free_attack_name(m, dir)
	m["attacks"].append({"action": key, "dir": dir, "anticipation": int(anticipation), "name": fresh})


static func attack_entry(m, aid):
	var key = str(int(aid))
	for e in m["attacks"]:
		if str(e["action"]) == key:
			return e
	return null


# ---- named attacks and response variants ------------------------------------------------------------
# Several attacks may share a direction. The one that comes FIRST in the mapping's list is that direction's default:
# a chart note that names no move (or an unknown one) gets it. A note can name another by its "name".
# A hit / strike / dodge slot can likewise hold more animations: roles[slot] is its default (the first assigned),
# mapping["variants"][slot] the others.

static func valid_name(n):
	return valid_projectile_id(n)


# is an attack already called this? (`except_action`: that action's own entry does not count)
static func attack_name_taken(m, name, except_action = ""):
	for e in m["attacks"]:
		if str(e.get("name", "")) == name and str(e["action"]) != str(except_action):
			return true
	return false


# the first of up_1, up_2 ... that no attack uses
static func free_attack_name(m, dir):
	var n = 1
	while attack_name_taken(m, "%s_%d" % [dir, n]):
		n += 1
	return "%s_%d" % [dir, n]


# the attack's name, or ""
static func attack_name(m, aid):
	var e = attack_entry(m, aid)
	return "" if e == null else str(e.get("name", ""))


# "" when renamed, else the reason it was not
static func rename_attack(m, aid, name):
	var e = attack_entry(m, aid)
	if e == null:
		return "That action is not an attack yet."
	if not valid_name(name):
		return "A name may only use a-z, 0-9 and _ (and cannot be empty)."
	if attack_name_taken(m, name, aid):
		return "Another attack is already called '%s'." % name
	e["name"] = name
	return ""


# the attacks of one direction, default first
static func attacks_of_dir(m, dir):
	var out = []
	for e in m["attacks"]:
		if str(e["dir"]) == dir:
			out.append(e)
	return out


# makes this attack the default of its direction (it moves ahead of the others of that direction)
static func make_default_attack(m, aid):
	var e = attack_entry(m, aid)
	if e == null:
		return false
	var first = attacks_of_dir(m, str(e["dir"]))[0]
	if first == e:
		return true
	m["attacks"].erase(e)
	m["attacks"].insert(m["attacks"].find(first), e)
	return true


static func variants_of(m, slot):
	return m["variants"].get(slot, [])


static func _free_variant_name(m, slot):
	var n = 1
	while true:
		var cand = "alt%d" % n
		var used = false
		for v in variants_of(m, slot):
			if str(v["name"]) == cand:
				used = true
		if not used:
			return cand
		n += 1


# Adds another animation to a slot that can have several (VARIANT_SLOTS; the slot must already have its default).
# "" when added, else the reason it was not. contact is [first, last] or null.
static func add_variant(m, slot, name, aid, from_i, to_i, contact = null):
	if not VARIANT_SLOTS.has(slot):
		return "'%s' keeps a single animation." % slot
	if not m["roles"].has(slot):
		return "Give '%s' its default animation first." % slot
	if not valid_name(name) or name == "default":
		return "A variant name may only use a-z, 0-9 and _, and cannot be 'default'."
	for v in variants_of(m, slot):
		if str(v["name"]) == name:
			return "'%s' already has a variant called '%s'." % [slot, name]
	var r = {"name": name, "action": str(int(aid)), "from": int(from_i), "to": int(to_i), "end": "loop" if MOVE_ROLES.has(slot) else "hold"}
	if contact != null:
		r["contact"] = [int(contact[0]), int(contact[1])]
	if not m["variants"].has(slot):
		m["variants"][slot] = []
	m["variants"][slot].append(r)
	return ""


static func remove_variant(m, slot, name):
	var vs = variants_of(m, slot)
	for i in range(vs.size()):
		if str(vs[i]["name"]) == name:
			vs.remove(i)
			break
	if vs.empty():
		m["variants"].erase(slot)


# A name for a variant nobody named: v2, v3 ... (the default is the first animation, so the next one is the second)
static func auto_variant_name(m, slot):
	var n = variants_of(m, slot).size() + 2
	while true:
		var used = false
		for v in variants_of(m, slot):
			if str(v["name"]) == "v%d" % n:
				used = true
		if not used:
			return "v%d" % n
		n += 1


# THE way to give a slot an animation. The first one assigned to a slot is its default; assigning a different one to a slot that
# already has one adds it as a variant by itself (named `name`, or v2, v3 ...); assigning the same one again just updates it. Slots
# that keep a single animation (idle, stagger) are replaced. Returns {"kind": "default" | "variant" | "updated" | "replaced",
# "name": the variant's name or "", "problem": "" or why nothing was done}. contact is [first, last] or null.
static func assign_animation(m, slot, aid, from_i, to_i, end = "hold", name = "", contact = null):
	var out = {"kind": "default", "name": "", "problem": ""}
	var key = str(int(aid))
	var cur = role_of(m, slot)
	var same = _same_range(cur, key, from_i, to_i)
	if cur == null:
		set_role(m, slot, aid, from_i, to_i, end)
		if contact != null:
			set_contact(m, slot, contact[0], contact[1])
		return out
	if not VARIANT_SLOTS.has(slot):
		set_role(m, slot, aid, from_i, to_i, end)
		out["kind"] = "updated" if same else "replaced"
		return out
	if same:
		var keep_speed = cur.get("speed", null)
		var keep_contact = cur.get("contact", null)
		set_role(m, slot, aid, from_i, to_i, end, keep_speed)
		if contact != null:
			set_contact(m, slot, contact[0], contact[1])
		elif keep_contact != null:
			m["roles"][slot]["contact"] = keep_contact
		out["kind"] = "updated"
		return out
	for v in variants_of(m, slot):
		if _same_range(v, key, from_i, to_i):
			v["end"] = str(end)
			if contact != null:
				v["contact"] = [int(contact[0]), int(contact[1])]
			out["kind"] = "updated"
			out["name"] = str(v["name"])
			return out
	var vname = name if name != "" else auto_variant_name(m, slot)
	var why = add_variant(m, slot, vname, aid, from_i, to_i, contact)
	if why != "":
		out["problem"] = why
		return out
	for v2 in variants_of(m, slot):
		if str(v2["name"]) == vname:
			v2["end"] = str(end)
	out["kind"] = "variant"
	out["name"] = vname
	return out


static func _same_range(r, key, from_i, to_i):
	return r != null and str(r["action"]) == key and int(r.get("from", 0)) == int(from_i) and int(r.get("to", -1)) == int(to_i)


# Removes one animation of a slot: `name` "" is the default, otherwise a variant. When the default goes, the first variant becomes
# the new default. Returns false when there was nothing to remove.
static func remove_animation(m, slot, name = ""):
	if name == "":
		if not m["roles"].has(slot):
			return false
		m["roles"].erase(slot)
		_promote_variant(m, slot)
		return true
	var before = variants_of(m, slot).size()
	remove_variant(m, slot, name)
	return before != variants_of(m, slot).size()


# swaps a variant with the slot's default: the old default becomes a variant (called alt1, alt2 ...)
static func make_variant_default(m, slot, name):
	var vs = variants_of(m, slot)
	for i in range(vs.size()):
		if str(vs[i]["name"]) == name:
			var promoted = vs[i].duplicate(true)
			promoted.erase("name")
			var old = m["roles"][slot].duplicate(true)
			old["name"] = _free_variant_name(m, slot)
			old.erase("speed")
			vs[i] = old
			m["roles"][slot] = promoted
			return true
	return false


# when a slot lost its default (its action was cleared) the first variant takes its place
static func _promote_variant(m, slot):
	var vs = variants_of(m, slot)
	if vs.empty():
		return
	var v = vs[0].duplicate(true)
	v.erase("name")
	m["roles"][slot] = v
	vs.remove(0)
	if vs.empty():
		m["variants"].erase(slot)


# ---- projectiles -----------------------------------------------------------------------------------

static func valid_projectile_id(pid):
	var t = str(pid)
	if t == "":
		return false
	for c in t:
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return false
	return true


# {name: frame range} of every animation a projectile uses, whether it is made of pieces or of the three older parts
static func part_refs(pr):
	var out = {}
	if pr.has("pieces"):
		for i in range(pr["pieces"].size()):
			out["piece%d" % i] = pr["pieces"][i]
	else:
		for part in PART_NAMES:
			if pr.has(part):
				out[part] = pr[part]
	return out


static func projectile_ids(m):
	var ids = m["projectiles"].keys()
	ids.sort()
	return ids


# creates the projectile if it is new; the kind is "bullet" or "beam"
static func set_projectile(m, pid, kind = "bullet"):
	if not m["projectiles"].has(pid):
		m["projectiles"][pid] = {}
	m["projectiles"][pid]["kind"] = str(kind)


# part is "fly", "spawn" or "impact": a range of frames of one action (to = -1: through the last frame).
# The flying part loops; the others play once. speed is optional (see part_speed).
static func set_projectile_part(m, pid, part, aid, from_i = 0, to_i = -1, speed = null):
	var r = {"action": str(int(aid)), "from": int(from_i), "to": int(to_i), "end": "loop" if part == "fly" else "hold"}
	if speed != null:
		r["speed"] = float(speed)
	var pr = m["projectiles"][pid]
	if not pr.has("pieces"):
		pr[part] = r
		return
	for piece in pr["pieces"]:
		if str(piece.get("part", "")) == part:
			for k in r:
				piece[k] = r[k]
			return
	for d in Pieces.preset("Beam" if str(pr.get("kind", "")) == "beam" else "Bullet"):
		if d["part"] == part:
			for k in r:
				d[k] = r[k]
			d["hits"] = d.get("hits", false) and pr["pieces"].empty()
			pr["pieces"].append(d)


# deletes a projectile; attacks that fired it go back to melee
static func remove_projectile(m, pid):
	m["projectiles"].erase(pid)
	for e in m["attacks"]:
		if str(e.get("projectile", "")) == str(pid):
			_make_melee(e)


# [[projectile, part], ...] that use this action
static func projectile_parts_of(m, aid):
	var key = str(int(aid))
	var out = []
	for pid in projectile_ids(m):
		var refs = part_refs(m["projectiles"][pid])
		for name in refs:
			if str(refs[name]["action"]) == key:
				out.append([pid, str(refs[name].get("part", "fly" if m["projectiles"][pid].has("pieces") else name))])
	return out


static func _make_melee(e):
	for k in ["style", "projectile", "fire_frame", "muzzle"]:
		e.erase(k)


# Makes an attack that is already mapped fire a projectile. fire_frame is a frame of the attack's action;
# muzzle is where the projectile comes out, in px from the fighter's feet (a Vector2 or [x, y], y negative =
# up). Leave muzzle out to keep the one already set. false when the attack is not mapped.
static func set_attack_ranged(m, aid, pid, fire_frame, muzzle = null):
	var e = attack_entry(m, aid)
	if e == null:
		return false
	e["style"] = "ranged"
	e["projectile"] = str(pid)
	e["fire_frame"] = int(fire_frame)
	if muzzle != null:
		if typeof(muzzle) == TYPE_VECTOR2:
			e["muzzle"] = [int(round(muzzle.x)), int(round(muzzle.y))]
		else:
			e["muzzle"] = [int(round(float(muzzle[0]))), int(round(float(muzzle[1])))]
	return true


static func set_attack_melee(m, aid):
	var e = attack_entry(m, aid)
	if e != null:
		_make_melee(e)


# Marks which frames of a hit / strike / dodge role are its contact (action frame numbers, inclusive).
# set_role() and set_pose() start the role afresh, so they clear the mark.
static func set_contact(m, role, from_i, to_i):
	m["roles"][role]["contact"] = [int(from_i), int(to_i)]


static func clear_contact(m, role):
	m["roles"][role].erase("contact")


# Splits a hit / strike / dodge role into startup / contact / recovery, the way an enemy attack is split:
#   contact  = from the first to the last frame with an attack box (Clsn1) inside the role's range,
#              or the frames the role marks as "contact"
#   startup  = the frames of the range before it        recovery = the frames after it
# With neither a mark nor an attack box (a hit reaction or a dodge normally has none) the FIRST frame is
# the contact and the rest is recovery. A one-frame role is therefore all contact.
# Returns {"startup": [action frame numbers], "contact": [...], "recovery": [...],
#          "source": "marked" | "clsn1" | "default"}.   The role must pass validate() first.
static func role_parts(src, r):
	var a = src.action(r["action"])
	var rng = role_range(src, r)
	var first = -1
	var last = -1
	var source = "default"
	if r.has("contact"):
		first = int(r["contact"][0])
		last = int(r["contact"][1])
		source = "marked"
	else:
		for i in range(rng[0], rng[1] + 1):
			if not a.frames[i].clsn1.empty():
				if first < 0:
					first = i
				last = i
		if first >= 0:
			source = "clsn1"
		else:
			first = rng[0]
			last = rng[0]
	var out = {"startup": [], "contact": [], "recovery": [], "source": source}
	for i in range(rng[0], rng[1] + 1):
		if i < first:
			out["startup"].append(i)
		elif i <= last:
			out["contact"].append(i)
		else:
			out["recovery"].append(i)
	return out


# remove every role this action has (idle, stagger, poses, attack)
static func clear_action(m, aid):
	var key = str(int(aid))
	for role in m["roles"].keys():
		if str(m["roles"][role]["action"]) == key:
			m["roles"].erase(role)
	for slot in m["variants"].keys():
		var vs = m["variants"][slot]
		for i in range(vs.size() - 1, -1, -1):
			if str(vs[i]["action"]) == key:
				vs.remove(i)
		if vs.empty():
			m["variants"].erase(slot)
		if not m["roles"].has(slot):
			_promote_variant(m, slot)
	for pid in m["projectiles"].keys():
		var pr = m["projectiles"][pid]
		var removed = false
		if pr.has("pieces"):
			for i in range(pr["pieces"].size() - 1, -1, -1):
				if str(pr["pieces"][i]["action"]) == key:
					pr["pieces"].remove(i)
					removed = true
		else:
			for part in PART_NAMES:
				if pr.has(part) and str(pr[part]["action"]) == key:
					pr.erase(part)
					removed = true
		if not removed or not part_refs(pr).empty():
			continue
		# nothing left in it and nothing fires it: remove it, or it would block the build
		var used = false
		for e in m["attacks"]:
			if str(e.get("projectile", "")) == str(pid) and str(e["action"]) != key:
				used = true
		if not used:
			m["projectiles"].erase(pid)
	for i in range(m["attacks"].size() - 1, -1, -1):
		if str(m["attacks"][i]["action"]) == key:
			m["attacks"].remove(i)


# short labels for every role the action has, e.g. ["IDLE", "ATK side", "hit_up"]
static func roles_of(m, aid):
	var key = str(int(aid))
	var out = []
	var r = role_of(m, "idle")
	if r != null and str(r["action"]) == key:
		out.append("IDLE")
	r = role_of(m, "stagger")
	if r != null and str(r["action"]) == key:
		out.append("DEFEATED")
	for mr in MOVE_ROLES:
		r = role_of(m, mr)
		if r != null and str(r["action"]) == key:
			out.append("MOVE " + mr)
	var e = attack_entry(m, aid)
	if e != null:
		out.append("ATK " + str(e["dir"]))
		if str(e.get("style", "melee")) == "ranged":
			out.append("fires " + str(e.get("projectile", "?")))
	for slot in POSE_SLOTS:
		r = role_of(m, slot)
		if r != null and str(r["action"]) == key:
			out.append(slot)
	for slot in VARIANT_SLOTS:
		for v in variants_of(m, slot):
			if str(v["action"]) == key:
				out.append("%s (%s)" % [slot, v["name"]])
	for pp in projectile_parts_of(m, aid):
		out.append("PROJ %s %s" % [pp[0], pp[1]])
	return out


# ---- attack anatomy --------------------------------------------------------------------------------

# {"startup": [frame indexes], "contact": [...], "recovery": [...]}; empty lists if no attack boxes
static func attack_parts(src, a, e = null):
	var out = {"startup": [], "contact": [], "recovery": []}
	var af = strike_frames_of(src, a, e)
	if af.empty():
		return out
	var first = af[0]
	var last = af[af.size() - 1]
	for i in range(a.frames.size()):
		if i < first:
			out["startup"].append(i)
		elif i <= last:
			out["contact"].append(i)
		else:
			out["recovery"].append(i)
	return out


# the suggestion for a ranged attack's fire frame: the first frame with an attack box
static func default_fire_frame(src, a, e = null):
	var c = attack_parts(src, a, e)["contact"]
	return int(c[0]) if not c.empty() else 0


# the engine's own default: hold two thirds of the way through the startup
static func default_anticipation(src, a, e = null):
	var n = attack_parts(src, a, e)["startup"].size()
	if a.get("virtual", false) and int(a.get("elastic_frame", -1)) >= 0 and n > 0:
		return int(clamp(int(a["elastic_frame"]), 0, n - 1))        # the frame the author chose to hold on
	return int(clamp(int(n * 2.0 / 3.0), 0, max(n - 1, 0)))


# ---- sequences and aerial moves ------------------------------------------------------------------------

# the mapping's sequences, {name: {"id", "steps", "elastic"}}
static func sequences_of(m):
	return m.get("sequences", {})


static func sequence_id(m, name):
	var s = sequences_of(m).get(name, null)
	return int(s["id"]) if s != null else -1


# the name of the sequence that has this id, or ""
static func sequence_name_of(m, aid):
	for name in sequences_of(m):
		if int(sequences_of(m)[name]["id"]) == int(aid):
			return name
	return ""


# a new, empty sequence. `name` may be "" (one is made up: seq_1, seq_2 ...). Returns its name, or "" when the name is not valid
# or already taken. Its id is the next free one from MugenSource.SEQUENCE_BASE + 1.
static func add_sequence(m, name = ""):
	var seqs = m["sequences"]
	if name == "":
		var n = 1
		while seqs.has("seq_%d" % n):
			n += 1
		name = "seq_%d" % n
	if not valid_name(name) or seqs.has(name):
		return ""
	var used = {}
	for k in seqs:
		used[int(seqs[k]["id"])] = true
	var id = MugenSource.SEQUENCE_BASE + 1
	while used.has(id):
		id += 1
	seqs[name] = {"id": id, "steps": [], "elastic": -1}
	return name


static func rename_sequence(m, old, new):
	var seqs = m["sequences"]
	if not seqs.has(old) or old == new or not valid_name(new) or seqs.has(new):
		return false
	seqs[new] = seqs[old]
	seqs.erase(old)
	return true


# removes the sequence and everything mapped to it (its attack, its roles ...)
static func remove_sequence(m, name):
	var seqs = m["sequences"]
	if not seqs.has(name):
		return false
	clear_action(m, int(seqs[name]["id"]))
	seqs.erase(name)
	return true


# adds a clip at the end (to_i -1 = through the last frame); returns the new number of steps
static func add_step(m, name, aid, from_i = 0, to_i = -1, speed = 1.0):
	var seq = m["sequences"].get(name, null)
	if seq == null:
		return -1
	seq["steps"].append({"action": str(int(aid)), "from": int(from_i), "to": int(to_i), "speed": float(speed)})
	return seq["steps"].size()


static func remove_step(m, name, idx):
	var seq = m["sequences"].get(name, null)
	if seq == null or idx < 0 or idx >= seq["steps"].size():
		return false
	seq["steps"].remove(idx)
	var e = int(seq.get("elastic", -1))
	if e == idx:
		seq["elastic"] = -1
	elif e > idx:
		seq["elastic"] = e - 1
	return true


# moves a step earlier (delta -1) or later (+1); the elastic mark follows its step
static func move_step(m, name, idx, delta):
	var seq = m["sequences"].get(name, null)
	if seq == null:
		return false
	var to = idx + int(delta)
	if idx < 0 or idx >= seq["steps"].size() or to < 0 or to >= seq["steps"].size():
		return false
	var step = seq["steps"][idx]
	seq["steps"][idx] = seq["steps"][to]
	seq["steps"][to] = step
	var e = int(seq.get("elastic", -1))
	if e == idx:
		seq["elastic"] = to
	elif e == to:
		seq["elastic"] = idx
	return true


static func set_step_speed(m, name, idx, speed):
	var seq = m["sequences"].get(name, null)
	if seq == null or idx < 0 or idx >= seq["steps"].size():
		return false
	seq["steps"][idx]["speed"] = clamp(float(speed), 0.1, 10.0)
	return true


# the step whose last frame the wind-up holds on when there is spare time; -1 clears it
static func set_elastic(m, name, idx):
	var seq = m["sequences"].get(name, null)
	if seq == null or idx >= seq["steps"].size():
		return false
	seq["elastic"] = int(idx) if idx >= 0 else -1
	return true


# What an attack's frames do while a HOLD note lasts: "hold" keeps the last strike frame up, "loop" plays the strike frames over and over
# (a barrage). Without a choice a melee attack holds and a ranged one loops.
static func set_attack_channel(m, aid, mode):
	var e = attack_entry(m, aid)
	if e == null:
		return false
	e["channel"] = str(mode) if str(mode) in ["loop", "range"] else "hold"
	return true


# How the player dodges (see the header): mode "move_anim" or "move", distance and hop in px before scaling (0 = the default).
static func set_dodge(m, mode, distance, hop):
	m["dodge"] = {"mode": "move" if str(mode) == "move" else "move_anim", "distance": max(float(distance), 0.0), "hop": max(float(hop), 0.0)}


# An attack that leaps: during the wind-up the enemy rises to `peak` px above the ground and arrives `land` px above it at the
# strike (0 = on the ground), then comes down. Both 0 removes it. false when the attack is not mapped.
static func set_attack_air(m, aid, peak, land, takeoff = -1, apex = -1, descend = false):
	var e = attack_entry(m, aid)
	if e == null:
		return false
	if float(peak) <= 0.0 and float(land) <= 0.0:
		e.erase("air")
	else:
		var air = {"peak": int(round(max(float(peak), 0.0))), "land": int(round(max(float(land), 0.0)))}
		if int(takeoff) >= 0:
			air["takeoff"] = int(takeoff)
		if int(apex) >= 0:
			air["apex"] = int(apex)
		if descend:
			air["descend"] = true
		e["air"] = air
	return true


# The frames of an attack that count as its strike: the attack's own range when it has one, else the frames with attack boxes.
static func strike_frames_of(src, a, e = null):
	if e != null and e.has("strike"):
		var out = []
		for i in range(int(e["strike"][0]), int(e["strike"][1]) + 1):
			if i >= 0 and i < a.frames.size():
				out.append(i)
		return out
	return src.attack_frames(a)


# Marks which frames are the strike (inclusive), for an action with no attack boxes or boxes in the wrong places. false when not mapped.
static func set_attack_strike(m, aid, from_i, to_i):
	var e = attack_entry(m, aid)
	if e == null:
		return false
	e["strike"] = [int(min(from_i, to_i)), int(max(from_i, to_i))]
	return true


static func clear_attack_strike(m, aid):
	var e = attack_entry(m, aid)
	if e != null:
		e.erase("strike")

# ---- suggestions from the usual MUGEN action numbers ------------------------------------------------------
# MUGEN fighters follow one numbering: 0 stand, 20 / 21 walk forward / back, 100 run forward, 105 hop back, 40 jump start,
# 41 / 42 / 43 the jump in the air (neutral / forward / back), 47 landing, 600 to 699 air attacks. These are SUGGESTIONS: the
# author's own animations may differ, so look at them in the preview.
const MOVE_SUGGESTIONS = [["neutral", 0], ["walk_fwd", 20], ["walk_back", 21], ["run", 100], ["run_back", 105], ["taunt", 195], ["jump", 41], ["crouch", 11]]


# Fills the movement roles that are still empty from the usual action numbers. Returns what it did, one line each.
static func suggest_movement(src, m, overwrite = false):
	var said = []
	for pair in MOVE_SUGGESTIONS:
		var role = pair[0]
		var aid = pair[1]
		var a = src.action(aid)
		if a == null or src.is_blank_action(a) or not a.attack_frames.empty() or a.get("virtual", false):
			continue
		if role_of(m, role) != null and not overwrite:
			continue
		set_role(m, role, aid, 0, -1, "loop")
		said.append("%s = action %d" % [role, aid])
	return said


# Makes the jump sequences a fighter's standard actions allow: jump / jump_fwd / jump_back (start, the air animation, landing)
# and air_<id> for each air attack 600-699 that has attack boxes (start, the first half of the jump, the attack, landing).
# The air step is elastic (the wind-up holds there when there is spare time). Names already taken are left alone.
# Returns the names made.
static func suggest_sequences(src, m):
	var made = []
	var start = src.action(40)
	var land = src.action(47)
	if start == null or land == null:
		return made
	for pair in [["jump", 41], ["jump_fwd", 42], ["jump_back", 43]]:
		var air = src.action(pair[1])
		if air == null:
			continue
		var n = add_sequence(m, pair[0])
		if n == "":
			continue
		add_step(m, n, 40, 0, -1, 1.0)
		add_step(m, n, pair[1], 0, -1, 1.0)
		add_step(m, n, 47, 0, -1, 1.0)
		set_elastic(m, n, 1)
		made.append(n)
	var rise = src.action(41)
	if rise == null:
		return made
	var rise_end = max(0, int(rise.frames.size() / 2) - 1)
	for aid in src.action_ids():
		if aid < 600 or aid > 699 or aid >= MugenSource.SEQUENCE_BASE:
			continue
		var a = src.action(aid)
		if a.attack_frames.empty() or attack_entry(m, aid) != null:
			continue
		var n2 = add_sequence(m, "air_%d" % aid)
		if n2 == "":
			continue
		add_step(m, n2, 40, 0, -1, 1.0)
		add_step(m, n2, 41, 0, rise_end, 1.0)
		add_step(m, n2, aid, 0, -1, 1.0)
		add_step(m, n2, 47, 0, -1, 1.0)
		set_elastic(m, n2, 1)
		made.append(n2)
	return made


# ---- checking --------------------------------------------------------------------------------------

# every reason this mapping cannot be built yet, in plain words. Empty = ready.
static func validate(src, m):
	upgrade_mapping(m)
	src.apply_sequences(m["sequences"])
	var problems = []
	problems.append_array(src.sequence_problems)
	var use = str(m.get("use", "enemy"))
	if use != "enemy" and use != "player" and use != "both":
		problems.append("'use' must be enemy, player or both")
	var scale = float(m.get("scale", 1))
	if scale < 0.05 or scale > 16.0:
		problems.append("scale must be between 0.05 and 16")
	if not FILTERS.has(str(m.get("filter", "auto"))):
		problems.append("filter must be auto, nearest or smooth")
	if float(m.get("hold_seconds", 0.2)) <= 0.0:
		problems.append("hold_seconds must be above 0")
	if float(m["speed"]) < 0.25 or float(m["speed"]) > 4.0:
		problems.append("overall speed must be between 0.25 and 4")
	for k in m["speeds"]:
		if float(m["speeds"][k]) < 0.25 or float(m["speeds"][k]) > 4.0:
			problems.append("speed of action %s must be between 0.25 and 4" % k)
	if use != "player":
		var sr = role_of(m, "stagger")
		if sr == null:
			problems.append("Defeated: no animation chosen (what the enemy does when its rhythm breaks)")
		else:
			problems.append_array(_role_problems(src, "Defeated", sr))

	var ir = role_of(m, "idle")
	if ir == null:
		problems.append("Idle: no action chosen (the loop that plays while standing)")
	else:
		problems.append_array(_role_problems(src, "Idle", ir))

	for slot in required_slots(use):
		if not m["roles"].has(slot):
			problems.append("Pose '%s' is not assigned" % slot)
	for role in m["roles"]:
		if not ALL_ROLES.has(role):
			problems.append("Pose slot '%s' is not one the game uses" % role)
		elif POSE_SLOTS.has(role):
			problems.append_array(_role_problems(src, "Pose '%s'" % role, m["roles"][role], true))
		elif MOVE_ROLES.has(role):
			problems.append_array(_role_problems(src, "Movement '%s'" % role, m["roles"][role]))

	if use != "player" and m["attacks"].empty():
		problems.append("No attacks mapped: an enemy needs at least one attack action")
	var seen = {}
	for e in m["attacks"]:
		var id = str(e["action"])
		if seen.has(id):
			problems.append("Attack action %s is mapped twice" % id)
		seen[id] = true
		var a = src.action(id)
		if a == null:
			problems.append("Attack: action %s does not exist" % id)
			continue
		if not DIRS.has(str(e["dir"])):
			problems.append("Attack %s: direction must be up, side or down" % id)
		if strike_frames_of(src, a, e).empty():
			problems.append(("Attack %s has no attack boxes (Clsn1), so the game cannot tell when it hits. "
					+ "Mark its strike frames yourself, use it as a Pose instead, or pick another action") % id)
			continue
		var n = attack_parts(src, a, e)["startup"].size()
		if int(e["anticipation"]) < 0 or int(e["anticipation"]) > max(n - 1, 0):
			problems.append("Attack %s: anticipation frame %d is outside its %d startup frames"
					% [id, int(e["anticipation"]), n])
		var style = str(e.get("style", "melee"))
		if style != "melee" and style != "ranged":
			problems.append("Attack %s: style must be melee or ranged" % id)
		elif style == "ranged":
			var pid = str(e.get("projectile", ""))
			if not m["projectiles"].has(pid):
				problems.append("Attack %s fires projectile '%s', which does not exist" % [id, pid])
			var ff = int(e.get("fire_frame", -1))
			if ff < 0 or ff >= a.frames.size():
				problems.append("Attack %s: fire frame %d is outside the action (it has %d frames)" % [id, ff, a.frames.size()])
			var mz = e.get("muzzle", null)
			if typeof(mz) != TYPE_ARRAY or mz.size() != 2:
				problems.append("Attack %s fires a projectile but has no spawn point: click in the preview where it comes out" % id)

	for e in m["attacks"]:
		if e.has("air"):
			var air = e["air"]
			if typeof(air) != TYPE_DICTIONARY or float(air.get("peak", -1)) < 0.0 or float(air.get("land", -1)) < 0.0 \
					or float(air.get("peak", 0)) > 2000.0 or float(air.get("land", 0)) > 2000.0:
				problems.append("Attack %s: 'air' needs a peak and a land height between 0 and 2000 px" % e["action"])
			elif air.has("takeoff") or air.has("apex"):
				var a_air = src.action(e["action"])
				var n_up = attack_parts(src, a_air, e)["startup"].size() if a_air != null else 0
				var tk = int(air.get("takeoff", 0))
				var ap = int(air.get("apex", tk))
				if tk < 0 or tk > max(n_up - 1, 0) or ap < 0 or ap > max(n_up, 0) or ap < tk:
					problems.append("Attack %s: the leap's takeoff frame (%d) and highest frame (%d) must be in its %d startup frames, takeoff first" % [e["action"], tk, ap, n_up])
	for e in m["attacks"]:
		if e.has("strike"):
			var a_st = src.action(e["action"])
			var sk = e["strike"]
			if typeof(sk) != TYPE_ARRAY or sk.size() != 2 or a_st == null or int(sk[0]) < 0 or int(sk[1]) < int(sk[0]) or int(sk[1]) >= a_st.frames.size():
				problems.append("Attack %s: 'strike' must be two frame numbers inside the action, first before last" % e["action"])
	var seq_ids = {}
	for sname in m["sequences"]:
		var sid = int(m["sequences"][sname].get("id", 0))
		if seq_ids.has(sid):
			problems.append("Sequences '%s' and '%s' have the same id %d" % [seq_ids[sid], sname, sid])
		seq_ids[sid] = sname
		if not valid_name(sname):
			problems.append("Sequence name '%s' may only use a-z, 0-9 and _" % sname)

	var names = {}
	for e in m["attacks"]:
		var nm = str(e.get("name", ""))
		if not valid_name(nm):
			problems.append("Attack %s: its name '%s' may only use a-z, 0-9 and _" % [e["action"], nm])
		elif names.has(nm):
			problems.append("Two attacks are called '%s'" % nm)
		names[nm] = true
	for slot in m["variants"]:
		if not VARIANT_SLOTS.has(slot):
			problems.append("Variants: '%s' cannot have variants" % slot)
			continue
		if not m["roles"].has(slot):
			problems.append("'%s' has variants but no default animation" % slot)
		var vseen = {}
		for v in m["variants"][slot]:
			var vname = str(v.get("name", ""))
			var vlabel = "'%s' variant '%s'" % [slot, vname]
			if not valid_name(vname) or vname == "default":
				problems.append("%s: the name may only use a-z, 0-9 and _, and cannot be 'default'" % vlabel)
			elif vseen.has(vname):
				problems.append("%s: the name is used twice" % vlabel)
			vseen[vname] = true
			problems.append_array(_role_problems(src, vlabel, v, POSE_SLOTS.has(slot)))

	for pid in m["projectiles"]:
		var pr = m["projectiles"][pid]
		var label = "Projectile '%s'" % pid
		if not valid_projectile_id(pid):
			problems.append("%s: the name may only use a-z, 0-9 and _" % label)
		if not PROJ_KINDS.has(str(pr.get("kind", "bullet"))):
			problems.append("%s: kind must be bullet or beam" % label)
		if pr.has("pieces"):
			var hitting = 0
			for piece in pr["pieces"]:
				if piece.get("hits", false):
					hitting += 1
			if hitting != 1:
				problems.append("%s: exactly one piece must be ticked 'This one hits' (%d are)" % [label, hitting])
		elif not pr.has("fly"):
			problems.append("%s: no flying animation chosen" % label)
		var refs = part_refs(pr)
		for part in refs:
			problems.append_array(_role_problems(src, "%s %s" % [label, part], refs[part]))
	return problems


# every reason one role's assignment cannot be built, each starting with `label`
static func _role_problems(src, label, r, is_pose = false):
	var out = []
	var a = src.action(r.get("action", ""))
	if a == null:
		out.append("%s: action %s does not exist" % [label, r.get("action", "")])
		return out
	if a.frames.empty():
		out.append("%s: action %s has no frames" % [label, r["action"]])
		return out
	var n = a.frames.size()
	var from_i = int(r.get("from", 0))
	var to_i = int(r.get("to", -1))
	if to_i < 0:
		to_i = n - 1
	var range_ok = true
	if from_i == to_i:
		if from_i < 0 or from_i >= n:
			out.append("%s: frame %d is outside action %s (it has %d frames)" % [label, from_i, r["action"], n])
			range_ok = false
	elif from_i < 0 or to_i >= n or from_i > to_i:
		out.append("%s: frames %d to %d are not inside action %s (it has %d frames)" % [label, from_i, to_i, r["action"], n])
		range_ok = false
	if range_ok:
		var shown = 0
		for i in range(from_i, to_i + 1):
			if not src.is_blank_frame(a.frames[i]):
				shown += 1
		if shown == 0:
			out.append("%s: every frame it plays is blank (the sprites could not be imported); choose another action or range" % label)
	var end = str(r.get("end", "hold"))
	if end != "hold" and end != "loop":
		out.append("%s: 'end' must be hold or loop" % label)
	if r.has("speed") and (float(r["speed"]) < 0.25 or float(r["speed"]) > 4.0):
		out.append("%s: speed must be between 0.25 and 4" % label)
	if r.has("contact"):
		if not is_pose:
			out.append("%s: 'contact' only applies to hit, strike and dodge roles" % label)
		elif typeof(r["contact"]) != TYPE_ARRAY or r["contact"].size() != 2:
			out.append("%s: 'contact' must be [first frame, last frame]" % label)
		elif range_ok:                                     # the range itself is fine, so the mark can be compared with it
			var c0 = int(r["contact"][0])
			var c1 = int(r["contact"][1])
			if c0 > c1 or c0 < from_i or c1 > to_i:
				out.append("%s: contact frames %d to %d are not inside the frames it plays (%d to %d)" % [label, c0, c1, from_i, to_i])
	return out


# things worth knowing that do not stop a build
# The combos the character carries (character.json "combos"): for each combo, its attacks and when each lands, in seconds after the FIRST
# one lands (the timing is the preview's, ComboTime). A clip whose attack has since been removed is dropped; a combo needs at least two attacks.
# {name: {"moves": [{"move", "dir", "at"}], "span": seconds}}
static func build_combos(src, m):
	var out = {}
	var cs = m.get("combos", {})
	if typeof(cs) != TYPE_DICTIONARY:
		return out
	var names = {}
	for e in m.get("attacks", []):
		names[str(e["name"])] = true
	for cname in cs:
		var combo = cs[cname]
		if typeof(combo) != TYPE_DICTIONARY:
			continue
		var moves = ComboTime.moves_of(src, combo.get("clips", []), float(m.get("hold_seconds", 0.2)), names)
		if moves.size() < 2:
			continue
		out[str(cname)] = {"moves": moves, "span": moves[moves.size() - 1]["at"]}
	return out


static func notes(src, m):
	var out = []
	for e in m.get("attacks", []):
		if str(e.get("style", "")) == "ranged" and not m.get("projectiles", {}).has(str(e.get("projectile", ""))):
			out.append("Action %s is ranged but has no projectile: it will strike up close." % str(e.get("action", "?")))
	var cs = m.get("combos", {})
	if typeof(cs) == TYPE_DICTIONARY:
		var built = build_combos(src, m)
		var names = {}
		for e in m.get("attacks", []):
			names[str(e["name"])] = true
		for cname in cs:
			var clips = cs[cname].get("clips", []) if typeof(cs[cname]) == TYPE_DICTIONARY else []
			var gone = 0
			for c in clips:
				if c.get("kind", "") == "attack" and not names.has(str(c.get("move", ""))):
					gone += 1
			if gone > 0:
				out.append("Combo '%s': %d attack clip(s) no longer match a mapped attack and are left out of the character's combo" % [str(cname), gone])
			if not built.has(str(cname)) and not clips.empty():
				out.append("Combo '%s' has fewer than two attacks, so the character does not carry it (it is still there to preview)" % str(cname))
	if role_of(m, "walk_fwd") == null and role_of(m, "walk_back") == null and role_of(m, "run") == null and role_of(m, "run_back") == null:
		out.append("No walk or run is assigned (Movement in the mapper): when the fighters move they slide in their idle pose")
	elif role_of(m, "walk_fwd") == null:
		out.append("No 'walk forward' is assigned, so walking and running forward slide in the idle pose")
	else:
		if role_of(m, "walk_back") == null:
			out.append("No 'walk backward' is assigned: walking back plays the forward walk in reverse")
		if role_of(m, "run") == null:
			out.append("No 'run' is assigned: fast moves use the walk")
	for e in m["attacks"]:
		var a = src.action(e["action"])
		if a == null or strike_frames_of(src, a, e).empty():
			continue
		var parts = attack_parts(src, a, e)
		if parts["startup"].empty():
			out.append("Attack %s hits on its very first frame: nothing to telegraph, the enemy will stand in idle until the hit" % e["action"])
		elif parts["startup"].size() == 1:
			out.append("Attack %s has only one startup frame" % e["action"])
		if parts["recovery"].empty():
			out.append("Attack %s ends on its last attack frame, so that frame is held for %.1fs as its recovery" % [e["action"], RECOVERY_FALLBACK])
		if a.loop_start != null and int(a.loop_start) > 0:
			out.append("Attack %s has a LoopStart (frame %d); attacks play once, so the game ignores it" % [e["action"], int(a.loop_start)])
		for fr in a.frames:
			if int(fr.ticks) < 0:
				out.append("Attack %s has a 'hold forever' frame; it will show for %.2fs" % [e["action"], float(m["hold_seconds"])])
				break
	for slot in POSE_SLOTS:
		var r = role_of(m, slot)
		if r == null or not _role_problems(src, slot, r, true).empty():
			continue
		var rng = role_range(src, r)
		if rng[1] == rng[0]:
			continue                                       # one frame: nothing to split
		var parts = role_parts(src, r)
		var how = "from its attack boxes"
		if parts["source"] == "marked":
			how = "as you marked them"
		elif parts["source"] == "default" and slot.begins_with("strike"):
			how = "NO attack box in these frames, so the first frame counts as the contact: pick a range that includes the attack frames, or mark the contact"
		elif parts["source"] == "default":
			how = "no attack boxes, so the first frame counts as the contact"
		out.append("%s plays frames %d to %d of action %s: startup %d, contact %d, recovery %d (%s)" % [slot, rng[0], rng[1],
				r["action"], parts["startup"].size(), parts["contact"].size(), parts["recovery"].size(), how])
	for line in _blank_notes(src, m):
		out.append(line)
	var standing = measure_height(src, m)
	var sc = float(m.get("scale", 1))
	if standing > 0.0:
		out.append("It stands %d px tall in the sprites and will stand about %d px tall in the game (scale %s)" % [
				int(round(standing)), int(round(standing * sc)), str(stepify(sc, 0.001))])
	var ds = src.def_size()
	if ds["found"]:
		var want = suggested_scale(src)
		if abs(want - sc) > 0.05 * want:
			out.append("The .def asks for a scale of about %s (localcoord %s, xscale %s); this mapping uses %s" % [
					str(want), ("%dx%d" % [int(ds["localcoord"].x), int(ds["localcoord"].y)]) if ds["localcoord"] != null else "not given",
					str(ds["xscale"]), str(stepify(sc, 0.001))])
		if abs(float(ds["xscale"]) - float(ds["yscale"])) > 0.05 * float(ds["xscale"]):
			out.append("The .def has different xscale (%s) and yscale (%s); only xscale is used, so the sprites are not stretched" % [str(ds["xscale"]), str(ds["yscale"])])
	var used = {}
	for e in m["attacks"]:
		if str(e.get("style", "melee")) == "ranged":
			used[str(e.get("projectile", ""))] = true
	for pid in projectile_ids(m):
		var pr = m["projectiles"][pid]
		var refs = part_refs(pr)
		var ok = not refs.empty()
		var bits = []
		for part in refs:
			if not _role_problems(src, "", refs[part]).empty():
				ok = false
				break
			var rng = role_range(src, refs[part])
			bits.append("%s %d frames" % [part, rng[1] - rng[0] + 1])
		if not ok:
			continue
		out.append("Projectile '%s' (%s): %s. It is drawn on its own canvas, apart from the character" % [pid,
				str(pr.get("kind", "bullet")), PoolStringArray(bits).join(", ")])
		if not used.has(pid):
			out.append("Projectile '%s' is not fired by any attack yet" % pid)
	return out


# ---- loop points -----------------------------------------------------------------------------------

# the action's LoopStart as a frame index, clamped into the action. MUGEN loops back to the first
# frame when an action has no LoopStart, so that is 0 here too.
static func loop_start_of(a):
	if a.loop_start == null or a.frames.empty():
		return 0
	return int(clamp(int(a.loop_start), 0, a.frames.size() - 1))


# which of `n_slots` equal time slots (each showing what is on screen at its midpoint, as the idle
# is built) the loop restarts from: the first slot whose midpoint is at or after the LoopStart frame
static func loop_start_slot(src, a, n_slots, hold):
	var ls = loop_start_of(a)
	if ls <= 0:
		return 0
	var total = src.action_seconds(a, hold)
	if total <= 0.0:
		return 0
	var pre = 0.0
	for i in range(ls):
		pre += src.frame_seconds(a.frames[i], hold)
	return int(clamp(ceil(pre / total * n_slots - 0.5), 0, n_slots - 1))


# ---- building --------------------------------------------------------------------------------------

# returns {"ok": bool, "problems": [..], "dir": out_dir, "frames": n, "files": n}
# With `measure` (a dictionary) nothing is written: it is filled with what the build would weigh in memory once loaded.
static func build(src, m, out_dir, measure = null):
	upgrade_mapping(m)
	var problems = validate(src, m)
	if not problems.empty():
		return {"ok": false, "problems": problems}
	var hold = float(m.get("hold_seconds", 0.2))
	var scale = float(m.get("scale", 1))
	var use = str(m.get("use", "enemy"))

	var specs = {}      # spec key -> the MUGEN frame to draw
	var frames = {}     # frame id (what the game asks for) -> spec key

	# idle: N equal time slots, each showing whichever frame is on screen then
	var ir = role_of(m, "idle")
	var irng = role_range(src, ir)
	var ia = slice_of(src.action(ir["action"]), irng[0], irng[1])
	var orig_period = src.action_seconds(ia, hold)
	var period = orig_period / role_speed(m, "idle")
	var n_idle = int(clamp(ceil(period * IDLE_SLOTS_PER_SEC), 8, 48))
	var idle_ids = []
	for k in range(n_idle):
		var fi = src.frame_index_at(ia, (k + 0.5) / float(n_idle) * orig_period, hold)
		var id = "idle_%02d" % k
		frames[id] = _spec(specs, _raised(ia.frames[fi], lift_at(role_of(m, "idle"), fi, ia.frames.size(), ia.get("first", 0))))
		idle_ids.append(id)
	frames["idle"] = frames["idle_00"]
	var idle_loop_start = loop_start_slot(src, ia, n_idle, hold)

	# the old single-frame poses: the pose is the role's first CONTACT frame (see role_parts), with a 4-frame
	# recovery. That is the frames that follow it in its action (a one-frame role), or the rest of the role's
	# range (a longer one); else the pose is held. The full animation is written below, under "animations".
	for slot in m["roles"]:
		if not POSE_SLOTS.has(slot):
			continue
		var pr = m["roles"][slot]
		var a = src.action(pr["action"])
		var prng = role_range(src, pr)
		var k = role_parts(src, pr)["contact"][0]
		frames[slot] = _spec(specs, _raised(a.frames[k], _pose_lift(pr, a, prng, k)))
		var after = []
		if prng[1] > prng[0]:
			for i in range(k + 1, prng[1] + 1):
				after.append(i)
		else:
			for i in range(k + 1, a.frames.size()):
				after.append(i)
		for j in range(REC_FRAMES):
			var fi = k
			if not after.empty():
				fi = after[int(j * after.size() / float(REC_FRAMES))]
			var down = _pose_lift(pr, a, prng, fi)
			if not pr.has("lift_take") and str(pr.get("lift_shape", "jump")) != "held":
				down = float(pr.get("lift", 0.0)) * (1.0 - float(j + 1) / REC_FRAMES)
			frames["rec_%s_%d" % [slot, j]] = _spec(specs, _raised(a.frames[fi], down))

	# stagger: the whole action plays when the enemy's rhythm breaks (enemy only)
	var stagger_doc = {}
	if use != "player":
		var sr = role_of(m, "stagger")
		var srng = role_range(src, sr)
		var sa = slice_of(src.action(sr["action"]), srng[0], srng[1])
		var ssp = role_speed(m, "stagger")
		var slist = []
		for i in range(sa.frames.size()):
			var sid = "stagger_%02d" % i
			frames[sid] = _spec(specs, _raised(sa.frames[i], lift_at(sr, i, sa.frames.size(), sa.get("first", 0))))
			slist.append({"f": sid, "d": src.frame_seconds(sa.frames[i], hold) / ssp})
		frames["stagger"] = frames["stagger_%02d" % (sa.frames.size() - 1)]   # a still, for older versions of the game
		stagger_doc = {"frames": slist, "loop": str(sr.get("end", "hold")) == "loop",
				"loop_start": loop_start_of(sa)}

	# attack moves
	var moves = {}
	var move_order = {"up": [], "down": [], "side": []}      # per direction, the default first
	var fx_anims = {}           # attack effects: their pictures bake on their own canvases, like projectiles
	var fx_files = {}
	for e in m["attacks"]:
		var a = src.action(e["action"])
		var parts = attack_parts(src, a, e)
		var mid = str(e["name"])
		var sp = speed_of(m, e["action"])
		var mv = {"dir": str(e["dir"]), "startup": [], "anticipation": int(e["anticipation"]),
				"contact": [], "recovery": []}
		var numbers = {}          # frame id -> action frame number (effects fire by it)
		for phase in ["startup", "contact", "recovery"]:
			var n = 0
			for i in parts[phase]:
				var fid = "%s_%s%02d" % [mid, phase.left(1), n]
				frames[fid] = _spec(specs, a.frames[i])
				numbers[fid] = i
				mv[phase].append({"f": fid, "d": src.frame_seconds(a.frames[i], hold) / sp})
				n += 1
		# how far the blow reaches (px from the axis, forward, in game px): the front of the furthest attack box of its strike frames
		var reach = src.attack_reach(a, parts["contact"])
		if reach >= 0.0:
			mv["reach"] = int(round(reach * scale))
		if mv["recovery"].empty():
			# MoveKit plays only the recovery after a hold note, and cannot cope with none
			var last = a.frames[parts["contact"][parts["contact"].size() - 1]]
			frames[mid + "_r00"] = _spec(specs, last)
			mv["recovery"].append({"f": mid + "_r00", "d": RECOVERY_FALLBACK})
		mv["channel"] = mv["contact"].duplicate(true)
		if str(e.get("channel", "")) == "range":          # a hold note loops these frames of the action instead
			var lo = int(clamp(int(e.get("channel_from", 0)), 0, a.frames.size() - 1))
			var hi = int(clamp(int(e.get("channel_to", lo)), lo, a.frames.size() - 1))
			var looped = []
			for i in range(lo, hi + 1):
				var hid = "%s_h%02d" % [mid, i - lo]
				frames[hid] = _spec(specs, a.frames[i])
				numbers[hid] = i
				looped.append({"f": hid, "d": src.frame_seconds(a.frames[i], hold) / sp})
			mv["channel"] = looped
		mv["ghost"] = mv["contact"][0]["f"]
		# melee, or ranged: fire_frame is a frame of the action, fire_time the seconds from the start of the
		# move to that frame, muzzle the px from the fighter's feet (scaled, y negative = up)
		var style = str(e.get("style", "melee"))
		mv["style"] = style
		if style == "ranged":
			var ff = int(e["fire_frame"])
			var ft = 0.0
			for i in range(ff):
				ft += src.frame_seconds(a.frames[i], hold)
			mv["fire_frame"] = ff
			mv["fire_time"] = ft / sp
			mv["projectile"] = str(e["projectile"])
			mv["muzzle"] = [_scaled(e["muzzle"][0], scale), _scaled(e["muzzle"][1], scale)]
		var chan = str(e.get("channel", ""))
		if chan == "":
			chan = "loop" if e.has("projectile") else "hold"
		mv["channel_mode"] = "loop" if chan == "range" else chan
		if e.has("air"):
			mv["air"] = {"peak": _scaled(e["air"]["peak"], scale), "land": _scaled(e["air"]["land"], scale)}
			for k in ["takeoff", "apex"]:                              # frame numbers: not scaled
				if e["air"].has(k):
					mv["air"][k] = int(e["air"][k])
			if e["air"].get("descend", false):
				mv["air"]["descend"] = true
			var g = int(e.get("air_ground", -1))          # on the ground from this action frame on
			if g >= 0 and not parts["recovery"].empty():
				var before = 0.0
				var total = 0.0
				for i in parts["recovery"]:
					var d = src.frame_seconds(a.frames[i], hold) / sp
					total += d
					if i < g:
						before += d
				mv["air"]["ground_u"] = clamp(before / max(total, 0.001), 0.05, 1.0)
		var effects = []
		for k in range(e.get("effects", []).size()):
			var ef = e["effects"][k]
			var ea = src.action(ef["action"])
			if ea == null or ea.frames.empty():
				return {"ok": false, "problems": ["effect %d of attack %s: action %s was not found" % [k + 1, mid, str(ef["action"])]]}
			var lo = int(clamp(int(ef.get("from", 0)), 0, ea.frames.size() - 1))
			var to = int(ef.get("to", -1))
			var hi = ea.frames.size() - 1 if to < 0 else int(clamp(to, lo, ea.frames.size() - 1))
			var especs = {}
			var keys = []
			for i in range(lo, hi + 1):
				keys.append(_spec(especs, ea.frames[i]))
			var egeo = _geometry(src, especs)
			var baked = _bake(src, especs, egeo, scale, out_dir, "effects", "%s_%d_" % [mid, k], str(m.get("filter", "auto")), measure)
			if not baked["ok"]:
				return baked
			var list = []
			for i in range(keys.size()):
				var id = "fx_%s_%d_%d" % [mid, k, i]
				fx_files[id] = baked["files"][keys[i]]
				list.append({"f": id, "d": src.frame_seconds(ea.frames[lo + i], hold)})
			var anim = "fx_%s_%d" % [mid, k]
			fx_anims[anim] = {"frames": list, "loop": true}
			effects.append({"anim": anim, "at": int(ef.get("at", 0)),
					"x": _scaled(ef.get("x", 0), scale), "y": _scaled(ef.get("y", 0), scale),
					"size": float(ef.get("size", 1.0)), "speed": float(ef.get("speed", 1.0)), "opacity": float(ef.get("opacity", 1.0)),
					"loops": int(ef.get("loops", 1)), "behind": bool(ef.get("behind", false)), "follow": bool(ef.get("follow", false)),
					"delay": float(ef.get("delay", 0.0)), "angle": float(ef.get("angle", 0.0)), "spin": float(ef.get("spin", 0.0)),
					# "center": placed by the middle of what is drawn (the canvas is the union of the drawn pixels)
					"anchor": [_canvas_px(egeo["cw"], scale) * 0.5, _canvas_px(egeo["ch"], scale) * 0.5] if ef.get("center", false) else [_scaled(egeo["ox"], scale), _scaled(egeo["oy"], scale)],
					"canvas": [_canvas_px(egeo["cw"], scale), _canvas_px(egeo["ch"], scale)]})
		if not effects.empty():
			mv["effects"] = effects
			mv["frame_no"] = numbers
			var clock = 0.0
			var frame_t = []
			for fr in a.frames:
				frame_t.append(clock)
				clock += src.frame_seconds(fr, hold) / sp
			mv["frame_t"] = frame_t
			mv["loop_from"] = int(e.get("channel_from", 0)) if str(e.get("channel", "")) == "range" else (parts["contact"][0] if not parts["contact"].empty() else 0)
		moves[mid] = mv
		move_order[str(e["dir"])].append(mid)

	# animations: every role as a whole animation, one entry per frame of its range. Frame ids are
	# "<action>_<index>", the frame's index in the MUGEN action, so they do not change when a range does.
	var anims = {}
	var role_anims = {}
	for role in ALL_ROLES:
		if not m["roles"].has(role) or (role == "stagger" and use == "player"):
			continue
		var rr = m["roles"][role]
		var rrng = role_range(src, rr)
		var rsl = slice_of(src.action(rr["action"]), rrng[0], rrng[1])
		if POSE_SLOTS.has(role) and rsl.frames.size() == 1:
			continue          # a one-frame pose has no animation: the game keeps its pose + recovery frames for it
		var rsp = role_speed(m, role)
		var alist = []
		for i in range(rsl.frames.size()):
			var fid = "%d_%d" % [int(rr["action"]), rsl.first + i]
			var up = lift_at(rr, i, rsl.frames.size(), rsl.first)
			if up >= 0.5:
				fid += "^%d" % int(round(up))                  # a raised copy: the same frame may be used on the ground elsewhere
			frames[fid] = _spec(specs, _raised(rsl.frames[i], up))
			alist.append({"f": fid, "d": src.frame_seconds(rsl.frames[i], hold) / rsp})
		anims[role] = {"frames": alist, "loop": str(rr.get("end", "hold")) == "loop", "loop_start": loop_start_of(rsl)}
		if POSE_SLOTS.has(role):
			# how many of the frames are startup, then contact, then recovery (they add up to the frame count)
			var parts = role_parts(src, rr)
			anims[role]["phases"] = {"startup": parts["startup"].size(), "contact": parts["contact"].size(),
					"recovery": parts["recovery"].size(), "source": parts["source"]}
			if role.begins_with("strike_"):
				var first_c = parts["startup"].size()
				var idx = []
				for k in range(parts["contact"].size()):
					idx.append(first_c + k)
				var rch = src.attack_reach(rsl, idx)            # how far this strike reaches, for the distance the fighters stand at
				if rch >= 0.0:
					anims[role]["reach"] = int(round(rch * scale))
		role_anims[role] = role

	# response variants: every extra animation of a hit / strike / dodge slot, always an animation (even one
	# frame), named "<slot>__<name>". A one-frame variant shows for at least the hold time.
	var role_variants = {}
	for slot in VARIANT_SLOTS:
		if not m["variants"].has(slot) or not m["roles"].has(slot):
			continue
		for v in m["variants"][slot]:
			var vrng = role_range(src, v)
			var vsl = slice_of(src.action(v["action"]), vrng[0], vrng[1])
			var vsp = part_speed(m, v)
			var vlist = []
			for i in range(vsl.frames.size()):
				var vfid = "%d_%d" % [int(v["action"]), vsl.first + i]
				var vup = lift_at(v, i, vsl.frames.size(), vsl.first)
				if vup >= 0.5:
					vfid += "^%d" % int(round(vup))
				frames[vfid] = _spec(specs, _raised(vsl.frames[i], vup))
				var vd = src.frame_seconds(vsl.frames[i], hold) / vsp
				if vsl.frames.size() == 1:
					vd = max(vd, hold)
				vlist.append({"f": vfid, "d": vd})
			var vparts = role_parts(src, v)
			var vid = "%s__%s" % [slot, v["name"]]
			anims[vid] = {"frames": vlist, "loop": str(v.get("end", "hold")) == "loop", "loop_start": 0,
					"phases": {"startup": vparts["startup"].size(), "contact": vparts["contact"].size(),
					"recovery": vparts["recovery"].size(), "source": vparts["source"]}}
			if not role_variants.has(slot):
				role_variants[slot] = []
			role_variants[slot].append({"name": str(v["name"]), "anim": vid})

	# geometry and baking: one canvas big enough for every frame, with the feet at the same spot in all of them
	var geo = _geometry(src, specs)
	var baked = _bake(src, specs, geo, scale, out_dir, "poses", "p", str(m.get("filter", "auto")), measure)
	if not baked["ok"]:
		return baked
	var files = baked["files"]
	var count = files.size()
	var portrait = ""
	for k in range(n_idle if measure == null else 0):
		portrait = _write_portrait(out_dir, files.get(frames.get("idle_%02d" % k, ""), ""))
		if portrait != "":
			break
	var cw = geo["cw"]
	var ch = geo["ch"]
	var ox = geo["ox"]
	var oy = geo["oy"]

	var frame_files = {}
	for id in frames:
		frame_files[id] = files[frames[id]]
	# projectiles: each on its own canvas and anchor (the projectile's origin), apart from the character's frames
	var pj = _bake_projectiles(src, m, out_dir, scale, hold, anims, measure)
	if not pj["ok"]:
		return pj
	if measure != null:
		return {"ok": true, "problems": []}
	for fid in pj["frames"]:
		frame_files[fid] = pj["frames"][fid]
	for fid in fx_files:
		frame_files[fid] = fx_files[fid]
	for id in fx_anims:
		anims[id] = fx_anims[id]
	# the older one-style-per-character setting: ranged only when every attack is
	var all_ranged = not m["attacks"].empty()
	for e in m["attacks"]:
		if str(e.get("style", "melee")) != "ranged":
			all_ranged = false
	var doc = {
		"format": "rhythm-character", "version": 2,
		"name": str(m["name"]), "style": "ranged" if all_ranged else "melee",
		"telegraph": float(m.get("telegraph", 0.8)),
		"facing": "right",          # MUGEN fighters face right; the game mirrors them where needed
		"roles": (["enemy", "player"] if use == "both" else [use]),
		"canvas": [_canvas_px(cw, scale), _canvas_px(ch, scale)],
		"anchor": [_scaled(ox, scale), _scaled(oy, scale)],
		"idle": {"frames": idle_ids, "period": period, "loop_start": idle_loop_start},
		"rec_frames": REC_FRAMES,
		"frames": frame_files,
		"moves": moves,
		"move_order": move_order,
	}
	if not stagger_doc.empty():
		doc["stagger"] = stagger_doc
	doc["animations"] = anims
	doc[ROLE_ANIMS_KEY] = role_anims
	if portrait != "":
		doc["portrait"] = portrait
	if not role_variants.empty():
		doc["role_variants"] = role_variants
	var standing = measure_height(src, m)
	if standing > 0.0:
		doc["height"] = int(round(standing * scale))       # how tall it stands in the game, in px
	# the front of its body, from the hurtbox (px from the feet, forward): where the opponent's blow lands. The game puts the fighters at
	# a distance where an attack's reach meets the other's body front.
	var front = measure_body_front(src, m)
	if front >= 0.0:
		doc["body_front"] = int(round(front * scale))
	# how fast the fighter really walks and runs (the .cns), in game px per second: the walk cycle is paced by it
	var mo = src.motion()
	if not mo.empty():
		var fw = {}
		var tps = MugenSource.TICKS_PER_SEC
		if mo.has("walk_fwd"):
			fw["walk_fwd"] = abs(float(mo["walk_fwd"])) * tps * scale
		if mo.has("walk_back"):
			fw["walk_back"] = abs(float(mo["walk_back"])) * tps * scale
		if mo.has("run_fwd"):
			fw["run"] = abs(float(mo["run_fwd"])) * tps * scale
		if mo.has("run_back"):
			fw["run_back"] = abs(float(mo["run_back"][0])) * tps * scale
		if not fw.empty():
			doc["footwork"] = fw
	if m.has("dodge") and typeof(m["dodge"]) == TYPE_DICTIONARY:
		var dd = {"mode": str(m["dodge"].get("mode", "move_anim"))}
		if float(m["dodge"].get("distance", 0.0)) > 0.0:
			dd["distance"] = _scaled(float(m["dodge"]["distance"]), scale)
		if float(m["dodge"].get("hop", 0.0)) > 0.0:
			dd["hop"] = _scaled(float(m["dodge"]["hop"]), scale)
		doc["dodge"] = dd
	if str(m.get("temperament", "")) != "":
		doc["temperament"] = str(m["temperament"])
	var combos = build_combos(src, m)
	if not combos.empty():
		doc["combos"] = combos
	if not pj["projectiles"].empty():
		doc["projectiles"] = pj["projectiles"]
	var f = File.new()
	if f.open(out_dir + "/character.json", File.WRITE) != OK:
		return {"ok": false, "problems": ["could not write " + out_dir + "/character.json"]}
	f.store_string(JSON.print(doc, "\t"))
	f.close()
	return {"ok": true, "problems": [], "dir": out_dir, "json": out_dir + "/character.json",
			"frames": frames.size(), "files": count, "canvas": Vector2(_canvas_px(cw, scale), _canvas_px(ch, scale)),
			"projectiles": pj["projectiles"].size(), "projectile_files": pj["files"], "blank_images": baked.get("blank", 0), "combos": combos.size()}


# ---- size: the .def's scale, measuring, fitting to a height -----------------------------------------

# a length in source px as px in the built images
static func _scaled(v, scale):
	return int(round(float(v) * scale))


# the size of a canvas that holds `v` source px: rounded up, plus one px of slack when the scale is not a
# whole number (so a rounded sprite can never be clipped at the edge)
static func _canvas_px(v, scale):
	var whole = abs(scale - round(scale)) < 0.0001
	return int(ceil(float(v) * scale - 0.0001)) + (0 if whole else 1)


# Scales an image in place. auto: a whole number above 1 is enlarged pixel-crisp; another number above 1 is
# enlarged crisp to the next whole number and then shrunk smoothly to the exact size; below 1 it is shrunk
# smoothly. nearest / smooth force one way. The edges are cleaned first so that a smooth shrink does not
# leave dark fringes round the transparent parts.
static func _resize(img, scale, filter):
	if abs(scale - 1.0) < 0.0001:
		return
	var w = max(1, int(round(img.get_width() * scale)))
	var h = max(1, int(round(img.get_height() * scale)))
	var whole = abs(scale - round(scale)) < 0.0001
	if filter == "nearest" or (filter == "auto" and whole and scale > 1.0):
		img.resize(w, h, Image.INTERPOLATE_NEAREST)
		return
	img.fix_alpha_edges()
	if filter == "auto" and scale > 1.0:
		var up = int(ceil(scale))
		img.resize(img.get_width() * up, img.get_height() * up, Image.INTERPOLATE_NEAREST)
	img.resize(w, h, Image.INTERPOLATE_LANCZOS)


# how far the front of the body is from the axis in source px (the idle action's hurtbox), -1 when it cannot be measured
static func measure_body_front(src, m):
	var a = null
	var ir = role_of(m, "idle")
	if ir != null:
		a = src.action(ir["action"])
	if a == null:
		a = src.action(0)
	if a == null:
		return -1.0
	return src.body_front(a)


# the fighter's standing height in source px: the standing hurtbox of its idle action (action 0 until an
# idle is chosen), else its tallest idle sprite; 0 when it cannot be measured
static func measure_height(src, m):
	var a = null
	var ir = role_of(m, "idle")
	if ir != null:
		a = src.action(ir["action"])
	if a == null:
		a = src.action(0)
	if a == null:
		return 0.0
	var h = src.standing_height(a)
	if h <= 0.0:
		for fr in a.frames:
			if fr.sprite != null and src.sprites.has(fr.sprite):
				h = max(h, float(src.sprites[fr.sprite]["size"][1]))
	return h


# the scale the .def asks for: the usual one for a plain fighter, times what localcoord and xscale say
static func suggested_scale(src, base = DEFAULT_SCALE):
	return clamp(stepify(base * src.def_scale_factor(), 0.001), 0.05, 16.0)


# the scale that makes the fighter stand `target` px tall in the game
static func fit_scale(src, m, target):
	var h = measure_height(src, m)
	if h <= 0.0:
		return float(m.get("scale", 1))
	return clamp(stepify(float(target) / h, 0.001), 0.05, 16.0)


# A tight crop of the idle pose (its used pixels plus a margin) saved as portrait.png, for the select screen.
# Returns the file name, or "" when it could not be made.
static func _write_portrait(out_dir, rel):
	if rel == "":
		return ""
	var img = Image.new()
	if img.load(out_dir + "/" + rel) != OK:
		return ""
	var used = img.get_used_rect()
	if used.size.x < 1 or used.size.y < 1:
		return ""
	var pad = 6
	var r = Rect2(used.position - Vector2(pad, pad), used.size + Vector2(pad * 2, pad * 2))
	r = r.clip(Rect2(0, 0, img.get_width(), img.get_height()))
	var crop = img.get_rect(r)
	if crop.save_png(out_dir + "/portrait.png") != OK:
		return ""
	return "portrait.png"


# notes about actions that are used but have some blank frames (the importer could not get their sprites)
static func _blank_notes(src, m):
	var out = []
	var seen = {}
	var uses = []
	for role in m["roles"]:
		uses.append([role, m["roles"][role]])
	for e in m["attacks"]:
		uses.append(["attack " + str(e["action"]), {"action": e["action"], "from": 0, "to": -1}])
	for pid in projectile_ids(m):
		var refs = part_refs(m["projectiles"][pid])
		for part in refs:
			uses.append(["projectile %s %s" % [pid, part], refs[part]])
	for u in uses:
		var r = u[1]
		var a = src.action(r["action"])
		var rng = role_range(src, r)
		if a == null or rng == null or rng[0] < 0 or rng[1] >= a.frames.size() or rng[0] > rng[1]:
			continue
		var blanks = 0
		for i in range(rng[0], rng[1] + 1):
			if src.is_blank_frame(a.frames[i]):
				blanks += 1
		var total = rng[1] - rng[0] + 1
		var key = "%s|%d|%d" % [r["action"], rng[0], rng[1]]
		if blanks > 0 and blanks < total and not seen.has(key):
			seen[key] = true
			out.append("%s: %d of its %d frames are blank (their sprites could not be imported); they show nothing" % [u[0], blanks, total])
	return out


# the canvas for a set of frames: every frame's rectangle, the origin kept inside, padded by 2 px
static func _geometry(src, specs):
	var rects = {}
	var minx = 0.0
	var miny = 0.0
	var maxx = 0.0
	var maxy = 0.0
	for key in specs:
		var r = src.frame_rect(specs[key])
		if r == null:
			continue
		rects[key] = r
		minx = min(minx, r.position.x)
		miny = min(miny, r.position.y)
		maxx = max(maxx, r.position.x + r.size.x)
		maxy = max(maxy, r.position.y + r.size.y)
	var pad = 2
	return {"rects": rects, "ox": pad - int(minx), "oy": pad - int(miny),
			"cw": int(maxx - minx) + 2 * pad, "ch": int(maxy - miny) + 2 * pad}


# bakes each distinct frame once onto the canvas of `geo`, as <subdir>/<prefix>000.png ...
# {"ok", "problems", "files": spec key -> relative path}
static func _bake(src, specs, geo, scale, out_dir, subdir, prefix, filter = "auto", measure = null):
	if measure != null:
		var w = _canvas_px(geo["cw"], scale)
		var h = _canvas_px(geo["ch"], scale)
		measure["bytes"] = measure.get("bytes", 0) + specs.size() * w * h * 4
		measure["images"] = measure.get("images", 0) + specs.size()
		if subdir == "poses":
			measure["canvas"] = Vector2(w, h)
		var none = {}
		for key in specs:
			none[key] = ""
		return {"ok": true, "problems": [], "files": none, "blank": 0}
	var dir = Directory.new()
	if dir.make_dir_recursive(out_dir + "/" + subdir) != OK:
		return {"ok": false, "problems": ["could not create the folder " + out_dir + "/" + subdir]}
	var files = {}
	var count = 0
	var blank = 0
	for key in specs:
		var img = Image.new()
		img.create(_canvas_px(geo["cw"], scale), _canvas_px(geo["ch"], scale), false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var base = null
		if geo["rects"].has(key):
			base = src.image_of(specs[key].sprite, str(specs[key].flip))
			if base == null:
				blank += 1                                      # its image is gone: the frame stays blank
		if base != null:
			var fr = specs[key]
			var s = Image.new()
			s.copy_from(base)
			_resize(s, scale, filter)
			var r = geo["rects"][key]
			img.blit_rect(s, Rect2(0, 0, s.get_width(), s.get_height()),
					Vector2(_scaled(geo["ox"] + int(r.position.x), scale), _scaled(geo["oy"] + int(r.position.y), scale)))
		var rel = "%s/%s%03d.png" % [subdir, prefix, count]
		if img.save_png(out_dir + "/" + rel) != OK:
			return {"ok": false, "problems": ["could not write " + out_dir + "/" + rel]}
		files[key] = rel
		count += 1
	return {"ok": true, "problems": [], "files": files, "blank": blank}


# Bakes every projectile on its own canvas, anchored at the projectile's own origin (the point MUGEN
# moves around), at the same pixel scale as the character. Adds each part to `anims` as
# "proj_<name>_<part>" with frame ids "p_<name>_<action>_<index>".
# {"ok", "problems", "projectiles": {name: {"kind", "fly", "spawn"?, "impact"?, "anchor", "canvas"}},
#  "frames": id -> file, "files": image count}
static func _bake_projectiles(src, m, out_dir, scale, hold, anims, measure = null):
	var docs = {}
	var frame_files = {}
	var n_files = 0
	for pid in projectile_ids(m):
		var pr = m["projectiles"][pid]
		var specs = {}
		var frame_spec = {}
		var pdoc = {"kind": str(pr.get("kind", "bullet"))}
		var refs = part_refs(pr)
		for part in refs:
			var r = refs[part]
			var rng = role_range(src, r)
			var sl = slice_of(src.action(r["action"]), rng[0], rng[1])
			var sp = part_speed(m, r)
			var alist = []
			for i in range(sl.frames.size()):
				var fid = "p_%s_%d_%d" % [pid, int(r["action"]), sl.first + i]
				frame_spec[fid] = _spec(specs, sl.frames[i])
				alist.append({"f": fid, "d": src.frame_seconds(sl.frames[i], hold) / sp})
			var aid = "%s%s_%s" % [PROJECTILE_ANIM_PREFIX, pid, part]
			anims[aid] = {"frames": alist, "loop": str(r.get("play", "")) == "loop" if pr.has("pieces") else str(r.get("end", "hold")) == "loop", "loop_start": loop_start_of(sl)}
			if not pr.has("pieces"):
				pdoc[part] = aid
				continue
			var piece = {"anim": aid}
			for f in Pieces.FIELDS:
				if r.has(f[0]):
					piece[f[0]] = r[f[0]]
			if not pdoc.has("pieces"):
				pdoc["pieces"] = []
			pdoc["pieces"].append(piece)
			if r.get("hits", false):
				pdoc["fly"] = aid
		var geo = _geometry(src, specs)
		var baked = _bake(src, specs, geo, scale, out_dir, "projectiles", pid + "_", str(m.get("filter", "auto")), measure)
		if not baked["ok"]:
			return baked
		for fid in frame_spec:
			frame_files[fid] = baked["files"][frame_spec[fid]]
		n_files += baked["files"].size()
		pdoc["anchor"] = [_scaled(geo["ox"], scale), _scaled(geo["oy"], scale)]
		pdoc["backoff"] = float(pr.get("backoff", 0.0))
		pdoc["backoff_lead"] = float(pr.get("backoff_lead", 0.25))
		pdoc["canvas"] = [_canvas_px(geo["cw"], scale), _canvas_px(geo["ch"], scale)]
		docs[pid] = pdoc
	return {"ok": true, "problems": [], "projectiles": docs, "frames": frame_files, "files": n_files}


static func _spec(specs, fr):
	var key = "%s|%d|%d|%s" % [("-" if fr.sprite == null else str(fr.sprite)), int(fr.x), int(fr.y), str(fr.flip)]
	specs[key] = fr
	return key


# ---- verifying the result against the game's own code ------------------------------------------------

# Loads the built package with CharacterPack and plays it through MoveKit the way the fight does,
# and reports every frame the game would ask for that does not exist. [] = the game can use it.
static func verify(json_path):
	var problems = []
	var pack = CharacterPack.new()
	if not pack.load_from(json_path):
		return ["the game cannot load it: " + pack.error]
	if not pack.missing.empty():
		problems.append("%d frame file(s) failed to load, first: %s" % [pack.missing.size(), pack.missing[0]])
	var need = []
	for k in range(pack.idle_frames):
		need.append("idle_%02d" % k)
	for slot in POSE_SLOTS:
		if pack.textures.has(slot):
			for j in range(pack.rec_frames):
				need.append("rec_%s_%d" % [slot, j])
	for sf in pack.data.get("stagger", {}).get("frames", []):
		need.append(sf["f"])
	for id in need:
		if not pack.textures.has(id):
			problems.append("frame '%s' is missing" % id)

	var anims = pack.data.get("animations", {})
	for aid in anims:
		for fr in anims[aid]["frames"]:
			if not pack.textures.has(fr["f"]):
				problems.append("animation '%s' uses frame '%s', which does not exist" % [aid, fr["f"]])
	var ra = pack.data.get(ROLE_ANIMS_KEY, {})
	for role in ra:
		if not anims.has(ra[role]):
			problems.append("role '%s' points to animation '%s', which does not exist" % [role, ra[role]])

	var portrait_file = str(pack.data.get("portrait", ""))
	if portrait_file != "" and not File.new().file_exists(json_path.get_base_dir() + "/" + portrait_file):
		problems.append("portrait '%s' is missing" % portrait_file)
	var projs = pack.data.get("projectiles", {})
	for pid in projs:
		var pj = projs[pid]
		if not pj.has("fly") or not anims.has(pj["fly"]):
			problems.append("projectile '%s' has no flying animation" % pid)
		for part in ["spawn", "impact"]:
			if pj.has(part) and not anims.has(pj[part]):
				problems.append("projectile '%s' points to %s animation '%s', which does not exist" % [pid, part, pj[part]])
		for k in ["anchor", "canvas"]:
			if typeof(pj.get(k)) != TYPE_ARRAY or pj[k].size() != 2:
				problems.append("projectile '%s' has no %s" % [pid, k])
	var moves_doc = pack.data.get("moves", {})
	for mid in moves_doc:
		if str(moves_doc[mid].get("style", "melee")) == "ranged" and not projs.has(str(moves_doc[mid].get("projectile", ""))):
			problems.append("move '%s' fires projectile '%s', which does not exist" % [mid, moves_doc[mid].get("projectile", "")])

	var chart = []
	var t = 2.0
	for mid in pack.moves:
		chart.append({"t": t, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid})
		chart.append({"t": t + 1.6, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid, "hold": 0.6})
		chart.append({"t": t + 3.4, "dir": pack.moves[mid]["dir"], "kind": "either", "move": mid, "fake": true})
		t += 5.0
	if chart.empty():
		return problems + ["the package has no moves"]
	var cfg = MoveKit.default_cfg(pack, 100.0)
	var entries = MoveKit.prepare(chart, pack, cfg)
	var tt = 0.0
	while tt < t + 2.0:
		var st = MoveKit.state_at(entries, tt, cfg)
		if st.frame != "idle" and not pack.textures.has(st.frame):
			problems.append("the fight would ask for frame '%s' at %.2fs, which does not exist" % [st.frame, tt])
			break
		tt += 1.0 / 60.0
	for a in entries:
		if not pack.textures.has(a.ghost):
			problems.append("ghost frame '%s' does not exist" % a.ghost)
	return problems

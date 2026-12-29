class_name BattleJudge
extends Reference
# Input and judgement: parry, dodge and hold notes, what each outcome costs or earns, the enemy's
# rhythm and the score. Reads and writes the match state held by battle.gd (`host`).

var host

var dodge_locked_until = 0.0     # a mistimed dodge locks the key out until this song time


func _init(h):
	host = h


# Step 1 of the frame: did the player let the current attack land? (a feint nobody fell for is fine)
func update_judging(t):
	if host.input_i < host.attacks.size():
		var j = host.attacks[host.input_i]
		if t > j.t + max(host.WINDOW, host.DODGE_WINDOW):
			if not host.is_fake(j):
				on_miss(host.input_i, t)
			host.input_i += 1



# Log how early/late a press was relative to its attack (ms, negative = early).
# Only presses aimed at an attack count, so random mashing doesn't pollute the average.
func record_error(delta):
	if host.meter and abs(delta) <= host.ATTEMPT_RADIUS:
		host.meter.add(delta * 1000.0)


func try_parry(dir):
	var t = host.song_time()
	if host.input_i < host.attacks.size():
		var j = host.attacks[host.input_i]
		if dir == j.dir and not host.is_fake(j):
			record_error(t - j.t)
		if dir == j.dir and abs(t - j.t) <= host.WINDOW:
			var idx = host.input_i
			host.input_i += 1
			if host.is_fake(j):
				on_miss(idx, t, "FEINT!")            # it was a bluff: you fell for it
			elif host.kind_of(j) == "dodge":
				on_miss(idx, t, "CAN'T PARRY!")      # dodge-only: parrying it fails
			elif FightKit.hold_len(j) > 0.0:
				start_hold(idx, "parry")             # a hold note: now keep the key down
			else:
				on_parry_success(idx)
			return
		# wrong direction, or right direction at the wrong time
		if dir != j.dir:
			host.show_msg("WRONG")
		elif t < j.t:
			host.show_msg("EARLY")
		else:
			host.show_msg("LATE")
	# The swing still happens, so the input visibly registers even when it fails.
	host.actors.set_player("strike_" + dir, host.PLAYER_POSE_TIME * 0.8, t)
	host.play_sfx("whiff")


# ---- counter-attacks: a perfect parry on the first note of a phrase turns the rest of the phrase into your attack --------

const PERFECT = 0.04               # seconds off the beat that still count as perfect

var counter_phrase = -1            # the phrase being countered, -1 = the enemy is attacking


func phrase_of(idx):
	return PhraseKit.index_at(host.phrases, float(host.attacks[idx].t))


func _first_of_phrase(idx):
	return idx == 0 or phrase_of(idx - 1) != phrase_of(idx)


# the last note of a phrase that had more than one: parrying it is a finisher, counter or not
func _is_finisher(idx):
	return _last_of_phrase(idx) and idx > 0 and phrase_of(idx - 1) == phrase_of(idx)


func _last_of_phrase(idx):
	return idx + 1 >= host.attacks.size() or phrase_of(idx + 1) != phrase_of(idx)


# is note `idx` one of your attacks? A dodge-only note or a feint stays the enemy's.
func in_counter(idx):
	if counter_phrase < 0 or idx < 0 or idx >= host.attacks.size() or host.is_fake(host.attacks[idx]):
		return false
	return host.kind_of(host.attacks[idx]) != "dodge" and (host.endless_counter or phrase_of(idx) == counter_phrase)


func _open_counter(idx, off):
	if _first_of_phrase(idx) and abs(off) <= PERFECT:
		counter_phrase = phrase_of(idx)
		return true
	return false


# the enemy was parried. It only shows a hit on a counter, or when there is room before the next note.
func _enemy_hit(idx, dir, t):
	var counter = in_counter(idx)
	var finish = _is_finisher(idx)
	host.hit_dir = dir
	if finish:
		host.finish_until = t + 0.55
	if counter or finish:
		host.actors.counter_push(t, finish)
		host.counter_zoom_until = t + 0.5
	elif host.counter_hits_only:               # it just keeps attacking: no hit frame, stagger or knockback
		host.hit_until = 0.0
		host.stagger_until = 0.0
		host.actors.clash()
		host.actors.back_off(idx, t)
		return
	if host.actors.exchange(idx, "enemy", t, true, counter or finish, finish):
		host.hit_until = t + (0.45 if finish else host.HIT_TIME)
		host.stagger_until = host.hit_until + host.STAGGER_TIME
	else:
		host.hit_until = 0.0
		host.stagger_until = 0.0
		host.actors.clash()


# the pose for answering note `idx`: its response variant if it asks for one this fighter has
func _pose(base, idx):
	return host.player_pack.resolve_pose(base, host.attacks[idx])


func on_parry_success(idx):
	var t = host.song_time()
	var dir = host.attacks[idx].dir
	var opened = _open_counter(idx, t - host.attacks[idx].t)
	var counter = in_counter(idx)
	var finish = _is_finisher(idx)
	host.show_msg("FINISH!" if finish else ("COUNTER!" if opened else ("HIT!" if counter else "PARRY!")))
	host.play_sfx("parry")
	host.projectiles._remove_bullet_for(idx)
	_enemy_hit(idx, dir, t)
	if not (counter and host.actors.play_attack(idx, t)):
		var pose = _pose("strike_" + dir, idx)
		host.actors.set_player(pose, host.actors.swing_time(pose), t)
	if not counter and not _is_finisher(idx):   # the less exact the parry, the more ground it costs
		var miss_by = max(abs(t - host.attacks[idx].t) - PERFECT, 0.0) / max(host.WINDOW - PERFECT, 0.001)
		if miss_by > 0.0:
			host.actors.lose_ground(host.actors.LOSE_GROUND * miss_by, t)
		elif host.pinning:                        # a perfect parry wins a little back
			host.actors.ground_move(host.actors._enemy_h() * host.actors.PERFECT_GROUND, t)
	host.stats.parries += 1
	_log_timing(t - host.attacks[idx].t)
	host.hitstop(160 if finish else (90 if counter else ChoreoKit.hitstop_for(host.attacks, idx, host.choreo)))
	host.score.answer(idx, host.attacks[idx], "parry", t - host.attacks[idx].t, host.WINDOW)
	host.ring.judged(t - host.attacks[idx].t)
	_change_rhythm(-host.parry_weight(host.attacks[idx]))   # a parry takes a unit of the enemy's rhythm


# One button, any direction. The pose played is chosen from the incoming attack.
func try_dodge():
	var t = host.song_time()
	if t < dodge_locked_until:
		return
	var dir = "side"
	if host.input_i < host.attacks.size():
		var j = host.attacks[host.input_i]
		dir = j.dir
		if not host.is_fake(j):
			record_error(t - j.t)
		if abs(t - j.t) <= host.DODGE_WINDOW:
			var idx = host.input_i
			host.input_i += 1
			if host.is_fake(j):
				on_miss(idx, t, "FEINT!")
			elif host.kind_of(j) == "parry":
				on_miss(idx, t, "CAN'T DODGE!")      # parry-only: dodging it fails
			elif FightKit.hold_len(j) > 0.0:
				start_hold(idx, "dodge")             # a hold note: stay evaded until it ends
			else:
				on_dodge_success(idx)
			return
	# mistimed: you still move, but the key locks out briefly
	host.show_msg("WHIFF")
	host.play_sfx("whiff")
	dodge_locked_until = t + host.DODGE_LOCKOUT
	if host.input_i < host.attacks.size():
		host.actors.dodge_keep(host.input_i, t)          # a mistimed hop keeps its ground too
	host.actors.set_player("dodge_" + dir, host.DODGE_POSE_TIME, t)


# Unlike a parry, a dodge doesn't hurt the enemy: no stagger, the bullet flies on past.
func on_dodge_success(idx):
	var t = host.song_time()
	if not host.endless_counter and (host.kind_of(host.attacks[idx]) != "dodge" or host.attacks[idx].get("barrage", false)):
		counter_phrase = -1                 # dodging a note you could have countered gives the turn back
	host.show_msg("DODGE!")
	host.play_sfx("dodge")
	host.stats.dodges += 1
	_log_timing(t - host.attacks[idx].t)
	host.score.answer(idx, host.attacks[idx], "dodge", t - host.attacks[idx].t, host.DODGE_WINDOW)
	host.ring.judged(t - host.attacks[idx].t)
	host.projectiles.mark_dodged(idx)
	host.actors.back_off(idx, host.song_time())
	host.actors.dodge_keep(idx, t)
	host.actors.set_player(_pose("dodge_" + host.attacks[idx].dir, idx), host.DODGE_POSE_TIME, t)


func on_miss(idx, t, msg = "MISS"):
	counter_phrase = -1
	host.stats.hits += 1
	host.score.miss(idx, host.attacks[idx], msg)
	if FightKit.hold_len(host.attacks[idx]) > 0.0:
		host.hold_outcome[idx] = "hit"
	if msg == "FEINT!":
		host.stats.feints += 1
	_change_rhythm(host.REGAIN_ON_HIT)  # a mistake lets the enemy recover
	host.show_msg(msg)
	host.play_sfx("hit")
	host.projectiles._remove_bullet_for(idx)
	if host.actors.exchange(idx, "player", t, msg != "FEINT!"):      # a feint never touches you: no push
		host.actors.set_player(_pose("hit_" + host.attacks[idx].dir, idx), host.PLAYER_POSE_TIME + 0.05, t)
	else:
		host.actors.set_player("idle", 0.0, t)                       # straight on to the next note
	host.hitstop(ChoreoKit.hitstop_for(host.attacks, idx, host.choreo, true))


func _change_rhythm(units):
	if host.broken or not host.drain:
		return
	host.rhythm_left = clamp(host.rhythm_left + units, 0.0, host.rhythm_total)
	if host.rhythm_meter:
		host.rhythm_meter.set_value(host.rhythm_left / host.rhythm_total)
	if host.rhythm_left <= 0.0001:
		_break_rhythm()


# The enemy loses the beat: it collapses, nothing more is thrown at you, the music fades out.
func _break_rhythm():
	host.broken = true
	host.broken_at = host.song_time()
	host.attacks.resize(host.input_i)                  # cancel every attack that hasn't happened yet
	host.holding = null
	if host.cue_player:
		host.cue_player.stop()                       # its remaining cues are for cancelled attacks
	host.projectiles.clear_bullets()
	var t = host.song_time()
	host.hit_until = t + 0.6                      # one last big hit reaction, then it stays slumped
	host.result_at = t + host.RESULT_DELAY
	host.show_msg("RHYTHM BROKEN!", host.RESULT_DELAY)


func _log_timing(delta):
	host.timing_sum += delta * 1000.0
	host.timing_abs += abs(delta) * 1000.0
	host.timing_n += 1


func _action_for(dir):
	for action in host.keys:
		if host.keys[action] == dir:
			return action
	return ""


func _is_held(h):
	if host.autoplay:
		return host.song_time() <= h.end
	if h.mode == "dodge":
		return Input.is_action_pressed(host.DODGE_ACTION)
	return Input.is_action_pressed(_action_for(h.dir))


func start_hold(idx, mode):
	var a = host.attacks[idx]
	var t = host.song_time()
	host.holding = {"idx": idx, "mode": mode, "dir": a.dir,
		"end": a.t + FightKit.hold_len(a), "credited": false}
	host.hold_outcome[idx] = mode
	if mode == "parry":
		_open_counter(idx, t - a.t)
	_log_timing(t - a.t)
	host.score.hold_press(idx, t - a.t)
	host.show_msg("HOLD...", FightKit.hold_len(a))
	host.play_sfx("parry" if mode == "parry" else "dodge")


func _update_holding(t):
	if host.holding == null:
		return
	var h = host.holding
	var still = _is_held(h)
	var pose = _pose(("dodge_" if h.mode == "dodge" else "strike_") + h.dir, h.idx)
	if t < h.end - host.HOLD_END_WINDOW:
		if not still:
			_drop_hold(t)                       # let go too early
			return
		_keep_pose(h, pose, t)                              # keep the pose up while the key stays down
		return
	if not h.credited:
		h.credited = true
		_complete_hold(h, t)
		if host.holding == null:
			return                              # completing it broke the enemy's rhythm
	if still and t <= h.end + host.HOLD_END_WINDOW:
		_keep_pose(h, pose, t)
	else:
		host.holding = null                          # released: the pose now relaxes back to idle
		if h.mode == "dodge":
			host.actors.dodge_keep(h.idx, t)


# a held parry during a counter is your attack held on its strike
func _keep_pose(h, pose, t):
	if h.mode == "parry" and in_counter(h.idx) and host.actors.hold_attack(h.idx, 0.2, t):
		return
	host.actors.hold_player(pose, 0.2, t)


func _complete_hold(h, t):
	var a = host.attacks[h.idx]
	host.stats.holds += 1
	host.score.hold_done(h.idx, a, h.mode, host.WINDOW if h.mode == "parry" else host.DODGE_WINDOW)
	host.show_msg("HELD!")
	if h.mode == "parry":
		host.stats.parries += 1
		host.play_sfx("parry")
		_enemy_hit(h.idx, a.dir, t)
		host.hitstop(ChoreoKit.hitstop_for(host.attacks, h.idx, host.choreo))
		_change_rhythm(-host.parry_weight(a))        # a long hold takes a lot of the enemy's rhythm
	else:
		host.stats.dodges += 1
		host.play_sfx("dodge")


func _drop_hold(t):
	var h = host.holding
	host.holding = null
	host.hold_outcome[h.idx] = "hit"
	on_miss(h.idx, t, "DROPPED!")

extends Reference
# What happens after a dodge, as a pure function of time. The player STAYS where the dodge took it; the enemy cuts its attack short
# and, when the next note nears, dashes in after it. Then both drift back to their places together, so the gap never jumps.
#   k = plan(t, p0, e0, dist, t_next, melee)     p = px the player stands back, e = px the enemy has followed
#   at(k, T) -> {"p", "e", "blend"}              blend 0 = the choreography is frozen as it was at the dodge, 1 = live again

const OUT = 0.12          # seconds to get away
const CUT = 0.15          # the enemy's attack is cut short this long after the dodge
const CLOSE = 0.45        # the longest the dash in takes
const ARRIVE = 0.2        # it is there this long before the next note
const DRIFT = 2.0         # seconds to drift back to the usual places afterwards


static func plan(t, p0, e0, dist, t_next, melee):
	var c0 = t + 0.6
	var c1 = t + 1.1
	if t_next > t:
		c1 = max(t_next - ARRIVE, min(t + 0.2, t_next))
		c0 = max(t + min(0.3, (c1 - t) * 0.4), c1 - CLOSE)
	var p = e0 + dist
	return {"t": t, "p0": p0, "p": p, "e0": e0, "e1": p if melee else e0, "c0": c0, "c1": c1}


static func at(k, T):
	if k == null or T < k.t:
		return {"p": 0.0, "e": 0.0, "blend": 1.0}
	var p = lerp(k.p0, k.p, smoothstep(0.0, 1.0, (T - k.t) / OUT))
	var e = lerp(k.e0, k.e1, smoothstep(0.0, 1.0, (T - k.c0) / max(k.c1 - k.c0, 0.001)))
	var rest = 1.0 - smoothstep(0.0, 1.0, (T - max(k.c1, k.t + OUT)) / DRIFT)
	return {"p": p * rest, "e": e * rest, "blend": smoothstep(0.0, 1.0, (T - k.c0) / max(k.c1 - k.c0, 0.001))}

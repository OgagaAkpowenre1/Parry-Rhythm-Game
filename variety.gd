extends Reference
# For imported osu! songs, which say little about WHICH animation a note wants: spread the fighters' whole sets over the
# notes, so every move and every response gets shown. A note that already asks (a "move", a "response", or a sample set
# that gave it a "variant") keeps what it asked for.


static func spread(attacks, enemy_pack):
	var used = {}           # move id -> times chosen
	var seen = {}           # direction + parry/dodge -> notes so far
	var out = []
	for a0 in attacks:
		var a = a0.duplicate()
		var explicit = int(a.get("variant", 0)) > 0
		var fake = bool(a.get("fake", false))
		if not explicit and str(a.get("move", "")) == "":
			var ids = enemy_pack.moves_by_dir.get(a.dir, [])
			if not ids.empty():
				var best = ids[0]
				for id in ids:
					if used.get(id, 0) < used.get(best, 0):
						best = id
				a["move"] = best
				if not fake:
					used[best] = used.get(best, 0) + 1
		if not explicit and not fake:
			var key = str(a.dir) + ("/dodge" if str(a.get("kind", "")) == "dodge" else "/parry")
			a["spread"] = seen.get(key, 0)            # CharacterPack.resolve_pose takes the slot's animations in turn
			seen[key] = a["spread"] + 1
		out.append(a)
	return out

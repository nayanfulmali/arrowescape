extends RefCounted
## Level generator. Long, bent "snake" arrows. Every level is solvable by
## construction: a snake is only placed if its own head ray never hits its own
## body, and later snakes never occupy cells already covered by earlier rays.

const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


static func dims(level: int) -> Vector2i:
	var w: int = clampi(5 + int(level / 2.0), 5, 11)
	var h: int = clampi(w + 2 + int((w - 5) / 3.0), 7, 15)
	return Vector2i(w, h)


## Returns {"w": int, "h": int, "snakes": [{"cells": Array[Vector2i], "dir": int}]}
static func generate(level: int) -> Dictionary:
	var d: Vector2i = dims(level)
	var fill: float = clampf(0.65 + level * 0.01, 0.65, 0.85)
	var max_len: int = clampi(5 + int(level / 2.0), 5, 20)
	return build(7919 * level + 13, d.x, d.y, fill, max_len)


static func ray_cells(c: Vector2i, d: int, w: int, h: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var p: Vector2i = c + DIRS[d]
	while p.x >= 0 and p.x < w and p.y >= 0 and p.y < h:
		out.append(p)
		p += DIRS[d]
	return out


static func _order(rng: RandomNumberGenerator, first: int) -> Array[int]:
	var order: Array[int] = [0, 1, 2, 3]
	for i in range(3, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	if first >= 0 and rng.randf() < 0.6:
		order.erase(first)
		order.insert(0, first)
	return order


static func _try_snake(rng: RandomNumberGenerator, start: Vector2i, w: int, h: int, max_len: int, occ: Dictionary, cov: Dictionary) -> Dictionary:
	if occ.has(start) or cov.has(start):
		return {}
	var length: int = rng.randi_range(2, max_len)
	var cells: Array[Vector2i] = [start]
	var seen: Dictionary = {start: true}
	var d: int = rng.randi_range(0, 3)
	while cells.size() < length:
		var last: Vector2i = cells[cells.size() - 1]
		var moved: bool = false
		for k in _order(rng, d):
			var nx: Vector2i = last + DIRS[k]
			if nx.x < 0 or nx.x >= w or nx.y < 0 or nx.y >= h:
				continue
			if occ.has(nx) or cov.has(nx) or seen.has(nx):
				continue
			cells.append(nx)
			seen[nx] = true
			d = k
			moved = true
			break
		if not moved:
			break
	if cells.size() < 2:
		return {}
	var r: Array[Vector2i] = ray_cells(cells[cells.size() - 1], d, w, h)
	for p in r:
		if seen.has(p):
			return {}
	var blocked: int = 0
	for p in r:
		if occ.has(p):
			blocked += 1
	return {"cells": cells, "dir": d, "ray": r, "blocked": blocked}


static func build(seed_val: int, w: int, h: int, fill: float, max_len: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var occ: Dictionary = {}
	var cov: Dictionary = {}
	var snakes: Array = []
	var target: int = int(w * h * fill)
	var filled: int = 0
	var fails: int = 0
	while filled < target and fails < 300:
		var best: Dictionary = {}
		var best_score: float = 1.0e9
		for _i in range(5):
			var st := Vector2i(rng.randi_range(0, w - 1), rng.randi_range(0, h - 1))
			var c: Dictionary = _try_snake(rng, st, w, h, max_len, occ, cov)
			if c.is_empty():
				continue
			var ray_arr: Array = c["ray"]
			var score: float = float(ray_arr.size()) - 1.5 * float(c["blocked"]) + rng.randf() * 2.0
			if score < best_score:
				best_score = score
				best = c
		if best.is_empty():
			fails += 1
			continue
		var bc: Array = best["cells"]
		for cell in bc:
			occ[cell] = snakes.size()
		var br: Array = best["ray"]
		for p in br:
			cov[p] = true
		filled += bc.size()
		snakes.append({"cells": bc, "dir": best["dir"]})
	return {"w": w, "h": h, "snakes": snakes}

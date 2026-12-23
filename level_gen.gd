extends RefCounted
## Level generator. Long, bent "snake" arrows packed into silhouettes (animals, birds, objects).
## Every level is solvable by construction: a snake is only placed if its own head ray never
## hits its own body, and later snakes never occupy cells already covered by earlier rays.

const Shapes := preload("res://shapes.gd")
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


static func shape_name(level: int) -> String:
	var names: Array[String] = Shapes.NAMES
	return names[(level - 1) % names.size()]


## Odd "laps" through the shape list use the mirrored silhouette, so no two levels look alike.
static func shape_flip(level: int) -> bool:
	var names: Array[String] = Shapes.NAMES
	return (int((level - 1) / float(names.size())) % 2) == 1


static func dim_for(level: int) -> int:
	return clampi(6 + int(level * 0.9), 6, 46)


## Returns {"w", "h", "snakes": [{"cells": Array, "dir": int}], "name": String}
static func generate(level: int) -> Dictionary:
	var fill: float = clampf(0.70 + level * 0.006, 0.70, 0.88)
	var max_len: int = clampi(10 + int(level * 0.6), 10, 34)
	var min_len: int = mini(4, 2 + int(level / 6.0))
	return build_shape(7919 * level + 13, shape_name(level), dim_for(level), fill, min_len, max_len, shape_flip(level))


static func generate_daily(seed_val: int, day_index: int) -> Dictionary:
	var names: Array[String] = Shapes.NAMES
	return build_shape(seed_val, names[day_index % names.size()], 30, 0.86, 3, 26, (int(day_index / float(names.size())) % 2) == 1)


static func build_shape(seed_val: int, shape: String, dim: int, fill: float, min_len: int, max_len: int, flip: bool = false) -> Dictionary:
	var m: Dictionary = make_mask(shape, dim, flip)
	var res: Dictionary = build(seed_val, int(m["w"]), int(m["h"]), m["mask"], fill, min_len, max_len, 0.65, 10)
	res["name"] = shape
	return res


## Scales the baked silhouette so its longest side is `dim` cells.
static func make_mask(shape: String, dim: int, flip: bool = false) -> Dictionary:
	var src: Array = Shapes.DATA[shape]
	var sh: int = src.size()
	var sw: int = String(src[0]).length()
	var sc: float = float(dim) / float(maxi(sw, sh))
	var tw: int = maxi(3, roundi(float(sw) * sc))
	var th: int = maxi(3, roundi(float(sh) * sc))
	var mask: Dictionary = {}
	for ty in range(th):
		for tx in range(tw):
			var x0: int = floori(float(tx * sw) / float(tw))
			var x1: int = maxi(x0 + 1, floori(float((tx + 1) * sw) / float(tw)))
			var y0: int = floori(float(ty * sh) / float(th))
			var y1: int = maxi(y0 + 1, floori(float((ty + 1) * sh) / float(th)))
			var hit: int = 0
			var tot: int = 0
			for y in range(y0, mini(y1, sh)):
				var row: String = src[y]
				for x in range(x0, mini(x1, sw)):
					tot += 1
					if row[x] == "#":
						hit += 1
			if tot > 0 and hit * 2 >= tot:
				mask[Vector2i(tw - 1 - tx if flip else tx, ty)] = true
	if mask.is_empty():
		for ty in range(th):
			for tx in range(tw):
				mask[Vector2i(tx, ty)] = true
	return {"w": tw, "h": th, "mask": mask}


static func ray_cells(c: Vector2i, d: int, w: int, h: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var p: Vector2i = c + DIRS[d]
	while p.x >= 0 and p.x < w and p.y >= 0 and p.y < h:
		out.append(p)
		p += DIRS[d]
	return out


static func _order(rng: RandomNumberGenerator, first: int, keep: float) -> Array[int]:
	var order: Array[int] = [0, 1, 2, 3]
	for i in range(3, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	if first >= 0 and rng.randf() < keep:
		order.erase(first)
		order.insert(0, first)
	return order


static func _try_snake(rng: RandomNumberGenerator, start: Vector2i, w: int, h: int, min_len: int, max_len: int, keep: float, mask: Dictionary, occ: Dictionary, cov: Dictionary) -> Dictionary:
	if occ.has(start) or cov.has(start) or not mask.has(start):
		return {}
	var length: int = rng.randi_range(min_len, max_len)
	var cells: Array[Vector2i] = [start]
	var seen: Dictionary = {start: true}
	var d: int = rng.randi_range(0, 3)
	while cells.size() < length:
		var last: Vector2i = cells[cells.size() - 1]
		var moved: bool = false
		for k in _order(rng, d, keep):
			var nx: Vector2i = last + DIRS[k]
			if not mask.has(nx) or occ.has(nx) or cov.has(nx) or seen.has(nx):
				continue
			cells.append(nx)
			seen[nx] = true
			d = k
			moved = true
			break
		if not moved:
			break
	if cells.size() < maxi(2, int(min_len / 2.0)):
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


static func build(seed_val: int, w: int, h: int, mask: Dictionary, fill: float, min_len: int, max_len: int, keep: float, tries: int = 8) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var mask_cells: Array = mask.keys()
	var occ: Dictionary = {}
	var cov: Dictionary = {}
	var snakes: Array = []
	var target: int = int(float(mask_cells.size()) * fill)
	var filled: int = 0
	var fails: int = 0
	while filled < target and fails < 400:
		var best: Dictionary = {}
		var best_score: float = 1.0e9
		for _i in range(tries):
			var st: Vector2i = mask_cells[rng.randi_range(0, mask_cells.size() - 1)]
			var c: Dictionary = _try_snake(rng, st, w, h, min_len, max_len, keep, mask, occ, cov)
			if c.is_empty():
				continue
			var ray_arr: Array = c["ray"]
			var cell_arr: Array = c["cells"]
			var score: float = float(ray_arr.size()) * 0.6 - 1.5 * float(c["blocked"]) - 0.25 * float(cell_arr.size()) + rng.randf() * 3.0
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

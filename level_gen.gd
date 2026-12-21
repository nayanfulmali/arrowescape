extends RefCounted
## Level generator. Every level it produces is guaranteed solvable.
##
## Idea: arrows are placed in REVERSE removal order. A new arrow may only sit on
## a cell that no existing arrow points through, so every existing arrow can
## still leave the board before the new one does.

# up, right, down, left
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


static func grid_size(level: int) -> int:
	return mini(4 + int(level / 4.0), 10)


static func _ray(c: Vector2i, d: int, n: int) -> Array:
	var out: Array = []
	var step: Vector2i = DIRS[d]
	var p := c + step
	while p.x >= 0 and p.y >= 0 and p.x < n and p.y < n:
		out.append(p)
		p += step
	return out


static func generate(level: int) -> Dictionary:
	var n := grid_size(level)
	var fill := clampf(0.55 + level * 0.01, 0.55, 0.8)
	return build(7919 * level + 13, n, fill)


static func build(seed_val: int, n: int, fill: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var target := int(n * n * fill)
	var arrows := {}
	var covered := {}
	var tries := 0
	while arrows.size() < target and tries < 2000:
		tries += 1
		var c := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
		if arrows.has(c) or covered.has(c):
			continue
		var d := rng.randi_range(0, 3)
		if rng.randf() < 0.7:
			# prefer a direction that is blocked by many arrows (harder puzzles)
			var best := -1
			for k in range(4):
				var score := 0
				for p in _ray(c, k, n):
					if arrows.has(p):
						score += 1
				score = score * 10 + rng.randi_range(0, 9)
				if score > best:
					best = score
					d = k
		arrows[c] = d
		for p in _ray(c, d, n):
			covered[p] = true
	return {"size": n, "arrows": arrows}

extends Node2D
## Arrow Escape - tap an arrow to slide it off the board.
## An arrow can only leave if nothing is in front of it. Wrong tap = lose a life.

const LevelGen := preload("res://level_gen.gd")

const BG := Color("#0f172a")
const PANEL := Color("#1e293b")
const TEXT := Color("#f8fafc")
const MUTED := Color("#94a3b8")
const GOOD := Color("#22c55e")
const BAD := Color("#ef4444")
const PALETTE := [
	Color("#38bdf8"), Color("#f472b6"), Color("#facc15"),
	Color("#4ade80"), Color("#fb923c"), Color("#a78bfa"),
]
const MAX_LIVES := 3
const SAVE_PATH := "user://progress.cfg"

var level := 1
var grid_n := 4
var arrows: Dictionary = {}      # Vector2i -> direction index
var lives := MAX_LIVES
var moves := 0
var state := "play"              # play | win | lose
var flying: Array = []
var shakes: Dictionary = {}
var hint_cell := Vector2i(-1, -1)
var hint_time := 0.0
var overlay_time := 0.0
var cell_size := 80.0
var board_pos := Vector2.ZERO
var restart_rect := Rect2()
var hint_rect := Rect2()


func _ready() -> void:
	_load_progress()
	_load_level()


func _load_level() -> void:
	var data: Dictionary = LevelGen.generate(level)
	grid_n = data["size"]
	arrows = data["arrows"]
	lives = MAX_LIVES
	moves = 0
	state = "play"
	flying.clear()
	shakes.clear()
	hint_cell = Vector2i(-1, -1)
	hint_time = 0.0
	overlay_time = 0.0


func _layout() -> void:
	var vp := get_viewport_rect().size
	var top := 240.0
	var bottom := vp.y - 200.0
	var avail := Vector2(vp.x - 60.0, bottom - top)
	cell_size = minf(minf(avail.x, avail.y) / float(grid_n), 110.0)
	var bs := cell_size * float(grid_n)
	board_pos = Vector2((vp.x - bs) * 0.5, top + (avail.y - bs) * 0.5)
	var bw := 260.0
	var by := vp.y - 160.0
	restart_rect = Rect2(vp.x * 0.5 - bw - 15.0, by, bw, 90.0)
	hint_rect = Rect2(vp.x * 0.5 + 15.0, by, bw, 90.0)


func _cell_center(c: Vector2i) -> Vector2:
	return board_pos + (Vector2(c) + Vector2(0.5, 0.5)) * cell_size


func _arrow_color(c: Vector2i) -> Color:
	return PALETTE[(c.x * 3 + c.y * 5) % PALETTE.size()]


func _ray_clear(c: Vector2i) -> bool:
	var step: Vector2i = LevelGen.DIRS[arrows[c]]
	var p := c + step
	while p.x >= 0 and p.y >= 0 and p.x < grid_n and p.y < grid_n:
		if arrows.has(p):
			return false
		p += step
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_tap(get_local_mouse_position())


func _tap(pos: Vector2) -> void:
	if state != "play":
		if overlay_time > 0.3:
			if state == "win":
				level += 1
				_save_progress()
			_load_level()
		return
	if restart_rect.has_point(pos):
		_load_level()
		return
	if hint_rect.has_point(pos):
		_show_hint()
		return
	var local := (pos - board_pos) / cell_size
	var c := Vector2i(floori(local.x), floori(local.y))
	if not arrows.has(c):
		return
	if _ray_clear(c):
		flying.append({
			"pos": _cell_center(c),
			"dir": arrows[c],
			"col": _arrow_color(c),
			"alpha": 1.0,
		})
		arrows.erase(c)
		moves += 1
		hint_time = 0.0
		if arrows.is_empty():
			state = "win"
			overlay_time = -0.5
	else:
		shakes[c] = 0.35
		lives -= 1
		if lives <= 0:
			state = "lose"
			overlay_time = -0.3


func _show_hint() -> void:
	for c in arrows.keys():
		if _ray_clear(c):
			hint_cell = c
			hint_time = 1.5
			return


func _process(delta: float) -> void:
	for f in flying:
		f["pos"] += Vector2(LevelGen.DIRS[f["dir"]]) * 1500.0 * delta
		f["alpha"] -= delta * 1.2
	flying = flying.filter(func(f): return f["alpha"] > 0.0)
	for k in shakes.keys():
		shakes[k] -= delta
		if shakes[k] <= 0.0:
			shakes.erase(k)
	if hint_time > 0.0:
		hint_time -= delta
	if state != "play":
		overlay_time += delta
	queue_redraw()


func _draw() -> void:
	_layout()
	var vp := get_viewport_rect().size
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, vp), BG)

	# header
	draw_string(font, Vector2(0, 110), "LEVEL %d" % level, HORIZONTAL_ALIGNMENT_CENTER, vp.x, 64, TEXT)
	draw_string(font, Vector2(0, 160), "Moves: %d" % moves, HORIZONTAL_ALIGNMENT_CENTER, vp.x, 32, MUTED)
	for i in range(MAX_LIVES):
		var heart_col := BAD if i < lives else Color(1, 1, 1, 0.15)
		draw_circle(Vector2(vp.x * 0.5 + (i - 1) * 50.0, 200.0), 16.0, heart_col)

	# board
	var bs := cell_size * float(grid_n)
	_panel(Rect2(board_pos - Vector2(14, 14), Vector2(bs + 28.0, bs + 28.0)), PANEL, 28)
	for y in range(grid_n):
		for x in range(grid_n):
			draw_circle(_cell_center(Vector2i(x, y)), 4.0, Color(1, 1, 1, 0.08))

	for c in arrows.keys():
		var off := Vector2.ZERO
		if shakes.has(c):
			var perp := Vector2(LevelGen.DIRS[arrows[c]]).orthogonal()
			off = perp * sin(shakes[c] * 70.0) * 10.0
		var center := _cell_center(c) + off
		if c == hint_cell and hint_time > 0.0:
			draw_arc(center, cell_size * 0.46, 0.0, TAU, 40, GOOD, 5.0, true)
		_draw_arrow(center, arrows[c], _arrow_color(c), 1.0, cell_size)

	for f in flying:
		_draw_arrow(f["pos"], f["dir"], f["col"], f["alpha"], cell_size)

	# buttons
	_panel(restart_rect, PANEL, 24)
	_panel(hint_rect, PANEL, 24)
	draw_string(font, Vector2(restart_rect.position.x, restart_rect.position.y + 58.0), "RESTART",
		HORIZONTAL_ALIGNMENT_CENTER, restart_rect.size.x, 34, TEXT)
	draw_string(font, Vector2(hint_rect.position.x, hint_rect.position.y + 58.0), "HINT",
		HORIZONTAL_ALIGNMENT_CENTER, hint_rect.size.x, 34, TEXT)

	# win / lose overlay
	if state != "play" and overlay_time > 0.0:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, 0.72))
		var title := "LEVEL COMPLETE!" if state == "win" else "OUT OF LIVES"
		var title_col := GOOD if state == "win" else BAD
		var sub := "Tap to continue" if state == "win" else "Tap to try again"
		draw_string(font, Vector2(0, vp.y * 0.45), title, HORIZONTAL_ALIGNMENT_CENTER, vp.x, 64, title_col)
		draw_string(font, Vector2(0, vp.y * 0.45 + 80.0), sub, HORIZONTAL_ALIGNMENT_CENTER, vp.x, 38, TEXT)


func _draw_arrow(center: Vector2, dir: int, col: Color, alpha: float, cs: float) -> void:
	var v := Vector2(LevelGen.DIRS[dir])
	var p := v.orthogonal()
	var s := cs * 0.8
	col.a = alpha
	draw_line(center - v * s * 0.38, center + v * s * 0.12, col, cs * 0.13, true)
	var base := center + v * s * 0.1
	var pts := PackedVector2Array([
		center + v * s * 0.46,
		base + p * s * 0.27,
		base - p * s * 0.27,
	])
	draw_colored_polygon(pts, col)


func _panel(r: Rect2, col: Color, radius: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	draw_style_box(sb, r)


func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		level = maxi(1, int(cfg.get_value("game", "level", 1)))


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "level", level)
	cfg.save(SAVE_PATH)

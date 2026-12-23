extends Node2D
## Arrow Escape - tap a long arrow to slide it off the board.
## An arrow can only leave if nothing is in front of its head. Wrong tap = lose a heart.
## Screens: menu, levels, daily, play (play has states: play / win / lose).

const LevelGen := preload("res://level_gen.gd")

const BG := Color("#f6f8ff")
const INK := Color("#0b1740")
const MUTED := Color("#4a5d85")
const CHIP := Color("#e6edfc")
const BLUE := Color("#2563eb")
const BLUE_SOFT := Color("#dbe7ff")
const RED := Color("#ef4444")
const RED_SOFT := Color("#fecaca")
const GREEN := Color("#22c55e")
const AMBER := Color("#f59e0b")
const LOCK_BG := Color("#eaeef8")
const GREY := Color("#9db0d6")
const DOT := Color("#c9d6f2")
const PALETTE := [
	Color("#2563eb"), Color("#db2777"), Color("#ea580c"),
	Color("#16a34a"), Color("#7c3aed"), Color("#0d9488"),
]
const DAY_NAMES := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTH_NAMES := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const WEEK_LETTERS := "SMTWTFS"

const MAX_LIVES := 3
const HINTS_PER_LEVEL := 3
const ERASERS_PER_LEVEL := 1
const PER_PAGE := 25
const SLIDE_SPEED := 28.0
const SAVE_PATH := "user://progress.cfg"

# --- saved progress ---
var max_level: int = 1
var streak: int = 0
var last_daily: String = ""
var sound_on: bool = true
var vibrate_on: bool = true

# --- navigation ---
var screen: String = "menu"   # menu | levels | daily | play
var mode: String = "level"    # level | daily
var level: int = 1
var levels_page: int = 0

# --- current puzzle ---
var grid_w: int = 5
var grid_h: int = 7
var snakes: Array = []            # {cells, dir, col, alive}
var cell_owner: Dictionary = {}   # Vector2i -> snake index
var alive_count: int = 0
var lives: int = MAX_LIVES
var hints_left: int = HINTS_PER_LEVEL
var erasers_left: int = ERASERS_PER_LEVEL
var eraser_mode: bool = false
var moves: int = 0
var state: String = "play"        # play | win | lose
var flying: Array = []
var shakes: Dictionary = {}
var hint_idx: int = -1
var hint_time: float = 0.0
var overlay_time: float = 0.0
var confetti: Array = []
var shape_name: String = ""

# --- zoom / pan / touch ---
var zoom: float = 1.0
var pan: Vector2 = Vector2.ZERO
var touches: Dictionary = {}      # finger index -> {pos, start, moved}
var pinch_dist: float = 0.0
var pinch_zoom: float = 1.0
var gesture_used: bool = false
var _dirty: bool = true
var _was_anim: bool = false

# --- layout / input ---
var cell_size: float = 60.0
var board_pos: Vector2 = Vector2.ZERO
var buttons: Array = []
var _time: float = 0.0

# --- audio ---
var snd_ok: AudioStreamPlayer
var snd_bad: AudioStreamPlayer
var snd_win: AudioStreamPlayer
var snd_click: AudioStreamPlayer


func _ready() -> void:
	_load_progress()
	snd_ok = _make_player(_make_tone([660.0, 880.0], 0.12, 0.35))
	snd_bad = _make_player(_make_tone([140.0], 0.25, 0.5))
	snd_win = _make_player(_make_tone([523.0, 659.0, 784.0, 1046.0], 0.6, 0.35))
	snd_click = _make_player(_make_tone([440.0], 0.05, 0.25))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if screen == "menu":
			get_tree().quit()
		else:
			screen = "menu"
		_dirty = true
	elif what == NOTIFICATION_WM_SIZE_CHANGED:
		_dirty = true


# ------------------------------------------------------------------ audio / haptics

func _make_tone(freqs: Array, dur: float, vol: float) -> AudioStreamWAV:
	var rate: int = 22050
	var n: int = int(float(rate) * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t: float = float(i) / float(rate)
		var seg: int = mini(int(float(i) / float(n) * float(freqs.size())), freqs.size() - 1)
		var f: float = freqs[seg]
		var env: float = 1.0 - float(i) / float(n)
		var s: float = sin(TAU * f * t) * env * vol
		data.encode_s16(i * 2, int(s * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _make_player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	add_child(p)
	return p


func _play(p: AudioStreamPlayer) -> void:
	if sound_on and p != null:
		p.play()


func _buzz(ms: int) -> void:
	if vibrate_on:
		Input.vibrate_handheld(ms)


# ------------------------------------------------------------------ dates

func _local_unix() -> int:
	return int(Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system(false)))


func _day_str(days_ago: int) -> String:
	return Time.get_date_string_from_unix_time(_local_unix() - days_ago * 86400)


func _valid_streak() -> int:
	if last_daily == _day_str(0) or last_daily == _day_str(1):
		return streak
	return 0


# ------------------------------------------------------------------ game flow

func _setup(data: Dictionary) -> void:
	grid_w = data["w"]
	grid_h = data["h"]
	shape_name = String(data.get("name", ""))
	zoom = 1.0
	pan = Vector2.ZERO
	touches.clear()
	gesture_used = false
	snakes.clear()
	cell_owner.clear()
	var src: Array = data["snakes"]
	for i in range(src.size()):
		var sd: Dictionary = src[i]
		var cells: Array = sd["cells"]
		var col: Color = PALETTE[i % PALETTE.size()]
		snakes.append({"cells": cells, "dir": int(sd["dir"]), "col": col, "alive": true})
		for c in cells:
			cell_owner[c] = i
	alive_count = snakes.size()
	lives = MAX_LIVES
	hints_left = HINTS_PER_LEVEL
	erasers_left = ERASERS_PER_LEVEL
	eraser_mode = false
	moves = 0
	state = "play"
	flying.clear()
	shakes.clear()
	confetti.clear()
	hint_idx = -1
	hint_time = 0.0
	overlay_time = 0.0
	screen = "play"


func _start_level(lv: int) -> void:
	mode = "level"
	level = lv
	_setup(LevelGen.generate(lv))


func _start_daily() -> void:
	mode = "daily"
	var d: Dictionary = Time.get_datetime_dict_from_system(false)
	var seed_val: int = int(d["year"]) * 10000 + int(d["month"]) * 100 + int(d["day"])
	var day_index: int = floori(float(_local_unix()) / 86400.0)
	_setup(LevelGen.generate_daily(seed_val, day_index))


func _restart() -> void:
	if mode == "daily":
		_start_daily()
	else:
		_start_level(level)


func _on_win() -> void:
	state = "win"
	overlay_time = -0.6
	_spawn_confetti()
	_play(snd_win)
	_buzz(80)
	if mode == "level":
		if level >= max_level:
			max_level = level + 1
	else:
		var today: String = _day_str(0)
		if last_daily != today:
			if last_daily == _day_str(1):
				streak += 1
			else:
				streak = 1
			last_daily = today
	_save_progress()


func _on_lose() -> void:
	state = "lose"
	overlay_time = -0.3
	eraser_mode = false


## Hook for the rewarded ad. For now it simply grants the heart.
func _reward_heart() -> void:
	if lives < MAX_LIVES:
		lives += 1


func _page_count() -> int:
	return maxi(1, ceili(float(max_level) / float(PER_PAGE)))


func _ray_len(i: int) -> int:
	var s: Dictionary = snakes[i]
	var cells: Array = s["cells"]
	var head: Vector2i = cells[cells.size() - 1]
	return LevelGen.ray_cells(head, int(s["dir"]), grid_w, grid_h).size()


func _is_free(i: int) -> bool:
	var s: Dictionary = snakes[i]
	var cells: Array = s["cells"]
	var head: Vector2i = cells[cells.size() - 1]
	var step: Vector2i = LevelGen.DIRS[int(s["dir"])]
	var p: Vector2i = head + step
	while p.x >= 0 and p.y >= 0 and p.x < grid_w and p.y < grid_h:
		if cell_owner.has(p):
			return false
		p += step
	return true


func _show_hint() -> void:
	if hints_left <= 0 or state != "play":
		return
	for i in range(snakes.size()):
		var s: Dictionary = snakes[i]
		if s["alive"] and _is_free(i):
			hint_idx = i
			hint_time = 2.0
			hints_left -= 1
			return


func _launch(i: int, fade: bool) -> void:
	var s: Dictionary = snakes[i]
	var cells: Array = s["cells"]
	var n: int = cells.size()
	var path := PackedVector2Array()
	for c in cells:
		var cc: Vector2i = c
		path.append(Vector2(cc) + Vector2(0.5, 0.5))
	var step: Vector2 = Vector2(LevelGen.DIRS[int(s["dir"])])
	var head: Vector2 = path[path.size() - 1]
	var rl: int = _ray_len(i)
	var ext: int = n + rl + 3
	for k in range(1, ext + 1):
		path.append(head + step * float(k))
	flying.append({
		"path": path,
		"len": n,
		"t": 0.0,
		"end": float(n + rl) + 1.0,
		"speed": maxf(SLIDE_SPEED, (float(n + rl) + 1.0) / 0.45),
		"col": s["col"],
		"fade": fade,
		"alpha": 1.0,
	})


func _remove_snake(i: int, fade: bool) -> void:
	var s: Dictionary = snakes[i]
	s["alive"] = false
	var cells: Array = s["cells"]
	for c in cells:
		cell_owner.erase(c)
	_launch(i, fade)
	alive_count -= 1
	if hint_idx == i:
		hint_time = 0.0
	if alive_count <= 0:
		_on_win()


func _spawn_confetti() -> void:
	confetti.clear()
	var vp: Vector2 = get_viewport_rect().size
	var cols: Array = [Color("#ffffff"), Color("#fde047"), Color("#f472b6"), Color("#34d399"), Color("#fb923c"), Color("#a5f3fc")]
	for _i in range(90):
		confetti.append({
			"pos": Vector2(randf() * vp.x, -randf() * vp.y * 0.6),
			"vel": Vector2(randf_range(-50.0, 50.0), randf_range(180.0, 420.0)),
			"rot": randf() * TAU,
			"rotv": randf_range(-6.0, 6.0),
			"size": randf_range(9.0, 18.0),
			"col": cols[randi() % cols.size()],
		})


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	_dirty = true
	if event is InputEventScreenTouch:
		var idx: int = event.index
		if event.pressed:
			touches[idx] = {"pos": event.position, "start": event.position, "moved": false}
			if touches.size() == 2:
				var ps: Array = touches.values()
				var a: Vector2 = ps[0]["pos"]
				var b: Vector2 = ps[1]["pos"]
				pinch_dist = maxf(a.distance_to(b), 1.0)
				pinch_zoom = zoom
				gesture_used = true
			elif touches.size() == 1:
				gesture_used = false
		else:
			if touches.has(idx):
				var t: Dictionary = touches[idx]
				var was_single: bool = touches.size() == 1
				touches.erase(idx)
				if was_single and not bool(t["moved"]) and not gesture_used:
					_tap(event.position)
				if touches.is_empty():
					gesture_used = false
	elif event is InputEventScreenDrag:
		var di: int = event.index
		if not touches.has(di):
			return
		var td: Dictionary = touches[di]
		td["pos"] = event.position
		if touches.size() == 1:
			var start: Vector2 = td["start"]
			if not bool(td["moved"]) and event.position.distance_to(start) > 14.0:
				td["moved"] = true
			if bool(td["moved"]) and _can_zoom() and zoom > 1.001:
				pan += event.relative
				_clamp_pan()
		elif touches.size() >= 2 and _can_zoom():
			var ps2: Array = touches.values()
			var a2: Vector2 = ps2[0]["pos"]
			var b2: Vector2 = ps2[1]["pos"]
			var d2: float = maxf(a2.distance_to(b2), 1.0)
			_set_zoom(pinch_zoom * d2 / pinch_dist, (a2 + b2) * 0.5)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and _can_zoom():
			_set_zoom(zoom * 1.15, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and _can_zoom():
			_set_zoom(zoom / 1.15, event.position)


func _can_zoom() -> bool:
	return screen == "play" and state == "play"


func _play_area(vp: Vector2) -> Rect2:
	return Rect2(0.0, 200.0, vp.x, vp.y - 400.0)


func _fit_cell(vp: Vector2) -> float:
	var area: Rect2 = _play_area(vp)
	return minf(minf((area.size.x - 24.0) / float(grid_w), (area.size.y - 16.0) / float(grid_h)), 72.0)


func _origin_for(vp: Vector2, cs: float, p: Vector2) -> Vector2:
	var area: Rect2 = _play_area(vp)
	var size := Vector2(float(grid_w), float(grid_h)) * cs
	return area.position + (area.size - size) * 0.5 + p


func _set_zoom(new_zoom: float, focus: Vector2) -> void:
	var vp: Vector2 = get_viewport_rect().size
	var base: float = _fit_cell(vp)
	var nz: float = clampf(new_zoom, 1.0, 6.0)
	var old_cs: float = base * zoom
	var u: Vector2 = (focus - _origin_for(vp, old_cs, pan)) / old_cs
	var new_cs: float = base * nz
	var origin: Vector2 = focus - u * new_cs
	zoom = nz
	pan = origin - _origin_for(vp, new_cs, Vector2.ZERO)
	_clamp_pan()


func _clamp_pan() -> void:
	if zoom <= 1.001:
		zoom = 1.0
		pan = Vector2.ZERO
		return
	var vp: Vector2 = get_viewport_rect().size
	var area: Rect2 = _play_area(vp)
	var cs: float = _fit_cell(vp) * zoom
	var lim_x: float = maxf(0.0, (cs * float(grid_w) - area.size.x) * 0.5) + 60.0
	var lim_y: float = maxf(0.0, (cs * float(grid_h) - area.size.y) * 0.5) + 60.0
	pan.x = clampf(pan.x, -lim_x, lim_x)
	pan.y = clampf(pan.y, -lim_y, lim_y)


func _tap(pos: Vector2) -> void:
	if screen == "play" and state != "play" and overlay_time < 0.5:
		return
	for i in range(buttons.size() - 1, -1, -1):
		var b: Dictionary = buttons[i]
		var r: Rect2 = b["rect"]
		if r.has_point(pos):
			_play(snd_click)
			_on_button(String(b["id"]))
			return
	if screen == "play" and state == "play":
		_tap_board(pos)


func _on_button(id: String) -> void:
	match id:
		"play":
			_start_level(max_level)
		"levels":
			levels_page = floori(float(max_level - 1) / float(PER_PAGE))
			screen = "levels"
		"daily":
			screen = "daily"
		"daily_start":
			_start_daily()
		"sound":
			sound_on = not sound_on
			_save_progress()
		"vibe":
			vibrate_on = not vibrate_on
			_save_progress()
		"back", "to_menu":
			screen = "menu"
		"restart", "retry":
			_restart()
		"hint":
			_show_hint()
		"eraser":
			if erasers_left > 0 and state == "play":
				eraser_mode = not eraser_mode
		"zoom_in":
			var vp1: Vector2 = get_viewport_rect().size
			_set_zoom(zoom * 1.6, _play_area(vp1).get_center())
		"zoom_out":
			var vp2: Vector2 = get_viewport_rect().size
			_set_zoom(zoom / 1.6, _play_area(vp2).get_center())
		"plus_heart":
			if state == "play":
				_reward_heart()
		"ad_heart":
			lives = 1
			state = "play"
			overlay_time = 0.0
		"next_level":
			_start_level(level + 1)
		"prev":
			levels_page = maxi(0, levels_page - 1)
		"next":
			levels_page = mini(_page_count() - 1, levels_page + 1)
		_:
			if id.begins_with("lv_"):
				_start_level(int(id.substr(3)))


func _pick_snake(pos: Vector2) -> int:
	var local: Vector2 = (pos - board_pos) / cell_size
	var bx: int = floori(local.x)
	var by: int = floori(local.y)
	var best: int = -1
	var best_d: float = maxf(0.62, 22.0 / cell_size)
	var reach: int = ceili(best_d)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c := Vector2i(bx + dx, by + dy)
			if cell_owner.has(c):
				var d: float = local.distance_to(Vector2(c) + Vector2(0.5, 0.5))
				if d < best_d:
					best_d = d
					best = int(cell_owner[c])
	return best


func _tap_board(pos: Vector2) -> void:
	var i: int = _pick_snake(pos)
	if i < 0:
		return
	if eraser_mode:
		eraser_mode = false
		erasers_left -= 1
		_play(snd_ok)
		_remove_snake(i, true)
		return
	if _is_free(i):
		moves += 1
		_play(snd_ok)
		_buzz(15)
		_remove_snake(i, false)
	else:
		shakes[i] = 0.4
		lives -= 1
		_play(snd_bad)
		_buzz(60)
		if lives <= 0:
			_on_lose()


# ------------------------------------------------------------------ update

func _process(delta: float) -> void:
	_time += delta
	var anim: bool = flying.size() > 0 or shakes.size() > 0 or hint_time > 0.0 or (screen == "play" and state != "play")
	for f in flying:
		var fd: Dictionary = f
		if fd["fade"]:
			fd["alpha"] = float(fd["alpha"]) - delta * 3.0
		else:
			fd["t"] = float(fd["t"]) + delta * float(fd["speed"])
	flying = flying.filter(func(f: Dictionary) -> bool: return float(f["alpha"]) > 0.0 and float(f["t"]) < float(f["end"]))
	for k in shakes.keys():
		shakes[k] = float(shakes[k]) - delta
		if float(shakes[k]) <= 0.0:
			shakes.erase(k)
	if hint_time > 0.0:
		hint_time -= delta
	if screen == "play" and state != "play":
		overlay_time += delta
	if state == "win":
		var vp: Vector2 = get_viewport_rect().size
		for cf in confetti:
			var p: Dictionary = cf
			var pos: Vector2 = p["pos"]
			var vel: Vector2 = p["vel"]
			pos += vel * delta
			pos.x += sin(_time * 3.0 + float(p["rot"])) * 30.0 * delta
			if pos.y > vp.y + 30.0:
				pos.y = -20.0
			p["pos"] = pos
			p["rot"] = float(p["rot"]) + float(p["rotv"]) * delta
	if anim or _was_anim or _dirty:
		queue_redraw()
		_dirty = false
	_was_anim = anim


# ------------------------------------------------------------------ draw helpers

func _txt(text: String, cx: float, y: float, size: int, col: Color, w: float = 800.0) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(cx - w * 0.5, y), text, HORIZONTAL_ALIGNMENT_CENTER, w, size, col)


func _panel(r: Rect2, col: Color, radius: int, shadow: bool = false) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	if shadow:
		sb.shadow_color = Color(0.05, 0.15, 0.45, 0.16)
		sb.shadow_size = 10
		sb.shadow_offset = Vector2(0.0, 5.0)
	draw_style_box(sb, r)


func _gradient(r: Rect2, top: Color, bottom: Color) -> void:
	var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var cols := PackedColorArray([top, top, bottom, bottom])
	draw_polygon(pts, cols)


func _pill(id: String, r: Rect2, label: String, fill: Color, col: Color, size: int, sub: String = "") -> void:
	_panel(r, fill, int(r.size.y * 0.5), true)
	var cx: float = r.position.x + r.size.x * 0.5
	var cy: float = r.position.y + r.size.y * 0.5
	if sub == "":
		_txt(label, cx, cy + float(size) * 0.36, size, col, r.size.x)
	else:
		var sub_size: int = int(float(size) * 0.55)
		var total: float = float(size) * 0.75 + 8.0 + float(sub_size) * 0.75
		var top: float = cy - total * 0.5
		_txt(label, cx, top + float(size) * 0.75, size, col, r.size.x)
		var sub_col: Color = col
		sub_col.a = 0.7
		_txt(sub, cx, top + float(size) * 0.75 + 8.0 + float(sub_size) * 0.75, sub_size, sub_col, r.size.x)
	buttons.append({"id": id, "rect": r})


func _chip(r: Rect2, text: String, fill: Color, col: Color, size: int) -> void:
	_panel(r, fill, int(r.size.y * 0.5))
	_txt(text, r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5 + float(size) * 0.36, size, col, r.size.x)


func _back_button(center: Vector2, light: bool = false) -> void:
	var fill: Color = Color(1, 1, 1, 0.22) if light else Color.WHITE
	var ink: Color = Color.WHITE if light else INK
	_panel(Rect2(center - Vector2(30, 30), Vector2(60, 60)), fill, 30, not light)
	var pts := PackedVector2Array([center + Vector2(5, -12), center + Vector2(-6, 0), center + Vector2(5, 12)])
	draw_polyline(pts, ink, 5.0, true)
	buttons.append({"id": "back", "rect": Rect2(center - Vector2(36, 36), Vector2(72, 72))})


func _heart(c: Vector2, r: float, col: Color) -> void:
	draw_circle(c + Vector2(-r * 0.5, -r * 0.25), r * 0.55, col)
	draw_circle(c + Vector2(r * 0.5, -r * 0.25), r * 0.55, col)
	var tri := PackedVector2Array([c + Vector2(-r * 1.02, -r * 0.05), c + Vector2(r * 1.02, -r * 0.05), c + Vector2(0.0, r)])
	draw_colored_polygon(tri, col)


func _compress(pts: PackedVector2Array) -> PackedVector2Array:
	var n: int = pts.size()
	if n < 3:
		return pts
	var out := PackedVector2Array()
	out.append(pts[0])
	for i in range(1, n - 1):
		var a: Vector2 = pts[i] - pts[i - 1]
		var b: Vector2 = pts[i + 1] - pts[i]
		if absf(a.cross(b)) > 0.02 * maxf(a.length() * b.length(), 0.0001) or a.dot(b) < 0.0:
			out.append(pts[i])
	out.append(pts[n - 1])
	return out


func _snake_line(raw: PackedVector2Array, col: Color, w: float, cs: float, head: bool) -> void:
	var pts: PackedVector2Array = _compress(raw)
	var n: int = pts.size()
	if n < 2:
		return
	draw_polyline(pts, col, w, true)
	for p in pts:
		draw_circle(p, w * 0.5, col)
	if head:
		var v: Vector2 = pts[n - 1] - pts[n - 2]
		if v.length() < 0.0001 and n >= 3:
			v = pts[n - 2] - pts[n - 3]
		if v.length() < 0.0001:
			return
		v = v.normalized()
		var perp: Vector2 = v.orthogonal()
		var h: Vector2 = pts[n - 1]
		var tri := PackedVector2Array([h + v * cs * 0.44, h - v * cs * 0.02 + perp * cs * 0.27, h - v * cs * 0.02 - perp * cs * 0.27])
		draw_colored_polygon(tri, col)


func _cells_px(cells: Array, off: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in cells:
		var cc: Vector2i = c
		out.append(board_pos + (Vector2(cc) + Vector2(0.5, 0.5)) * cell_size + off)
	return out


func _path_at(path: PackedVector2Array, d: float) -> Vector2:
	var n: int = path.size()
	if d <= 0.0:
		return path[0]
	if d >= float(n - 1):
		return path[n - 1]
	var i: int = int(floor(d))
	var f: float = d - float(i)
	return path[i].lerp(path[i + 1], f)


func _window_px(fd: Dictionary) -> PackedVector2Array:
	var path: PackedVector2Array = fd["path"]
	var n: int = int(fd["len"])
	var t: float = float(fd["t"])
	var d1: float = t + float(n - 1)
	var out := PackedVector2Array()
	out.append(board_pos + _path_at(path, t) * cell_size)
	var k: int = int(floor(t)) + 1
	while float(k) < d1:
		out.append(board_pos + _path_at(path, float(k)) * cell_size)
		k += 1
	out.append(board_pos + _path_at(path, d1) * cell_size)
	return out


func _difficulty_text() -> String:
	if mode == "daily":
		return "Daily"
	if level < 10:
		return "Easy"
	if level < 30:
		return "Normal"
	return "Hard"


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	buttons.clear()
	var vp: Vector2 = get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), BG)
	match screen:
		"menu":
			_draw_menu(vp)
		"levels":
			_draw_levels(vp)
		"daily":
			_draw_daily(vp)
		"play":
			_draw_play(vp)


func _draw_menu(vp: Vector2) -> void:
	_gradient(Rect2(Vector2.ZERO, vp), Color("#dbe8ff"), BG)
	# decorative snakes
	var deco: Array = [
		[[0.10, 0.07], [0.10, 0.15], [0.30, 0.15], [0.30, 0.10]],
		[[0.90, 0.05], [0.70, 0.05], [0.70, 0.13], [0.82, 0.13]],
		[[0.88, 0.78], [0.88, 0.85], [0.68, 0.85]],
		[[0.08, 0.74], [0.08, 0.80], [0.24, 0.80], [0.24, 0.74]],
	]
	for i in range(deco.size()):
		var pts := PackedVector2Array()
		var raw: Array = deco[i]
		for q in raw:
			var qq: Array = q
			pts.append(Vector2(float(qq[0]) * vp.x, float(qq[1]) * vp.y))
		var col: Color = PALETTE[i % PALETTE.size()]
		col.a = 0.9
		_snake_line(pts, col, 24.0, 70.0, true)

	_txt("Arrow Escape", vp.x * 0.5, vp.y * 0.275, 88, INK)
	_txt("TAP PUZZLE", vp.x * 0.5, vp.y * 0.275 + 62.0, 34, MUTED)

	var bw: float = 540.0
	var bx: float = (vp.x - bw) * 0.5
	var y: float = vp.y * 0.38
	_pill("play", Rect2(bx, y, bw, 124.0), "Play", BLUE, Color.WHITE, 48, "Level %d" % max_level)
	_pill("levels", Rect2(bx, y + 152.0, bw, 104.0), "Levels", Color.WHITE, INK, 40)
	var dr := Rect2(bx, y + 284.0, bw, 104.0)
	_pill("daily", dr, "Daily Challenge", Color.WHITE, INK, 38)
	var sv: int = _valid_streak()
	if sv > 0:
		_chip(Rect2(dr.end.x - 150.0, dr.position.y + 26.0, 130.0, 52.0), "Streak %d" % sv, Color("#fef3c7"), Color("#b45309"), 26)

	var cw: float = 240.0
	var cy: float = vp.y - 150.0
	var s_text: String = "Sound: On" if sound_on else "Sound: Off"
	var v_text: String = "Vibrate: On" if vibrate_on else "Vibrate: Off"
	_pill("sound", Rect2(vp.x * 0.5 - cw - 12.0, cy, cw, 76.0), s_text, Color.WHITE if sound_on else CHIP, BLUE if sound_on else MUTED, 28)
	_pill("vibe", Rect2(vp.x * 0.5 + 12.0, cy, cw, 76.0), v_text, Color.WHITE if vibrate_on else CHIP, BLUE if vibrate_on else MUTED, 28)


func _draw_levels(vp: Vector2) -> void:
	_back_button(Vector2(62.0, 76.0))
	_txt("Levels", vp.x * 0.5, 90.0, 52, INK)
	var cols: int = 5
	var gap: float = 14.0
	var cs: float = (vp.x - 60.0 - gap * float(cols - 1)) / float(cols)
	var top: float = 190.0
	for i in range(PER_PAGE):
		var n: int = levels_page * PER_PAGE + i + 1
		var cx: int = i % cols
		var row: int = floori(float(i) / float(cols))
		var r := Rect2(30.0 + float(cx) * (cs + gap), top + float(row) * (cs + gap), cs, cs)
		if n < max_level:
			_pill("lv_%d" % n, r, str(n), BLUE_SOFT, BLUE, 40)
		elif n == max_level:
			_pill("lv_%d" % n, r, str(n), BLUE, Color.WHITE, 44)
		else:
			_panel(r, LOCK_BG, 28)
			var c: Vector2 = r.position + r.size * 0.5
			draw_rect(Rect2(c.x - 16.0, c.y - 2.0, 32.0, 24.0), GREY)
			draw_arc(Vector2(c.x, c.y - 2.0), 11.0, PI, TAU, 16, GREY, 5.0, true)
	var ny: float = top + floor(float(PER_PAGE) / float(cols)) * (cs + gap) + 24.0
	if levels_page > 0:
		_pill("prev", Rect2(30.0, ny, 120.0, 80.0), "<", Color.WHITE, INK, 44)
	if levels_page < _page_count() - 1:
		_pill("next", Rect2(vp.x - 150.0, ny, 120.0, 80.0), ">", Color.WHITE, INK, 44)
	_txt("Page %d / %d" % [levels_page + 1, _page_count()], vp.x * 0.5, ny + 52.0, 32, MUTED)


func _draw_daily(vp: Vector2) -> void:
	_back_button(Vector2(62.0, 76.0))
	_txt("Daily Challenge", vp.x * 0.5, 90.0, 52, INK)
	var dd: Dictionary = Time.get_datetime_dict_from_system(false)
	var wd: int = int(dd["weekday"])
	var date_text: String = "%s %d, %d" % [MONTH_NAMES[int(dd["month"]) - 1], int(dd["day"]), int(dd["year"])]

	var c1 := Rect2(40.0, 190.0, vp.x - 80.0, 190.0)
	_panel(c1, Color.WHITE, 36, true)
	_txt(DAY_NAMES[wd], vp.x * 0.5, 270.0, 58, INK)
	_txt(date_text, vp.x * 0.5, 320.0, 34, BLUE)
	_txt("A new puzzle every day. Same for everyone.", vp.x * 0.5, 364.0, 26, MUTED)

	var c2 := Rect2(40.0, 410.0, vp.x - 80.0, 300.0)
	_panel(c2, Color.WHITE, 36, true)
	var sv: int = _valid_streak()
	_txt("Daily streak", vp.x * 0.5, 470.0, 30, MUTED)
	_txt("%d day%s" % [sv, "" if sv == 1 else "s"], vp.x * 0.5, 540.0, 60, INK)
	var done_today: bool = last_daily == _day_str(0)
	var offset: int = 0 if done_today else 1
	for i in range(7):
		var k: int = 6 - i
		var dc := Vector2(vp.x * 0.5 - 228.0 + float(i) * 76.0, 610.0)
		var is_done: bool = sv > 0 and k >= offset and k < offset + sv
		if is_done:
			draw_circle(dc, 24.0, BLUE)
			var ck := PackedVector2Array([dc + Vector2(-9, 1), dc + Vector2(-2, 8), dc + Vector2(10, -7)])
			draw_polyline(ck, Color.WHITE, 4.0, true)
		else:
			draw_circle(dc, 24.0, CHIP)
		if k == 0:
			draw_arc(dc, 29.0, 0.0, TAU, 40, BLUE, 4.0, true)
		var letter: String = WEEK_LETTERS.substr(posmod(wd - k, 7), 1)
		_txt(letter, dc.x, 666.0, 24, MUTED, 60.0)

	var label: String = "Play again" if done_today else "Start today's puzzle"
	var sub: String = "Streak already counted today" if done_today else ""
	_pill("daily_start", Rect2(90.0, 760.0, vp.x - 180.0, 124.0), label, BLUE, Color.WHITE, 40, sub)


func _draw_play(vp: Vector2) -> void:
	# layout (zoom + pan around the fitted board)
	var base_cs: float = _fit_cell(vp)
	cell_size = base_cs * zoom
	board_pos = _origin_for(vp, cell_size, pan)

	# board dots (only when cells are big enough to matter)
	if cell_size >= 30.0:
		for y in range(grid_h):
			for x in range(grid_w):
				draw_circle(board_pos + (Vector2(x, y) + Vector2(0.5, 0.5)) * cell_size, 2.5, DOT)

	# snakes on the board
	var lw: float = clampf(cell_size * 0.14, 2.2, 16.0)
	for i in range(snakes.size()):
		var s: Dictionary = snakes[i]
		if not s["alive"]:
			continue
		var off := Vector2.ZERO
		var col: Color = s["col"]
		if shakes.has(i):
			off = Vector2(sin(float(shakes[i]) * 60.0) * cell_size * 0.12, 0.0)
			col = RED
		var cells: Array = s["cells"]
		var pts: PackedVector2Array = _cells_px(cells, off)
		if i == hint_idx and hint_time > 0.0:
			var glow: Color = GREEN
			glow.a = 0.30 + 0.20 * sin(_time * 10.0)
			_snake_line(pts, glow, lw * 2.1, cell_size * 1.3, false)
		_snake_line(pts, col, lw, cell_size, true)

	# sliding / fading snakes
	for f in flying:
		var fd: Dictionary = f
		var fc: Color = fd["col"]
		fc.a = float(fd["alpha"])
		if fd["fade"]:
			var path: PackedVector2Array = fd["path"]
			var pts2 := PackedVector2Array()
			for k in range(int(fd["len"])):
				pts2.append(board_pos + path[k] * cell_size)
			_snake_line(pts2, fc, lw, cell_size, true)
		else:
			_snake_line(_window_px(fd), fc, lw, cell_size, true)

	# hide anything the zoomed board spills outside its area
	draw_rect(Rect2(0.0, 0.0, vp.x, 200.0), BG)
	draw_rect(Rect2(0.0, vp.y - 200.0, vp.x, 200.0), BG)

	# zoom buttons
	_zoom_button("zoom_out", Vector2(vp.x - 52.0, vp.y - 262.0), false)
	_zoom_button("zoom_in", Vector2(vp.x - 52.0, vp.y - 332.0), true)
	if zoom > 1.001:
		_txt("%d%%" % roundi(zoom * 100.0), vp.x - 52.0, vp.y - 220.0, 22, MUTED, 90.0)

	# header
	_back_button(Vector2(62.0, 70.0))
	var title: String = "Level %d" % level if mode == "level" else "Daily Challenge"
	_txt(title, vp.x * 0.5, 84.0, 46, INK)
	_chip(Rect2(30.0, 122.0, 150.0, 48.0), "Left: %d" % alive_count, CHIP, INK, 26)
	_chip(Rect2(vp.x - 180.0, 122.0, 150.0, 48.0), _difficulty_text(), CHIP, BLUE, 26)
	var hx: float = vp.x * 0.5 - 78.0
	for i in range(MAX_LIVES):
		var hc: Color = RED if i < lives else RED_SOFT
		_heart(Vector2(hx + float(i) * 52.0, 144.0), 18.0, hc)
	var plus_c := Vector2(hx + 3.0 * 52.0 + 2.0, 146.0)
	var can_plus: bool = lives < MAX_LIVES and state == "play"
	draw_circle(plus_c, 22.0, BLUE if can_plus else GREY)
	draw_line(plus_c + Vector2(-9, 0), plus_c + Vector2(9, 0), Color.WHITE, 4.0, true)
	draw_line(plus_c + Vector2(0, -9), plus_c + Vector2(0, 9), Color.WHITE, 4.0, true)
	if can_plus:
		draw_circle(plus_c + Vector2(16, -16), 10.0, AMBER)
		var tri := PackedVector2Array([plus_c + Vector2(13, -21), plus_c + Vector2(13, -11), plus_c + Vector2(21, -16)])
		draw_colored_polygon(tri, Color.WHITE)
	buttons.append({"id": "plus_heart", "rect": Rect2(plus_c - Vector2(30, 30), Vector2(60, 60))})

	# bottom buttons
	var by: float = vp.y - 96.0
	if eraser_mode:
		_txt("Tap an arrow to remove it", vp.x * 0.5, by - 62.0, 30, BLUE)
	_round_button("hint", Vector2(vp.x * 0.5 - 120.0, by), "bulb", hints_left, false)
	_round_button("eraser", Vector2(vp.x * 0.5, by), "eraser", erasers_left, eraser_mode)
	_round_button("restart", Vector2(vp.x * 0.5 + 120.0, by), "restart", -1, false)

	# win / lose overlays
	if state != "play":
		buttons.clear()
		if overlay_time > 0.0:
			if state == "win":
				_draw_win(vp)
			else:
				_draw_lose(vp)


func _zoom_button(id: String, c: Vector2, plus: bool) -> void:
	var r: float = 28.0
	_panel(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), Color(1, 1, 1, 0.92), int(r), true)
	draw_line(c + Vector2(-10, 0), c + Vector2(10, 0), BLUE, 4.0, true)
	if plus:
		draw_line(c + Vector2(0, -10), c + Vector2(0, 10), BLUE, 4.0, true)
	buttons.append({"id": id, "rect": Rect2(c - Vector2(r + 6.0, r + 6.0), Vector2((r + 6.0) * 2.0, (r + 6.0) * 2.0))})


func _round_button(id: String, c: Vector2, icon: String, count: int, active: bool) -> void:
	var r: float = 38.0
	var fill: Color = BLUE if active else Color.WHITE
	var ink: Color = Color.WHITE if active else BLUE
	if count == 0:
		ink = GREY
	_panel(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), fill, int(r), true)
	match icon:
		"bulb":
			draw_circle(c + Vector2(0, -5), 13.0, ink)
			draw_rect(Rect2(c.x - 7.0, c.y + 7.0, 14.0, 8.0), ink)
		"eraser":
			draw_set_transform(c, -0.6, Vector2.ONE)
			draw_rect(Rect2(-16.0, -10.0, 32.0, 20.0), ink)
			var light: Color = fill
			draw_rect(Rect2(-16.0, -10.0, 12.0, 20.0), light)
			draw_rect(Rect2(-16.0, -10.0, 32.0, 20.0), ink, false, 3.0)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		"restart":
			draw_arc(c, 14.0, -PI * 0.15, PI * 1.5, 28, ink, 5.0, true)
			var tri := PackedVector2Array([c + Vector2(0, -22), c + Vector2(11, -14), c + Vector2(0, -6)])
			draw_colored_polygon(tri, ink)
	if count >= 0:
		var bc: Color = BLUE if count > 0 else GREY
		draw_circle(c + Vector2(r * 0.72, -r * 0.72), 15.0, bc)
		_txt(str(count), c.x + r * 0.72, c.y - r * 0.72 + 8.0, 22, Color.WHITE, 40.0)
	buttons.append({"id": id, "rect": Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0))})


func _draw_thumb(area: Rect2) -> void:
	var ts: float = minf(area.size.x / float(grid_w), area.size.y / float(grid_h))
	var origin := Vector2(area.position.x + (area.size.x - ts * float(grid_w)) * 0.5, area.position.y + (area.size.y - ts * float(grid_h)) * 0.5)
	for s in snakes:
		var sd: Dictionary = s
		var cells: Array = sd["cells"]
		var pts := PackedVector2Array()
		for c in cells:
			var cc: Vector2i = c
			pts.append(origin + (Vector2(cc) + Vector2(0.5, 0.5)) * ts)
		var col: Color = sd["col"]
		_snake_line(pts, col, maxf(1.6, ts * 0.14), ts, true)


func _draw_win(vp: Vector2) -> void:
	var a: float = clampf(overlay_time / 0.35, 0.0, 1.0)
	_gradient(Rect2(Vector2.ZERO, vp), Color("#1f78ec"), Color("#1250b8"))
	# rotating rays
	var center := Vector2(vp.x * 0.5, vp.y * 0.30)
	var big: float = vp.length()
	for i in range(12):
		var a0: float = _time * 0.15 + float(i) * TAU / 12.0
		var a1: float = a0 + TAU / 24.0
		var tri := PackedVector2Array([center, center + Vector2(cos(a0), sin(a0)) * big, center + Vector2(cos(a1), sin(a1)) * big])
		draw_colored_polygon(tri, Color(1, 1, 1, 0.07))
	for cf in confetti:
		var p: Dictionary = cf
		var sz: float = float(p["size"])
		draw_set_transform(p["pos"], float(p["rot"]), Vector2.ONE)
		draw_rect(Rect2(-sz * 0.5, -sz * 0.25, sz, sz * 0.5), p["col"])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var rise: float = (1.0 - a) * 40.0
	_txt("Level complete!", vp.x * 0.5, vp.y * 0.20 + rise, 70, Color.WHITE)
	var sub: String = "%d arrows cleared - %d heart%s left" % [snakes.size(), lives, "" if lives == 1 else "s"]
	if shape_name != "":
		_txt("It was a %s!" % shape_name, vp.x * 0.5, vp.y * 0.20 + 100.0, 34, Color("#fde68a"))
	_txt(sub, vp.x * 0.5, vp.y * 0.20 + 56.0 + rise, 30, Color(1, 1, 1, 0.85))

	var card := Rect2(vp.x * 0.5 - 210.0, vp.y * 0.28 + rise, 420.0, 470.0)
	_panel(card, Color.WHITE, 40, true)
	_draw_thumb(Rect2(card.position + Vector2(28, 28), card.size - Vector2(56, 56)))

	if mode == "level":
		_pill("next_level", Rect2(vp.x * 0.5 - 250.0, vp.y * 0.28 + 520.0, 500.0, 124.0), "Next level", Color.WHITE, BLUE, 46, "Level %d" % (level + 1))
		_txt("Menu", vp.x * 0.5, vp.y * 0.28 + 700.0, 34, Color.WHITE)
		buttons.append({"id": "to_menu", "rect": Rect2(vp.x * 0.5 - 120.0, vp.y * 0.28 + 660.0, 240.0, 70.0)})
	else:
		var sv: int = _valid_streak()
		_txt("Daily streak: %d" % sv, vp.x * 0.5, vp.y * 0.28 + 548.0, 36, Color.WHITE)
		_pill("to_menu", Rect2(vp.x * 0.5 - 250.0, vp.y * 0.28 + 590.0, 500.0, 124.0), "Back to menu", Color.WHITE, BLUE, 44)


func _draw_lose(vp: Vector2) -> void:
	_gradient(Rect2(Vector2.ZERO, vp), Color("#4b5d85"), Color("#26355a"))
	for i in range(MAX_LIVES):
		_heart(Vector2(vp.x * 0.5 + float(i - 1) * 120.0, vp.y * 0.20), 44.0, Color(1, 1, 1, 0.28))
	_txt("Out of lives", vp.x * 0.5, vp.y * 0.30, 68, Color.WHITE)
	_txt("An arrow with another one in its way", vp.x * 0.5, vp.y * 0.30 + 62.0, 30, Color(1, 1, 1, 0.8))
	_txt("can't leave. Try a different order!", vp.x * 0.5, vp.y * 0.30 + 100.0, 30, Color(1, 1, 1, 0.8))
	var prefix: String = "Level %d" % level if mode == "level" else "Daily"
	var cleared: int = snakes.size() - alive_count
	_chip(Rect2(vp.x * 0.5 - 230.0, vp.y * 0.30 + 140.0, 460.0, 56.0), "%s - %d of %d arrows cleared" % [prefix, cleared, snakes.size()], Color(1, 1, 1, 0.16), Color.WHITE, 26)

	var y: float = vp.y * 0.30 + 250.0
	var ad := Rect2(vp.x * 0.5 - 260.0, y, 520.0, 130.0)
	_pill("ad_heart", ad, "Watch ad: +1 heart", Color.WHITE, INK, 38, "Continue from where you stopped")
	var oy: float = y + 160.0
	var orr := Rect2(vp.x * 0.5 - 260.0, oy, 520.0, 100.0)
	_panel(orr, Color(1, 1, 1, 0.12), 50)
	_txt("Try again from start", vp.x * 0.5, oy + 62.0, 34, Color.WHITE)
	buttons.append({"id": "retry", "rect": orr})
	_txt("Menu", vp.x * 0.5, oy + 170.0, 32, Color(1, 1, 1, 0.85))
	buttons.append({"id": "to_menu", "rect": Rect2(vp.x * 0.5 - 100.0, oy + 126.0, 200.0, 70.0)})


# ------------------------------------------------------------------ save / load

func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	var old_level: int = int(cfg.get_value("game", "level", 1))
	max_level = maxi(1, int(cfg.get_value("game", "max_level", old_level)))
	streak = int(cfg.get_value("game", "streak", 0))
	last_daily = str(cfg.get_value("game", "last_daily", ""))
	sound_on = bool(cfg.get_value("game", "sound_on", true))
	vibrate_on = bool(cfg.get_value("game", "vibrate_on", true))


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "max_level", max_level)
	cfg.set_value("game", "streak", streak)
	cfg.set_value("game", "last_daily", last_daily)
	cfg.set_value("game", "sound_on", sound_on)
	cfg.set_value("game", "vibrate_on", vibrate_on)
	cfg.save(SAVE_PATH)

extends Node2D
## Arrow Escape - tap an arrow to slide it off the board.
## An arrow can only leave if nothing is in front of it. Wrong tap = lose a life.
## Screens: menu, levels (level select), play. Modes: level, daily.

const LevelGen := preload("res://level_gen.gd")

const BG := Color("#0f172a")
const PANEL := Color("#1e293b")
const PANEL_HI := Color("#334155")
const TEXT := Color("#f8fafc")
const MUTED := Color("#94a3b8")
const GOOD := Color("#22c55e")
const BAD := Color("#ef4444")
const ACCENT := Color("#38bdf8")
const PALETTE := [
	Color("#38bdf8"), Color("#f472b6"), Color("#facc15"),
	Color("#4ade80"), Color("#fb923c"), Color("#a78bfa"),
]
const MAX_LIVES := 3
const HINTS_PER_LEVEL := 3
const PER_PAGE := 25
const DAILY_SIZE := 7
const SAVE_PATH := "user://progress.cfg"

# --- saved progress ---
var max_level := 1
var streak := 0
var last_daily := ""
var sound_on := true
var vibrate_on := true

# --- navigation ---
var screen := "menu"      # menu | levels | play
var mode := "level"       # level | daily
var level := 1
var levels_page := 0

# --- current puzzle ---
var grid_n := 4
var arrows: Dictionary = {}      # Vector2i -> direction index
var lives := MAX_LIVES
var hints_left := HINTS_PER_LEVEL
var moves := 0
var state := "play"              # play | win | lose
var flying: Array = []
var shakes: Dictionary = {}
var hint_cell := Vector2i(-1, -1)
var hint_time := 0.0
var overlay_time := 0.0

# --- layout / input ---
var cell_size := 80.0
var board_pos := Vector2.ZERO
var buttons: Array = []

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


# ------------------------------------------------------------------ audio / haptics

func _make_tone(freqs: Array, dur: float, vol: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(rate)
		var seg := mini(int(float(i) / float(n) * float(freqs.size())), freqs.size() - 1)
		var f: float = freqs[seg]
		var env := 1.0 - float(i) / float(n)
		var s := sin(TAU * f * t) * env * vol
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


# ------------------------------------------------------------------ game flow

func _setup(data: Dictionary) -> void:
	grid_n = data["size"]
	arrows = data["arrows"]
	lives = MAX_LIVES
	hints_left = HINTS_PER_LEVEL
	moves = 0
	state = "play"
	flying.clear()
	shakes.clear()
	hint_cell = Vector2i(-1, -1)
	hint_time = 0.0
	overlay_time = 0.0
	screen = "play"


func _start_level(lv: int) -> void:
	mode = "level"
	level = lv
	_setup(LevelGen.generate(lv))


func _start_daily() -> void:
	mode = "daily"
	var d := Time.get_datetime_dict_from_system(false)
	var seed_val: int = int(d["year"]) * 10000 + int(d["month"]) * 100 + int(d["day"])
	_setup(LevelGen.build(seed_val, DAILY_SIZE, 0.7))


func _restart() -> void:
	if mode == "daily":
		_start_daily()
	else:
		_start_level(level)


func _local_unix() -> int:
	return int(Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system(false)))


func _today_str() -> String:
	return Time.get_date_string_from_unix_time(_local_unix())


func _on_win() -> void:
	state = "win"
	overlay_time = -0.5
	_play(snd_win)
	_buzz(80)
	if mode == "level":
		if level >= max_level:
			max_level = level + 1
	else:
		var today := _today_str()
		if last_daily != today:
			var yesterday := Time.get_date_string_from_unix_time(_local_unix() - 86400)
			if last_daily == yesterday:
				streak += 1
			else:
				streak = 1
			last_daily = today
	_save_progress()


func _on_lose() -> void:
	state = "lose"
	overlay_time = -0.3


func _page_count() -> int:
	return maxi(1, ceili(float(max_level) / float(PER_PAGE)))


func _ray_clear(c: Vector2i) -> bool:
	var step: Vector2i = LevelGen.DIRS[arrows[c]]
	var p := c + step
	while p.x >= 0 and p.y >= 0 and p.x < grid_n and p.y < grid_n:
		if arrows.has(p):
			return false
		p += step
	return true


func _show_hint() -> void:
	if hints_left <= 0:
		return
	for c in arrows.keys():
		if _ray_clear(c):
			hint_cell = c
			hint_time = 1.5
			hints_left -= 1
			return


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_tap(get_local_mouse_position())


func _tap(pos: Vector2) -> void:
	if screen == "play" and state != "play":
		if overlay_time > 0.3:
			if state == "win":
				if mode == "level":
					_start_level(level + 1)
				else:
					screen = "menu"
			else:
				_restart()
		return
	for i in range(buttons.size() - 1, -1, -1):
		var b: Dictionary = buttons[i]
		var r: Rect2 = b["rect"]
		if r.has_point(pos):
			_play(snd_click)
			_on_button(String(b["id"]))
			return
	if screen == "play":
		_tap_board(pos)


func _on_button(id: String) -> void:
	match id:
		"play":
			_start_level(max_level)
		"levels":
			levels_page = floori(float(max_level - 1) / float(PER_PAGE))
			screen = "levels"
		"daily":
			_start_daily()
		"sound":
			sound_on = not sound_on
			_save_progress()
		"vibe":
			vibrate_on = not vibrate_on
			_save_progress()
		"back":
			screen = "menu"
		"restart":
			_restart()
		"hint":
			_show_hint()
		"prev":
			levels_page = maxi(0, levels_page - 1)
		"next":
			levels_page = mini(_page_count() - 1, levels_page + 1)
		_:
			if id.begins_with("lv_"):
				_start_level(int(id.substr(3)))


func _tap_board(pos: Vector2) -> void:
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
		_play(snd_ok)
		_buzz(15)
		if arrows.is_empty():
			_on_win()
	else:
		shakes[c] = 0.35
		lives -= 1
		_play(snd_bad)
		_buzz(60)
		if lives <= 0:
			_on_lose()


# ------------------------------------------------------------------ update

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
	if screen == "play" and state != "play":
		overlay_time += delta
	queue_redraw()


# ------------------------------------------------------------------ layout helpers

func _layout(vp: Vector2) -> void:
	var top := 270.0
	var bottom := vp.y - 220.0
	var avail := Vector2(vp.x - 60.0, bottom - top)
	cell_size = minf(minf(avail.x, avail.y) / float(grid_n), 110.0)
	var bs := cell_size * float(grid_n)
	board_pos = Vector2((vp.x - bs) * 0.5, top + (avail.y - bs) * 0.5)


func _cell_center(c: Vector2i) -> Vector2:
	return board_pos + (Vector2(c) + Vector2(0.5, 0.5)) * cell_size


func _arrow_color(c: Vector2i) -> Color:
	return PALETTE[(c.x * 3 + c.y * 5) % PALETTE.size()]


# ------------------------------------------------------------------ drawing

func _txt(text: String, y: float, size: int, col: Color) -> void:
	var vp := get_viewport_rect().size
	draw_string(ThemeDB.fallback_font, Vector2(0.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, vp.x, size, col)


func _panel(r: Rect2, col: Color, radius: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	draw_style_box(sb, r)


func _btn(id: String, r: Rect2, label: String, fill: Color = PANEL, size: int = 36, col: Color = TEXT) -> void:
	_panel(r, fill, 24)
	var ty := r.position.y + r.size.y * 0.5 + float(size) * 0.35
	draw_string(ThemeDB.fallback_font, Vector2(r.position.x, ty), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, size, col)
	buttons.append({"id": id, "rect": r})


func _draw() -> void:
	buttons.clear()
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), BG)
	match screen:
		"menu":
			_draw_menu(vp)
		"levels":
			_draw_levels(vp)
		"play":
			_draw_play(vp)


func _draw_menu(vp: Vector2) -> void:
	var cy := vp.y * 0.14
	for i in range(5):
		var cx := vp.x * 0.5 + float(i - 2) * 110.0
		_draw_arrow(Vector2(cx, cy), i % 4, PALETTE[i % PALETTE.size()], 1.0, 110.0)
	_txt("ARROW ESCAPE", vp.y * 0.27, 80, TEXT)
	_txt("TAP PUZZLE", vp.y * 0.27 + 60.0, 38, MUTED)

	var bw := 540.0
	var bx := (vp.x - bw) * 0.5
	var y := vp.y * 0.38
	_btn("play", Rect2(bx, y, bw, 130.0), "PLAY - LEVEL %d" % max_level, ACCENT, 46, BG)
	_btn("levels", Rect2(bx, y + 160.0, bw, 110.0), "LEVELS", PANEL, 40)
	var daily_label := "DAILY CHALLENGE"
	var daily_fill := PANEL
	if last_daily == _today_str():
		daily_label = "DAILY - DONE TODAY"
		daily_fill = PANEL_HI
	_btn("daily", Rect2(bx, y + 300.0, bw, 110.0), daily_label, daily_fill, 38)
	if streak > 0:
		_txt("Daily streak: %d" % streak, y + 460.0, 34, MUTED)

	var sw := 260.0
	var sy := vp.y - 170.0
	var s_label := "SOUND: ON" if sound_on else "SOUND: OFF"
	var v_label := "VIBRATE: ON" if vibrate_on else "VIBRATE: OFF"
	_btn("sound", Rect2(vp.x * 0.5 - sw - 12.0, sy, sw, 90.0), s_label, PANEL, 30)
	_btn("vibe", Rect2(vp.x * 0.5 + 12.0, sy, sw, 90.0), v_label, PANEL, 30)


func _draw_levels(vp: Vector2) -> void:
	_btn("back", Rect2(30.0, 50.0, 110.0, 90.0), "<", PANEL, 48)
	_txt("LEVELS", 125.0, 70, TEXT)
	var cols := 5
	var gap := 16.0
	var cs := (vp.x - 60.0 - gap * float(cols - 1)) / float(cols)
	var top := 210.0
	for i in range(PER_PAGE):
		var n := levels_page * PER_PAGE + i + 1
		var cx := i % cols
		var row := floori(float(i) / float(cols))
		var r := Rect2(30.0 + float(cx) * (cs + gap), top + float(row) * (cs + gap), cs, cs)
		if n <= max_level:
			if n == max_level:
				_btn("lv_%d" % n, r, str(n), ACCENT, 38, BG)
			else:
				_btn("lv_%d" % n, r, str(n), PANEL_HI, 38, TEXT)
		else:
			_panel(r, PANEL, 20)
			draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.position.y + cs * 0.5 + 12.0), "-", HORIZONTAL_ALIGNMENT_CENTER, cs, 36, MUTED)
	var ny := top + 5.0 * (cs + gap) + 30.0
	if levels_page > 0:
		_btn("prev", Rect2(30.0, ny, 130.0, 90.0), "<", PANEL, 48)
	if levels_page < _page_count() - 1:
		_btn("next", Rect2(vp.x - 160.0, ny, 130.0, 90.0), ">", PANEL, 48)
	_txt("%d / %d" % [levels_page + 1, _page_count()], ny + 62.0, 36, MUTED)


func _draw_play(vp: Vector2) -> void:
	_layout(vp)
	_btn("back", Rect2(30.0, 50.0, 110.0, 90.0), "<", PANEL, 48)
	var title := "LEVEL %d" % level if mode == "level" else "DAILY CHALLENGE"
	_txt(title, 112.0, 60, TEXT)
	_txt("Moves: %d" % moves, 165.0, 32, MUTED)
	for i in range(MAX_LIVES):
		var heart_col := BAD if i < lives else Color(1, 1, 1, 0.15)
		draw_circle(Vector2(vp.x * 0.5 + float(i - 1) * 50.0, 215.0), 16.0, heart_col)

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

	# bottom buttons
	var by := vp.y - 160.0
	_btn("restart", Rect2(vp.x * 0.5 - 275.0, by, 260.0, 90.0), "RESTART", PANEL, 32)
	var hint_fill := PANEL if hints_left > 0 else Color("#151e2e")
	var hint_col := TEXT if hints_left > 0 else MUTED
	_btn("hint", Rect2(vp.x * 0.5 + 15.0, by, 260.0, 90.0), "HINT (%d)" % hints_left, hint_fill, 32, hint_col)

	# win / lose overlay
	if state != "play" and overlay_time > 0.0:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, 0.72))
		var head := "LEVEL COMPLETE!" if state == "win" else "OUT OF LIVES"
		var head_col := GOOD if state == "win" else BAD
		var sub := "Tap to continue" if state == "win" else "Tap to try again"
		_txt(head, vp.y * 0.42, 64, head_col)
		if state == "win" and mode == "daily":
			_txt("Daily streak: %d" % streak, vp.y * 0.42 + 70.0, 40, TEXT)
			sub = "Tap to go to menu"
		_txt(sub, vp.y * 0.42 + 140.0, 38, TEXT)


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


# ------------------------------------------------------------------ save / load

func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	var old_level := int(cfg.get_value("game", "level", 1))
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

extends Node2D

# ─────────────────────────────────────────────────────────────────────────
# Scene pool
# ─────────────────────────────────────────────────────────────────────────
@export_file("*.tscn") var spike_paths_array: Array[String] = []
@export_file("*.tscn") var coin_path: String = ""
@export_file("*.tscn") var bonus_path: String = ""

# ─────────────────────────────────────────────────────────────────────────
# Layout
# ─────────────────────────────────────────────────────────────────────────
@export var vertical_spawners_amount: int = 10

# ─────────────────────────────────────────────────────────────────────────
# Scroll
# ─────────────────────────────────────────────────────────────────────────
@export_group("Spawning")
@export var scroll_speed: float = 150.0
@export var spawn_ahead: float = 80.0

@export_subgroup("Horizontal gap")
## Gap (px) between end of one pattern and start of the next, at default speed.
@export var min_gap: float = 250.0
@export var max_gap: float = 450.0
## Multiplier applied to both gaps at speed_multiplier == max.
## At ratio 1 (max speed) gap becomes [min_gap*X, max_gap*X].
@export var gap_multiplier_at_max_speed: float = 3.0

@export_subgroup("Coin path")
@export var coin_arc_count_min: int = 3
@export var coin_arc_count_max: int = 7
## Horizontal distance between adjacent coins, at default and max speed.
@export var coin_spacing_at_default: float = 50.0
@export var coin_spacing_at_max: float = 150.0
## Arc height in ROWS (spacing between rows in world units), at default and max.
@export var coin_arc_amplitude_rows_at_default: float = 2.0
@export var coin_arc_amplitude_rows_at_max: float = 3.0

@export_subgroup("Combined pattern")
@export var combined_coin_count_min: int = 3
@export var combined_coin_count_max: int = 5
@export var combined_arc_amplitude_rows_at_default: float = 2.5
@export var combined_arc_amplitude_rows_at_max: float = 3.0

# ─────────────────────────────────────────────────────────────────────────
# Weights / chances
# ─────────────────────────────────────────────────────────────────────────
@export_group("Pattern Weights")
@export var weight_rest: float = 1.0
@export var weight_spike_mid: float = 2.0
@export var weight_spike_border: float = 2.0
@export var weight_coin_path: float = 2.0
@export var weight_combined: float = 1.5
@export var bonus_chance: float = 0.04

@export_group("Gravity Push (optional)")
@export var gravity_push_coins: bool = false
@export var gravity_push_bonus: bool = false

# ─────────────────────────────────────────────────────────────────────────
# Debug
# ─────────────────────────────────────────────────────────────────────────
@export_group("Debug")
@export var debug_print: bool = true
@export var debug_markers: bool = true
## If true (or if debug_print is on), prints a one-shot AABB report on start.
@export var run_aabb_report: bool = true

# ─────────────────────────────────────────────────────────────────────────
# Internal
# ─────────────────────────────────────────────────────────────────────────
enum Pattern { REST, SPIKE_MID, SPIKE_BORDER, COIN_PATH, COMBINED, BONUS }

# Pools:
#   _spike_any    – the round spike, spawnable on any row
#   _spike_border – the two top-authored spikes (small + big).
#                   Placed on row 0 or row 9; flipped when on row 9.
var _spike_any:    Array[PackedScene] = []
var _spike_border: Array[PackedScene] = []
var _coin_scene:   PackedScene
var _bonus_scene:  PackedScene

var _row_ys: Array[float] = []
var _next_spawn_x: float = 0.0
var _last_pattern: Pattern = Pattern.REST
var _started: bool = false
var _was_paused: bool = false
var _spawned: Array[Node2D] = []
## Last measured coin size, used to keep arcs inside the borders.
var _coin_size: Vector2 = Vector2(40, 40)

@onready var marker_top:    Node2D = $MarkerTop
@onready var marker_bottom: Node2D = $MarkerBottom


func _ready() -> void:
	call_deferred("_initialize")


func _initialize() -> void:
	_load_scenes()
	_compute_row_ys()
	_begin_spawning()
	if run_aabb_report or debug_print:
		call_deferred("_run_aabb_report")


# ═════════════════════════════════════════════════════════════════════════
# Scene loading
# ═════════════════════════════════════════════════════════════════════════
func _load_scenes() -> void:
	for p in spike_paths_array:
		if p.is_empty():
			continue
		var scene := load(p) as PackedScene
		if scene == null:
			push_warning("[Spawner] Failed to load spike scene: " + p)
			continue

		var probe := scene.instantiate()
		var on_border := false
		if "only_on_border" in probe:
			on_border = bool(probe.get("only_on_border"))
		probe.free()

		# Design rule (per your spec):
		#   only_on_border == true  → top-authored spike, used top & bottom (flipped).
		#   only_on_border == false → round spike, used on any row.
		if on_border:
			_spike_border.append(scene)
		else:
			_spike_any.append(scene)

	if not coin_path.is_empty():
		_coin_scene = load(coin_path) as PackedScene
	if not bonus_path.is_empty():
		_bonus_scene = load(bonus_path) as PackedScene

	if debug_print:
		print("[Spawner] scenes: any=", _spike_any.size(),
			" border=", _spike_border.size(),
			" coin=", _coin_scene != null,
			" bonus=", _bonus_scene != null)


func _compute_row_ys() -> void:
	_row_ys.clear()
	var n := maxi(3, vertical_spawners_amount)
	if marker_top == null or marker_bottom == null:
		push_error("[Spawner] MarkerTop/MarkerBottom missing — using fallback rows")
		for i in n:
			_row_ys.append(lerpf(200.0, 600.0, float(i) / float(n - 1)))
		return
	var top_y := marker_top.global_position.y
	var bot_y := marker_bottom.global_position.y
	if is_equal_approx(top_y, bot_y):
		push_warning("[Spawner] Markers at same Y — spreading rows by 400px")
		bot_y = top_y + 400.0
	for i in n:
		_row_ys.append(lerpf(top_y, bot_y, float(i) / float(n - 1)))
	if debug_print:
		print("[Spawner] rows=", _row_ys,
			" row_spacing=", (_row_ys[1] - _row_ys[0]) if _row_ys.size() > 1 else 0.0)


func _begin_spawning() -> void:
	if _started:
		return
	_next_spawn_x = _camera_right_world() - 20.0
	_started = true
	if debug_print:
		print("[Spawner] started next_x=", _next_spawn_x,
			" speed=", _effective_speed(),
			" cam_left=", _camera_left_world(),
			" cam_right=", _camera_right_world())


# ═════════════════════════════════════════════════════════════════════════
# Main loop
# ═════════════════════════════════════════════════════════════════════════
func _process(delta: float) -> void:
	var paused := _game_paused()
	if paused != _was_paused:
		_was_paused = paused
	if paused or not _started:
		return

	_next_spawn_x -= _effective_speed() * delta

	var cam_right := _camera_right_world()
	var cam_left  := _camera_left_world()

	var guard := 0
	while _next_spawn_x <= cam_right + spawn_ahead and guard < 6:
		_spawn_next()
		guard += 1

	_cleanup_offscreen(cam_left)


func _spawn_next() -> void:
	var pattern := _pick_pattern()
	var start_x := _next_spawn_x
	var width := 0.0
	var height := 0.0
	match pattern:
		Pattern.REST:
			width = randf_range(min_gap, max_gap) * 1.2
		Pattern.SPIKE_MID:
			var r := _spawn_any_spike(start_x)
			width = r.x; height = r.y
		Pattern.SPIKE_BORDER:
			var r := _spawn_border_spike(start_x)
			width = r.x; height = r.y
		Pattern.COIN_PATH:
			var r := _spawn_coin_path(start_x)
			width = r.x; height = r.y
		Pattern.COMBINED:
			var r := _spawn_combined(start_x)
			width = r.x; height = r.y
		Pattern.BONUS:
			var r := _spawn_bonus(start_x)
			width = r.x; height = r.y

	var gap_r := _current_gap_range()
	var gap := randf_range(gap_r.x, gap_r.y)
	_next_spawn_x = start_x + width + gap
	_last_pattern = pattern

	if debug_print:
		print("[Spawner] ", Pattern.keys()[pattern],
			" @ x=", snappedf(start_x, 0.1),
			" w=", snappedf(width, 0.1),
			" h=", snappedf(height, 0.1),
			" gap=", snappedf(gap, 0.1),
			" next=", snappedf(_next_spawn_x, 0.1))


func _pick_pattern() -> Pattern:
	var candidates: Array = [
		[Pattern.REST, weight_rest],
		[Pattern.SPIKE_MID, weight_spike_mid],
		[Pattern.SPIKE_BORDER, weight_spike_border],
		[Pattern.COIN_PATH, weight_coin_path],
		[Pattern.COMBINED, weight_combined],
	]
	var total_other := 0.0
	for c in candidates:
		if float(c[1]) > 0.0:
			total_other += float(c[1])
	var bonus_weight := 0.0
	if bonus_chance > 0.0 and total_other > 0.0:
		bonus_weight = bonus_chance / maxf(0.001, 1.0 - bonus_chance) * total_other
		candidates.append([Pattern.BONUS, bonus_weight])

	var options: Array[Pattern] = []
	var weights: Array[float] = []
	for c in candidates:
		var p: Pattern = c[0]
		var w: float = c[1]
		if w <= 0.0:
			continue
		if p == _last_pattern and (p == Pattern.SPIKE_MID or p == Pattern.SPIKE_BORDER or p == Pattern.COMBINED):
			w *= 0.15
		options.append(p)
		weights.append(w)

	if options.is_empty():
		return Pattern.REST
	var total := 0.0
	for w in weights:
		total += w
	var r := randf() * total
	for i in options.size():
		r -= weights[i]
		if r <= 0.0:
			return options[i]
	return options[options.size() - 1]


# ═════════════════════════════════════════════════════════════════════════
# Pattern spawners — each returns Vector2(width, height) of the pattern
# ═════════════════════════════════════════════════════════════════════════
func _spawn_any_spike(x: float) -> Vector2:
	if _spike_any.is_empty():
		return Vector2.ZERO
	var scene := _pick(_spike_any) as PackedScene
	var row := randi_range(0, _row_ys.size() - 1)
	var inst := _instantiate(scene, Vector2(x, _row_ys[row]))
	if inst == null:
		return Vector2.ZERO
	return _object_size(inst)


func _spawn_border_spike(x: float) -> Vector2:
	if _spike_border.is_empty():
		return Vector2.ZERO

	var use_top := randf() < 0.5
	var scene := _pick(_spike_border) as PackedScene
	var row := 0 if use_top else _row_ys.size() - 1
	var inst := _instantiate(scene, Vector2(x, _row_ys[row]))
	if inst == null:
		return Vector2.ZERO

	# Author rule: both border scenes are top-designed.
	# Flip vertically (scale.y = -1) when placed on the bottom row so
	# the spike points down from row 9 instead of up.
	if not use_top:
		inst.scale.y = -0.5

	return _object_size(inst)


func _spawn_coin_path(x: float) -> Vector2:
	if _coin_scene == null:
		return Vector2.ZERO

	var count := randi_range(coin_arc_count_min, coin_arc_count_max)
	var spacing := _current_coin_spacing()
	var width := spacing * float(maxi(0, count - 1))
	var roll := randf()
	var center_row := _random_mid_row()

	# FIX: arc bends toward the side with more room (away from the nearest
	# border) and its height is limited so the peak coin stays inside.
	var arc := _arc_shape(center_row,
		_current_arc_amplitude(coin_arc_amplitude_rows_at_default, coin_arc_amplitude_rows_at_max))
	var arc_dir := arc.x
	var amplitude := arc.y

	var coin_size := _coin_size
	var top_y := INF
	var bot_y := -INF

	for i in count:
		var t := float(i) / float(maxi(1, count - 1))
		var row_f: float
		if roll < 0.45:
			row_f = float(center_row)
		elif roll < 0.85:
			row_f = float(center_row) + arc_dir * amplitude * sin(t * PI)
		else:
			var end_row := float(_row_ys.size() - 1 - center_row)
			row_f = lerpf(float(center_row), end_row, t)
		var y := _clamp_coin_y(_row_to_y(row_f), coin_size.y)
		coin_size = _spawn_coin(Vector2(x + spacing * i, y))
		top_y = minf(top_y, y - coin_size.y * 0.5)
		bot_y = maxf(bot_y, y + coin_size.y * 0.5)

	var height := bot_y - top_y if top_y != INF else 0.0
	return Vector2(width, height)


func _spawn_combined(x: float) -> Vector2:
	if _spike_any.is_empty():
		return _spawn_coin_path(x)

	var center_row := _random_mid_row()
	var spike_scene := _pick(_spike_any) as PackedScene
	var spike := _instantiate(spike_scene, Vector2(x, _row_ys[center_row]))
	var spike_sz := _object_size(spike) if spike != null else Vector2(60, 60)

	var coin_count := randi_range(combined_coin_count_min, combined_coin_count_max)
	var spacing := _current_coin_spacing()

	# FIX: same border-safe arc logic as the coin path.
	var arc := _arc_shape(center_row,
		_current_arc_amplitude(combined_arc_amplitude_rows_at_default, combined_arc_amplitude_rows_at_max))
	var arc_dir := arc.x
	var arc_h := arc.y

	var coin_size := _coin_size
	var top_y := INF
	var bot_y := -INF

	for i in coin_count:
		var t := float(i) / float(maxi(1, coin_count - 1))
		var row_f := float(center_row) + arc_dir * arc_h * sin(t * PI)
		var x_i := x + (float(i) - (coin_count - 1) * 0.5) * spacing
		var y := _clamp_coin_y(_row_to_y(row_f), coin_size.y)
		coin_size = _spawn_coin(Vector2(x_i, y))
		top_y = minf(top_y, y - coin_size.y * 0.5)
		bot_y = maxf(bot_y, y + coin_size.y * 0.5)

	var coin_h := bot_y - top_y if top_y != INF else 0.0
	var width := maxf(spike_sz.x, spacing * float(coin_count))
	var height := maxf(spike_sz.y, coin_h)
	return Vector2(width, height)


func _spawn_bonus(x: float) -> Vector2:
	if _bonus_scene == null:
		return Vector2.ZERO
	var row := _random_mid_row()
	var inst := _instantiate(_bonus_scene, Vector2(x, _row_ys[row]))
	if inst == null:
		return Vector2.ZERO
	if gravity_push_bonus and "gravity_push_enabled" in inst:
		inst.set("gravity_push_enabled", true)
	return _object_size(inst)


# ═════════════════════════════════════════════════════════════════════════
# Border-safe arc helpers
# ═════════════════════════════════════════════════════════════════════════
## Returns Vector2(direction, amplitude_in_rows).
## direction = -1.0 → arc bulges UP (used when the centre is in the lower half)
## direction = +1.0 → arc bulges DOWN (used when the centre is in the upper half)
## The amplitude is limited so the peak coin (including half its height)
## never goes past row 0 / last row.
func _arc_shape(center_row: int, requested_rows: float) -> Vector2:
	var n := _row_ys.size()
	var last := float(n - 1)
	var margin := _coin_half_height_in_rows()

	var room_up := float(center_row) - margin
	var room_down := (last - float(center_row)) - margin

	var dir := 1.0
	if room_up > room_down:
		dir = -1.0
	elif is_equal_approx(room_up, room_down):
		dir = -1.0 if randf() < 0.5 else 1.0

	var room := room_up if dir < 0.0 else room_down
	var amp := clampf(requested_rows, 0.0, maxf(0.0, room))
	return Vector2(dir, amp)


## Half of the coin height expressed in rows.
func _coin_half_height_in_rows() -> float:
	if _row_ys.size() < 2:
		return 0.0
	var row_spacing := absf(_row_ys[1] - _row_ys[0])
	if row_spacing <= 0.0:
		return 0.0
	return (_coin_size.y * 0.5) / row_spacing


## Final safety net: keeps a coin's half-height inside the top/bottom rows.
func _clamp_coin_y(y: float, coin_height: float) -> float:
	if _row_ys.size() < 2:
		return y
	var top_border := minf(_row_ys[0], _row_ys[_row_ys.size() - 1])
	var bottom_border := maxf(_row_ys[0], _row_ys[_row_ys.size() - 1])
	var half := coin_height * 0.5
	var lo := top_border + half
	var hi := bottom_border - half
	if hi < lo:
		return y
	return clampf(y, lo, hi)


# ═════════════════════════════════════════════════════════════════════════
# Instantiation / helpers
# ═════════════════════════════════════════════════════════════════════════
func _instantiate(scene: PackedScene, pos: Vector2) -> Node2D:
	var inst := scene.instantiate() as Node2D
	if inst == null:
		push_error("[Spawner] scene root is not Node2D for " + scene.resource_path)
		return null

	inst.position = to_local(pos)
	add_child(inst)

	inst.visible = true
	inst.z_index = 100

	if inst.has_method("set_base_y"):
		inst.call("set_base_y", pos.y)
	else:
		inst.set("_base_y", pos.y)

	if "scroll_speed" in inst:
		inst.set("scroll_speed", scroll_speed)
	if "parallax" in inst:
		inst.set("parallax", 1.0)

	if debug_markers:
		_add_debug_marker(inst)

	_spawned.append(inst)
	return inst


func _add_debug_marker(inst: Node2D) -> void:
	var poly := Polygon2D.new()
	poly.polygon = PackedVector2Array([
		Vector2(-24, -24), Vector2(24, -24),
		Vector2(24, 24), Vector2(-24, 24),
	])
	poly.color = Color(1.0, 0.1, 0.9, 0.6)
	poly.z_index = 999
	inst.add_child(poly)


func _spawn_coin(pos: Vector2) -> Vector2:
	if _coin_scene == null:
		return Vector2.ZERO
	var inst := _instantiate(_coin_scene, pos)
	if inst != null and gravity_push_coins and "gravity_push_enabled" in inst:
		inst.set("gravity_push_enabled", true)
	var sz := _object_size(inst)
	_coin_size = sz
	return sz


func _cleanup_offscreen(cam_left: float) -> void:
	var to_remove: Array[int] = []
	for i in _spawned.size():
		var n := _spawned[i]
		if not is_instance_valid(n):
			to_remove.append(i)
			continue
		if n.global_position.x < cam_left - 200.0:
			n.queue_free()
			to_remove.append(i)
	for i in range(to_remove.size() - 1, -1, -1):
		_spawned.remove_at(to_remove[i])


# ═════════════════════════════════════════════════════════════════════════
# Speed-scaled helpers
# ═════════════════════════════════════════════════════════════════════════
## 0.0 at speed_multiplier_default, 1.0 at speed_multiplier_max, clamped.
## Reads BOTH the correct property names (speed_multiplier_*) and the
## legacy names (game_speed_*) so this works with any GameScript.
func _speed_ratio() -> float:
	var b := _speed_bounds()
	if b == Vector2.ZERO:
		return 0.0
	if is_equal_approx(b.x, b.y):
		return 0.0
	return clampf((_speed_mult() - b.x) / (b.y - b.x), 0.0, 1.0)


func _speed_bounds() -> Vector2:
	# Returns (default, max). Vector2.ZERO if unavailable.
	if not is_instance_valid(G):
		return Vector2.ZERO
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return Vector2.ZERO
	var df: Variant = game.get("speed_multiplier_default")
	if not (df is float or df is int):
		df = game.get("game_speed_default")
	var mx: Variant = game.get("speed_multiplier_max")
	if not (mx is float or mx is int):
		mx = game.get("game_speed_max")
	if not ((df is float or df is int) and (mx is float or mx is int)):
		return Vector2.ZERO
	return Vector2(float(df), float(mx))


func _current_gap_range() -> Vector2:
	var mult := lerpf(1.0, gap_multiplier_at_max_speed, _speed_ratio())
	return Vector2(min_gap * mult, max_gap * mult)


func _current_coin_spacing() -> float:
	return lerpf(coin_spacing_at_default, coin_spacing_at_max, _speed_ratio())


func _current_arc_amplitude(default_rows: float, max_rows: float) -> float:
	return lerpf(default_rows, max_rows, _speed_ratio())


# ═════════════════════════════════════════════════════════════════════════
# AABB / utility
# ═════════════════════════════════════════════════════════════════════════
func _object_size(node: Node2D) -> Vector2:
	if node == null:
		return Vector2(60, 60)
	if node.has_method("get_width"):
		return Vector2(float(node.call("get_width")), 40)
	var best := Vector2.ZERO
	for c in node.get_children():
		if not (c is CollisionShape2D) or c.shape == null:
			continue
		var sz := Vector2.ZERO
		if c.shape is RectangleShape2D:
			sz = c.shape.size
		elif c.shape is CircleShape2D:
			sz = Vector2.ONE * c.shape.radius * 2.0
		elif c.shape is CapsuleShape2D:
			sz = Vector2(c.shape.radius * 2.0, c.shape.height)
		best = best.max(sz)
	if best == Vector2.ZERO:
		best = Vector2(40, 40)
	return best


func _row_to_y(row_f: float) -> float:
	var n := _row_ys.size()
	if n == 0:
		return 0.0
	var clamped := clampf(row_f, 0.0, float(n - 1))
	var i := int(floor(clamped))
	if i >= n - 1:
		return _row_ys[n - 1]
	return lerpf(_row_ys[i], _row_ys[i + 1], clamped - float(i))


func _random_mid_row() -> int:
	var n := _row_ys.size()
	if n <= 2:
		return 0
	return randi_range(1, n - 2)


func _pick(arr: Array) -> Variant:
	return arr[randi() % arr.size()]


# ═════════════════════════════════════════════════════════════════════════
# Camera / speed / pause
# ═════════════════════════════════════════════════════════════════════════
func _camera_left_world() -> float:
	var cam := get_viewport().get_camera_2d()
	var vp_w := get_viewport().get_visible_rect().size.x
	if cam != null:
		return cam.global_position.x - (vp_w / cam.zoom.x) * 0.5
	return -vp_w * 0.5


func _camera_right_world() -> float:
	var cam := get_viewport().get_camera_2d()
	var vp_w := get_viewport().get_visible_rect().size.x
	if cam != null:
		return cam.global_position.x + (vp_w / cam.zoom.x) * 0.5
	return vp_w * 0.5


func _effective_speed() -> float:
	return scroll_speed * _speed_mult()


func _speed_mult() -> float:
	if not is_instance_valid(G):
		return 1.0
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return 1.0
	var m: Variant = game.get("speed_multiplier")
	if m is float or m is int:
		return float(m)
	return 1.0


func _game_paused() -> bool:
	if not is_instance_valid(G):
		return false
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return false
	var p: Variant = game.get("paused")
	return p is bool and p


# ═════════════════════════════════════════════════════════════════════════
# AABB report — fires once on start when debug_print or run_aabb_report
# ═════════════════════════════════════════════════════════════════════════
func _run_aabb_report() -> void:
	await get_tree().process_frame
	print("\n================ AABB REPORT ================")

	# Player
	var player: Node2D = null
	if is_instance_valid(G):
		var g: Variant = G.get("game")
		if is_instance_valid(g):
			player = g.get("player")
	if is_instance_valid(player):
		print("[PLAYER]        %s" % _describe_aabb(player))
	else:
		print("[PLAYER]        <not available>")

	# Spike pools
	for entry in [["spike_any", _spike_any], ["spike_border", _spike_border]]:
		var label: String = entry[0]
		var pool: Array = entry[1]
		if pool.is_empty():
			print("[%-14s] <empty>" % label)
			continue
		for i in pool.size():
			var scene: PackedScene = pool[i]
			var inst := scene.instantiate() as Node2D
			if inst == null:
				continue
			inst.visible = false
			add_child(inst)
			await get_tree().process_frame
			print("[%-14s #%d] %-24s %s" % [
				label, i,
				scene.resource_path.get_file(),
				_describe_aabb(inst)])
			inst.queue_free()
			await get_tree().process_frame

	# Coin / bonus
	for pair in [["coin", _coin_scene], ["bonus", _bonus_scene]]:
		var label: String = pair[0]
		var sc: PackedScene = pair[1]
		if sc == null:
			print("[%-14s] <not loaded>" % label)
			continue
		var inst := sc.instantiate() as Node2D
		if inst == null:
			continue
		inst.visible = false
		add_child(inst)
		await get_tree().process_frame
		print("[%-14s]    %-24s %s" % [label, sc.resource_path.get_file(), _describe_aabb(inst)])
		inst.queue_free()
		await get_tree().process_frame

	# Speed table
	print("\n============= SPEED IMPACT ==================")
	print("scroll_speed(base)=%.1f  ratio=%.2f" % [scroll_speed, _speed_ratio()])
	var vp_w := get_viewport().get_visible_rect().size.x
	var bounds := _speed_bounds()
	var speeds: Array[float] = [5.0, 10.0, 15.0, 20.0]
	if bounds != Vector2.ZERO:
		speeds = [bounds.x, lerpf(bounds.x, bounds.y, 0.33), lerpf(bounds.x, bounds.y, 0.66), bounds.y]
	for s in speeds:
		var px_per_s: float = scroll_speed * s
		var screen_cross := vp_w / px_per_s
		var obj_pass_250 := 250.0 / px_per_s
		var gap_mult := lerpf(1.0, gap_multiplier_at_max_speed, _speed_ratio_for_value(s))
		var gap_min := min_gap * gap_mult
		var gap_max := max_gap * gap_mult
		print("speed=%-5.1f  px/s=%-6.0f  screen_cross=%.2fs  250px_pass=%.3fs  gap=%.0f..%.0f" % [
			s, px_per_s, screen_cross, obj_pass_250, gap_min, gap_max])
	print("=============================================\n")


func _speed_ratio_for_value(v: float) -> float:
	var b := _speed_bounds()
	if b == Vector2.ZERO or is_equal_approx(b.x, b.y):
		return 0.0
	return clampf((v - b.x) / (b.y - b.x), 0.0, 1.0)


func _describe_aabb(n: Node2D) -> String:
	var merged := Rect2()
	var have_any := false
	for c in n.get_children():
		var rect := Rect2()
		var found := false
		if c is CollisionShape2D and c.shape != null:
			var cs: CollisionShape2D = c
			var sz := Vector2.ZERO
			var sh = cs.shape
			if sh is RectangleShape2D:   sz = sh.size
			elif sh is CircleShape2D:    sz = Vector2.ONE * sh.radius * 2.0
			elif sh is CapsuleShape2D:   sz = Vector2(sh.radius * 2.0, sh.height)
			rect = Rect2(n.global_position + cs.position - sz * 0.5, sz)
			found = true
		elif c is Sprite2D and c.texture != null:
			var s: Sprite2D = c
			var sz: Vector2 = s.texture.get_size() * s.global_scale
			rect = Rect2(s.global_position - sz * 0.5, sz)
			found = true
		if not found:
			continue
		merged = rect if not have_any else merged.merge(rect)
		have_any = true
	if not have_any:
		return "size=?x?"
	return "size=%.0fx%.0f" % [merged.size.x, merged.size.y]

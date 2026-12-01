extends CanvasLayer

## Target height for scene pieces, relative to viewport height.
## >1.0 bleeds slightly past top/bottom so aspect rounding can't show a gap.
@export var fill_screen_height_ratio: float = 1.05

## Base scroll speed in px/sec. Positive = content scrolls left.
## Multiplied by G.game.speed_multiplier each frame.
@export var scroll_speed: float = 150.0

## Overlap (px) between consecutive pieces so seams can't show.
@export var width_overlap: float = 2.0

## Per Chain: { control, ref_height, items: [{ tr, orig_pos, orig_size }] }
## Order matches tree order — no name checks, no sorting.
var _chains: Array = []
var _static: Array[TextureRect] = []
var _paused: bool = false


func _ready() -> void:
	get_viewport().size_changed.connect(_relayout)
	_classify()
	_relayout()
	# Viewport may not be sized yet on the very first _ready.
	call_deferred("_relayout")


func _classify() -> void:
	_chains.clear()
	_static.clear()

	var has_control: bool = false

	for child in get_children():
		if not (child is Control):
			continue
		has_control = true

		var items: Array = []
		_collect_textures(child, items)

		_chains.append({
			control = child,
			ref_height = maxf(child.size.y, 1.0),
			items = items,
		})

	if has_control:
		# Direct TextureRect children of CanvasLayer (bg_color etc.) stay put.
		for child in get_children():
			if child is TextureRect:
				_static.append(child)
	else:
		# Fallback: no Control nodes at all — treat each direct TextureRect
		# as its own single-piece chain. Preserves layout, still scrolls.
		for child in get_children():
			if child is TextureRect:
				_chains.append({
					control = child,
					ref_height = maxf(child.size.y, 1.0),
					items = [{
						tr = child,
						orig_pos = child.position,
						orig_size = child.size,
					}],
				})


## Recursively collect TextureRects in tree order.
func _collect_textures(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is TextureRect:
			out.append({
				tr = c,
				orig_pos = c.position,
				orig_size = c.size,
			})
		else:
			_collect_textures(c, out)


func _relayout() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size

	# Static layers fill the viewport, never move.
	for tr in _static:
		_reset_anchors(tr)
		tr.position = Vector2.ZERO
		tr.size = vp

	for chain in _chains:
		var control: Control = chain.control

		# Scroll roots fill the viewport so children's local coords
		# equal screen-space pixels.
		_reset_anchors(control)
		control.position = Vector2.ZERO
		control.size = vp

		var ref_h: float = chain.ref_height
		var target_h: float = vp.y * fill_screen_height_ratio
		var s: float = target_h / ref_h

		# Chain pieces left-to-right; Y layout is preserved from the scene.
		var cursor_x: float = 0.0
		for item in chain.items:
			var tr: TextureRect = item.tr
			_reset_anchors(tr)

			var orig_pos: Vector2 = item.orig_pos
			var orig_size: Vector2 = item.orig_size

			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.size = orig_size * s
			tr.position = Vector2(cursor_x, orig_pos.y * s)

			cursor_x += tr.size.x - width_overlap


func _reset_anchors(ctrl: Control) -> void:
	ctrl.anchor_left = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_bottom = 0.0


func _process(delta: float) -> void:
	if _paused or _chains.is_empty():
		return

	var dx: float = scroll_speed * _game_speed_mult() * delta
	if dx == 0.0:
		return

	for chain in _chains:
		var items: Array = chain.items

		for item in items:
			var tr: TextureRect = item.tr
			tr.position.x -= dx

		# Anything fully off the left edge leaps behind the rightmost
		# piece of the SAME chain.
		for item in items:
			var tr: TextureRect = item.tr
			if tr.position.x + tr.size.x <= 0.0:
				var rightmost: float = -INF
				for other_item in items:
					var other: TextureRect = other_item.tr
					if other == tr:
						continue
					rightmost = maxf(rightmost, other.position.x + other.size.x)
				if rightmost != -INF:
					tr.position.x = rightmost - width_overlap


## Live read of G.game.speed_multiplier. Returns 1.0 if anything is missing,
## so this works in the menu / editor / before the game node exists.
func _game_speed_mult() -> float:
	if not is_instance_valid(G):
		return 1.0
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return 1.0
	var m: Variant = game.get("speed_multiplier")
	if m is float or m is int:
		return float(m)
	return 1.0


# ---- Control API ----------------------------------------------------------

func set_scroll_speed(speed: float) -> void:
	scroll_speed = speed


func pause_animation() -> void:
	_paused = true


func resume_animation() -> void:
	_paused = false

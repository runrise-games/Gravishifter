extends Area2D
class_name Interactable

## Interactable Area2D that:
##  - scrolls left at ParallaxBg.scroll_speed (synced with the background)
##  - respects G.game.speed_multiplier
##  - freezes when G.game.paused
##  - optionally gets a gentle, one-way push on G.game.gravity_flipped
@export var only_on_border = false
@export_group("Scroll")
## Matches ParallaxBg.scroll_speed. World scroll speed (px/s) at speed_multiplier = 1.
@export var scroll_speed: float = 150.0
## Depth factor on top of scroll_speed. 1.0 = same as background, 0.0 = static.
@export var parallax: float = 1.0

@export_group("Gravity Flip Push")
## OFF by default. Enable per-instance if you want this object to react to flips.
@export var gravity_push_enabled: bool = false
## Distance (px) added to the object's offset per gravity flip.
@export var push_distance: float = 12.0
## Time (s) the push takes to ease in. Gentle = larger value.
@export var push_duration: float = 0.6

var _base_y: float = 0.0
var _offset_y: float = 0.0
var _push_tween: Tween
var _connected_game: Node = null
var _was_paused: bool = false


func _ready() -> void:
	_base_y = global_position.y
	if gravity_push_enabled:
		_connect_game_signal.call_deferred()

	on_ready()
	
func on_ready():
	pass

func _process(delta: float) -> void:
	if global_position.x <= -2000.0:
		queue_free()
	# Reconnect if the game scene hasn't loaded yet, or has been reloaded.
	if not is_instance_valid(_connected_game):
		_connect_game_signal()

	var paused := _game_paused()
	if paused != _was_paused:
		_was_paused = paused
		if _push_tween and _push_tween.is_valid():
			if paused:
				_push_tween.pause()
			else:
				_push_tween.play()

	if paused:
		return

	# Horizontal scroll, synced with ParallaxBg.
	var dx := scroll_speed * parallax * _speed_mult() * delta
	if not is_zero_approx(dx):
		global_position.x -= dx

	# Apply accumulated Y offset from any past gravity pushes.
	global_position.y = _base_y + _offset_y




# ---- Gravity flip push (gentle, one-way) ------------------------------

func _connect_game_signal() -> void:
	if not gravity_push_enabled:
		return
	if not is_instance_valid(G):
		return
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return
	if not game.has_signal("gravity_flipped"):
		return
	if _connected_game == game:
		return
	if is_instance_valid(_connected_game) \
			and _connected_game.gravity_flipped.is_connected(_on_gravity_flipped):
		_connected_game.gravity_flipped.disconnect(_on_gravity_flipped)
	game.gravity_flipped.connect(_on_gravity_flipped)
	_connected_game = game


func _on_gravity_flipped() -> void:
	if not gravity_push_enabled or _game_paused():
		return
	var dir := _gravity_dir()
	if is_zero_approx(dir):
		return

	# Accumulate target — each flip adds another step in the new direction.
	var target := _offset_y + dir * push_distance

	if _push_tween and _push_tween.is_valid():
		_push_tween.kill()
	_push_tween = create_tween()
	_push_tween.tween_property(self, "_offset_y", target, push_duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# ---- Helpers ----------------------------------------------------------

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


func _gravity_dir() -> float:
	if not is_instance_valid(G):
		return 1.0
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return 1.0
	var g: Variant = game.get("gravity")
	if g is float or g is int:
		return float(g)
	if g is Vector2:
		return signf(g.y) if not is_zero_approx(g.y) else 1.0
	return 1.0


func _game_paused() -> bool:
	if not is_instance_valid(G):
		return false
	var game: Variant = G.get("game")
	if not is_instance_valid(game):
		return false
	var p: Variant = game.get("paused")
	return p is bool and p

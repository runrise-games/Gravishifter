extends CPUParticles2D
class_name DustField

enum Mode {
	FLIP_ONLY,    # Gentle drift; hard yank only when pull() is called.
	ALWAYS_FALL,  # Continuously falls per G.game.gravity.
}

## FLIP_ONLY = menu dust (drift + yank on pull()).
## ALWAYS_FALL = world dust (constant vertical fall per G.game.gravity).
@export var mode: Mode = Mode.ALWAYS_FALL

## Base horizontal scroll speed in px/s (matches ParallaxBg.scroll_speed).
## Multiplied by parallax and G.game.speed_multiplier each frame.
@export var scroll_speed: float = 150.0

## Depth factor on top of scroll_speed. 0.35 = far back, 1.0 = bg-level,
## 1.3+ = foreground. 0.0 disables horizontal scroll entirely.
@export var parallax: float = 1.0

## Vertical acceleration (px/s²). ALWAYS_FALL uses this constantly;
## FLIP_ONLY uses it only while pull() is animating.
@export var fall_accel: float = 2400.0

## Baseline drift (applied when not being pulled / before any fall kicks in).
@export var drift: Vector2 = Vector2(0, 2)

@export_group("Gravity-Flip Impulse")
## Velocity delta (px/s) applied to all live particles when G.game emits
## "gravity_flipped". Direction = the NEW G.game.gravity.
@export var flip_impulse: float = 600.0
## How long (s) the impulse accelerates particles. Δv stays = flip_impulse.
@export var flip_impulse_duration: float = 0.15

var _pull_tween: Tween
var _applied_h_speed: float = NAN
var _was_paused: bool = false
var _connected_game: Node = null

# Impulse state. Driven entirely by _process — no Tween involved.
# _impulse_peak is only read while _impulse_time_left > 0, so it can't
# leak into later frames even if a second flip interrupts an active one.
var _impulse_time_left: float = 0.0
var _impulse_peak: float = 0.0


func _ready() -> void:
	gravity = drift
	_sync()
	_connect_game_signal.call_deferred()


func _process(delta: float) -> void:
	# Reconnect if the game scene hasn't loaded yet, or has been reloaded.
	if not is_instance_valid(_connected_game):
		_connect_game_signal()

	var paused := _game_paused()
	if paused != _was_paused:
		_was_paused = paused
		speed_scale = 0.0 if paused else 1.0
		if _pull_tween and _pull_tween.is_valid():
			if paused:
				_pull_tween.pause()
			else:
				_pull_tween.play()

	if paused:
		return

	# Decay the impulse via a plain timer. When time runs out, the peak is
	# zeroed immediately so `gravity` reverts to pure _gravity_dir * fall_accel.
	var impulse_accel := 0.0
	if _impulse_time_left > 0.0:
		_impulse_time_left = maxf(0.0, _impulse_time_left - delta)
		if _impulse_time_left > 0.0:
			impulse_accel = _impulse_peak
		else:
			_impulse_peak = 0.0

	if mode == Mode.ALWAYS_FALL:
		gravity = Vector2(0, _gravity_dir() * fall_accel + impulse_accel)
	elif not _is_pull_active():
		gravity = drift + Vector2(0, impulse_accel)

	_apply_scroll()


## Flip-style hard yank. No-op in ALWAYS_FALL mode (gravity already handles it).
func pull(dir: float) -> void:
	if mode != Mode.FLIP_ONLY or _game_paused():
		return
	if _pull_tween and _pull_tween.is_valid():
		_pull_tween.kill()
	_pull_tween = create_tween()
	_pull_tween.tween_property(self, "gravity",
			Vector2(0, dir * fall_accel), 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pull_tween.tween_interval(0.48)
	_pull_tween.tween_property(self, "gravity", drift, 0.60) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# ---- Internals ------------------------------------------------------------

func _sync() -> void:
	if mode == Mode.ALWAYS_FALL:
		gravity = Vector2(0, _gravity_dir() * fall_accel)
	_apply_scroll()


func _is_pull_active() -> bool:
	return _pull_tween != null and _pull_tween.is_valid() and _pull_tween.is_running()


func _connect_game_signal() -> void:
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
	if _game_paused():
		return
	var dir := _gravity_dir()
	if is_zero_approx(dir):
		return

	# Δv = peak_accel * duration. Pick peak so Δv == flip_impulse exactly.
	_impulse_peak = (flip_impulse / maxf(flip_impulse_duration, 0.001)) * signf(dir)
	_impulse_time_left = flip_impulse_duration

	# In FLIP_ONLY mode, pull() drives `gravity` too. Kill any in-flight pull
	# so the impulse is actually visible instead of being overwritten next frame.
	if mode == Mode.FLIP_ONLY and _is_pull_active():
		_pull_tween.kill()


func _apply_scroll() -> void:
	var v := scroll_speed * parallax * _speed_mult()
	if is_equal_approx(v, _applied_h_speed):
		return
	_applied_h_speed = v
	if is_zero_approx(v):
		initial_velocity_min = 0.0
		initial_velocity_max = 0.0
		return
	direction = Vector2(-signf(v), 0)
	initial_velocity_min = absf(v)
	initial_velocity_max = absf(v)
	spread = 0.0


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

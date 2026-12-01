extends CharacterBody2D
class_name Player

@onready var animated_sprite = $AnimatedSprite
@onready var raycast_down: RayCast2D = $RayCastDown
@onready var raycast_up: RayCast2D = $RayCastUp

@export_group("Gravity & Jump")
@export var gravity_scale_default: float = 100.0
@export var gravity_scale_max: float = 750.0

## Jump velocity as a percentage of the current gravity acceleration.
## 0.82 means the player jumps upward at 82% of current gravity strength.
@export_range(0.0, 2.0, 0.01) var jump_force_percent_default: float = 0.82
@export_range(0.0, 2.0, 0.01) var jump_force_percent_max: float = 0.30

@export_range(0.0, 1.0, 0.01) var jump_hold_gravity_scale: float = 0.85
@export_range(0.0, 1.0, 0.01) var jump_release_cut: float = 0.75
@export_range(0.0, 0.2, 0.005) var jump_force_variance: float = 0.08

@export_group("Physics")
@export var max_fall_speed_default: float = 1200.0
@export var max_fall_speed_max: float = 2500.0
@export_range(0.0, 1.0, 0.01) var flip_velocity_reduction: float = 0.6

@export_group("Animation")
@export var high_speed: float = 2.0

@export_group("Networking")
@export var reconnect_interval: float = 0.5

@onready var glass_click = $GlassClick
@onready var glass_stab = $GlassStab

@onready var dash1= $MovementAndActionsDash003
@onready var dash2= $MovementAndActionsDash004
@onready var jump = $AirWhooshTinyF


enum State { RUN, JUMP, LAND, FLY }

var _gravity: float = 0.0
var _gravity_dir: float = 1.0
var _connected_game: Node = null
var _reconnect_timer: float = 0.0
var _current_state: State = State.FLY
var _holding_jump: bool = false

var protection: int = 3
var max_protection: int = 3


func hit() -> void:
	if protection > 0:
		protection -= 1
		G.ui.gui.manage_protection_visual(protection, max_protection)
		glass_click.play()
	else:
		kill()


func add_protection(max = false) -> void:
	if max:
		protection = max_protection
	elif protection < max_protection:
		protection += 1
		G.game.ItemCollect.play()
	G.ui.gui.manage_protection_visual(protection, max_protection)


func kill() -> void:
	G.game.reset()
	glass_stab.play()

func _ready() -> void:
	if _game_ready():
		G.game.player = self
		_try_connect_game()


func _input(event: InputEvent) -> void:
	if not _game_ready() or G.game.paused:
		return
	
	if event.is_action_pressed("Shift") and not event.is_echo():
		G.game.flip_global_gravity()


func _physics_process(delta: float) -> void:
	_ensure_game_connection(delta)
	
	if _game_ready():
		var game_gravity: Variant = G.game.get("gravity")
		
		if game_gravity is float or game_gravity is int:
			_gravity = float(game_gravity)
		
		if is_nan(_gravity) or is_inf(_gravity):
			_gravity = 0.0
	
	_gravity_dir = signf(_gravity)
	
	if is_zero_approx(_gravity_dir):
		_gravity_dir = 1.0
	
	up_direction = Vector2(0, -_gravity_dir)
	animated_sprite.flip_v = _gravity_dir < 0.0
	
	var speed_ratio := _get_speed_ratio()
	var active_gravity_scale := lerpf(
		gravity_scale_default,
		gravity_scale_max,
		speed_ratio
	)
	var active_gravity_strength := absf(_gravity) * active_gravity_scale
	var active_jump_percent := lerpf(
		jump_force_percent_default,
		jump_force_percent_max,
		speed_ratio
	)
	var active_jump_force := active_gravity_strength * active_jump_percent
	var active_max_fall_speed := lerpf(
		max_fall_speed_default,
		max_fall_speed_max,
		speed_ratio
	)
	
	if is_on_floor() and Input.is_action_just_pressed("Jump") and _current_state != State.JUMP:
		
		var variance := 1.0 + randf_range(-jump_force_variance, jump_force_variance)
		velocity.y = -_gravity_dir * active_jump_force * variance
		jump.play()
		_current_state = State.JUMP
		_holding_jump = true
	
	if _holding_jump and not Input.is_action_pressed("Jump"):
		_holding_jump = false
		
		if velocity.y * _gravity_dir < 0.0:
			velocity.y *= jump_release_cut
	
	var gravity_multiplier := 1.0
	
	if _holding_jump and velocity.y * _gravity_dir < 0.0:
		gravity_multiplier = jump_hold_gravity_scale
	
	velocity.y += _gravity * active_gravity_scale * gravity_multiplier * delta
	
	if active_max_fall_speed > 0.0:
		velocity.y = clampf(
			velocity.y,
			-active_max_fall_speed,
			active_max_fall_speed
		)
	
	if is_nan(velocity.x) or is_nan(velocity.y) or is_inf(velocity.x) or is_inf(velocity.y):
		velocity = Vector2.ZERO
	
	move_and_slide()
	
	if _holding_jump and (is_on_floor() or velocity.y * _gravity_dir >= 0.0):
		_holding_jump = false
	
	_update_animation_state()


func _update_animation_state() -> void:
	var fall_ray: RayCast2D = raycast_down if _gravity_dir > 0.0 else raycast_up
	var moving_with_gravity := velocity.y * _gravity_dir >= 0.0
	var ray_hits_ground := fall_ray.is_colliding()
	var on_floor := is_on_floor()
	
	match _current_state:
		State.JUMP:
			if not ray_hits_ground:
				_current_state = State.FLY
			elif moving_with_gravity:
				_current_state = State.LAND
		
		State.FLY:
			if on_floor:
				_current_state = State.LAND
			elif ray_hits_ground and moving_with_gravity:
				_current_state = State.LAND
		
		State.LAND:
			if on_floor and not animated_sprite.is_playing():
				_current_state = State.RUN
			elif not ray_hits_ground or not moving_with_gravity:
				_current_state = State.FLY
		
		State.RUN:
			if not on_floor:
				if ray_hits_ground and moving_with_gravity:
					_current_state = State.LAND
				else:
					_current_state = State.FLY
	
	var speed_suffix := "2" if _speed_mult() >= high_speed else ""
	var target_animation := ""
	if _speed_mult() >= high_speed:
		G.main.ovani_set(0.5)
	match _current_state:
		State.RUN:
			target_animation = "RunCycle"
		State.JUMP:
			target_animation = "Jump"
		State.LAND:
			target_animation = "Land"
		State.FLY:
			target_animation = "Fly"
	
	target_animation += speed_suffix
	
	if animated_sprite.animation != target_animation:
		animated_sprite.play(target_animation)


func _get_speed_ratio() -> float:
	if not _game_ready():
		return 0.0
	
	var speed_bounds := _speed_bounds()
	
	if speed_bounds == Vector2.ZERO or is_equal_approx(speed_bounds.x, speed_bounds.y):
		return 0.0
	
	var ratio := (_speed_mult() - speed_bounds.x) / (speed_bounds.y - speed_bounds.x)
	return clampf(ratio, 0.0, 1.0)


func _speed_bounds() -> Vector2:
	if not _game_ready():
		return Vector2.ZERO
	
	var default_speed: Variant = G.game.get("speed_multiplier_default")
	var max_speed: Variant = G.game.get("speed_multiplier_max")
	
	if not (default_speed is float or default_speed is int):
		return Vector2.ZERO
	
	if not (max_speed is float or max_speed is int):
		return Vector2.ZERO
	
	return Vector2(float(default_speed), float(max_speed))


func _game_ready() -> bool:
	return is_instance_valid(G) and is_instance_valid(G.get("game"))


func _ensure_game_connection(delta: float) -> void:
	if is_instance_valid(_connected_game):
		return
	
	_reconnect_timer += delta
	
	if _reconnect_timer >= reconnect_interval:
		_reconnect_timer = 0.0
		_try_connect_game()


func _try_connect_game() -> void:
	if not is_instance_valid(G):
		return
	
	var game: Variant = G.get("game")
	
	if not is_instance_valid(game) or not game.has_signal("gravity_flipped"):
		return
	
	if _connected_game == game:
		return
	
	if is_instance_valid(_connected_game) and _connected_game.gravity_flipped.is_connected(_on_gravity_flipped):
		_connected_game.gravity_flipped.disconnect(_on_gravity_flipped)
	
	game.gravity_flipped.connect(_on_gravity_flipped)
	_connected_game = game


func _on_gravity_flipped() -> void:
	if not _game_ready() or G.game.paused:
		return
	
	velocity.y *= 1.0 - flip_velocity_reduction


func _speed_mult() -> float:
	if not _game_ready():
		return 1.0
	
	var speed: Variant = G.game.get("speed_multiplier")
	
	if speed is float or speed is int:
		return float(speed)
	
	return 1.0


func contact_up() -> void:
	pass


func contact_down() -> void:
	pass

extends Node
const WINDOW_SCALE := 0.7
const MIN_SIZE := Vector2i(960, 540)
const BASE_ASPECT := 16.0 / 9.0

var _last_mode: int = -1   
@onready var best_score = $MenuCanvas/UI/Menu/Content/VBox/BestScore
@onready var ovani_player = $OvaniPlayer
@export var ovani_wind_time: float = 1.5   ## Seconds for a full 0 → 1 change
var _ovani_tween: Tween
func _ready() -> void:
	_last_mode = DisplayServer.window_get_mode()
	_apply_windowed_mode()
	G.main = self
func _process(_delta: float) -> void:
	var current_mode := DisplayServer.window_get_mode()
	if current_mode != _last_mode:
		_last_mode = current_mode
		
		if current_mode == DisplayServer.WINDOW_MODE_WINDOWED:
			_apply_windowed_mode()

func _apply_windowed_mode() -> void:
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var max_w := int(usable.size.x * WINDOW_SCALE)
	var max_h := int(usable.size.y * WINDOW_SCALE)

	var w := max_w
	var h := int(w / BASE_ASPECT)
	if h > max_h:
		h = max_h
		w = int(h * BASE_ASPECT)

	w = max(w, MIN_SIZE.x)
	h = max(h, MIN_SIZE.y)

	var new_size := Vector2i(w, h)
	var pos := usable.position + (usable.size - new_size) / 2

	DisplayServer.window_set_size(new_size)
	DisplayServer.window_set_position(pos)
	
	
func ovani_set(new_state: float) -> void:
	if ovani_player == null:
		return

	var current: float = ovani_player.Intensity
	if is_equal_approx(current, new_state):
		return

	if _ovani_tween and _ovani_tween.is_valid():
		_ovani_tween.kill()

	# Duration scales with distance, so 0 → 0.5 takes half of ovani_wind_time.
	var duration := ovani_wind_time * absf(new_state - current)

	_ovani_tween = create_tween()
	_ovani_tween.set_trans(Tween.TRANS_SINE)
	_ovani_tween.set_ease(Tween.EASE_IN_OUT)
	_ovani_tween.tween_property(ovani_player, "Intensity", new_state, duration)
	

extends Node2D
class_name GameScript

var player: Player
var paused := true

@onready var ovani_player = $OvaniPlayer
@export var coin_toss_min_interval: float = 0.05

var _last_coin_toss_time: float = -999.0
@export var speed_multiplier := 5.0
var speed_multiplier_default := 5.0
var speed_multiplier_max := 12.0

@export var speed_increase_per_second := 0.08

var gravity := 9.8
signal gravity_flipped

var current_score := 0

@onready var background = $Background

@onready var CoinTossA = $CoinsTossA
@onready var CoinTossB = $CoinsTossB
@onready var ItemCollect = $ItemCollectA
@onready var limbo = $LimboCalmLoopF
@onready var whoosh_c = $AirWhooshTinyC
@onready var whoosh_a = $AirWhooshTinyA
var high_score = 0

func _init() -> void:
	G.game = self
	

func _ready() -> void:
	await get_tree().process_frame
	pause()
	
	_load_high_score()
	G.ui.update_score(high_score)
func _load_high_score() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(G.SAVE_PATH)
	if err != OK:
		high_score = 0.0
		return
	high_score = float(cfg.get_value("score", "high_score", 0.0))


func _process(delta: float) -> void:
	if paused:
		return
	
	_increase_speed(delta)


func _increase_speed(delta: float) -> void:
	if speed_multiplier >= speed_multiplier_max:
		return
	
	speed_multiplier = minf(
		speed_multiplier + speed_increase_per_second * delta,
		speed_multiplier_max
	)


func add_score(base_score: float) -> void:
	var speed_ratio := speed_multiplier / speed_multiplier_default
	var final_score := int(round(base_score * speed_ratio))

	current_score += final_score
	G.ui.gui.score.text = str(current_score)

	_play_coin_toss()

func _play_coin_toss() -> void:
	var now := Time.get_ticks_msec() / 1000.0

	if now - _last_coin_toss_time < coin_toss_min_interval:
		return

	_last_coin_toss_time = now

	var coin_toss: Node = CoinTossA if randi() % 2 == 0 else CoinTossB
	coin_toss.play()
func add_bonus() -> void:
	player.add_protection()
	

func flip_global_gravity() -> void:
	gravity = -gravity
	emit_signal("gravity_flipped")
	if gravity> 0:
		whoosh_c.play()
	else:
		whoosh_a.play()
		

func pause() -> void:
	if paused:
		return
	
	paused = true
	_pause_recursive(self, true)
	background.pause_animation()


func unpause() -> void:
	if not paused:
		return
	
	paused = false
	_pause_recursive(self, false)
	_update_ovani()
	background.resume_animation()


func reset() -> void:
	speed_multiplier = speed_multiplier_default
	gravity = 9.8
	if current_score > high_score:
		high_score = current_score
		_save_high_score()
		G.ui.update_score(high_score)
	current_score = 0
	G.ui.gui.score.text = str(current_score)
	speed_multiplier = speed_multiplier_default
	player.add_protection(true)
	pause()
	G.ui.change_state(G.ui.GameState.NOT_IN_GAME)
	for child in $Spawner.get_children(true):
		if child is Interactable:
			child.queue_free()
	player.position.x = -1216.67
	player.position.y = 839.583
	G.main.ovani_set(0.0)
func _save_high_score() -> void:
	var cfg := ConfigFile.new()
	cfg.load(G.SAVE_PATH)  
	cfg.set_value("score", "high_score", high_score)
	cfg.save(G.SAVE_PATH)
	
func _pause_recursive(node: Node, state: bool) -> void:
	for child in node.get_children():
		if child is CanvasLayer:
			continue
		
		child.process_mode = Node.PROCESS_MODE_DISABLED if state else Node.PROCESS_MODE_INHERIT
		_pause_recursive(child, state)


func _update_ovani() -> void:
	pass

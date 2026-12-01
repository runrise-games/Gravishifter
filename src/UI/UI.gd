extends Control
class_name UI

enum GameState {
	NOT_IN_GAME,
	IN_GAME,
	IN_GAME_MENU_OPEN,
}

@export var active_theme: Theme


@onready var menu: GravityMenu = $Menu

@onready var background = $Menu/Background
@onready var panel = $Menu/Panel
@onready var gui = $GUI
@onready var best_score = $Menu/Content/VBox/BestScore

var state = 0

func _init() -> void:
	G.ui = self
func _ready() -> void:
	if menu:
		menu.start_pressed.connect(_on_menu_start)
		menu.quit_pressed.connect(_on_menu_quit)
	change_state(GameState.NOT_IN_GAME)



func _enter_tree() -> void:
	# Apply BEFORE children's _ready() so their theme lookups succeed.
	if active_theme:
		theme = active_theme


func _input(event: InputEvent) -> void:
	if Input.is_action_just_pressed("ui_cancel"):
		match state:
			0:
				pass
			1:
				change_state(GameState.IN_GAME_MENU_OPEN)
			2:
				change_state(GameState.IN_GAME)





func change_state(new_state: GameState) -> void:
	print("new state: " + str(new_state))
	state = new_state
	match new_state:
		GameState.NOT_IN_GAME:
			menu.start_button.grab_focus()
			if is_instance_valid(G.game):
				G.game.pause()
			if menu:
				menu.show()
				
			background.show()
			panel.hide()
			gui.hide()
		GameState.IN_GAME:
			if menu:
				menu.hide()
			if is_instance_valid(G.game):
				G.game.unpause()
			gui.show()
		GameState.IN_GAME_MENU_OPEN:
			menu.start_button.grab_focus()
			if menu:
				menu.show()
			if is_instance_valid(G.game):
				G.game.pause()
			background.hide()
			panel.show()
			gui.show()
func _on_menu_start() -> void:
	change_state(GameState.IN_GAME)

func _on_menu_quit() -> void:
	get_tree().quit()
	
func update_score(new_score):
	if new_score ==null or new_score <=0: 
		best_score.hide()
	else:
		best_score.show()
	best_score.text = "Best Score: " + str(new_score)

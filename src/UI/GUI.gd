extends Control

@onready var bonus1 = $VBoxContainer/Control2/Control3/Bonus1
@onready var bonus2 = $VBoxContainer/Control2/Control4/Bonus2
@onready var bonus3 = $VBoxContainer/Control2/Control5/Bonus3
@onready var score = $VBoxContainer/Control3/Score
func manage_protection_visual(current: int, maximum: int = 3) -> void:
	current = clampi(current, 0, maximum)
	
	bonus1.visible = current >= 1
	bonus2.visible = current >= 2
	bonus3.visible = current >= 3

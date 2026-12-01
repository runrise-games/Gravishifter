extends Interactable




func on_ready():
	$Sprite2D.play("default")


func _on_area_entered(area: Area2D) -> void:
	if area is PlayerCollider:
		G.game.add_score(10)
		set_collision_layer_value(0, false)
		set_collision_mask_value(0, false)
		queue_free()

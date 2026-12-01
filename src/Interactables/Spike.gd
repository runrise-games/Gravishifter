extends Interactable



func _on_area_entered(area: Area2D) -> void:
	if area is PlayerCollider:
		G.game.player.hit()
		set_collision_layer_value(0, false)
		set_collision_mask_value(0, false)
		

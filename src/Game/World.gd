extends Node2D



@export var scroll_speed: float = 150.0   # global units / sec
@export var width_overlap: float = 2.0    #

@export var managed_node_path: NodePath = NodePath("")

var _managed: Node2D
var _chains: Array = []   # Array[Array[Sprite2D]]
var _paused: bool = false


func _ready() -> void:
	_managed = _resolve_managed()
	_classify()
	call_deferred("_arrange_all")


func _resolve_managed() -> Node2D:
	if not managed_node_path.is_empty():
		var n := get_node_or_null(managed_node_path) as Node2D
		if n != null:
			return n
	var s := self as Node2D
	if _looks_like_holder(s):
		return s
	var p := get_parent() as Node2D
	if p != null and _looks_like_holder(p):
		return p
	return p if p != null else s


func _looks_like_holder(n: Node) -> bool:
	if n == null:
		return false
	var groups := 0
	for c in n.get_children():
		if not (c is Node2D) or c is Sprite2D:
			continue
		var sp := 0
		for gc in c.get_children():
			if gc is Sprite2D:
				sp += 1
		if sp >= 2:
			groups += 1
	return groups >= 2


func _classify() -> void:
	_chains.clear()
	if _managed == null:
		return
	for child in _managed.get_children():
		if not (child is Node2D) or child is Sprite2D:
			continue
		var sprites: Array = []
		for c in child.get_children():
			if c is Sprite2D:
				sprites.append(c)
		if sprites.size() >= 2:
			_chains.append(sprites)
	print("[BackgroundScroller] managed=", _managed.name,
		" chains=", _chains.size(),
		" sizes=", _chains.map(func(ch): return ch.size()))




func _sprite_width_global(s: Sprite2D) -> float:
	if s.texture == null:
		return 0.0
	return s.texture.get_size().x * absf(s.global_scale.x)


func _sprite_left_global(s: Sprite2D) -> float:
	var w := _sprite_width_global(s)
	return s.global_position.x - (w * 0.5 if s.centered else 0.0)


func _set_sprite_left_global(s: Sprite2D, x: float) -> void:
	var w := _sprite_width_global(s)
	var gp := s.global_position
	gp.x = x + (w * 0.5 if s.centered else 0.0)
	s.global_position = gp


func _camera_left_world() -> float:
	var cam := get_viewport().get_camera_2d()
	var vp_w := get_viewport().get_visible_rect().size.x
	if cam != null:
		return cam.global_position.x - (vp_w / cam.zoom.x) * 0.5
	return -vp_w * 0.5


func _camera_width_world() -> float:
	var cam := get_viewport().get_camera_2d()
	var vp_w := get_viewport().get_visible_rect().size.x
	if cam != null:
		return vp_w / cam.zoom.x
	return vp_w



func _arrange_all() -> void:
	if _chains.is_empty():
		return
	var cursor := _camera_left_world()

	for chain in _chains:
		var c := cursor
		for sprite in chain:
			if sprite.texture == null:
				continue
			_set_sprite_left_global(sprite, c)
			c += _sprite_width_global(sprite) - width_overlap




func _process(delta: float) -> void:
	if _paused or _chains.is_empty():
		return
	var dx := scroll_speed * _game_speed_mult() * delta
	if dx == 0.0:
		return

	var cam_left := _camera_left_world()
	var cam_w := _camera_width_world()

	for chain in _chains:
		for sprite in chain:
			sprite.global_position.x -= dx

		for sprite in chain:
			if sprite.texture == null:
				continue
			var w := _sprite_width_global(sprite)
			if _sprite_left_global(sprite) + w <= cam_left:
				
				var rightmost := -INF
				for other in chain:
					if other == sprite or other.texture == null:
						continue
					rightmost = maxf(rightmost, _sprite_left_global(other) + _sprite_width_global(other))
				if rightmost != -INF:
					_set_sprite_left_global(sprite, rightmost - width_overlap)
				else:
					_set_sprite_left_global(sprite, cam_left + cam_w + w)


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




func set_scroll_speed(speed: float) -> void:
	scroll_speed = speed


func pause_animation() -> void:
	_paused = true


func resume_animation() -> void:
	_paused = false

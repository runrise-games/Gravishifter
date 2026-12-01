extends Control
class_name GravityMenu

signal start_pressed
signal quit_pressed

var _entry_tween: Tween

@onready var content: Control        = $Content
@onready var vbox: VBoxContainer     = $Content/VBox

@onready var start_button: Button    = $Content/VBox/StartButton
@onready var quit_button: Button     = $Content/VBox/QuitButton
@onready var sfx_slider: HSlider     = $Content/VBox/SFXRow/Slider
@onready var sfx_value: Label        = $Content/VBox/SFXRow/Value
@onready var music_slider: HSlider   = $Content/VBox/MusicRow/Slider
@onready var music_value: Label      = $Content/VBox/MusicRow/Value
@onready var master_slider: HSlider  = $Content/VBox/MasterRow/Slider
@onready var master_value: Label     = $Content/VBox/MasterRow/Value
@onready var flash: ColorRect        = $Flash
@onready var dust: CPUParticles2D    = $Dust

# Palette from the active theme.
@onready var _accent: Color      = get_theme_color("accent", "MenuPalette")
@onready var _flash_color: Color = get_theme_color("flash", "MenuPalette")
@onready var _dust_color: Color  = get_theme_color("dust", "MenuPalette")

const DESIGN_SIZE := Vector2(720, 720)
const DUST_DRIFT := Vector2(0, 2)
const DUST_PULL := 2400.0

const DEFAULT_MASTER_VOLUME := 0.5
const DEFAULT_MUSIC_VOLUME := 0.5
const DEFAULT_SFX_VOLUME := 0.6

const AUDIO_SECTION := "audio"
const MASTER_VOLUME_KEY := "master_volume"
const MUSIC_VOLUME_KEY := "music_volume"
const SFX_VOLUME_KEY := "sfx_volume"

var gravity_dir: float = 1.0
var _home_pos: Vector2 = Vector2.ZERO
var _busy: bool = false
var _dust_tween: Tween
@onready var whoosh_c = $AirWhooshTinyC
@onready var whoosh_a = $AirWhooshTinyA


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	flash.color = Color(_flash_color, 0.0)
	dust.color = _dust_color

	start_button.pressed.connect(func() -> void: start_pressed.emit())
	quit_button.pressed.connect(func() -> void: quit_pressed.emit())

	_load_audio_settings()

	_setup_slider("SFX", sfx_slider, sfx_value)
	_setup_slider("Music", music_slider, music_value)
	_setup_slider("Master", master_slider, master_value)

	resized.connect(_layout)
	vbox.minimum_size_changed.connect(func() -> void: _layout.call_deferred())
	_layout.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	var flip := false

	if InputMap.has_action("Shift") and event.is_action_pressed("Shift"):
		flip = true

	if not flip and event is InputEventKey:
		var k := event as InputEventKey
		flip = k.pressed and not k.echo \
			and (k.keycode == KEY_SHIFT or k.physical_keycode == KEY_SHIFT)

	if flip:
		flip_gravity()
		get_viewport().set_input_as_handled()
		return

	if _action_pressed(event, "jump"):
		jump()
		get_viewport().set_input_as_handled()
		return




func _action_pressed(event: InputEvent, base_name: String) -> bool:
	# Accept both "jump"/"Jump" and "attack"/"Attack" in the InputMap.
	if InputMap.has_action(base_name) and event.is_action_pressed(base_name):
		return true

	var cap := base_name.capitalize()
	if cap != base_name and InputMap.has_action(cap) \
			and event.is_action_pressed(cap):
		return true

	return false


func _layout() -> void:
	if _busy or not is_instance_valid(content):
		return

	var vp := size
	if vp.x < 100.0 or vp.y < 100.0:
		return

	var min_size := vbox.get_combined_minimum_size()
	content.size = min_size

	var s := clampf(
		minf(vp.x / DESIGN_SIZE.x, vp.y / DESIGN_SIZE.y),
		0.5,
		4.0
	)

	content.scale = Vector2(s, s)
	content.pivot_offset = Vector2.ZERO
	_home_pos = (vp - min_size * s) * 0.5
	content.position = _home_pos

	flash.size = vp
	flash.position = Vector2.ZERO
	dust.position = vp * 0.5
	dust.emission_rect_extents = vp * 0.5 + Vector2(100, 100)


func flip_gravity() -> void:
	if _busy or not visible:
		return

	_busy = true

	var g_old := gravity_dir
	var vp := size
	var travel := vp.y + content.size.y * content.scale.y + 100.0

	_pull_dust(g_old)

	var t1 := create_tween()
	t1.tween_property(
		content,
		"position",
		_home_pos + Vector2(0, g_old * travel),
		0.35
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	t1.parallel().tween_property(content, "modulate:a", 0.0, 0.35)

	await t1.finished

	gravity_dir = -g_old
	if visible:
		if gravity_dir> 0:
			whoosh_c.play()
		else:
			whoosh_a.play()
	_flash_screen()

	content.position = _home_pos - Vector2(0, g_old * travel)
	content.modulate.a = 1.0

	var t2 := create_tween()
	t2.tween_property(
		content,
		"position",
		_home_pos,
		0.62
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	await t2.finished

	_shake_content()
	_busy = false

	if is_instance_valid(G.game) and G.game.has_method("flip_gravity"):
		G.game.flip_gravity()


func jump() -> void:
	if _busy or not visible:
		return

	_busy = true

	# Hop against current gravity (so it flips direction after a shift).
	var dir := gravity_dir
	var height := 70.0 * clampf(content.scale.y, 0.75, 2.0)
	var start := _home_pos

	var t := create_tween()
	t.tween_property(
		content,
		"position",
		start + Vector2(0, dir * height),
		0.13
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	t.tween_property(
		content,
		"position",
		start,
		0.17
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	await t.finished

	# Small settling shake on landing.
	var settle := _shake_content(0.35)
	await settle.finished

	_busy = false


func attack() -> void:
	if _busy or not visible:
		return

	_busy = true

	var shake := _shake_content(1.0)
	await shake.finished

	_busy = false


func _shake_content(amp_scale: float = 1.0) -> Tween:
	var original := content.position
	var t := create_tween()

	for i in 6:
		var amp := 12.0 * amp_scale * (1.0 - float(i) / 6.0)

		t.tween_property(
			content,
			"position",
			original + Vector2(
				randf_range(-amp, amp),
				randf_range(-amp, amp)
			),
			0.018
		)

		t.tween_property(content, "position", original, 0.045)

	return t


func _flash_screen() -> void:
	flash.color = Color(_flash_color, 0.0)

	var t := create_tween()
	t.tween_property(flash, "color:a", 0.75, 0.05)
	t.tween_property(flash, "color:a", 0.0, 0.55).set_ease(Tween.EASE_IN)


func _pull_dust(dir: float) -> void:
	if _dust_tween and _dust_tween.is_valid():
		_dust_tween.kill()

	_dust_tween = create_tween()
	_dust_tween.tween_property(
		dust,
		"gravity",
		Vector2(0, dir * DUST_PULL),
		0.12
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	_dust_tween.tween_interval(0.48)

	_dust_tween.tween_property(
		dust,
		"gravity",
		DUST_DRIFT,
		0.60
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _load_audio_settings() -> void:
	var config := ConfigFile.new()
	var error := config.load(G.SAVE_PATH)

	var master_volume := DEFAULT_MASTER_VOLUME
	var music_volume := DEFAULT_MUSIC_VOLUME
	var sfx_volume := DEFAULT_SFX_VOLUME

	if error == OK:
		master_volume = clampf(
			float(config.get_value(
				AUDIO_SECTION,
				MASTER_VOLUME_KEY,
				DEFAULT_MASTER_VOLUME
			)),
			0.0,
			1.0
		)

		music_volume = clampf(
			float(config.get_value(
				AUDIO_SECTION,
				MUSIC_VOLUME_KEY,
				DEFAULT_MUSIC_VOLUME
			)),
			0.0,
			1.0
		)

		sfx_volume = clampf(
			float(config.get_value(
				AUDIO_SECTION,
				SFX_VOLUME_KEY,
				DEFAULT_SFX_VOLUME
			)),
			0.0,
			1.0
		)

	_apply_bus_volume("Master", master_volume)
	_apply_bus_volume("Music", music_volume)
	_apply_bus_volume("SFX", sfx_volume)


func _save_audio_settings() -> void:
	var config := ConfigFile.new()

	# Load first so existing data, including the high score, is preserved.
	config.load(G.SAVE_PATH)

	config.set_value(
		AUDIO_SECTION,
		MASTER_VOLUME_KEY,
		_get_bus_volume("Master")
	)

	config.set_value(
		AUDIO_SECTION,
		MUSIC_VOLUME_KEY,
		_get_bus_volume("Music")
	)

	config.set_value(
		AUDIO_SECTION,
		SFX_VOLUME_KEY,
		_get_bus_volume("SFX")
	)

	config.save(G.SAVE_PATH)


func _get_bus_volume(bus: String) -> float:
	var idx := AudioServer.get_bus_index(bus)

	if idx == -1:
		return 1.0

	return clampf(
		db_to_linear(AudioServer.get_bus_volume_db(idx)),
		0.0,
		1.0
	)


func _apply_bus_volume(bus: String, volume: float) -> void:
	var idx := AudioServer.get_bus_index(bus)

	if idx == -1:
		return

	volume = clampf(volume, 0.0, 1.0)

	AudioServer.set_bus_mute(idx, volume <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.001)))


func _setup_slider(bus: String, slider: HSlider, value_label: Label) -> void:
	var idx := AudioServer.get_bus_index(bus)

	if idx == -1:
		slider.editable = false
		slider.value = 1.0
		slider.modulate = Color(1, 1, 1, 0.3)
	else:
		slider.value = _get_bus_volume(bus)

	value_label.text = "%d%%" % roundi(slider.value * 100.0)
	slider.value_changed.connect(
		_on_volume_changed.bind(slider, value_label, bus)
	)


func _on_volume_changed(
	v: float,
	_slider: HSlider,
	value_label: Label,
	bus: String
) -> void:
	value_label.text = "%d%%" % roundi(v * 100.0)

	_apply_bus_volume(bus, v)
	_save_audio_settings()

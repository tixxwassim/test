extends Control
## Title screen: New Game / Continue / Quit.

func _ready() -> void:
	get_tree().set_quit_on_go_back(true)
	get_tree().paused = false
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(_make_rain())

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)

	var title := Label.new()
	title.text = "LAST STOP"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	box.add_child(title)

	var sub := Label.new()
	sub.text = "The bus stopped coming. The town didn't."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 24)
	sub.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	box.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 20)
	box.add_child(spacer)

	box.add_child(_button("NEW GAME", _on_new))
	var cont := _button("CONTINUE", _on_continue)
	cont.disabled = not GameState.has_save()
	box.add_child(cont)
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		box.add_child(_button("QUIT", func() -> void: get_tree().quit()))

	var help := Label.new()
	help.text = "Touch: left side = move, right side = look. Keyboard: WASD, Shift, Space, E, F, I, Esc."
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 18)
	help.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	box.add_child(help)

	# animation: the whole menu fades in, the title slowly pulses
	box.modulate.a = 0.0
	create_tween().tween_property(box, "modulate:a", 1.0, 1.4)
	var pulse := create_tween().set_loops()
	pulse.tween_property(title, "modulate:a", 0.75, 1.8).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(title, "modulate:a", 1.0, 1.8).set_trans(Tween.TRANS_SINE)
	if Input.get_connected_joypads().size() > 0:
		for c in box.get_children():
			if c is Button and not (c as Button).disabled:
				(c as Button).grab_focus()
				break


func _make_rain() -> CPUParticles2D:
	var vs := get_viewport_rect().size
	var img := Image.create(2, 30, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.7, 0.8, 1.0, 0.35))
	var rain := CPUParticles2D.new()
	rain.position = Vector2(vs.x * 0.5, -40.0)
	rain.amount = 260
	rain.lifetime = 1.2
	rain.preprocess = 1.5
	rain.texture = ImageTexture.create_from_image(img)
	rain.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	rain.emission_rect_extents = Vector2(vs.x * 0.65, 4.0)
	rain.direction = Vector2(0.18, 1.0)
	rain.spread = 2.0
	rain.gravity = Vector2.ZERO
	rain.initial_velocity_min = 900.0
	rain.initial_velocity_max = 1100.0
	rain.particle_flag_align_y = true
	return rain


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 70)
	b.add_theme_font_size_override("font_size", 30)
	b.pressed.connect(cb)
	return b


func _on_new() -> void:
	GameState.new_game()
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _on_continue() -> void:
	if GameState.load_game():
		get_tree().change_scene_to_file("res://scenes/game.tscn")

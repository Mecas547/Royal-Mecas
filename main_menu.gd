extends Control

var current_level: int = 1
var play_btn: Button

func _ready() -> void:
	_load_data()
	_start_global_music()
	_build_ui()

func _start_global_music() -> void:
	var root := get_tree().root
	if root.has_node("GlobalMusicPlayer"):
		return
	var player := AudioStreamPlayer.new()
	player.name = "GlobalMusicPlayer"
	player.volume_db = -4.0
	player.autoplay = true
	if ResourceLoader.exists("res://music.mp3"):
		var stream = load("res://music.mp3")
		if stream is AudioStreamMP3:
			stream.loop = true
		player.stream = stream
		root.add_child.call_deferred(player)

func _load_data() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		current_level = cfg.get_value("progress", "level", 1)
	else:
		current_level = 1
		_save_data()

func _save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", current_level)
	cfg.save("user://save.cfg")

func _build_ui() -> void:
	var vp: Vector2 = get_viewport_rect().size

	if ResourceLoader.exists("res://1.png"):
		var bg := TextureRect.new()
		bg.texture = load("res://1.png")
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.size = vp
		add_child(bg)
	else:
		var bg_col := ColorRect.new()
		bg_col.color = Color("#0f172a")
		bg_col.size = vp
		add_child(bg_col)

	var mute_btn := Button.new()
	mute_btn.size = Vector2(56, 56)
	mute_btn.position = Vector2(vp.x - 76, 24)
	mute_btn.text = "🔇" if AudioServer.is_bus_mute(0) else "🔊"
	mute_btn.add_theme_font_size_override("font_size", 26)
	var m_st := StyleBoxFlat.new()
	m_st.bg_color = Color(0.06, 0.09, 0.16, 0.88)
	m_st.set_corner_radius_all(28)
	m_st.set_border_width_all(3)
	m_st.border_color = Color("#fbbf24")
	mute_btn.add_theme_stylebox_override("normal", m_st)
	mute_btn.pressed.connect(func():
		var next_mute := not AudioServer.is_bus_mute(0)
		AudioServer.set_bus_mute(0, next_mute)
		mute_btn.text = "🔇" if next_mute else "🔊"
	)
	add_child(mute_btn)

	play_btn = Button.new()
	play_btn.text = "▶  УРОВЕНЬ " + str(current_level)
	play_btn.size = Vector2(380, 88)
	play_btn.position = Vector2((vp.x - 380) * 0.5, vp.y - 125)
	play_btn.pivot_offset = play_btn.size * 0.5
	play_btn.add_theme_font_size_override("font_size", 32)
	play_btn.add_theme_color_override("font_color", Color.WHITE)
	play_btn.add_theme_color_override("font_outline_color", Color("#064e3b"))
	play_btn.add_theme_constant_override("outline_size", 6)

	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = Color("#10b981")
	style_normal.set_corner_radius_all(24)
	style_normal.border_width_bottom = 8
	style_normal.border_color = Color("#047857")
	play_btn.add_theme_stylebox_override("normal", style_normal)
	play_btn.add_theme_stylebox_override("hover", style_normal)
	play_btn.pressed.connect(_on_play_pressed)
	add_child(play_btn)

	var tween := create_tween().set_loops()
	tween.tween_property(play_btn, "scale", Vector2(1.04, 1.04), 0.75).set_trans(Tween.TRANS_SINE)
	tween.tween_property(play_btn, "scale", Vector2(1.0, 1.0), 0.75).set_trans(Tween.TRANS_SINE)

func _on_play_pressed() -> void:
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.22)
	await fade.finished
	get_tree().change_scene_to_file("res://node_2d.tscn")

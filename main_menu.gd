extends Control

const MAX_LEVELS := 20
var current_level: int = 1
var prev_level: int = 1
var scroll_container: ScrollContainer
var map_canvas: Control
var play_btn: Button
var hero_marker: Panel
var node_positions := {}

func _ready() -> void:
	_load_data()
	_start_global_music()
	_build_ui()

func _safe_load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			return res
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img := Image.new()
		if img.load(abs_path) == OK:
			return ImageTexture.create_from_image(img)
	return null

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
		current_level = clamp(cfg.get_value("progress", "level", 1), 1, MAX_LEVELS)
		prev_level = clamp(cfg.get_value("progress", "map_shown_level", current_level), 1, MAX_LEVELS)
	else:
		current_level = 1
		prev_level = 1
		_save_data()

func _save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", current_level)
	cfg.set_value("progress", "map_shown_level", current_level)
	cfg.save("user://save.cfg")

func _build_ui() -> void:
	var vp: Vector2 = get_viewport_rect().size
	var tex: Texture2D = _safe_load_tex("res://map_bg.png")
	if tex == null:
		tex = _safe_load_tex("res://1.png")

	var map_height: float = 1920.0
	if tex != null and tex.get_width() > 0:
		var aspect: float = float(tex.get_height()) / float(tex.get_width())
		map_height = max(vp.y * 1.85, vp.x * aspect)

	scroll_container = ScrollContainer.new()
	scroll_container.size = vp
	scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll_container)

	map_canvas = Control.new()
	map_canvas.custom_minimum_size = Vector2(vp.x, map_height)
	map_canvas.size = Vector2(vp.x, map_height)
	scroll_container.add_child(map_canvas)

	# Базовый красивый фон, чтобы экран никогда не был чёрным
	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color("#0f2922")
	fallback_bg.size = map_canvas.size
	map_canvas.add_child(fallback_bg)

	if tex != null:
		var bg := TextureRect.new()
		bg.texture = tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.size = map_canvas.size
		map_canvas.add_child(bg)

	var waypoints := [
		Vector2(0.42, 0.905), Vector2(0.32, 0.865), Vector2(0.28, 0.820), Vector2(0.35, 0.775),
		Vector2(0.50, 0.735), Vector2(0.68, 0.695), Vector2(0.75, 0.650), Vector2(0.66, 0.605),
		Vector2(0.46, 0.565), Vector2(0.29, 0.525), Vector2(0.27, 0.480), Vector2(0.40, 0.440),
		Vector2(0.58, 0.400), Vector2(0.66, 0.355), Vector2(0.58, 0.310), Vector2(0.48, 0.275),
		Vector2(0.45, 0.248), Vector2(0.45, 0.223), Vector2(0.45, 0.199), Vector2(0.45, 0.175)
	]

	for i in range(MAX_LEVELS):
		var lvl: int = i + 1
		var pt: Vector2 = waypoints[i]
		node_positions[lvl] = Vector2(pt.x * vp.x, pt.y * map_height)

	for lvl in range(1, MAX_LEVELS):
		var p1: Vector2 = node_positions[lvl]
		var p2: Vector2 = node_positions[lvl + 1]
		for step in [0.35, 0.65]:
			var dot := Panel.new()
			dot.size = Vector2(12, 12)
			dot.position = p1.lerp(p2, step) - Vector2(6, 6)
			var dst := StyleBoxFlat.new()
			dst.bg_color = Color("#fde047") if lvl < current_level else Color(1.0, 0.96, 0.80, 0.75)
			dst.set_corner_radius_all(6)
			dst.set_border_width_all(2)
			dst.border_color = Color("#b45309")
			dot.add_theme_stylebox_override("panel", dst)
			map_canvas.add_child(dot)

	for lvl in range(1, MAX_LEVELS + 1):
		_create_level_node(lvl, node_positions[lvl])

	_create_hero_marker()

	await get_tree().process_frame
	var focus_y: float = clamp(node_positions[current_level].y - vp.y * 0.58, 0.0, map_height - vp.y)
	scroll_container.scroll_vertical = int(focus_y)
	_animate_hero_progress()

func _create_level_node(lvl: int, center: Vector2) -> void:
	var is_done: bool = lvl < current_level
	var is_curr: bool = lvl == current_level
	var is_boss: bool = (lvl == MAX_LEVELS)
	var sz: float = 76.0 if (is_curr or is_boss) else 58.0

	if is_curr:
		for ring_i in range(2):
			var halo := Panel.new()
			var h_sz: float = 106.0 if ring_i == 0 else 88.0
			halo.size = Vector2(h_sz, h_sz)
			halo.position = center - halo.size * 0.5
			halo.pivot_offset = halo.size * 0.5
			var h_st := StyleBoxFlat.new()
			h_st.bg_color = Color(0.06, 0.85, 0.55, 0.22 if ring_i == 0 else 0.35)
			h_st.set_corner_radius_all(int(h_sz * 0.5))
			h_st.set_border_width_all(3 if ring_i == 0 else 4)
			h_st.border_color = Color("#a7f3d0") if ring_i == 0 else Color("#34d399")
			halo.add_theme_stylebox_override("panel", h_st)
			map_canvas.add_child(halo)

			var tw := create_tween().set_loops()
			var delay: float = ring_i * 0.25
			tw.tween_property(halo, "scale", Vector2(1.25, 1.25), 0.85).set_delay(delay).set_trans(Tween.TRANS_SINE)
			tw.tween_property(halo, "scale", Vector2(0.94, 0.94), 0.85).set_trans(Tween.TRANS_SINE)

	var rim := Panel.new()
	rim.size = Vector2(sz, sz + 6.0)
	rim.position = center - Vector2(sz * 0.5, sz * 0.5 + 2.0)
	var rim_st := StyleBoxFlat.new()
	rim_st.set_corner_radius_all(int(sz * 0.5))
	rim_st.border_width_left = 3
	rim_st.border_width_right = 3
	rim_st.border_width_top = 3
	rim_st.border_width_bottom = 9
	rim_st.shadow_color = Color(0, 0, 0, 0.72)
	rim_st.shadow_size = 9
	rim_st.shadow_offset = Vector2(0, 5)

	if is_curr:
		rim_st.bg_color = Color("#fef08a")
		rim_st.border_color = Color("#b45309")
	elif is_done:
		rim_st.bg_color = Color("#fde047")
		rim_st.border_color = Color("#92400e")
	elif is_boss:
		rim_st.bg_color = Color("#fbbf24")
		rim_st.border_color = Color("#78350f")
	else:
		rim_st.bg_color = Color("#64748b")
		rim_st.border_color = Color("#1e293b")
	rim.add_theme_stylebox_override("panel", rim_st)
	map_canvas.add_child(rim)

	var core_sz: float = sz - 10.0
	var core := Panel.new()
	core.size = Vector2(core_sz, core_sz)
	core.position = Vector2(5, 4)
	core.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var core_st := StyleBoxFlat.new()
	core_st.set_corner_radius_all(int(core_sz * 0.5))
	core_st.border_width_bottom = 4

	if is_curr:
		core_st.bg_color = Color("#059669")
		core_st.border_color = Color("#064e3b")
	elif is_done:
		core_st.bg_color = Color("#f59e0b")
		core_st.border_color = Color("#b45309")
	elif is_boss:
		core_st.bg_color = Color("#dc2626")
		core_st.border_color = Color("#7f1d1d")
	else:
		core_st.bg_color = Color("#0f172a")
		core_st.border_color = Color("#020617")
	core.add_theme_stylebox_override("panel", core_st)
	rim.add_child(core)

	var shine := Panel.new()
	shine.size = Vector2(core_sz * 0.72, core_sz * 0.30)
	shine.position = Vector2(core_sz * 0.14, 3)
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh_st := StyleBoxFlat.new()
	sh_st.bg_color = Color(1, 1, 1, 0.36 if (is_curr or is_done or is_boss) else 0.14)
	sh_st.set_corner_radius_all(int(core_sz * 0.15))
	shine.add_theme_stylebox_override("panel", sh_st)
	core.add_child(shine)

	var lbl := Label.new()
	lbl.size = Vector2(core_sz, core_sz - 3)
	lbl.text = "👑" if (is_boss and not is_done and not is_curr) else (str(lvl) if (is_done or is_curr) else "🔒")
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 26 if (is_curr or is_boss) else 20)
	lbl.add_theme_color_override("font_color", Color.WHITE if (is_done or is_curr or is_boss) else Color("#94a3b8"))
	lbl.add_theme_color_override("font_outline_color", Color("#090d16"))
	lbl.add_theme_constant_override("outline_size", 5)
	core.add_child(lbl)

	if is_done:
		var star := Label.new()
		star.size = Vector2(30, 24)
		star.position = Vector2((sz - 30.0) * 0.5, -13.0)
		star.text = "⭐"
		star.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		star.add_theme_font_size_override("font_size", 15)
		rim.add_child(star)

	if is_done or is_curr:
		var hit_btn := Button.new()
		hit_btn.size = rim.size
		hit_btn.flat = true
		hit_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit_btn.pressed.connect(func():
			current_level = lvl
			_save_data()
			_on_play_pressed()
		)
		rim.add_child(hit_btn)

func _create_hero_marker() -> void:
	hero_marker = Panel.new()
	hero_marker.size = Vector2(60, 60)
	hero_marker.pivot_offset = hero_marker.size * 0.5
	hero_marker.z_index = 10
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#0f172a")
	st.set_corner_radius_all(30)
	st.set_border_width_all(4)
	st.border_color = Color("#fbbf24")
	st.shadow_color = Color(0, 0, 0, 0.65)
	st.shadow_size = 7
	hero_marker.add_theme_stylebox_override("panel", st)
	map_canvas.add_child(hero_marker)

	var clip := Panel.new()
	clip.size = Vector2(50, 50)
	clip.position = Vector2(5, 5)
	clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	var cst := StyleBoxFlat.new()
	cst.bg_color = Color.WHITE
	cst.set_corner_radius_all(25)
	clip.add_theme_stylebox_override("panel", cst)
	hero_marker.add_child(clip)

	var av_tex: Texture2D = _safe_load_tex("res://app_icon.png")
	if av_tex == null:
		av_tex = _safe_load_tex("res://1.png")
	if av_tex != null:
		var icon := TextureRect.new()
		icon.texture = av_tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		icon.size = clip.size
		clip.add_child(icon)

	var start_lvl: int = prev_level if prev_level < current_level else current_level
	hero_marker.position = node_positions[start_lvl] - Vector2(30, 80)

func _animate_hero_progress() -> void:
	if prev_level < current_level:
		var target_pos: Vector2 = node_positions[current_level] - Vector2(30, 80)
		var jump := create_tween()
		jump.tween_property(hero_marker, "position", target_pos, 0.65).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		_save_data()
	var bob := create_tween().set_loops()
	bob.tween_property(hero_marker, "position:y", hero_marker.position.y - 8.0, 0.6).set_trans(Tween.TRANS_SINE)
	bob.tween_property(hero_marker, "position:y", hero_marker.position.y, 0.6).set_trans(Tween.TRANS_SINE)

	var vp: Vector2 = get_viewport_rect().size

	# Золотая плашка с надписью вверху экрана выбора уровней
	var title_banner := Panel.new()
	title_banner.size = Vector2(vp.x - 106, 56)
	title_banner.position = Vector2(18, 24)
	title_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tb_st := StyleBoxFlat.new()
	tb_st.bg_color = Color(0.06, 0.09, 0.16, 0.90)
	tb_st.set_corner_radius_all(20)
	tb_st.set_border_width_all(3)
	tb_st.border_color = Color("#fbbf24")
	tb_st.shadow_color = Color(0, 0, 0, 0.55)
	tb_st.shadow_size = 6
	title_banner.add_theme_stylebox_override("panel", tb_st)
	add_child(title_banner)

	var title_lbl := Label.new()
	title_lbl.size = title_banner.size
	title_lbl.text = "❤️ Игра для своих родных"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 22)
	title_lbl.add_theme_color_override("font_color", Color("#fef08a"))
	title_lbl.add_theme_color_override("font_outline_color", Color("#451a03"))
	title_lbl.add_theme_constant_override("outline_size", 4)
	title_banner.add_child(title_lbl)

	var mute_btn := Button.new()
	mute_btn.size = Vector2(56, 56)
	mute_btn.position = Vector2(vp.x - 74, 24)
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
	play_btn.size = Vector2(360, 86)
	play_btn.position = Vector2((vp.x - 360) * 0.5, vp.y - 115)
	play_btn.pivot_offset = play_btn.size * 0.5
	play_btn.add_theme_font_size_override("font_size", 32)
	play_btn.add_theme_color_override("font_color", Color.WHITE)
	play_btn.add_theme_color_override("font_outline_color", Color("#064e3b"))
	play_btn.add_theme_constant_override("outline_size", 6)

	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = Color("#10b981")
	style_normal.set_corner_radius_all(28)
	style_normal.border_width_bottom = 8
	style_normal.border_color = Color("#047857")
	play_btn.add_theme_stylebox_override("normal", style_normal)
	play_btn.add_theme_stylebox_override("hover", style_normal)
	play_btn.pressed.connect(_on_play_pressed)
	add_child(play_btn)

	var pulse := create_tween().set_loops()
	pulse.tween_property(play_btn, "scale", Vector2(1.05, 1.05), 0.75).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(play_btn, "scale", Vector2(1.0, 1.0), 0.75).set_trans(Tween.TRANS_SINE)

func _on_play_pressed() -> void:
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.22)
	await fade.finished
	get_tree().change_scene_to_file("res://node_2d.tscn")

extends Control

var stars: int = 0
var current_level: int = 1
var upgrade_stage: int = 0

const UPGRADES := [
	{ "name": "Очистить ангар от завалов", "cost": 1, "icon": "🧹", "color": Color("#38bdf8") },
	{ "name": "Запустить плазменный реактор", "cost": 1, "icon": "⚡", "color": Color("#fbbf24") },
	{ "name": "Установить неоновое освещение", "cost": 2, "icon": "💡", "color": Color("#a855f7") },
	{ "name": "Собрать энергощит Меха", "cost": 2, "icon": "🛡️", "color": Color("#10b981") },
	{ "name": "Активировать золотую броню", "cost": 3, "icon": "👑", "color": Color("#f59e0b") }
]

var stars_label: Label
var stage_label: Label
var upgrade_btn: Button
var progress_bar: ProgressBar
var hangar_glow: Panel
var play_btn: Button

func _ready() -> void:
	_load_data()
	_build_ui()
	_refresh_ui()

func _load_data() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		current_level = cfg.get_value("progress", "level", 1)
		stars = cfg.get_value("progress", "stars", 0)
		upgrade_stage = cfg.get_value("progress", "upgrade_stage", 0)
	else:
		current_level = 1
		stars = 0
		upgrade_stage = 0
		_save_data()

func _save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", current_level)
	cfg.set_value("progress", "stars", stars)
	cfg.set_value("progress", "upgrade_stage", upgrade_stage)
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

	hangar_glow = Panel.new()
	hangar_glow.size = Vector2(460, 460)
	hangar_glow.position = Vector2((vp.x - 460) * 0.5, 110)
	hangar_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hangar_glow)

	var top_bar := Panel.new()
	top_bar.size = Vector2(200, 56)
	top_bar.position = Vector2(20, 24)
	var top_st := StyleBoxFlat.new()
	top_st.bg_color = Color(0.06, 0.09, 0.16, 0.88)
	top_st.set_corner_radius_all(28)
	top_st.set_border_width_all(3)
	top_st.border_color = Color("#fbbf24")
	top_bar.add_theme_stylebox_override("panel", top_st)
	add_child(top_bar)

	stars_label = Label.new()
	stars_label.size = top_bar.size
	stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stars_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stars_label.add_theme_font_size_override("font_size", 26)
	stars_label.add_theme_color_override("font_color", Color("#fde047"))
	top_bar.add_child(stars_label)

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

	var meta_card := Panel.new()
	meta_card.size = Vector2(vp.x - 40, 175)
	meta_card.position = Vector2(20, vp.y - 310)
	var card_st := StyleBoxFlat.new()
	card_st.bg_color = Color(0.06, 0.09, 0.16, 0.92)
	card_st.set_corner_radius_all(22)
	card_st.set_border_width_all(3)
	card_st.border_color = Color("#38bdf8")
	meta_card.add_theme_stylebox_override("panel", card_st)
	add_child(meta_card)

	stage_label = Label.new()
	stage_label.size = Vector2(meta_card.size.x - 24, 48)
	stage_label.position = Vector2(12, 10)
	stage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stage_label.add_theme_font_size_override("font_size", 19)
	stage_label.add_theme_color_override("font_color", Color.WHITE)
	meta_card.add_child(stage_label)

	progress_bar = ProgressBar.new()
	progress_bar.size = Vector2(meta_card.size.x - 48, 22)
	progress_bar.position = Vector2(24, 64)
	progress_bar.max_value = UPGRADES.size()
	meta_card.add_child(progress_bar)

	upgrade_btn = Button.new()
	upgrade_btn.size = Vector2(meta_card.size.x - 48, 62)
	upgrade_btn.position = Vector2(24, 98)
	upgrade_btn.add_theme_font_size_override("font_size", 22)
	var upg_st := StyleBoxFlat.new()
	upg_st.bg_color = Color("#f59e0b")
	upg_st.set_corner_radius_all(16)
	upg_st.border_width_bottom = 5
	upg_st.border_color = Color("#b45309")
	upgrade_btn.add_theme_stylebox_override("normal", upg_st)
	upgrade_btn.pressed.connect(_on_upgrade_pressed)
	meta_card.add_child(upgrade_btn)

	play_btn = Button.new()
	play_btn.size = Vector2(380, 86)
	play_btn.position = Vector2((vp.x - 380) * 0.5, vp.y - 112)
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

func _refresh_ui() -> void:
	stars_label.text = "⭐  " + str(stars)
	progress_bar.value = upgrade_stage
	play_btn.text = "▶  УРОВЕНЬ " + str(current_level)

	var glow_st := StyleBoxFlat.new()
	glow_st.set_corner_radius_all(230)
	if upgrade_stage == 0:
		glow_st.bg_color = Color(0, 0, 0, 0.0)
	else:
		var col: Color = UPGRADES[min(upgrade_stage - 1, UPGRADES.size() - 1)].color
		glow_st.bg_color = Color(col.r, col.g, col.b, 0.14 + upgrade_stage * 0.04)
	hangar_glow.add_theme_stylebox_override("panel", glow_st)

	if upgrade_stage >= UPGRADES.size():
		stage_label.text = "🏆 МАСТЕРСКАЯ МЕХА ПОЛНОСТЬЮ ВОССТАНОВЛЕНА!"
		upgrade_btn.text = "ВСЕ УЛУЧШЕНИЯ ОТКРЫТЫ"
		upgrade_btn.disabled = true
	else:
		var item: Dictionary = UPGRADES[upgrade_stage]
		stage_label.text = item.icon + " Задача: " + item.name
		upgrade_btn.text = "УЛУЧШИТЬ ЗА  " + str(item.cost) + " ⭐"
		upgrade_btn.disabled = stars < item.cost

func _on_upgrade_pressed() -> void:
	if upgrade_stage >= UPGRADES.size():
		return
	var cost: int = UPGRADES[upgrade_stage].cost
	if stars >= cost:
		stars -= cost
		upgrade_stage += 1
		_save_data()
		_refresh_ui()

func _on_play_pressed() -> void:
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.22)
	await fade.finished
	get_tree().change_scene_to_file("res://node_2d.tscn")

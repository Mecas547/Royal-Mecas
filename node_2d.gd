extends Node2D

const COLS := 8
const ROWS := 8
const TILE_SIZE := 60
const GAP := 4
const MAX_LEVELS := 20
const COLORS := [
	Color("#ef4444"),
	Color("#3b82f6"),
	Color("#10b981"),
	Color("#f59e0b"),
	Color("#a855f7")
]

enum Booster { NONE, ROCKET_H, ROCKET_V, BOMB, DISCO, DRONE }
enum Tool { NONE, HAMMER, ROW, COL }
enum ObjType { PIECE, CRATE, DUCK, MONKEY }

var grid := []
var board_offset := Vector2.ZERO
var drag_start_pos := Vector2.ZERO
var selected_cell := Vector2i(-1, -1)
var is_busy := false
var game_over := false

var current_level := 1
var moves_left := 22
var obstacles_left := 0
var level_goal_icon := "📦"
var combo_chain := 0

var active_tool: int = Tool.NONE
var tool_counts := { Tool.HAMMER: 3, Tool.ROW: 2, Tool.COL: 2 }
var shuffle_count := 2

var moves_label: Label
var goal_label: Label
var level_label: Label
var tool_hint_label: Label
var tool_buttons := {}
var shuffle_badge: Label
var popup_panel: Panel
var popup_title: Label
var popup_btn: Button
var _alpha_shader: Shader = null

var sfx_player: AudioStreamPlayer
var sfx_playback: AudioStreamGeneratorPlayback

func _ready() -> void:
	randomize()
	_load_progress()
	_setup_audio()
	var total_w: float = COLS * (TILE_SIZE + GAP) - GAP
	var total_h: float = ROWS * (TILE_SIZE + GAP) - GAP
	var vp: Vector2 = get_viewport_rect().size
	board_offset = Vector2((vp.x - total_w) * 0.5, (vp.y - total_h) * 0.5 + 25)

	_setup_ui()
	_start_level()

func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		current_level = clamp(cfg.get_value("progress", "level", 1), 1, MAX_LEVELS)

func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", current_level)
	cfg.save("user://save.cfg")

func _setup_audio() -> void:
	sfx_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.25
	sfx_player.stream = gen
	sfx_player.volume_db = -6.0
	add_child(sfx_player)
	sfx_player.play()
	sfx_playback = sfx_player.get_stream_playback()

func _play_sfx(kind: String, pitch_step: int = 0) -> void:
	if sfx_playback == null:
		return
	var rate: float = 22050.0
	var frames_avail: int = sfx_playback.get_frames_available()
	if frames_avail <= 0:
		return
	var dur: float = 0.14 if kind == "boom" else (0.28 if kind == "win" else 0.09)
	var count: int = min(frames_avail, int(rate * dur))
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		var env: float = (1.0 - t) * (1.0 - t)
		var sample: float = 0.0
		if kind == "swap":
			var freq: float = lerp(320.0, 520.0, t)
			phase += freq / rate
			sample = sin(phase * TAU) * env * 0.35
		elif kind == "match":
			var base_f: float = 440.0 * pow(1.12, min(pitch_step, 8))
			phase += base_f / rate
			sample = (sin(phase * TAU) + 0.3 * sin(phase * TAU * 2.0)) * env * 0.4
		elif kind == "boom":
			var freq: float = lerp(140.0, 38.0, t)
			phase += freq / rate
			var noise: float = randf_range(-1.0, 1.0) * 0.45
			sample = (sin(phase * TAU) * 0.7 + noise) * env * 0.75
		elif kind == "win":
			var note: float = 523.25 if t < 0.33 else (659.25 if t < 0.66 else 783.99)
			phase += note / rate
			sample = sin(phase * TAU) * (1.0 - t * 0.5) * 0.45
		sfx_playback.push_frame(Vector2(sample, sample))

func _shake_screen(strength: float = 8.0) -> void:
	var orig := position
	var tw := create_tween()
	for i in range(5):
		var offset := Vector2(randf_range(-strength, strength), randf_range(-strength, strength))
		tw.tween_property(self, "position", orig + offset, 0.03)
	tw.tween_property(self, "position", orig, 0.03)

func _spawn_burst(pos: Vector2, col: Color, amount: int = 8) -> void:
	for i in range(amount):
		var p := ColorRect.new()
		p.size = Vector2(8, 8)
		p.position = pos + Vector2(TILE_SIZE * 0.5 - 4, TILE_SIZE * 0.5 - 4)
		p.color = col
		p.z_index = 15
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(p)
		var angle: float = randf() * TAU
		var dist: float = randf_range(28.0, 75.0)
		var target: Vector2 = p.position + Vector2(cos(angle), sin(angle)) * dist
		var tw := create_tween().set_parallel(true)
		tw.tween_property(p, "position", target, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "scale", Vector2.ZERO, 0.32)
		tw.tween_property(p, "rotation", randf_range(-4.0, 4.0), 0.32)
		tw.chain().tween_callback(p.queue_free)

func _fx_rocket_fly(cell: Vector2i, horizontal: bool) -> void:
	var start_pos: Vector2 = _cell_to_pos(cell.x, cell.y) + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	var vp: Vector2 = get_viewport_rect().size
	var dirs := [Vector2(-1, 0), Vector2(1, 0)] if horizontal else [Vector2(0, -1), Vector2(0, 1)]
	for d in dirs:
		var beam := Panel.new()
		beam.size = Vector2(54, 14) if horizontal else Vector2(14, 54)
		beam.position = start_pos - beam.size * 0.5
		beam.z_index = 25
		beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := StyleBoxFlat.new()
		st.bg_color = Color("#fde047")
		st.set_corner_radius_all(7)
		st.set_border_width_all(2)
		st.border_color = Color("#ef4444")
		st.shadow_color = Color(0.98, 0.45, 0.08, 0.8)
		st.shadow_size = 8
		beam.add_theme_stylebox_override("panel", st)
		add_child(beam)

		var target: Vector2 = beam.position + d * (vp.x if horizontal else vp.y)
		var tw := create_tween()
		tw.tween_property(beam, "position", target, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(beam.queue_free)

func _fx_bomb_ring(cell: Vector2i) -> void:
	var center: Vector2 = _cell_to_pos(cell.x, cell.y) + Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	var ring := Panel.new()
	ring.size = Vector2(TILE_SIZE, TILE_SIZE)
	ring.position = center - ring.size * 0.5
	ring.pivot_offset = ring.size * 0.5
	ring.z_index = 24
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.98, 0.65, 0.10, 0.28)
	st.set_corner_radius_all(30)
	st.set_border_width_all(5)
	st.border_color = Color("#fde047")
	ring.add_theme_stylebox_override("panel", st)
	add_child(ring)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(3.4, 3.4), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, 0.26)
	tw.chain().tween_callback(ring.queue_free)

func _fx_drone_fly(from_cell: Vector2i, to_cell: Vector2i) -> void:
	var drone_lbl := Label.new()
	drone_lbl.text = "🛸"
	drone_lbl.size = Vector2(54, 54)
	drone_lbl.position = _cell_to_pos(from_cell.x, from_cell.y)
	drone_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	drone_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	drone_lbl.add_theme_font_size_override("font_size", 36)
	drone_lbl.z_index = 30
	drone_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(drone_lbl)

	var target_pos: Vector2 = _cell_to_pos(to_cell.x, to_cell.y)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(drone_lbl, "position", target_pos, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(drone_lbl, "scale", Vector2(1.35, 1.35), 0.14)
	tw.chain().tween_callback(func():
		_spawn_burst(target_pos, Color("#38bdf8"), 10)
		drone_lbl.queue_free()
	)

func _setup_ui() -> void:
	var vp: Vector2 = get_viewport_rect().size
	var bg := ColorRect.new()
	bg.color = Color("#090f1e")
	bg.size = vp
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	if ResourceLoader.exists("res://bg.png"):
		var bg_tex := TextureRect.new()
		bg_tex.texture = load("res://bg.png")
		bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_tex.size = vp
		bg_tex.modulate = Color(0.85, 0.88, 1.0, 0.9)
		bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_tex)
	else:
		var arch := Panel.new()
		arch.size = Vector2(vp.x - 24, vp.y - 24)
		arch.position = Vector2(12, 12)
		arch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var arch_st := StyleBoxFlat.new()
		arch_st.bg_color = Color("#111c33")
		arch_st.set_corner_radius_all(36)
		arch_st.set_border_width_all(3)
		arch_st.border_color = Color("#b45309")
		arch.add_theme_stylebox_override("panel", arch_st)
		add_child(arch)

	var board_w: float = COLS * (TILE_SIZE + GAP) - GAP
	var board_h: float = ROWS * (TILE_SIZE + GAP) - GAP
	var board_frame := Panel.new()
	board_frame.position = board_offset - Vector2(10, 10)
	board_frame.size = Vector2(board_w + 20, board_h + 20)
	board_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color("#cbd5e1")
	frame_style.set_corner_radius_all(16)
	frame_style.set_border_width_all(4)
	frame_style.border_color = Color("#f59e0b")
	frame_style.shadow_color = Color(0, 0, 0, 0.55)
	frame_style.shadow_size = 12
	board_frame.add_theme_stylebox_override("panel", frame_style)
	add_child(board_frame)

	for x in range(COLS):
		for y in range(ROWS):
			var cell_bg := ColorRect.new()
			cell_bg.size = Vector2(TILE_SIZE, TILE_SIZE)
			cell_bg.position = _cell_to_pos(x, y)
			cell_bg.color = Color("#e2e8f0") if (x + y) % 2 == 0 else Color("#d8e1eb")
			cell_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(cell_bg)

	var hud_y: float = board_offset.y - 145
	_create_hud_card(Vector2(18, hud_y), Vector2(155, 118), "ЦЕЛЬ", Color("#3b82f6"))
	goal_label = Label.new()
	goal_label.position = Vector2(18, hud_y + 42)
	goal_label.size = Vector2(155, 68)
	goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	goal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	goal_label.add_theme_font_size_override("font_size", 32)
	goal_label.add_theme_color_override("font_color", Color("#1e293b"))
	add_child(goal_label)

	var medal_outer := Panel.new()
	medal_outer.size = Vector2(138, 138)
	medal_outer.position = Vector2((vp.x - 138) * 0.5, hud_y - 10)
	medal_outer.pivot_offset = medal_outer.size * 0.5
	medal_outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var outer_st := StyleBoxFlat.new()
	outer_st.bg_color = Color("#0f172a")
	outer_st.set_corner_radius_all(69)
	outer_st.set_border_width_all(6)
	outer_st.border_color = Color("#fbbf24")
	outer_st.shadow_color = Color(0.98, 0.75, 0.14, 0.45)
	outer_st.shadow_size = 12
	medal_outer.add_theme_stylebox_override("panel", outer_st)
	add_child(medal_outer)

	var clip_circle := Panel.new()
	clip_circle.size = Vector2(122, 122)
	clip_circle.position = Vector2(8, 8)
	clip_circle.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	clip_circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clip_st := StyleBoxFlat.new()
	clip_st.bg_color = Color.WHITE
	clip_st.set_corner_radius_all(61)
	clip_circle.add_theme_stylebox_override("panel", clip_st)
	medal_outer.add_child(clip_circle)

	var avatar_path: String = "res://app_icon.png" if ResourceLoader.exists("res://app_icon.png") else "res://1.png"
	if ResourceLoader.exists(avatar_path):
		var tex: Texture2D = load(avatar_path)
		var tex_rect := TextureRect.new()
		if avatar_path == "res://app_icon.png":
			tex_rect.texture = tex
		else:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			var side: float = min(float(tex.get_width()), float(tex.get_height())) * 0.62
			var cx: float = (float(tex.get_width()) - side) * 0.5
			var cy: float = (float(tex.get_height()) - side) * 0.36
			atlas.region = Rect2(cx, cy, side, side)
			tex_rect.texture = atlas
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex_rect.size = clip_circle.size
		clip_circle.add_child(tex_rect)

	var glass := Panel.new()
	glass.size = Vector2(90, 34)
	glass.position = Vector2(16, 4)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass_st := StyleBoxFlat.new()
	glass_st.bg_color = Color(1, 1, 1, 0.22)
	glass_st.set_corner_radius_all(17)
	glass.add_theme_stylebox_override("panel", glass_st)
	clip_circle.add_child(glass)

	var lvl_badge := Panel.new()
	lvl_badge.size = Vector2(126, 32)
	lvl_badge.position = Vector2(6, 108)
	lvl_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_st := StyleBoxFlat.new()
	badge_st.bg_color = Color("#b45309")
	badge_st.set_corner_radius_all(14)
	badge_st.set_border_width_all(2)
	badge_st.border_color = Color("#fde047")
	lvl_badge.add_theme_stylebox_override("panel", badge_st)
	medal_outer.add_child(lvl_badge)

	level_label = Label.new()
	level_label.size = lvl_badge.size
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	level_label.add_theme_font_size_override("font_size", 15)
	level_label.add_theme_color_override("font_outline_color", Color("#451a03"))
	level_label.add_theme_constant_override("outline_size", 4)
	lvl_badge.add_child(level_label)

	_create_hud_card(Vector2(vp.x - 173, hud_y), Vector2(155, 118), "ХОДЫ", Color("#10b981"))
	moves_label = Label.new()
	moves_label.position = Vector2(vp.x - 173, hud_y + 40)
	moves_label.size = Vector2(155, 72)
	moves_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	moves_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	moves_label.add_theme_font_size_override("font_size", 44)
	moves_label.add_theme_color_override("font_color", Color("#0f172a"))
	moves_label.add_theme_color_override("font_outline_color", Color("#fbbf24"))
	moves_label.add_theme_constant_override("outline_size", 4)
	add_child(moves_label)

	tool_hint_label = Label.new()
	tool_hint_label.size = Vector2(vp.x, 32)
	tool_hint_label.position = Vector2(0, board_offset.y + board_h + 18)
	tool_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tool_hint_label.add_theme_font_size_override("font_size", 18)
	tool_hint_label.add_theme_color_override("font_color", Color("#fde047"))
	tool_hint_label.visible = false
	add_child(tool_hint_label)

	var bar_y: float = board_offset.y + board_h + 56
	_create_tool_button(Vector2(24, bar_y), "🔨", Tool.HAMMER, tool_counts[Tool.HAMMER])
	_create_tool_button(Vector2(126, bar_y), "↔", Tool.ROW, tool_counts[Tool.ROW])
	_create_tool_button(Vector2(228, bar_y), "↕", Tool.COL, tool_counts[Tool.COL])
	_create_shuffle_button(Vector2(330, bar_y))
	_create_menu_button(Vector2(436, bar_y))

	popup_panel = Panel.new()
	popup_panel.size = Vector2(380, 240)
	popup_panel.position = (vp - popup_panel.size) * 0.5
	popup_panel.z_index = 100
	popup_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	popup_panel.visible = false
	var pop_style := StyleBoxFlat.new()
	pop_style.bg_color = Color("#0f172a")
	pop_style.set_border_width_all(4)
	pop_style.border_color = Color("#fbbf24")
	pop_style.set_corner_radius_all(22)
	popup_panel.add_theme_stylebox_override("panel", pop_style)
	add_child(popup_panel)

	popup_title = Label.new()
	popup_title.size = Vector2(380, 115)
	popup_title.position = Vector2(0, 18)
	popup_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	popup_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	popup_title.add_theme_font_size_override("font_size", 28)
	popup_panel.add_child(popup_title)

	popup_btn = Button.new()
	popup_btn.size = Vector2(280, 60)
	popup_btn.position = Vector2(50, 148)
	popup_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	popup_btn.add_theme_font_size_override("font_size", 22)
	var pbtn_st := StyleBoxFlat.new()
	pbtn_st.bg_color = Color("#10b981")
	pbtn_st.set_corner_radius_all(16)
	pbtn_st.border_width_bottom = 5
	pbtn_st.border_color = Color("#047857")
	popup_btn.add_theme_stylebox_override("normal", pbtn_st)
	popup_btn.add_theme_stylebox_override("hover", pbtn_st)
	popup_btn.pressed.connect(_on_popup_btn_pressed)
	popup_panel.add_child(popup_btn)

func _create_hud_card(pos: Vector2, sz: Vector2, title_text: String, header_col: Color) -> void:
	var card := Panel.new()
	card.position = pos
	card.size = sz
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#fef3c7")
	st.set_corner_radius_all(18)
	st.set_border_width_all(3)
	st.border_color = Color("#f59e0b")
	card.add_theme_stylebox_override("panel", st)
	add_child(card)

	var header := Panel.new()
	header.size = Vector2(sz.x, 36)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h_st := StyleBoxFlat.new()
	h_st.bg_color = header_col
	h_st.corner_radius_top_left = 15
	h_st.corner_radius_top_right = 15
	header.add_theme_stylebox_override("panel", h_st)
	card.add_child(header)

	var lbl := Label.new()
	lbl.size = header.size
	lbl.text = title_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_outline_color", Color("#0f172a"))
	lbl.add_theme_constant_override("outline_size", 4)
	header.add_child(lbl)

func _make_tool_sprite(col: int, row: int) -> TextureRect:
	var tex: Texture2D = load("res://tools.png")
	var cell_w: float = float(tex.get_width()) * 0.5
	var cell_h: float = float(tex.get_height()) * 0.5
	var pad_x: float = cell_w * 0.13
	var pad_y: float = cell_h * 0.13
	var tex_rect := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(col * cell_w + pad_x, row * cell_h + pad_y, cell_w - pad_x * 2.0, cell_h - pad_y * 2.0)
	tex_rect.texture = atlas
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.size = Vector2(72, 72)
	tex_rect.position = Vector2(5, 4)
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.material = _get_black_key_material()
	return tex_rect

func _create_tool_button(pos: Vector2, icon_text: String, tool_id: int, count: int) -> void:
	var btn := Button.new()
	btn.position = pos
	btn.size = Vector2(82, 86)
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#1e293b")
	st.set_corner_radius_all(41)
	st.border_width_left = 4
	st.border_width_right = 4
	st.border_width_top = 4
	st.border_width_bottom = 8
	st.border_color = Color("#f59e0b")
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 5
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.pressed.connect(func(): _select_tool(tool_id))
	add_child(btn)

	if ResourceLoader.exists("res://tools.png"):
		var col: int = 0 if tool_id == Tool.HAMMER or tool_id == Tool.COL else 1
		var row: int = 0 if tool_id == Tool.HAMMER or tool_id == Tool.ROW else 1
		btn.add_child(_make_tool_sprite(col, row))
	else:
		btn.text = icon_text
		btn.add_theme_font_size_override("font_size", 36)

	var badge := Label.new()
	badge.size = Vector2(30, 30)
	badge.position = Vector2(54, 54)
	badge.text = str(count)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 16)
	var b_st := StyleBoxFlat.new()
	b_st.bg_color = Color("#ef4444")
	b_st.set_corner_radius_all(15)
	b_st.set_border_width_all(2)
	b_st.border_color = Color.WHITE
	badge.add_theme_stylebox_override("normal", b_st)
	btn.add_child(badge)

	tool_buttons[tool_id] = { "btn": btn, "badge": badge }

func _create_shuffle_button(pos: Vector2) -> void:
	var btn := Button.new()
	btn.position = pos
	btn.size = Vector2(82, 86)
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#1e293b")
	st.set_corner_radius_all(41)
	st.border_width_left = 4
	st.border_width_right = 4
	st.border_width_top = 4
	st.border_width_bottom = 8
	st.border_color = Color("#f59e0b")
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 5
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.pressed.connect(_use_shuffle)
	add_child(btn)

	if ResourceLoader.exists("res://tools.png"):
		btn.add_child(_make_tool_sprite(1, 1))
	else:
		btn.text = "🔀"
		btn.add_theme_font_size_override("font_size", 36)

	shuffle_badge = Label.new()
	shuffle_badge.size = Vector2(30, 30)
	shuffle_badge.position = Vector2(54, 54)
	shuffle_badge.text = str(shuffle_count)
	shuffle_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shuffle_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	shuffle_badge.add_theme_font_size_override("font_size", 16)
	var b_st := StyleBoxFlat.new()
	b_st.bg_color = Color("#ef4444")
	b_st.set_corner_radius_all(15)
	b_st.set_border_width_all(2)
	b_st.border_color = Color.WHITE
	shuffle_badge.add_theme_stylebox_override("normal", b_st)
	btn.add_child(shuffle_badge)

func _create_menu_button(pos: Vector2) -> void:
	var btn := Button.new()
	btn.position = pos
	btn.size = Vector2(82, 86)
	btn.text = "⚙️"
	btn.add_theme_font_size_override("font_size", 38)
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#2563eb")
	st.set_corner_radius_all(41)
	st.border_width_left = 4
	st.border_width_right = 4
	st.border_width_top = 4
	st.border_width_bottom = 8
	st.border_color = Color("#fbbf24")
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 5
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.pressed.connect(func():
		if ResourceLoader.exists("res://main_menu.tscn"):
			get_tree().change_scene_to_file("res://main_menu.tscn")
		else:
			_start_level()
	)
	add_child(btn)


func _start_level() -> void:
	for x in range(grid.size()):
		for y in range(grid[x].size()):
			if grid[x][y] != null:
				grid[x][y].node.queue_free()

	obstacles_left = 0
	combo_chain = 0
	game_over = false
	is_busy = false
	active_tool = Tool.NONE
	tool_hint_label.visible = false
	popup_panel.visible = false

	var base_moves: int = 20 + int(current_level / 3)
	moves_left = clamp(base_moves + randi_range(-2, 4), 18, 35)

	var mode: int = current_level if current_level <= 4 else (randi() % 4 + 1)
	if mode == 1:
		level_goal_icon = "📦"
	elif mode == 2:
		level_goal_icon = "🧊"
	elif mode == 3:
		level_goal_icon = "🦆"
	else:
		level_goal_icon = "🐵"

	grid.resize(COLS)
	for x in range(COLS):
		grid[x] = []
		grid[x].resize(ROWS)

	var all_cells: Array[Vector2i] = []
	for x in range(COLS):
		for y in range(ROWS):
			all_cells.append(Vector2i(x, y))
	all_cells.shuffle()

	var target_count: int = clamp(5 + int(current_level * 0.6), 5, 16)
	var placed: int = 0

	for cell in all_cells:
		if placed >= target_count:
			break
		if level_goal_icon == "🦆":
			if cell.y <= 2:
				grid[cell.x][cell.y] = _create_duck(cell.x, cell.y)
				obstacles_left += 1
				placed += 1
		elif level_goal_icon == "🐵":
			if cell.x >= 1 and cell.x <= 6 and cell.y >= 1 and cell.y <= 6:
				grid[cell.x][cell.y] = _create_monkey(cell.x, cell.y)
				obstacles_left += 1
				placed += 1
		elif level_goal_icon == "🧊":
			if cell.y >= 1:
				grid[cell.x][cell.y] = _create_piece(cell.x, cell.y, _pick_safe_color(cell.x, cell.y), Booster.NONE, -3, true)
				obstacles_left += 1
				placed += 1
		else:
			if cell.y >= 1:
				var hp: int = 2 if (current_level >= 5 and randf() < 0.35) else 1
				grid[cell.x][cell.y] = _create_crate(cell.x, cell.y, hp)
				obstacles_left += hp
				placed += 1

	if current_level >= 6 and level_goal_icon != "📦":
		var extra_crates: int = 0
		for cell in all_cells:
			if extra_crates >= 3:
				break
			if grid[cell.x][cell.y] == null and cell.y >= 2 and cell.y <= 6:
				grid[cell.x][cell.y] = _create_crate(cell.x, cell.y, 1)
				extra_crates += 1

	for x in range(COLS):
		for y in range(ROWS):
			if grid[x][y] == null:
				grid[x][y] = _create_piece(x, y, _pick_safe_color(x, y), Booster.NONE, -3, false)

	_update_hud()

func _update_hud() -> void:
	moves_label.text = str(moves_left)
	goal_label.text = level_goal_icon + " " + str(obstacles_left)
	level_label.text = "УРОВЕНЬ " + str(current_level) + "/" + str(MAX_LEVELS)

func _pick_safe_color(x: int, y: int) -> int:
	var candidates := range(COLORS.size())
	candidates.shuffle()
	for c in candidates:
		if x >= 2 and _is_color(x - 1, y, c) and _is_color(x - 2, y, c):
			continue
		if y >= 2 and _is_color(x, y - 1, c) and _is_color(x, y - 2, c):
			continue
		return c
	return 0

func _is_color(x: int, y: int, c: int) -> bool:
	var p = grid[x][y]
	return p != null and p.obj_type == ObjType.PIECE and p.color_idx == c

func _cell_to_pos(x: int, y: int) -> Vector2:
	return board_offset + Vector2(x * (TILE_SIZE + GAP), y * (TILE_SIZE + GAP))

func _pos_to_cell(pos: Vector2) -> Vector2i:
	var local: Vector2 = pos - board_offset
	var cx: int = int(floor(local.x / (TILE_SIZE + GAP)))
	var cy: int = int(floor(local.y / (TILE_SIZE + GAP)))
	if cx >= 0 and cx < COLS and cy >= 0 and cy < ROWS:
		return Vector2i(cx, cy)
	return Vector2i(-1, -1)


func _get_black_key_material() -> ShaderMaterial:
	if _alpha_shader == null:
		_alpha_shader = Shader.new()
		_alpha_shader.code = """
		shader_type canvas_item;
		void fragment() {
			vec4 col = texture(TEXTURE, UV);
			float brightness = max(col.r, max(col.g, col.b));
			float alpha = smoothstep(0.06, 0.18, brightness);
			COLOR = vec4(col.rgb, col.a * alpha);
		}
		"""
	var mat := ShaderMaterial.new()
	mat.shader = _alpha_shader
	return mat

func _make_icon_from_atlas(region: Rect2, sz: Vector2, rot_deg: float = 0.0) -> TextureRect:
	var tex_rect := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = load("res://icons.png")
	atlas.region = region
	tex_rect.texture = atlas
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.size = sz
	tex_rect.pivot_offset = sz * 0.5
	tex_rect.rotation_degrees = rot_deg
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.material = _get_black_key_material()
	return tex_rect

func _create_duck(x: int, y: int) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := Panel.new()
	bg.size = node.size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#fef08a")
	st.set_corner_radius_all(30)
	st.set_border_width_all(3)
	st.border_color = Color("#eab308")
	bg.add_theme_stylebox_override("panel", st)
	node.add_child(bg)

	var lbl := Label.new()
	lbl.size = node.size
	lbl.text = "🦆"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 36)
	node.add_child(lbl)

	add_child(node)
	return { "node": node, "obj_type": ObjType.DUCK, "hp": 1, "color_idx": -1, "booster": Booster.NONE, "ice": false }

func _create_monkey(x: int, y: int) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := Panel.new()
	bg.name = "Bg"
	bg.size = node.size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#7c2d12")
	st.set_corner_radius_all(18)
	st.set_border_width_all(3)
	st.border_color = Color("#fb923c")
	bg.add_theme_stylebox_override("panel", st)
	node.add_child(bg)

	var lbl := Label.new()
	lbl.size = node.size
	lbl.text = "🐵"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 34)
	node.add_child(lbl)

	var hp_lbl := Label.new()
	hp_lbl.name = "HpBadge"
	hp_lbl.size = Vector2(24, 24)
	hp_lbl.position = Vector2(TILE_SIZE - 24, TILE_SIZE - 24)
	hp_lbl.text = "2"
	hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hp_lbl.add_theme_font_size_override("font_size", 15)
	hp_lbl.add_theme_color_override("font_color", Color("#fde047"))
	hp_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	hp_lbl.add_theme_constant_override("outline_size", 4)
	node.add_child(hp_lbl)

	add_child(node)
	return { "node": node, "obj_type": ObjType.MONKEY, "hp": 2, "color_idx": -1, "booster": Booster.NONE, "ice": false }

func _create_crate(x: int, y: int, hp: int = 1) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if ResourceLoader.exists("res://icons.png"):
		var tex: Texture2D = load("res://icons.png")
		var w: float = float(tex.get_width()) * 0.5
		var h: float = float(tex.get_height()) / 3.0
		var icon: TextureRect = _make_icon_from_atlas(Rect2(w, h * 2.0, w, h), Vector2(TILE_SIZE, TILE_SIZE))
		icon.name = "CrateSprite"
		node.add_child(icon)

	var lbl := Label.new()
	lbl.name = "HpBadge"
	lbl.size = Vector2(24, 24)
	lbl.position = Vector2(TILE_SIZE - 24, TILE_SIZE - 24)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 4)
	node.add_child(lbl)

	add_child(node)
	var data := { "node": node, "obj_type": ObjType.CRATE, "hp": hp, "color_idx": -1, "booster": Booster.NONE, "ice": false }
	_refresh_crate_visual(data)
	return data

func _refresh_crate_visual(data: Dictionary) -> void:
	var badge: Label = data.node.get_node("HpBadge")
	if data.node.has_node("CrateSprite"):
		var sprite: TextureRect = data.node.get_node("CrateSprite")
		if data.hp >= 2:
			sprite.modulate = Color(0.65, 0.80, 1.0)
			badge.text = "2"
		else:
			sprite.modulate = Color.WHITE
			badge.text = ""


func _create_piece(x: int, y: int, color_idx: int, booster: int = Booster.NONE, spawn_y_offset: int = 0, iced: bool = false) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y + spawn_y_offset)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if booster == Booster.NONE:
		var style := StyleBoxFlat.new()
		var base_col: Color = COLORS[color_idx]
		style.bg_color = base_col
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 6
		style.border_color = base_col.darkened(0.38)
		style.set_corner_radius_all(16)
		style.shadow_color = Color(0, 0, 0, 0.30)
		style.shadow_size = 3
		style.shadow_offset = Vector2(0, 2)

		var panel := Panel.new()
		panel.size = node.size
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel", style)
		node.add_child(panel)

		var shine := Panel.new()
		shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shine.position = Vector2(7, 4)
		shine.size = Vector2(TILE_SIZE - 14, 15)
		var shine_style := StyleBoxFlat.new()
		shine_style.bg_color = Color(1, 1, 1, 0.38)
		shine_style.set_corner_radius_all(9)
		shine.add_theme_stylebox_override("panel", shine_style)
		node.add_child(shine)
	elif booster == Booster.DRONE:
		var d_panel := Panel.new()
		d_panel.size = node.size
		d_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var d_st := StyleBoxFlat.new()
		d_st.bg_color = Color("#0284c7")
		d_st.set_corner_radius_all(30)
		d_st.set_border_width_all(3)
		d_st.border_color = Color("#fde047")
		d_panel.add_theme_stylebox_override("panel", d_st)
		node.add_child(d_panel)

		var d_lbl := Label.new()
		d_lbl.size = node.size
		d_lbl.text = "🛸"
		d_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		d_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		d_lbl.add_theme_font_size_override("font_size", 34)
		node.add_child(d_lbl)
	elif ResourceLoader.exists("res://icons.png"):
		var tex: Texture2D = load("res://icons.png")
		var w: float = float(tex.get_width()) * 0.5
		var h: float = float(tex.get_height()) / 3.0
		var icon: TextureRect
		match booster:
			Booster.ROCKET_H:
				icon = _make_icon_from_atlas(Rect2(0, h, w, h), Vector2(TILE_SIZE, TILE_SIZE), 45.0)
			Booster.ROCKET_V:
				icon = _make_icon_from_atlas(Rect2(0, h, w, h), Vector2(TILE_SIZE, TILE_SIZE), -45.0)
			Booster.BOMB:
				icon = _make_icon_from_atlas(Rect2(w, h, w, h), Vector2(TILE_SIZE, TILE_SIZE), 0.0)
			Booster.DISCO:
				icon = _make_icon_from_atlas(Rect2(0, h * 2.0, w, h), Vector2(TILE_SIZE, TILE_SIZE), 0.0)
		node.add_child(icon)

	if iced:
		var ice_box := Panel.new()
		ice_box.name = "IceOverlay"
		ice_box.size = node.size
		ice_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ice_st := StyleBoxFlat.new()
		ice_st.bg_color = Color(0.55, 0.90, 1.0, 0.48)
		ice_st.set_corner_radius_all(16)
		ice_st.set_border_width_all(3)
		ice_st.border_color = Color("#e0f2fe")
		ice_box.add_theme_stylebox_override("panel", ice_st)
		node.add_child(ice_box)

		var ice_lbl := Label.new()
		ice_lbl.name = "IceIcon"
		ice_lbl.size = node.size
		ice_lbl.text = "🧊"
		ice_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ice_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		ice_lbl.add_theme_font_size_override("font_size", 20)
		node.add_child(ice_lbl)

	add_child(node)
	var target: Vector2 = _cell_to_pos(x, y)
	if spawn_y_offset != 0:
		var tw := create_tween()
		tw.tween_property(node, "position", target, 0.30).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

	return { "node": node, "obj_type": ObjType.PIECE, "hp": 1, "color_idx": color_idx, "booster": booster, "ice": iced }

func _select_tool(tool_id: int) -> void:
	if is_busy or game_over or tool_counts[tool_id] <= 0:
		return
	if active_tool == tool_id:
		active_tool = Tool.NONE
		tool_hint_label.visible = false
	else:
		active_tool = tool_id
		tool_hint_label.visible = true
		match tool_id:
			Tool.HAMMER: tool_hint_label.text = "🔨 Нажми на любую клетку на поле"
			Tool.ROW: tool_hint_label.text = "↔ Выбери ряд для лазерного залпа"
			Tool.COL: tool_hint_label.text = "↕ Выбери столбец для лазерного залпа"

func _use_shuffle() -> void:
	if is_busy or game_over or shuffle_count <= 0:
		return
	is_busy = true
	_play_sfx("swap")
	shuffle_count -= 1
	shuffle_badge.text = str(shuffle_count)
	var pieces := []
	var coords := []
	for x in range(COLS):
		for y in range(ROWS):
			var p = grid[x][y]
			if p != null and p.obj_type == ObjType.PIECE and not p.ice:
				pieces.append(p)
				coords.append(Vector2i(x, y))
	pieces.shuffle()
	var tw := create_tween().set_parallel(true)
	for i in range(coords.size()):
		var c: Vector2i = coords[i]
		grid[c.x][c.y] = pieces[i]
		tw.tween_property(pieces[i].node, "position", _cell_to_pos(c.x, c.y), 0.25)
	await tw.finished
	var matches := _find_matches()
	if not matches.is_empty():
		await _process_matches(matches, Vector2i(-1, -1))
	is_busy = false

func _input(event: InputEvent) -> void:
	if is_busy or game_over:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var cell: Vector2i = _pos_to_cell(event.position)
			if active_tool != Tool.NONE and cell != Vector2i(-1, -1):
				_apply_active_tool(cell)
				return
			drag_start_pos = event.position
			selected_cell = cell
		else:
			if selected_cell != Vector2i(-1, -1):
				var tapped: Vector2i = selected_cell
				selected_cell = Vector2i(-1, -1)
				var p = grid[tapped.x][tapped.y]
				if p != null and p.obj_type == ObjType.PIECE and not p.ice and p.booster != Booster.NONE:
					_activate_tapped_booster(tapped)
	elif event is InputEventMouseMotion and selected_cell != Vector2i(-1, -1):
		var delta: Vector2 = event.position - drag_start_pos
		if delta.length() > TILE_SIZE * 0.35:
			var dir := Vector2i.ZERO
			if abs(delta.x) > abs(delta.y):
				dir.x = 1 if delta.x > 0 else -1
			else:
				dir.y = 1 if delta.y > 0 else -1
			var from_cell: Vector2i = selected_cell
			var target: Vector2i = from_cell + dir
			selected_cell = Vector2i(-1, -1)
			if target.x >= 0 and target.x < COLS and target.y >= 0 and target.y < ROWS:
				_try_swap(from_cell, target)

func _apply_active_tool(cell: Vector2i) -> void:
	is_busy = true
	combo_chain = 0
	var used_tool: int = active_tool
	active_tool = Tool.NONE
	tool_hint_label.visible = false
	tool_counts[used_tool] -= 1
	tool_buttons[used_tool].badge.text = str(tool_counts[used_tool])

	var to_clear := {}
	if used_tool == Tool.HAMMER:
		to_clear[cell] = true
	elif used_tool == Tool.ROW:
		_fx_rocket_fly(cell, true)
		for rx in range(COLS):
			to_clear[Vector2i(rx, cell.y)] = true
	elif used_tool == Tool.COL:
		_fx_rocket_fly(cell, false)
		for ry in range(ROWS):
			to_clear[Vector2i(cell.x, ry)] = true

	_play_sfx("boom")
	_shake_screen(7.0)
	await _clear_cells_with_chain(to_clear, [], true)
	await _collapse_and_refill()
	var matches := _find_matches()
	if not matches.is_empty():
		await _process_matches(matches, cell)
	_check_end_game()
	is_busy = false

func _activate_tapped_booster(pos: Vector2i) -> void:
	is_busy = true
	combo_chain = 0
	moves_left -= 1
	_update_hud()
	_play_sfx("boom")
	_shake_screen(8.0)
	await _clear_cells_with_chain({ pos: true }, [])
	await _collapse_and_refill()
	var next_matches := _find_matches()
	if not next_matches.is_empty():
		await _process_matches(next_matches, pos)
	_check_end_game()
	is_busy = false

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	var pa = grid[a.x][a.y]
	var pb = grid[b.x][b.y]
	if pa == null or pb == null:
		return
	if pa.obj_type == ObjType.CRATE or pb.obj_type == ObjType.CRATE:
		return
	if pa.obj_type == ObjType.MONKEY or pb.obj_type == ObjType.MONKEY:
		return
	if pa.ice or pb.ice:
		return

	is_busy = true
	combo_chain = 0
	_play_sfx("swap")
	await _animate_swap(a, b)

	if pa.obj_type == ObjType.PIECE and pb.obj_type == ObjType.PIECE and pa.booster != Booster.NONE and pb.booster != Booster.NONE:
		moves_left -= 1
		_update_hud()
		_play_sfx("boom")
		_shake_screen(12.0)
		await _trigger_booster_combo(a, b, pa.booster, pb.booster)
		await _collapse_and_refill()
		var next_matches := _find_matches()
		if not next_matches.is_empty():
			await _process_matches(next_matches, b)
		_check_end_game()
		is_busy = false
		return

	if (pa.obj_type == ObjType.PIECE and pa.booster == Booster.DISCO) or (pb.obj_type == ObjType.PIECE and pb.booster == Booster.DISCO):
		moves_left -= 1
		_update_hud()
		_play_sfx("boom")
		_shake_screen(9.0)
		_fx_bomb_ring(b)
		var target_color: int = pb.color_idx if pa.booster == Booster.DISCO else pa.color_idx
		if target_color < 0:
			target_color = randi() % COLORS.size()
		var initial_clear := { a: true, b: true }
		for x in range(COLS):
			for y in range(ROWS):
				if _is_color(x, y, target_color):
					initial_clear[Vector2i(x, y)] = true
		await _clear_cells_with_chain(initial_clear, [])
		await _collapse_and_refill()
		var next_matches := _find_matches()
		if not next_matches.is_empty():
			await _process_matches(next_matches, b)
		_check_end_game()
		is_busy = false
		return

	var matches := _find_matches()
	if matches.is_empty():
		_play_sfx("swap")
		await _animate_swap(a, b)
		is_busy = false
	else:
		moves_left -= 1
		_update_hud()
		await _process_matches(matches, b)
		_check_end_game()
		is_busy = false

func _trigger_booster_combo(a: Vector2i, b: Vector2i, type_a: int, type_b: int) -> void:
	var to_clear := { a: true, b: true }
	var is_a_rocket: bool = (type_a == Booster.ROCKET_H or type_a == Booster.ROCKET_V)
	var is_b_rocket: bool = (type_b == Booster.ROCKET_H or type_b == Booster.ROCKET_V)

	if type_a == Booster.DISCO and type_b == Booster.DISCO:
		_fx_bomb_ring(b)
		for x in range(COLS):
			for y in range(ROWS):
				to_clear[Vector2i(x, y)] = true
	elif type_a == Booster.DISCO or type_b == Booster.DISCO:
		var other_type: int = type_b if type_a == Booster.DISCO else type_a
		var target_color: int = _get_most_common_color()
		for x in range(COLS):
			for y in range(ROWS):
				if _is_color(x, y, target_color):
					var p = grid[x][y]
					p.booster = Booster.BOMB if other_type == Booster.BOMB else (Booster.ROCKET_H if randi() % 2 == 0 else Booster.ROCKET_V)
					to_clear[Vector2i(x, y)] = true
	elif type_a == Booster.DRONE or type_b == Booster.DRONE:
		var other_type: int = type_b if type_a == Booster.DRONE else type_a
		var hits: int = 3 if other_type == Booster.DRONE else 1
		for h in range(hits):
			var target_c: Vector2i = _pick_smart_target(to_clear)
			_fx_drone_fly(b, target_c)
			to_clear[target_c] = true
			if other_type == Booster.BOMB:
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var nb := Vector2i(target_c.x + dx, target_c.y + dy)
						if nb.x >= 0 and nb.x < COLS and nb.y >= 0 and nb.y < ROWS:
							to_clear[nb] = true
			elif other_type == Booster.ROCKET_H or other_type == Booster.ROCKET_V:
				_fx_rocket_fly(target_c, randi() % 2 == 0)
				for rx in range(COLS):
					to_clear[Vector2i(rx, target_c.y)] = true
	elif (is_a_rocket and type_b == Booster.BOMB) or (type_a == Booster.BOMB and is_b_rocket):
		for offset in range(-1, 2):
			if b.y + offset >= 0 and b.y + offset < ROWS:
				_fx_rocket_fly(Vector2i(b.x, b.y + offset), true)
			if b.x + offset >= 0 and b.x + offset < COLS:
				_fx_rocket_fly(Vector2i(b.x + offset, b.y), false)
			for rx in range(COLS):
				if b.y + offset >= 0 and b.y + offset < ROWS:
					to_clear[Vector2i(rx, b.y + offset)] = true
			for ry in range(ROWS):
				if b.x + offset >= 0 and b.x + offset < COLS:
					to_clear[Vector2i(b.x + offset, ry)] = true
	elif type_a == Booster.BOMB and type_b == Booster.BOMB:
		_fx_bomb_ring(b)
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				var c2 := Vector2i(b.x + dx, b.y + dy)
				if c2.x >= 0 and c2.x < COLS and c2.y >= 0 and c2.y < ROWS:
					to_clear[c2] = true
	elif is_a_rocket and is_b_rocket:
		_fx_rocket_fly(b, true)
		_fx_rocket_fly(b, false)
		for rx in range(COLS):
			to_clear[Vector2i(rx, b.y)] = true
		for ry in range(ROWS):
			to_clear[Vector2i(b.x, ry)] = true

	grid[a.x][a.y].booster = Booster.NONE
	grid[b.x][b.y].booster = Booster.NONE
	await _clear_cells_with_chain(to_clear, [])

func _pick_smart_target(exclude: Dictionary = {}) -> Vector2i:
	var priority := []
	var fallback := []
	for x in range(COLS):
		for y in range(ROWS):
			var c := Vector2i(x, y)
			if exclude.has(c):
				continue
			var p = grid[x][y]
			if p == null:
				continue
			if p.obj_type == ObjType.CRATE or p.obj_type == ObjType.MONKEY or p.ice:
				priority.append(c)
			elif p.obj_type == ObjType.DUCK and y + 1 < ROWS:
				priority.append(Vector2i(x, y + 1))
			elif p.obj_type == ObjType.PIECE:
				fallback.append(c)
	if not priority.is_empty():
		return priority[randi() % priority.size()]
	if not fallback.is_empty():
		return fallback[randi() % fallback.size()]
	return Vector2i(randi() % COLS, randi() % ROWS)

func _get_most_common_color() -> int:
	var counts := [0, 0, 0, 0, 0]
	for x in range(COLS):
		for y in range(ROWS):
			var p = grid[x][y]
			if p != null and p.obj_type == ObjType.PIECE and p.color_idx >= 0:
				counts[p.color_idx] += 1
	var best_c: int = 0
	for i in range(1, counts.size()):
		if counts[i] > counts[best_c]:
			best_c = i
	return best_c

func _animate_swap(a: Vector2i, b: Vector2i) -> void:
	var pa = grid[a.x][a.y]
	var pb = grid[b.x][b.y]
	grid[a.x][a.y] = pb
	grid[b.x][b.y] = pa
	var tw := create_tween().set_parallel(true)
	tw.tween_property(pa.node, "position", _cell_to_pos(b.x, b.y), 0.15)
	tw.tween_property(pb.node, "position", _cell_to_pos(a.x, a.y), 0.15)
	await tw.finished

func _find_matches() -> Array:
	var groups := []
	for y in range(ROWS):
		var x: int = 0
		while x < COLS:
			var p = grid[x][y]
			if p == null or p.obj_type != ObjType.PIECE or p.booster == Booster.DISCO:
				x += 1
				continue
			var c: int = p.color_idx
			var run := [Vector2i(x, y)]
			while x + 1 < COLS and _is_color(x + 1, y, c) and grid[x + 1][y].booster != Booster.DISCO:
				x += 1
				run.append(Vector2i(x, y))
			if run.size() >= 3:
				groups.append({ "cells": run, "kind": "horiz", "color": c })
			x += 1
	for x in range(COLS):
		var y: int = 0
		while y < ROWS:
			var p = grid[x][y]
			if p == null or p.obj_type != ObjType.PIECE or p.booster == Booster.DISCO:
				y += 1
				continue
			var c: int = p.color_idx
			var run := [Vector2i(x, y)]
			while y + 1 < ROWS and _is_color(x, y + 1, c) and grid[x][y + 1].booster != Booster.DISCO:
				y += 1
				run.append(Vector2i(x, y))
			if run.size() >= 3:
				groups.append({ "cells": run, "kind": "vert", "color": c })
			y += 1
	for x in range(COLS - 1):
		for y in range(ROWS - 1):
			var p = grid[x][y]
			if p == null or p.obj_type != ObjType.PIECE or p.booster == Booster.DISCO:
				continue
			var c: int = p.color_idx
			if _is_color(x + 1, y, c) and _is_color(x, y + 1, c) and _is_color(x + 1, y + 1, c):
				groups.append({
					"cells": [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x, y + 1), Vector2i(x + 1, y + 1)],
					"kind": "square",
					"color": c
				})
	return groups

func _process_matches(groups: Array, last_moved: Vector2i) -> void:
	while not groups.is_empty():
		var to_clear := {}
		var boosters_to_spawn := []
		var merge_targets := {}
		var claimed := {}

		for i in range(groups.size()):
			for j in range(i + 1, groups.size()):
				var g1 = groups[i]
				var g2 = groups[j]
				if (g1.kind == "horiz" and g2.kind == "vert") or (g1.kind == "vert" and g2.kind == "horiz"):
					if g1.color == g2.color and not claimed.has(i) and not claimed.has(j):
						for c in g1.cells:
							if c in g2.cells:
								claimed[i] = true
								claimed[j] = true
								for cell in g1.cells:
									to_clear[cell] = true
									merge_targets[cell] = c
								for cell in g2.cells:
									to_clear[cell] = true
									merge_targets[cell] = c
								boosters_to_spawn.append({ "cell": c, "color": g1.color, "booster": Booster.BOMB })
								break

		for i in range(groups.size()):
			var g = groups[i]
			for cell in g.cells:
				to_clear[cell] = true
			if claimed.has(i):
				continue
			var spawn_cell: Vector2i = last_moved if last_moved in g.cells else g.cells[0]
			if g.kind == "square":
				var already_has := false
				for cell in g.cells:
					if merge_targets.has(cell):
						already_has = true
				if not already_has:
					for cell in g.cells:
						merge_targets[cell] = spawn_cell
					boosters_to_spawn.append({ "cell": spawn_cell, "color": g.color, "booster": Booster.DRONE })
			elif g.cells.size() >= 5:
				for cell in g.cells:
					merge_targets[cell] = spawn_cell
				boosters_to_spawn.append({ "cell": spawn_cell, "color": g.color, "booster": Booster.DISCO })
			elif g.cells.size() == 4:
				for cell in g.cells:
					merge_targets[cell] = spawn_cell
				var b_type: int = Booster.ROCKET_V if g.kind == "horiz" else Booster.ROCKET_H
				boosters_to_spawn.append({ "cell": spawn_cell, "color": g.color, "booster": b_type })

		_play_sfx("match", combo_chain)
		combo_chain += 1
		await _clear_cells_with_chain(to_clear, boosters_to_spawn, false, merge_targets)
		await _collapse_and_refill()
		groups = _find_matches()

func _clear_cells_with_chain(to_clear: Dictionary, boosters_to_spawn: Array, direct_tool: bool = false, merge_targets: Dictionary = {}) -> void:
	if not direct_tool:
		var base_cells := to_clear.keys()
		for cell in base_cells:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var adj: Vector2i = cell + d
				if adj.x >= 0 and adj.x < COLS and adj.y >= 0 and adj.y < ROWS:
					var np = grid[adj.x][adj.y]
					if np != null and (np.obj_type == ObjType.CRATE or np.obj_type == ObjType.MONKEY):
						to_clear[adj] = true

	var queue := to_clear.keys()
	while not queue.is_empty():
		var curr: Vector2i = queue.pop_front()
		var piece = grid[curr.x][curr.y]
		if piece == null or piece.obj_type != ObjType.PIECE or piece.ice:
			continue
		if piece.booster != Booster.NONE:
			_play_sfx("boom")
			_shake_screen(7.0)
		match piece.booster:
			Booster.ROCKET_H:
				_fx_rocket_fly(curr, true)
				for rx in range(COLS):
					var c2 := Vector2i(rx, curr.y)
					if not to_clear.has(c2):
						to_clear[c2] = true
						queue.append(c2)
			Booster.ROCKET_V:
				_fx_rocket_fly(curr, false)
				for ry in range(ROWS):
					var c2 := Vector2i(curr.x, ry)
					if not to_clear.has(c2):
						to_clear[c2] = true
						queue.append(c2)
			Booster.BOMB:
				_fx_bomb_ring(curr)
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var c2 := Vector2i(curr.x + dx, curr.y + dy)
						if c2.x >= 0 and c2.x < COLS and c2.y >= 0 and c2.y < ROWS and not to_clear.has(c2):
							to_clear[c2] = true
							queue.append(c2)
			Booster.DISCO:
				_fx_bomb_ring(curr)
				var rc: int = randi() % COLORS.size()
				for rx in range(COLS):
					for ry in range(ROWS):
						if _is_color(rx, ry, rc):
							var c2 := Vector2i(rx, ry)
							if not to_clear.has(c2):
								to_clear[c2] = true
								queue.append(c2)
			Booster.DRONE:
				var target_c: Vector2i = _pick_smart_target(to_clear)
				_fx_drone_fly(curr, target_c)
				if not to_clear.has(target_c):
					to_clear[target_c] = true
					queue.append(target_c)

	var tw: Tween = null
	var full_destroy := []
	for cell in to_clear.keys():
		var p = grid[cell.x][cell.y]
		if p == null or p.obj_type == ObjType.DUCK:
			continue
		var cell_pos: Vector2 = _cell_to_pos(cell.x, cell.y)
		if p.obj_type == ObjType.CRATE:
			p.hp -= 1
			if level_goal_icon == "📦":
				obstacles_left = max(0, obstacles_left - 1)
			_spawn_burst(cell_pos, Color("#d97706"), 7)
			if p.hp > 0:
				_refresh_crate_visual(p)
			else:
				full_destroy.append(cell)
				if tw == null:
					tw = create_tween().set_parallel(true)
				tw.tween_property(p.node, "scale", Vector2.ZERO, 0.18)
		elif p.obj_type == ObjType.MONKEY:
			p.hp -= 1
			_spawn_burst(cell_pos, Color("#fb923c"), 9)
			if p.hp > 0:
				p.node.get_node("HpBadge").text = str(p.hp)
				var bg_p: Panel = p.node.get_node("Bg")
				var st_m: StyleBoxFlat = bg_p.get_theme_stylebox("panel").duplicate()
				st_m.bg_color = Color("#ea580c")
				bg_p.add_theme_stylebox_override("panel", st_m)
			else:
				obstacles_left = max(0, obstacles_left - 1)
				_fx_bomb_ring(cell)
				full_destroy.append(cell)
				if tw == null:
					tw = create_tween().set_parallel(true)
				tw.tween_property(p.node, "scale", Vector2.ZERO, 0.18)
		elif p.ice:
			p.ice = false
			if level_goal_icon == "🧊":
				obstacles_left = max(0, obstacles_left - 1)
			_spawn_burst(cell_pos, Color("#bae6fd"), 8)
			if p.node.has_node("IceOverlay"):
				p.node.get_node("IceOverlay").queue_free()
			if p.node.has_node("IceIcon"):
				p.node.get_node("IceIcon").queue_free()
		else:
			var burst_col: Color = COLORS[p.color_idx] if p.color_idx >= 0 else Color("#fbbf24")
			_spawn_burst(cell_pos, burst_col, 6)
			full_destroy.append(cell)
			if tw == null:
				tw = create_tween().set_parallel(true)
			if merge_targets.has(cell):
				var target_c: Vector2i = merge_targets[cell]
				p.node.z_index = 20
				tw.tween_property(p.node, "position", _cell_to_pos(target_c.x, target_c.y), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
				tw.tween_property(p.node, "scale", Vector2(0.3, 0.3), 0.18)
			else:
				tw.tween_property(p.node, "scale", Vector2.ZERO, 0.18)

	_update_hud()
	if tw != null:
		await tw.finished

	for cell in full_destroy:
		if grid[cell.x][cell.y] != null:
			grid[cell.x][cell.y].node.queue_free()
			grid[cell.x][cell.y] = null

	for b in boosters_to_spawn:
		var bc: Vector2i = b.cell
		if grid[bc.x][bc.y] == null:
			var new_b := _create_piece(bc.x, bc.y, b.color, b.booster, 0, false)
			grid[bc.x][bc.y] = new_b
			_spawn_burst(_cell_to_pos(bc.x, bc.y), Color("#fde047"), 10)
			new_b.node.scale = Vector2(0.15, 0.15)
			var pop_tw := create_tween()
			pop_tw.tween_property(new_b.node, "scale", Vector2(1.22, 1.22), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			pop_tw.tween_property(new_b.node, "scale", Vector2(1.0, 1.0), 0.12).set_trans(Tween.TRANS_BOUNCE)

func _collapse_and_refill() -> void:
	var moved := true
	var tw: Tween = null
	while moved:
		moved = false
		var last_row: int = ROWS - 1
		for x in range(COLS):
			var bot = grid[x][last_row]
			if bot != null and bot.obj_type == ObjType.DUCK:
				_play_sfx("match", 5)
				_spawn_burst(_cell_to_pos(x, last_row), Color("#fde047"), 12)
				bot.node.queue_free()
				grid[x][last_row] = null
				obstacles_left = max(0, obstacles_left - 1)
				_update_hud()
				moved = true

		for x in range(COLS):
			for y in range(ROWS - 2, -1, -1):
				var next_y: int = y + 1
				var p = grid[x][y]
				var can_fall: bool = p != null and (p.obj_type == ObjType.PIECE or p.obj_type == ObjType.DUCK) and not p.ice
				if can_fall and grid[x][next_y] == null:
					grid[x][next_y] = p
					grid[x][y] = null
					if tw == null:
						tw = create_tween().set_parallel(true)
					tw.tween_property(p.node, "position", _cell_to_pos(x, next_y), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
					moved = true

		var row0: int = 0
		for x in range(COLS):
			if grid[x][row0] == null:
				var c: int = randi() % COLORS.size()
				grid[x][row0] = _create_piece(x, row0, c, Booster.NONE, -1, false)
				moved = true

		if not moved:
			for y in range(ROWS - 2, -1, -1):
				var next_y: int = y + 1
				for x in range(COLS):
					var p = grid[x][y]
					var can_fall: bool = p != null and (p.obj_type == ObjType.PIECE or p.obj_type == ObjType.DUCK) and not p.ice
					if can_fall:
						var diag_dirs := [-1, 1]
						diag_dirs.shuffle()
						for dx in diag_dirs:
							var nx: int = x + dx
							if nx >= 0 and nx < COLS and grid[nx][next_y] == null:
								grid[nx][next_y] = p
								grid[x][y] = null
								if tw == null:
									tw = create_tween().set_parallel(true)
								tw.tween_property(p.node, "position", _cell_to_pos(nx, next_y), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
								moved = true
								break
	if tw != null:
		await tw.finished

func _check_end_game() -> void:
	if obstacles_left <= 0:
		game_over = true
		_play_sfx("win")
		if current_level >= MAX_LEVELS:
			popup_title.text = "👑 ПОЗДРАВЛЯЕМ!\nВСЕ 20 УРОВНЕЙ ПРОЙДЕНЫ!"
		else:
			popup_title.text = "🏆 УРОВЕНЬ " + str(current_level) + "\nПРОЙДЕН!"
		popup_btn.text = "На карту уровней ➔"
		popup_panel.z_index = 100
		popup_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		popup_btn.mouse_filter = Control.MOUSE_FILTER_STOP
		popup_panel.visible = true
	elif moves_left <= 0:
		game_over = true
		popup_title.text = "😢 ХОДЫ ЗАКОНЧИЛИСЬ\nОсталось: " + str(obstacles_left)
		popup_btn.text = "🎬 +5 Ходов (Реклама)"
		popup_panel.z_index = 100
		popup_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		popup_btn.mouse_filter = Control.MOUSE_FILTER_STOP
		popup_panel.visible = true

func _on_popup_btn_pressed() -> void:
	if obstacles_left <= 0:
		if current_level >= MAX_LEVELS:
			current_level = 1
		else:
			current_level += 1
		_save_progress()
		get_tree().change_scene_to_file("res://main_menu.tscn")
	else:
		moves_left = 5
		game_over = false
		popup_panel.visible = false
		_update_hud()

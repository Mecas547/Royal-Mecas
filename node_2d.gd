extends Node2D

const COLS := 8
const ROWS := 8
const TILE_SIZE := 60
const GAP := 5
const COLORS := [
	Color("#ef4444"),
	Color("#3b82f6"),
	Color("#10b981"),
	Color("#f59e0b"),
	Color("#a855f7")
]

enum Booster { NONE, ROCKET_H, ROCKET_V, BOMB, DISCO }

var grid := []
var board_offset := Vector2.ZERO
var drag_start_pos := Vector2.ZERO
var selected_cell := Vector2i(-1, -1)
var is_busy := false
var game_over := false

var score := 0
var moves_left := 22
var crates_left := 0

var score_label: Label
var moves_label: Label
var goal_label: Label
var popup_panel: Panel
var popup_title: Label

func _ready() -> void:
	randomize()
	var total_w := COLS * (TILE_SIZE + GAP) - GAP
	var total_h := ROWS * (TILE_SIZE + GAP) - GAP
	var vp := get_viewport_rect().size
	board_offset = Vector2((vp.x - total_w) * 0.5, (vp.y - total_h) * 0.5 + 55)

	_setup_ui()
	_start_level()

func _setup_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0f172a")
	bg.size = get_viewport_rect().size
	add_child(bg)

	var board_bg := ColorRect.new()
	board_bg.color = Color("#1e293b")
	board_bg.position = board_offset - Vector2(10, 10)
	board_bg.size = Vector2(COLS * (TILE_SIZE + GAP) - GAP + 20, ROWS * (TILE_SIZE + GAP) - GAP + 20)
	add_child(board_bg)

	var hud := Panel.new()
	hud.position = Vector2(board_offset.x - 10, board_offset.y - 115)
	hud.size = Vector2(COLS * (TILE_SIZE + GAP) - GAP + 20, 92)
	var hud_style := StyleBoxFlat.new()
	hud_style.bg_color = Color("#1e293b")
	hud_style.set_corner_radius_all(14)
	hud.add_theme_stylebox_override("panel", hud_style)
	add_child(hud)

	moves_label = Label.new()
	moves_label.position = Vector2(16, 12)
	moves_label.add_theme_font_size_override("font_size", 22)
	moves_label.add_theme_color_override("font_color", Color("#38bdf8"))
	hud.add_child(moves_label)

	goal_label = Label.new()
	goal_label.position = Vector2(16, 48)
	goal_label.add_theme_font_size_override("font_size", 22)
	goal_label.add_theme_color_override("font_color", Color("#fbbf24"))
	hud.add_child(goal_label)

	score_label = Label.new()
	score_label.position = Vector2(hud.size.x - 180, 12)
	score_label.size = Vector2(164, 34)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_label.add_theme_font_size_override("font_size", 20)
	hud.add_child(score_label)

	popup_panel = Panel.new()
	popup_panel.size = Vector2(360, 220)
	popup_panel.position = (get_viewport_rect().size - popup_panel.size) * 0.5
	popup_panel.z_index = 20
	popup_panel.visible = false
	var pop_style := StyleBoxFlat.new()
	pop_style.bg_color = Color("#0f172a")
	pop_style.set_border_width_all(3)
	pop_style.border_color = Color("#fbbf24")
	pop_style.set_corner_radius_all(18)
	popup_panel.add_theme_stylebox_override("panel", pop_style)
	add_child(popup_panel)

	popup_title = Label.new()
	popup_title.size = Vector2(360, 100)
	popup_title.position = Vector2(0, 20)
	popup_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	popup_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	popup_title.add_theme_font_size_override("font_size", 28)
	popup_panel.add_child(popup_title)

	var btn_restart := Button.new()
	btn_restart.text = "🔄 Играть снова"
	btn_restart.size = Vector2(220, 52)
	btn_restart.position = Vector2(70, 135)
	btn_restart.add_theme_font_size_override("font_size", 20)
	btn_restart.pressed.connect(_start_level)
	popup_panel.add_child(btn_restart)
func _start_level() -> void:
	for x in range(grid.size()):
		for y in range(grid[x].size()):
			if grid[x][y] != null:
				grid[x][y].node.queue_free()

	score = 0
	moves_left = 22
	crates_left = 0
	game_over = false
	is_busy = false
	popup_panel.visible = false

	grid.resize(COLS)
	for x in range(COLS):
		grid[x] = []
		grid[x].resize(ROWS)
		for y in range(ROWS):
			if y == 3 or y == 4:
				grid[x][y] = _create_crate(x, y)
				crates_left += 1
			else:
				var c := _pick_safe_color(x, y)
				grid[x][y] = _create_piece(x, y, c, Booster.NONE, -3)

	_update_hud()

func _update_hud() -> void:
	moves_label.text = "Ходы: " + str(moves_left)
	goal_label.text = "Цель: 📦 × " + str(crates_left)
	score_label.text = "Очки: " + str(score)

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
	return p != null and not p.get("is_crate", false) and p.color_idx == c

func _cell_to_pos(x: int, y: int) -> Vector2:
	return board_offset + Vector2(x * (TILE_SIZE + GAP), y * (TILE_SIZE + GAP))

func _pos_to_cell(pos: Vector2) -> Vector2i:
	var local := pos - board_offset
	var cx := int(floor(local.x / (TILE_SIZE + GAP)))
	var cy := int(floor(local.y / (TILE_SIZE + GAP)))
	if cx >= 0 and cx < COLS and cy >= 0 and cy < ROWS:
		return Vector2i(cx, cy)
	return Vector2i(-1, -1)

func _create_crate(x: int, y: int) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)

	var style := StyleBoxFlat.new()
	style.bg_color = Color("#92400e")
	style.set_corner_radius_all(12)
	style.border_width_left = 4
	style.border_width_right = 4
	style.border_width_top = 4
	style.border_width_bottom = 6
	style.border_color = Color("#78350f")

	var panel := Panel.new()
	panel.size = node.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	node.add_child(panel)

	var lbl := Label.new()
	lbl.size = node.size
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 28)
	lbl.text = "📦"
	node.add_child(lbl)

	add_child(node)
	return { "node": node, "is_crate": true, "color_idx": -1, "booster": Booster.NONE }

func _create_piece(x: int, y: int, color_idx: int, booster: int = Booster.NONE, spawn_y_offset: int = 0) -> Dictionary:
	var node := Control.new()
	node.size = Vector2(TILE_SIZE, TILE_SIZE)
	node.position = _cell_to_pos(x, y + spawn_y_offset)
	node.pivot_offset = Vector2(TILE_SIZE * 0.5, TILE_SIZE * 0.5)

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
		style.shadow_color = Color(0, 0, 0, 0.35)
		style.shadow_size = 4
		style.shadow_offset = Vector2(0, 3)

		var panel := Panel.new()
		panel.size = node.size
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel", style)
		node.add_child(panel)

		var facet := Panel.new()
		facet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		facet.position = Vector2(8, 8)
		facet.size = Vector2(TILE_SIZE - 16, TILE_SIZE - 18)
		var facet_style := StyleBoxFlat.new()
		facet_style.bg_color = Color(1, 1, 1, 0.14)
		facet_style.set_corner_radius_all(10)
		facet_style.set_border_width_all(1)
		facet_style.border_color = Color(1, 1, 1, 0.28)
		facet.add_theme_stylebox_override("panel", facet_style)
		node.add_child(facet)

		var shine := Panel.new()
		shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shine.position = Vector2(7, 4)
		shine.size = Vector2(TILE_SIZE - 14, 15)
		var shine_style := StyleBoxFlat.new()
		shine_style.bg_color = Color(1, 1, 1, 0.36)
		shine_style.set_corner_radius_all(9)
		shine.add_theme_stylebox_override("panel", shine_style)
		node.add_child(shine)

		var spark := ColorRect.new()
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spark.color = Color(1, 1, 1, 0.75)
		spark.position = Vector2(11, 7)
		spark.size = Vector2(6, 4)
		node.add_child(spark)
	else:
		var lbl := Label.new()
		lbl.size = node.size
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 42)
		lbl.add_theme_color_override("font_outline_color", Color("#0f172a"))
		lbl.add_theme_constant_override("outline_size", 6)
		match booster:
			Booster.ROCKET_H: lbl.text = "🚀"
			Booster.ROCKET_V: lbl.text = "🚀"
			Booster.BOMB: lbl.text = "💣"
			Booster.DISCO: lbl.text = "🪩"
		if booster == Booster.ROCKET_H:
			lbl.pivot_offset = node.size * 0.5
			lbl.rotation_degrees = 45
		elif booster == Booster.ROCKET_V:
			lbl.pivot_offset = node.size * 0.5
			lbl.rotation_degrees = -45
		node.add_child(lbl)

	add_child(node)
	var target := _cell_to_pos(x, y)
	if spawn_y_offset != 0:
		var tw := create_tween()
		tw.tween_property(node, "position", target, 0.30).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

	return { "node": node, "is_crate": false, "color_idx": color_idx, "booster": booster }
func _input(event: InputEvent) -> void:
	if is_busy or game_over:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_start_pos = event.position
			selected_cell = _pos_to_cell(event.position)
		else:
			if selected_cell != Vector2i(-1, -1):
				var tapped := selected_cell
				selected_cell = Vector2i(-1, -1)
				var p = grid[tapped.x][tapped.y]
				if p != null and not p.is_crate and p.booster != Booster.NONE:
					_activate_tapped_booster(tapped)
	elif event is InputEventMouseMotion and selected_cell != Vector2i(-1, -1):
		var delta: Vector2 = event.position - drag_start_pos
		if delta.length() > TILE_SIZE * 0.35:
			var dir := Vector2i.ZERO
			if abs(delta.x) > abs(delta.y):
				dir.x = 1 if delta.x > 0 else -1
			else:
				dir.y = 1 if delta.y > 0 else -1
			var from_cell := selected_cell
			var target := from_cell + dir
			selected_cell = Vector2i(-1, -1)
			if target.x >= 0 and target.x < COLS and target.y >= 0 and target.y < ROWS:
				_try_swap(from_cell, target)

func _activate_tapped_booster(pos: Vector2i) -> void:
	is_busy = true
	moves_left -= 1
	_update_hud()
	var initial_clear := { pos: true }
	await _clear_cells_with_chain(initial_clear, [])
	await _collapse_and_refill()
	var next_matches := _find_matches()
	if not next_matches.is_empty():
		await _process_matches(next_matches, pos)
	_check_end_game()
	is_busy = false

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	var pa = grid[a.x][a.y]
	var pb = grid[b.x][b.y]
	if pa == null or pb == null or pa.is_crate or pb.is_crate:
		return

	is_busy = true
	await _animate_swap(a, b)

	if pa.booster != Booster.NONE and pb.booster != Booster.NONE:
		moves_left -= 1
		_update_hud()
		await _trigger_booster_combo(a, b, pa.booster, pb.booster)
		await _collapse_and_refill()
		var next_matches := _find_matches()
		if not next_matches.is_empty():
			await _process_matches(next_matches, b)
		_check_end_game()
		is_busy = false
		return

	if pa.booster == Booster.DISCO or pb.booster == Booster.DISCO:
		moves_left -= 1
		_update_hud()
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
	var is_a_rocket := (type_a == Booster.ROCKET_H or type_a == Booster.ROCKET_V)
	var is_b_rocket := (type_b == Booster.ROCKET_H or type_b == Booster.ROCKET_V)

	if type_a == Booster.DISCO and type_b == Booster.DISCO:
		for x in range(COLS):
			for y in range(ROWS):
				to_clear[Vector2i(x, y)] = true
	elif type_a == Booster.DISCO or type_b == Booster.DISCO:
		var other_type := type_b if type_a == Booster.DISCO else type_a
		var target_color := _get_most_common_color()
		for x in range(COLS):
			for y in range(ROWS):
				if _is_color(x, y, target_color):
					var p = grid[x][y]
					if other_type == Booster.BOMB:
						p.booster = Booster.BOMB
					else:
						p.booster = Booster.ROCKET_H if randi() % 2 == 0 else Booster.ROCKET_V
					to_clear[Vector2i(x, y)] = true
	elif (is_a_rocket and type_b == Booster.BOMB) or (type_a == Booster.BOMB and is_b_rocket):
		for offset in range(-1, 2):
			for rx in range(COLS):
				if b.y + offset >= 0 and b.y + offset < ROWS:
					to_clear[Vector2i(rx, b.y + offset)] = true
			for ry in range(ROWS):
				if b.x + offset >= 0 and b.x + offset < COLS:
					to_clear[Vector2i(b.x + offset, ry)] = true
	elif type_a == Booster.BOMB and type_b == Booster.BOMB:
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				var c2 := Vector2i(b.x + dx, b.y + dy)
				if c2.x >= 0 and c2.x < COLS and c2.y >= 0 and c2.y < ROWS:
					to_clear[c2] = true
	elif is_a_rocket and is_b_rocket:
		for rx in range(COLS):
			to_clear[Vector2i(rx, b.y)] = true
		for ry in range(ROWS):
			to_clear[Vector2i(b.x, ry)] = true

	grid[a.x][a.y].booster = Booster.NONE
	grid[b.x][b.y].booster = Booster.NONE
	await _clear_cells_with_chain(to_clear, [])
func _get_most_common_color() -> int:
	var counts := [0, 0, 0, 0, 0]
	for x in range(COLS):
		for y in range(ROWS):
			var p = grid[x][y]
			if p != null and not p.is_crate and p.color_idx >= 0:
				counts[p.color_idx] += 1
	var best_c := 0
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
		var x := 0
		while x < COLS:
			var p = grid[x][y]
			if p == null or p.is_crate or p.booster == Booster.DISCO:
				x += 1
				continue
			var c: int = p.color_idx
			var run := [Vector2i(x, y)]
			while x + 1 < COLS and _is_color(x + 1, y, c) and grid[x + 1][y].booster != Booster.DISCO:
				x += 1
				run.append(Vector2i(x, y))
			if run.size() >= 3:
				groups.append({ "cells": run, "horiz": true, "color": c })
			x += 1
	for x in range(COLS):
		var y := 0
		while y < ROWS:
			var p = grid[x][y]
			if p == null or p.is_crate or p.booster == Booster.DISCO:
				y += 1
				continue
			var c: int = p.color_idx
			var run := [Vector2i(x, y)]
			while y + 1 < ROWS and _is_color(x, y + 1, c) and grid[x][y + 1].booster != Booster.DISCO:
				y += 1
				run.append(Vector2i(x, y))
			if run.size() >= 3:
				groups.append({ "cells": run, "horiz": false, "color": c })
			y += 1
	return groups

func _process_matches(groups: Array, last_moved: Vector2i) -> void:
	while not groups.is_empty():
		var to_clear := {}
		var boosters_to_spawn := []
		var claimed := {}

		for i in range(groups.size()):
			for j in range(i + 1, groups.size()):
				var g1 = groups[i]
				var g2 = groups[j]
				if g1.horiz != g2.horiz and g1.color == g2.color:
					for c in g1.cells:
						if c in g2.cells and not claimed.has(i) and not claimed.has(j):
							claimed[i] = true
							claimed[j] = true
							for cell in g1.cells:
								to_clear[cell] = true
							for cell in g2.cells:
								to_clear[cell] = true
							boosters_to_spawn.append({ "cell": c, "color": g1.color, "booster": Booster.BOMB })

		for i in range(groups.size()):
			var g = groups[i]
			for cell in g.cells:
				to_clear[cell] = true
			if claimed.has(i):
				continue
			var spawn_cell: Vector2i = last_moved if last_moved in g.cells else g.cells[0]
			if g.cells.size() >= 5:
				boosters_to_spawn.append({ "cell": spawn_cell, "color": g.color, "booster": Booster.DISCO })
			elif g.cells.size() == 4:
				var b_type := Booster.ROCKET_V if g.horiz else Booster.ROCKET_H
				boosters_to_spawn.append({ "cell": spawn_cell, "color": g.color, "booster": b_type })

		await _clear_cells_with_chain(to_clear, boosters_to_spawn)
		await _collapse_and_refill()
		groups = _find_matches()

func _clear_cells_with_chain(to_clear: Dictionary, boosters_to_spawn: Array) -> void:
	var base_cells := to_clear.keys()
	for cell in base_cells:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var adj: Vector2i = cell + d
			if adj.x >= 0 and adj.x < COLS and adj.y >= 0 and adj.y < ROWS:
				var np = grid[adj.x][adj.y]
				if np != null and np.is_crate:
					to_clear[adj] = true

	var queue := to_clear.keys()
	while not queue.is_empty():
		var curr: Vector2i = queue.pop_front()
		var piece = grid[curr.x][curr.y]
		if piece == null or piece.is_crate:
			continue
		match piece.booster:
			Booster.ROCKET_H:
				for rx in range(COLS):
					var c2 := Vector2i(rx, curr.y)
					if not to_clear.has(c2):
						to_clear[c2] = true
						queue.append(c2)
			Booster.ROCKET_V:
				for ry in range(ROWS):
					var c2 := Vector2i(curr.x, ry)
					if not to_clear.has(c2):
						to_clear[c2] = true
						queue.append(c2)
			Booster.BOMB:
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var c2 := Vector2i(curr.x + dx, curr.y + dy)
						if c2.x >= 0 and c2.x < COLS and c2.y >= 0 and c2.y < ROWS and not to_clear.has(c2):
							to_clear[c2] = true
							queue.append(c2)
			Booster.DISCO:
				var rc := randi() % COLORS.size()
				for rx in range(COLS):
					for ry in range(ROWS):
						if _is_color(rx, ry, rc):
							var c2 := Vector2i(rx, ry)
							if not to_clear.has(c2):
								to_clear[c2] = true
								queue.append(c2)

	var tw: Tween = null
	for cell in to_clear.keys():
		var p = grid[cell.x][cell.y]
		if p != null:
			if p.is_crate:
				crates_left = max(0, crates_left - 1)
				score += 50
			else:
				score += 10
			if tw == null:
				tw = create_tween().set_parallel(true)
			tw.tween_property(p.node, "scale", Vector2.ZERO, 0.18)

	_update_hud()
	if tw != null:
		await tw.finished

	for cell in to_clear.keys():
		if grid[cell.x][cell.y] != null:
			grid[cell.x][cell.y].node.queue_free()
			grid[cell.x][cell.y] = null

	for b in boosters_to_spawn:
		var bc: Vector2i = b.cell
		if grid[bc.x][bc.y] == null:
			grid[bc.x][bc.y] = _create_piece(bc.x, bc.y, b.color, b.booster, 0)

func _collapse_and_refill() -> void:
	var tw: Tween = null
	var has_new := false
	for x in range(COLS):
		var empty_y := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			var p = grid[x][y]
			if p != null:
				if p.is_crate:
					empty_y = y - 1
				else:
					if y != empty_y:
						grid[x][empty_y] = p
						grid[x][y] = null
						if tw == null:
							tw = create_tween().set_parallel(true)
						tw.tween_property(p.node, "position", _cell_to_pos(x, empty_y), 0.24).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
					empty_y -= 1
		for y in range(empty_y, -1, -1):
			if grid[x][y] == null:
				var c := randi() % COLORS.size()
				grid[x][y] = _create_piece(x, y, c, Booster.NONE, -(empty_y - y + 2))
				has_new = true
	if tw != null:
		await tw.finished
	elif has_new:
		await get_tree().create_timer(0.30).timeout

func _check_end_game() -> void:
	if crates_left <= 0:
		game_over = true
		var bonus := moves_left * 50
		score += bonus
		_update_hud()
		popup_title.text = "🏆 ПОБЕДА!\nСчёт: " + str(score)
		popup_panel.visible = true
	elif moves_left <= 0:
		game_over = true
		popup_title.text = "😢 ХОДЫ ЗАКОНЧИЛИСЬ\nОсталось ящиков: " + str(crates_left)
		popup_panel.visible = true

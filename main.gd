extends Node2D
# Kolony MVP. Генерация карты сектор-колоний по параметрам из balance.json.
# Рендер через ColorRect и Line2D, без спрайтов.

const CELL_SIZE: float = 80.0
const CELL_PADDING: float = 8.0

var sectors: Array[ColorRect] = []


func _ready() -> void:
	visible = true
	print("Kolony: generating sector map...")
	_generate_sector_map()
	print("Kolony: done, grid = ", Balance.grid_size)


func _generate_sector_map() -> void:
	var gs: int = Balance.grid_size
	var map_origin: Vector2 = get_viewport_rect().size * 0.5

	for row in range(gs):
		for col in range(gs):
			var rect := ColorRect.new()
			rect.size = Vector2(CELL_SIZE - CELL_PADDING, CELL_SIZE - CELL_PADDING)
			rect.position = _cell_origin(map_origin, gs, row, col)
			rect.color = _sector_color(row, col)
			add_child(rect)
			sectors.append(rect)

	_draw_connections(map_origin, gs)
	_highlight_entrance(gs)


func _sector_color(row: int, col: int) -> Color:
	var queen: Vector2i = Balance.queen_cell_pos
	var entrance: Vector2i = Balance.entrance_pos

	if Vector2i(col, row) == queen:
		return Color(1.0, 0.84, 0.0)  # Золотой — клетка матки
	if Vector2i(col, row) == entrance:
		return Color(0.6, 0.4, 0.2)  # Коричневый — вход
	return Color(0.3, 0.55, 0.3)  # Зелёный — обычный сектор


# Соединения между центрами соседних секторов.
# У Line2D нет режима «пары точек = отдельные отрезки»: сегменты строятся
# между смежными точками, поэтому на каждый отрезок — свой узел.
func _draw_connections(map_origin: Vector2, gs: int) -> void:
	for row in range(gs):
		for col in range(gs):
			var center := _cell_center(map_origin, gs, row, col)

			if col + 1 < gs:
				_add_connection(center, _cell_center(map_origin, gs, row, col + 1))

			if row + 1 < gs:
				_add_connection(center, _cell_center(map_origin, gs, row + 1, col))


func _add_connection(from_pos: Vector2, to_pos: Vector2) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array([from_pos, to_pos])
	line.default_color = Color(0.55, 0.55, 0.55, 0.6)
	line.width = 3.0
	line.antialiased = true
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.z_index = -1  # линии за секторами, видны только в зазорах
	add_child(line)


func _cell_center(map_origin: Vector2, gs: int, row: int, col: int) -> Vector2:
	var top_left := _cell_origin(map_origin, gs, row, col)
	return top_left + Vector2.ONE * (CELL_SIZE - CELL_PADDING) * 0.5


func _cell_origin(map_origin: Vector2, gs: int, row: int, col: int) -> Vector2:
	var x: float = map_origin.x - (gs * CELL_SIZE) / 2.0 + col * CELL_SIZE + CELL_PADDING / 2.0
	var y: float = map_origin.y - (gs * CELL_SIZE) / 2.0 + row * CELL_SIZE + CELL_PADDING / 2.0
	return Vector2(x, y)


func _highlight_entrance(gs: int) -> void:
	var entrance: Vector2i = Balance.entrance_pos
	var idx: int = entrance.y * gs + entrance.x

	if idx >= sectors.size():
		return

	var highlight := ColorRect.new()
	highlight.size = Vector2(CELL_SIZE - CELL_PADDING, CELL_SIZE - CELL_PADDING)
	highlight.position = sectors[idx].position
	highlight.color = Color(1.0, 0.6, 0.0, 0.35)
	add_child(highlight)
	print("Kolony: entrance highlighted at (", entrance.x, ",", entrance.y, ")")

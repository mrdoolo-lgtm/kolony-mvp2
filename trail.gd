extends Node2D
# Тропа M3: феромонный путь от матки наружу. Рисуется кодом (_draw), без сцены.
# Данные живут в Gamestate.trails; узел держит ссылку на словарь и только читает.

# Толщина и маркер — косметика, не игровые числа.
const TRAIL_WIDTH := 6.0
const MARKER_RADIUS := 5.0

# Цвета по типу источника (совпадают с ключами result в balance.json).
const COLOR_FOOD := Color(0.35, 0.8, 0.35, 1.0)
const COLOR_MATERIALS := Color(0.6, 0.6, 0.8, 1.0)
const COLOR_AMBUSH := Color(0.8, 0.35, 0.35, 1.0)
const COLOR_UNKNOWN := Color(0.7, 0.7, 0.7, 1.0)

# Ссылка на словарь тропы из Gamestate.trails (не копия).
var data: Dictionary = {}
var direction: String = ""
var center: Vector2 = Vector2.ZERO
var length: float = 0.0

var _last_pheromone: float = -1.0


# Вызывается из main.gd сразу после создания узла.
func setup(trail_data: Dictionary, from_center: Vector2, trail_length: float) -> void:
	data = trail_data
	direction = String(trail_data.get("position", ""))
	center = from_center
	length = trail_length
	_last_pheromone = -1.0
	queue_redraw()


func _process(_delta: float) -> void:
	# Феромон тикает в main.gd; перерисовываем только когда значение изменилось.
	var current: float = float(data.get("pheromone", 0.0))
	if not is_equal_approx(current, _last_pheromone):
		_last_pheromone = current
		queue_redraw()


# Тропа погасла: феромон исчерпан, либо сток пуст и источники не восстанавливаются.
# main.gd по этому признаку удаляет запись из Gamestate.trails и сам узел.
func is_expired() -> bool:
	if data.is_empty():
		return true
	if float(data.get("pheromone", 0.0)) <= 0.0:
		return true
	# Нулевой сток гасит тропу только при sources_do_not_restore (решение 3).
	if int(data.get("stock", 0)) <= 0 and Balance.exploration_sources_do_not_restore:
		return true
	return false


func _draw() -> void:
	if data.is_empty():
		return

	var ratio: float = _pheromone_ratio()
	var color: Color = _source_color()
	# Затухание: яркость и толщина падают вместе с феромоном.
	color.a = ratio
	var width: float = maxf(TRAIL_WIDTH * ratio, 1.0)
	var end_pos: Vector2 = center + _direction_vector(direction) * length

	draw_line(center, end_pos, color, width, true)
	# Маркер источника на дальнем конце.
	draw_circle(end_pos, MARKER_RADIUS * ratio, color)


# Доля оставшегося феромона: 1 — полный, 0 — погасла.
func _pheromone_ratio() -> float:
	var base: float = Balance.exploration_pheromone_base_sec
	if base <= 0.0:
		return 1.0
	return clampf(float(data.get("pheromone", 0.0)) / base, 0.0, 1.0)


func _source_color() -> Color:
	match String(data.get("source", "")):
		"food":
			return COLOR_FOOD
		"materials":
			return COLOR_MATERIALS
		"ambush":
			return COLOR_AMBUSH
		_:
			return COLOR_UNKNOWN


# Единичный вектор направления наружу (в Godot Y растёт вниз).
func _direction_vector(dir: String) -> Vector2:
	match dir:
		"north":
			return Vector2.UP
		"east":
			return Vector2.RIGHT
		"south":
			return Vector2.DOWN
		"west":
			return Vector2.LEFT
		_:
			return Vector2.ZERO

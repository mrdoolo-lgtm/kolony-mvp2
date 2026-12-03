extends Node2D
# Kolony MVP. Генерация карты сектор-колоний по параметрам из balance.json.
# Рендер через ColorRect и Line2D, без спрайтов.

const CELL_SIZE: float = 80.0
const CELL_PADDING: float = 8.0

# Период прокорма: расшифровка суффикса "per_30s" в ключах balance.json.
const UPKEEP_PERIOD_SEC := 30.0
# Единственный поддержанный вариант starvation.auto_priority.
const STARVATION_PRIORITY_MOST_EXPENSIVE := "most expensive"

var sectors: Array[ColorRect] = []
var _ui: CanvasLayer

# Накопитель до тика прокорма и отсчёт автосброса в голоде.
var _upkeep_timer: float = 0.0
var _starve_timer: float = 0.0

# Узлы троп (M3). Данные — в Gamestate.trails, здесь только визуальные узлы.
# Тип не указан намеренно: элементы — узлы trail.gd, нужен вызов is_expired().
var _trail_nodes: Array = []


func _ready() -> void:
	visible = true
	if Balance.starvation_auto_priority != STARVATION_PRIORITY_MOST_EXPENSIVE:
		push_warning("M2: приоритет автосброса не поддержан: " + Balance.starvation_auto_priority)
	print("Kolony: generating sector map...")
	_generate_sector_map()
	_build_ui()
	_bind_exploration()
	print("Kolony: done, grid = ", Balance.grid_size)


func _build_ui() -> void:
	_ui = load("res://ui.gd").new()
	add_child(_ui)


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


# --- M2: прокорм и голод ---


func _process(delta: float) -> void:
	# Колония мертва: апкип/голод/тропы/рабочие замирают до рестарта.
	if Gamestate.game_over:
		return
	_tick_upkeep(delta)
	_tick_starvation(delta)
	_tick_trails(delta)
	_tick_workers()


# Раз в UPKEEP_PERIOD_SEC: списываем еду на матку и всех муравьёв.
# Сначала актив, остаток — из резерва. Не хватило — голод.
func _tick_upkeep(delta: float) -> void:
	_upkeep_timer += delta
	if _upkeep_timer < UPKEEP_PERIOD_SEC:
		return
	_upkeep_timer -= UPKEEP_PERIOD_SEC

	var need: float = Gamestate.upkeep_per_period()
	# Снимок до списания — чтобы показать, откуда реально ушла еда на этом тике.
	var before_active: float = Gamestate.active_food
	var before_reserve: float = Gamestate.reserve_food
	var paid: float = Gamestate.consume_food(need)
	var took_active: float = before_active - Gamestate.active_food
	var took_reserve: float = before_reserve - Gamestate.reserve_food
	print("Kolony: upkeep t=%ds need=%.1f paid=%.1f (took active=%.1f reserve=%.1f) left active=%.1f reserve=%.1f" % [
		int(Gamestate.elapsed_sec), need, paid, took_active, took_reserve,
		Gamestate.active_food, Gamestate.reserve_food
	])
	if paid + Gamestate.CMP_EPSILON < need:
		if not Gamestate.starving:
			print("Kolony: STARVING entered — food is empty")
		Gamestate.set_starving(true)
	elif Gamestate.starving:
		print("Kolony: STARVING exited — food restored")
		Gamestate.set_starving(false)


# В голоде — отсчёт автосброса. Сбросили муравья — отсчёт заново.
func _tick_starvation(delta: float) -> void:
	if not Gamestate.starving:
		_starve_timer = 0.0
		return
	_starve_timer += delta
	if _starve_timer < Balance.starvation_auto_reset_delay_sec:
		return
	_starve_timer = 0.0
	_starvation_reset_one()


# Вызов из UI (шаг 5): кнопка «Сбросить муравья».
func starvation_reset_by_player() -> void:
	_starve_timer = 0.0
	_starvation_reset_one()


func _starvation_reset_one() -> void:
	var index: int = Gamestate.pick_most_expensive_ant()
	if index < 0:
		# Сбрасывать некого: голод длится до появления еды или Game Over (M5).
		return
	var role := String(Gamestate.ants[index]["role"])
	print("Kolony: starvation reset — removed ant role=", role)
	Gamestate.remove_ant(index)


# --- M3: разведка и тропы ---


func _bind_exploration() -> void:
	Gamestate.exploration_completed.connect(_on_exploration_completed)
	Gamestate.trail_created.connect(_on_trail_created)


# Разведка вернулась: источник есть только у исходов со stock > 0.
# AMBUSH-POLICY: «пусто» и «засада» тропу не создают.
func _on_exploration_completed(result: String, direction: String) -> void:
	if not _result_has_source(result):
		print("Kolony: no trail for result=%s dir=%s" % [result, direction])
		return
	Gamestate.create_trail(direction, result)


func _result_has_source(result: String) -> bool:
	for entry in Balance.exploration_table:
		if String(entry.get("result")) == result:
			return int(entry.get("stock", 0)) > 0
	return false


# Тропа создана в GameState — поднимаем визуальный узел.
func _on_trail_created(direction: String, result: String) -> void:
	if Gamestate.trails.is_empty():
		return
	var trail_data: Dictionary = Gamestate.trails[Gamestate.trails.size() - 1]
	var node = load("res://trail.gd").new()
	add_child(node)
	node.setup(trail_data, _map_center(), _trail_length())
	_trail_nodes.append(node)
	print("Kolony: trail node spawned — dir=%s result=%s length=%.1f trails=%d" % [
		direction, result, _trail_length(), _trail_nodes.size()
	])


func _map_center() -> Vector2:
	return get_viewport_rect().size * 0.5


# Тропа идёт от центра сетки до её края.
func _trail_length() -> float:
	return (Balance.grid_size * CELL_SIZE) / 2.0


# Феромон тает по времени; погасшие тропы убираем целиком.
func _tick_trails(delta: float) -> void:
	if Gamestate.trails.is_empty():
		return
	for trail in Gamestate.trails:
		trail["pheromone"] = float(trail.get("pheromone", 0.0)) - delta
	_cleanup_expired_trails()


# Уборка: узел сам сообщает, что погас (is_expired в trail.gd).
func _cleanup_expired_trails() -> void:
	for i in range(_trail_nodes.size() - 1, -1, -1):
		var node = _trail_nodes[i]
		if not node.is_expired():
			continue
		_remove_trail_data(node.data)
		node.queue_free()
		_trail_nodes.remove_at(i)
		print("Kolony: trail expired — node removed, trails left=%d" % Gamestate.trails.size())


# Удаление по идентичности словаря, а не по равенству содержимого.
func _remove_trail_data(target: Dictionary) -> void:
	for i in range(Gamestate.trails.size() - 1, -1, -1):
		if is_same(Gamestate.trails[i], target):
			Gamestate.trails.remove_at(i)
			return


# --- M4: сбор рабочими ---


# idle-рабочие назначаются на рейс, рейсы по таймеру завершаются доставкой.
# Проверка роли/состояния — здесь, на стороне вызывающего.
# Обратный проход — индексация устойчива к удалению муравьёв из массива.
func _tick_workers() -> void:
	var ants: Array[Dictionary] = Gamestate.ants
	for i in range(ants.size() - 1, -1, -1):
		var ant: Dictionary = ants[i]
		if String(ant["role"]) != Gamestate.ROLE_WORKER:
			continue
		if String(ant["state"]) == Gamestate.ANT_STATE_IDLE:
			Gamestate.dispatch_worker(ant, Gamestate.elapsed_sec)
		elif String(ant["state"]) == Gamestate.ANT_STATE_TRIP:
			if Gamestate.elapsed_sec >= float(ant["trip_end_sec"]):
				Gamestate.finish_worker_trip(ant)

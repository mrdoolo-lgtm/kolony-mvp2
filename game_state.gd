extends Node
# GameState autoload — состояние колонии: время раунда, еда, муравьи, голод.
# Тайминги тиков живут в main.gd, здесь — данные и правила расхода еды.

signal food_changed
signal reserve_unlocked_changed
signal starving_changed(is_starving: bool)
signal ants_changed

# Разведка (M3).
signal exploration_started(direction: String)
signal exploration_completed(result: String, direction: String)
signal trail_created(direction: String, result: String)

# Единая смерть муравья: cause = "old_age" (старение) / "starvation" (голод).
signal ant_died(role: String, cause: String, age: float)
signal ant_aging(role: String)

# Инкубация и финал (M5).
signal incubation_changed
signal colony_died(reason: String)

# Сбор (M4).
signal materials_changed

const CMP_EPSILON := 0.0001
const ROLE_SCOUT := "scout"
const ROLE_WORKER := "worker"
const ROLE_SOLDIER := "soldier"

# Порядок обхода ролей при стартовой генерации и при разборе состава.
const ROLES: Array[String] = [ROLE_SCOUT, ROLE_WORKER, ROLE_SOLDIER]

# Направления разведки (соответствуют кнопкам UI: Север, Восток, Юг, Запад).
const DIR_NORTH := "north"
const DIR_EAST  := "east"
const DIR_SOUTH := "south"
const DIR_WEST  := "west"
const DIRECTIONS: Array[String] = [DIR_NORTH, DIR_EAST, DIR_SOUTH, DIR_WEST]

# Окно гарантии: из 4 разведок подряд минимум одна не «пусто».
const GUARANTEE_WINDOW_TRIPS := 4

# Состояния рабочего для сбора (M4).
const ANT_STATE_IDLE := "idle"
const ANT_STATE_TRIP := "trip"

var elapsed_sec: float = 0.0
var active_food: float = 0.0
var reserve_food: float = 0.0
var materials: int = 0
var reserve_unlocked: bool = false
var starving: bool = false

# Муравей = { "id": int, "role": String, "age_sec": float, "hp": float,
#             "state": "idle"/"trip", "trip_trail": Dictionary|null,
#             "trip_end_sec": float, "aging_warned": bool }.
var ants: Array[Dictionary] = []

# Монотонный внутри раунда счётчик id: смерти не откатывают, reset() обнуляет
# (дубликаты id между раундами допустимы, решено в чате).
var _next_ant_id: int = 1

# --- состояние разведки ---
# is_exploring == true: разведчик в рейсе, возвращение на trip_end_sec.
var is_exploring: bool = false
var exploring_direction: String = ""
var trip_start_sec: float = 0.0
var trip_end_sec: float = 0.0
var cooldown_until_sec: float = 0.0

# --- тропы ---
# Позиция = направление, откуда пришла разведка.
# { "position": String, "source": String, "pheromone": float, "stock": int }
var trails: Array[Dictionary] = []

# --- инкубация (M5) ---
# Яйцо = { "role": String, "ready_at": float } — созревание по elapsed_sec.
var incubating: Array[Dictionary] = []

# --- game over (M5) ---
var game_over: bool = false
var game_over_reason: String = ""
var final_score_sec: float = 0.0

# --- гарантия «из 4 разведок минимум одна не пусто» ---
# Счётчик пустых подряд; при >= 3 исключаем «пусто» из пула.
var empty_streak: int = 0


func _ready() -> void:
	reset()


func reset() -> void:
	elapsed_sec = 0.0
	active_food = Balance.start_active_food
	reserve_food = Balance.start_reserve_food
	materials = 0
	materials_changed.emit()
	reserve_unlocked = false
	starving = false
	ants.clear()
	_next_ant_id = 1
	_spawn_start_ants()
	food_changed.emit()
	reserve_unlocked_changed.emit()
	starving_changed.emit(starving)
	ants_changed.emit()

	# Разведка (M3).
	is_exploring = false
	exploring_direction = ""
	trip_start_sec = 0.0
	trip_end_sec = 0.0
	cooldown_until_sec = 0.0
	trails.clear()
	empty_streak = 0

	# Инкубация и финал (M5).
	incubating.clear()
	game_over = false
	game_over_reason = ""
	final_score_sec = 0.0
	incubation_changed.emit()


func _process(delta: float) -> void:
	if game_over:
		return
	elapsed_sec += delta
	_tick_aging(delta)
	_tick_incubation()

	# Резерв открывается по времени; на прокорм он тратится и до разблокировки.
	if not reserve_unlocked and elapsed_sec >= Balance.reserve_unlock_sec:
		reserve_unlocked = true
		reserve_unlocked_changed.emit()

	# Тик рейса разведки: завершение, если время вышло.
	if is_exploring and elapsed_sec >= trip_end_sec:
		_complete_exploration()

	# Тик кулдауна разведки.
	if cooldown_until_sec > 0.0 and elapsed_sec >= cooldown_until_sec:
		cooldown_until_sec = 0.0

	_check_game_over()


# Стартовый состав из balance.json, возраст рассредоточен по start_ages_sec.
func _spawn_start_ants() -> void:
	var ages: Array = Balance.start_ages_sec
	var age_index := 0

	for role in ROLES:
		var count: int = int(Balance.auto_composition.get(role, 0))
		for i in range(count):
			var age: float = 0.0
			if not ages.is_empty():
				age = float(ages[age_index % ages.size()])
			ants.append(_make_ant(role, age))
			age_index += 1


# Муравей по роли и возрасту — общая конструкция для старта и инкубации.
func _make_ant(role: String, age: float) -> Dictionary:
	var ant := {
		"id": _next_ant_id,
		"role": role,
		"age_sec": age,
		"hp": float(Balance.hp_per_role.get(role, 0.0)),
		"state": ANT_STATE_IDLE,
		"trip_trail": null,
		"trip_end_sec": 0.0,
		"aging_warned": false,
	}
	_next_ant_id += 1
	return ant


# Суммарный расход еды за один период прокорма: матка + все муравьи.
func upkeep_per_period() -> float:
	var total: float = Balance.queen_upkeep_per_30s
	for ant in ants:
		total += float(Balance.upkeep_per_30s.get(String(ant["role"]), 0.0))
	return total


func total_food() -> float:
	return active_food + reserve_food


func can_pay(amount: float) -> bool:
	return total_food() >= amount


# Списание еды: сначала актив, остаток — из резерва.
# Возвращает фактически списанное количество.
func consume_food(amount: float) -> float:
	var from_active: float = minf(amount, active_food)
	active_food -= from_active
	var from_reserve: float = minf(amount - from_active, reserve_food)
	reserve_food -= from_reserve
	food_changed.emit()
	return from_active + from_reserve


func set_starving(value: bool) -> void:
	if starving == value:
		return
	starving = value
	starving_changed.emit(starving)


# Индекс муравья с наибольшим расходом еды (starvation.auto_priority).
# При равном расходе выбирается случайный из кандидатов.
func pick_most_expensive_ant() -> int:
	var best_upkeep := -1.0
	var candidates: Array[int] = []

	for i in range(ants.size()):
		var ant_upkeep: float = float(Balance.upkeep_per_30s.get(String(ants[i]["role"]), 0.0))
		if ant_upkeep > best_upkeep + CMP_EPSILON:
			best_upkeep = ant_upkeep
			candidates = [i]
		elif absf(ant_upkeep - best_upkeep) <= CMP_EPSILON:
			candidates.append(i)

	if candidates.is_empty():
		return -1
	return candidates[randi_range(0, candidates.size() - 1)]


# Сброс при голоде. Смерть — единым сигналом/форматом лога, как старость.
func remove_ant(index: int) -> void:
	if index < 0 or index >= ants.size():
		return
	var role := String(ants[index]["role"])
	var age: float = float(ants[index]["age_sec"])
	ants.remove_at(index)
	print("Kolony: ant died — role=%s cause=starvation age=%.1f" % [role, age])
	ant_died.emit(role, "starvation", age)
	ants_changed.emit()


# --- разведка (M3) ---


# Запуск разведки по направлению. Проверяет кулдаун и текущий рейс.
# Возвращает true — стартовал, false — нельзя (кулдаун или уже летит).
func start_exploration(direction: String) -> bool:
	if is_exploring:
		return false
	if elapsed_sec < cooldown_until_sec:
		return false

	is_exploring = true
	exploring_direction = direction
	trip_start_sec = elapsed_sec
	# Длительность рейса — из конфига, случайная в диапазоне.
	var trip_sec: float = randf_range(Balance.exploration_trip_sec_min, Balance.exploration_trip_sec_max)
	trip_end_sec = trip_start_sec + trip_sec
	cooldown_until_sec = elapsed_sec + Balance.exploration_cooldown_sec

	print("Kolony: exploration started — dir=%s trip=%.1fs cooldown=%.1fs" % [
		direction, trip_sec, Balance.exploration_cooldown_sec
	])
	exploration_started.emit(direction)
	return true


# Бросок по таблице шансов из balance.json.
# Гарантирует: из 4 разведок подряд минимум одна не «пусто».
# Парсинг таблицы — здесь, в game_state.gd.
func _roll_exploration() -> String:
	var table: Array = Balance.exploration_table
	# Кумулятивная сумма шансов.
	var total_chance: int = 0
	for entry in table:
		total_chance += int(entry.get("chance_percent", 0))

	var roll: int = randi() % total_chance
	var accumulator: int = 0

	# Если гарантия сработала — исключаем «пусто» из пула.
	if empty_streak >= GUARANTEE_WINDOW_TRIPS - 1:
		# Пересчитываем пул без «empty».
		var filtered_total: int = 0
		for entry in table:
			if String(entry.get("result")) != "empty":
				filtered_total += int(entry.get("chance_percent", 0))

		if filtered_total > 0:
			var filtered_roll: int = randi() % filtered_total
			var filtered_acc: int = 0
			for entry in table:
				if String(entry.get("result")) == "empty":
					continue
				var chance: int = int(entry.get("chance_percent", 0))
				if filtered_roll < filtered_acc + chance:
					var result: String = String(entry.get("result"))
					print("Kolony: exploration guarantee — empty forbidden (streak=%d), rolled=%s" % [empty_streak, result])
					return result

	# Обычный бросок по полному пулу.
	for entry in table:
		var chance: int = int(entry.get("chance_percent", 0))
		accumulator += chance
		if roll < accumulator:
			return String(entry.get("result"))

	# Фолбэк: первое не-пустое, если бросок попал за пределы (защита от float-ошибок).
	for entry in table:
		if String(entry.get("result")) != "empty":
			return String(entry.get("result"))
	return "empty"


# Завершение рейса: бросок, применение результата, обновление гарантии.
func _complete_exploration() -> void:
	var result: String = _roll_exploration()
	print("Kolony: exploration completed — dir=%s result=%s" % [exploring_direction, result])

	# Обновление счётчика гарантии.
	if result == "empty":
		empty_streak += 1
	else:
		empty_streak = 0

	is_exploring = false
	exploration_completed.emit(result, exploring_direction)

	# Применение результата.
	if result == "food":
		for entry in Balance.exploration_table:
			if String(entry.get("result")) == "food":
				var per_trip: int = int(entry.get("per_trip", 0))
				active_food += per_trip
				food_changed.emit()
				break
	elif result == "materials":
		# Находка материалов (пока не используется в MVP).
		pass
	elif result == "ambush":
		# Засада: потеря еды через consume_food, дефицит по правилам прокорма.
		for entry in Balance.exploration_table:
			if String(entry.get("result")) == "ambush":
				var food_loss: int = int(entry.get("food", 0))
				consume_food(food_loss)
				print("Kolony: ambush — lost %d food via consume_food" % food_loss)
				break
	# «empty» — ничего не происходит.


# Создание тропы по результату разведки.
# Вызывается из main.gd после создания источника на секторе.
func create_trail(direction: String, result: String) -> void:
	var trail: Dictionary = {
		"position": direction,
		"source": result,
		"pheromone": Balance.exploration_pheromone_base_sec,
		"stock": 0,
	}

	# Заполняем stock из таблицы результатов.
	for entry in Balance.exploration_table:
		if String(entry.get("result")) == result:
			trail["stock"] = int(entry.get("stock", 0))
			break

	trails.append(trail)
	print("Kolony: trail created — dir=%s result=%s stock=%d" % [direction, result, trail["stock"]])
	trail_created.emit(direction, result)


# --- старение (M4) ---


# Тик возраста: инкремент всегда, но смерть/подсказка — только если lifespan задан.
# При lifespan <= 0 (нулевой/повреждённый конфиг) старение выключено, колония живёт.
func _tick_aging(delta: float) -> void:
	var lifespan: float = Balance.lifespan_sec
	var hint: float = Balance.hint_before_death_sec

	# Обратный проход: удаление не сдвигает ещё не пройденные индексы.
	for i in range(ants.size() - 1, -1, -1):
		var ant: Dictionary = ants[i]
		ant["age_sec"] = float(ant["age_sec"]) + delta

		if lifespan <= 0.0:
			continue

		var age: float = float(ant["age_sec"])
		var role := String(ant["role"])

		if age >= lifespan:
			ants.remove_at(i)
			print("Kolony: ant died — role=%s cause=old_age age=%.1f" % [role, age])
			ant_died.emit(role, "old_age", age)
			ants_changed.emit()
			continue

		# Подсказка за hint сек до смерти — один раз на муравья.
		if hint > 0.0 and not bool(ant.get("aging_warned", false)) and age >= lifespan - hint:
			ant["aging_warned"] = true
			print("Kolony: ant aging — role=%s age=%.1f, dies in %.1fs" % [role, age, lifespan - age])
			ant_aging.emit(role)


# --- сбор (M4) ---


# Назначение idle-рабочего на рейс. Тропы нет — рабочий остаётся в idle.
func dispatch_worker(ant: Dictionary, now: float) -> void:
	var trail = _pick_trail()
	if trail == null:
		return
	ant["state"] = ANT_STATE_TRIP
	ants_changed.emit()
	ant["trip_trail"] = trail
	ant["trip_end_sec"] = now + Balance.economy_worker_trip_sec
	print("Kolony: worker dispatched — dir=%s source=%s stock=%d trip=%.1fs" % [
		String(trail["position"]), String(trail["source"]),
		int(trail["stock"]), Balance.economy_worker_trip_sec
	])


# Выбор тропы (решение 4): максимальный феромон среди стоков > 0
# с ненулевым феромоном.
func _pick_trail():
	var best = null
	var best_pheromone := 0.0
	for trail in trails:
		if int(trail.get("stock", 0)) <= 0:
			continue
		var pheromone: float = float(trail.get("pheromone", 0.0))
		if pheromone <= 0.0:
			continue
		if best == null or pheromone > best_pheromone:
			best = trail
			best_pheromone = pheromone
	return best


# Завершение рейса по таймеру: доставка, если тропа дожила до возврата.
# Рейс доигрывается всегда, даже если тропа растаяла в пути (решение из чата).
func finish_worker_trip(ant: Dictionary) -> void:
	ant["state"] = ANT_STATE_IDLE
	ants_changed.emit()
	var trail = ant["trip_trail"]
	ant["trip_trail"] = null
	if trail == null:
		return

	# Сверка по идентичности: тропу уже мог убрать тик феромона.
	if not _trail_alive(trail):
		print("Kolony: worker returned to expired trail — no loot")
		return

	# Проход продлевает феромон без клампа к базовому (решение 2).
	trail["pheromone"] = float(trail["pheromone"]) + Balance.exploration_worker_prolong_sec

	var source := String(trail.get("source", ""))
	var stock: int = int(trail.get("stock", 0))
	if source == "food":
		var take: int = mini(stock, Balance.economy_food_per_trip)
		trail["stock"] = stock - take
		add_food(take)
		print("Kolony: delivery food=%d trail_stock=%d active_food=%.1f" % [
			take, trail["stock"], active_food
		])
	elif source == "materials":
		var take: int = mini(stock, Balance.economy_materials_per_trip)
		trail["stock"] = stock - take
		add_materials(take)
		print("Kolony: delivery materials=%d trail_stock=%d materials=%d" % [
			take, trail["stock"], materials
		])

	if int(trail["stock"]) <= 0 and Balance.exploration_sources_do_not_restore:
		print("Kolony: source exhausted at dir=%s — trail will fade" % String(trail["position"]))


func _trail_alive(trail) -> bool:
	for candidate in trails:
		if is_same(candidate, trail):
			return true
	return false


func add_food(amount: int) -> void:
	if amount <= 0:
		return
	active_food += amount
	food_changed.emit()


func add_materials(amount: int) -> void:
	if amount <= 0:
		return
	materials += amount
	materials_changed.emit()


# --- инкубация (M5) ---


# Запрос на вылупление count муравьёв роли. Отказ — false и print с причиной.
# Еда списывается сразу (активная, затем резерв — как в upkeep).
func request_incubation(role: String, count: int) -> bool:
	if game_over:
		print("Kolony: incubation refused — colony is dead")
		return false
	if not ROLES.has(role):
		print("Kolony: incubation refused — unknown role=%s" % role)
		return false
	if count < 1 or count > Balance.incubation_max_queue:
		print("Kolony: incubation refused — count=%d outside 1..%d" % [
			count, Balance.incubation_max_queue
		])
		return false
	if ants.size() + incubating.size() + count > Balance.ant_limit:
		print("Kolony: incubation refused — ant_limit %d (alive=%d maturing=%d request=%d)" % [
			Balance.ant_limit, ants.size(), incubating.size(), count
		])
		return false

	var cost: int = int(Balance.hatch_cost.get(role, 0)) * count
	# Вылуп оплачивается из активной еды; резерв — только после разблокировки (ТЗ M2).
	var available: float = active_food + (reserve_food if reserve_unlocked else 0.0)
	if available < float(cost):
		print("Kolony: incubation refused — need %d food, active=%.1f reserve=%.1f unlocked=%s" % [
			cost, active_food, reserve_food, str(reserve_unlocked)
		])
		return false

	consume_food(cost)
	for i in range(count):
		incubating.append({
			"role": role,
			"ready_at": elapsed_sec + Balance.incubation_mature_sec,
		})
	print("Kolony: incubation queued — role=%s count=%d cost=%d mature=%.0fs" % [
		role, count, cost, Balance.incubation_mature_sec
	])
	incubation_changed.emit()
	return true


# Созревание по таймеру: обратный проход — удаление не сдвигает индексы.
func _tick_incubation() -> void:
	if incubating.is_empty():
		return
	for i in range(incubating.size() - 1, -1, -1):
		var egg: Dictionary = incubating[i]
		if elapsed_sec < float(egg["ready_at"]):
			continue
		incubating.remove_at(i)
		var ant: Dictionary = _make_ant(String(egg["role"]), 0.0)
		ants.append(ant)
		print("Kolony: ant hatched — role=%s id=%d colony=%d" % [
			String(ant["role"]), int(ant["id"]), ants.size()
		])
		ants_changed.emit()
	incubation_changed.emit()


# --- game over (M5) ---


# Смерть колонии: ни живых, ни зреющих. Голод — не мгновенная смерть:
# он сжигает колонию через сбросы (M2), далее срабатывает это условие.
func _check_game_over() -> void:
	if game_over:
		return
	if not ants.is_empty() or not incubating.is_empty():
		return
	game_over = true
	game_over_reason = "colony_empty"
	final_score_sec = elapsed_sec
	print("Kolony: GAME OVER — reason=%s score=%.1fs" % [game_over_reason, final_score_sec])
	colony_died.emit(game_over_reason)

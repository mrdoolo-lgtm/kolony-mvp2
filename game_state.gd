extends Node
# GameState autoload — состояние колонии: время раунда, еда, муравьи, голод.
# Тайминги тиков живут в main.gd, здесь — данные и правила расхода еды.

signal food_changed
signal reserve_unlocked_changed
signal starving_changed(is_starving: bool)
signal ants_changed
signal ant_removed(role: String)

const CMP_EPSILON := 0.0001
const ROLE_SCOUT := "scout"
const ROLE_WORKER := "worker"
const ROLE_SOLDIER := "soldier"

# Порядок обхода ролей при стартовой генерации и при разборе состава.
const ROLES: Array[String] = [ROLE_SCOUT, ROLE_WORKER, ROLE_SOLDIER]

var elapsed_sec: float = 0.0
var active_food: float = 0.0
var reserve_food: float = 0.0
var reserve_unlocked: bool = false
var starving: bool = false

# Муравей = { "role": String, "age_sec": float, "hp": float }.
var ants: Array[Dictionary] = []


func _ready() -> void:
	reset()


func reset() -> void:
	elapsed_sec = 0.0
	active_food = Balance.start_active_food
	reserve_food = Balance.start_reserve_food
	reserve_unlocked = false
	starving = false
	ants.clear()
	_spawn_start_ants()
	food_changed.emit()
	reserve_unlocked_changed.emit()
	starving_changed.emit(starving)
	ants_changed.emit()


func _process(delta: float) -> void:
	elapsed_sec += delta
	for ant in ants:
		ant["age_sec"] = float(ant["age_sec"]) + delta

	# Резерв открывается по времени; на прокорм он тратится и до разблокировки.
	if not reserve_unlocked and elapsed_sec >= Balance.reserve_unlock_sec:
		reserve_unlocked = true
		reserve_unlocked_changed.emit()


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
			ants.append({
				"role": role,
				"age_sec": age,
				"hp": float(Balance.hp_per_role.get(role, 0.0)),
			})
			age_index += 1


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


func remove_ant(index: int) -> void:
	if index < 0 or index >= ants.size():
		return
	var role := String(ants[index]["role"])
	ants.remove_at(index)
	ant_removed.emit(role)
	ants_changed.emit()

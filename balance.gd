extends Node
# Balance autoload — единая точка чтения balance.json.
# Все параметры сетки и экономики берутся отсюда.

const BALANCE_PATH := "res://balance.json"
const DEFAULT_GRID_SIZE := 3

var data: Dictionary = {}


func _ready() -> void:
	var file := FileAccess.open(BALANCE_PATH, FileAccess.READ)
	if file == null:
		push_error("Balance: не открыт " + BALANCE_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		data = parsed
	else:
		push_error("Balance: некорректный JSON в " + BALANCE_PATH)


# --- сетка ---

var grid_size: int:
	get:
		return int(_section("grid").get("size", DEFAULT_GRID_SIZE))


var queen_cell_pos: Vector2i:
	get:
		# Сейчас поддержано только "center" — центральная клетка сетки.
		if String(_section("grid").get("queen_cell", "center")) == "center":
			var mid: int = int(grid_size / 2.0)
			return Vector2i(mid, mid)
		return Vector2i.ZERO


var entrance_pos: Vector2i:
	get:
		# Сейчас поддержано только "bottom-center" — нижний ряд, середина.
		if String(_section("grid").get("entrance", "bottom-center")) == "bottom-center":
			var mid: int = int(grid_size / 2.0)
			return Vector2i(mid, grid_size - 1)
		return Vector2i.ZERO


# --- старт колонии (M2: еда и прокорм) ---

var start_active_food: float:
	get:
		return float(_section("start").get("active_food", 0.0))


var start_reserve_food: float:
	get:
		return float(_section("start").get("reserve_food", 0.0))


var reserve_unlock_sec: float:
	get:
		return float(_section("start").get("reserve_unlock_sec", 0.0))


# Стартовый авто-состав: { "scout": 2, "worker": 5, "soldier": 3 }.
var auto_composition: Dictionary:
	get:
		return _section("start").get("auto_composition", {})


# Рассредоточение стартового возраста: [0, 30, 60, 90].
var start_ages_sec: Array:
	get:
		var raw: Variant = _section("start").get("start_ages_sec", [])
		if raw is Array:
			return raw
		return []


# --- расход еды и хп ---

# Расход на муравья за период прокорма по ролям. Суффикс "per_30s" в имени —
# это сами роли; период расшифровывается в main.gd (UPKEEP_PERIOD_SEC).
var upkeep_per_30s: Dictionary:
	get:
		return _section("upkeep_per_30s")


var queen_upkeep_per_30s: float:
	get:
		return float(_section("queen").get("upkeep_per_30s", 0.0))


var hp_per_role: Dictionary:
	get:
		return _section("hp")


# --- голод ---

var starvation_reset_button: bool:
	get:
		return bool(_section("starvation").get("reset_button", false))


var starvation_auto_reset_delay_sec: float:
	get:
		return float(_section("starvation").get("auto_reset_delay_sec", 0.0))


var starvation_auto_priority: String:
	get:
		return String(_section("starvation").get("auto_priority", "most expensive"))


func _section(section_name: String) -> Dictionary:
	var raw: Variant = data.get(section_name)
	if raw is Dictionary:
		return raw
	return {}

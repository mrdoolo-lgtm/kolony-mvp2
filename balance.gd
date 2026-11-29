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


func _section(section_name: String) -> Dictionary:
	var raw: Variant = data.get(section_name)
	if raw is Dictionary:
		return raw
	return {}

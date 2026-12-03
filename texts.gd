extends RefCounted
# Все тексты UI в одном месте (KODA.md: чтобы потом легко переводить).
class_name Texts

const ACTIVE_FOOD_LABEL := "Активная еда"
const RESERVE_FOOD_LABEL := "Резервная еда"
const RESERVE_LOCKED := "Резерв откроется через %d сек"
const RESERVE_UNLOCKED := "Резерв открыт"
const STARVATION_RESET_BUTTON := "Сбросить муравья"
const ROUND_TIME_LABEL := "Время"
const ANTS_LABEL := "Муравьи"
const RESERVE_LOCK_ICON := "🔒"
const RESERVE_UNLOCK_ICON := "🔓"

# Разведка (M3).
const EXPLORATION_TITLE := "Разведка"
const EXPLORATION_READY := "Готово к разведке"
const EXPLORATION_IN_TRIP := "Разведчик в пути: %s"
const EXPLORATION_COOLDOWN := "Кулдаун: %d сек"
const DIRECTION_NAMES := {
	"north": "Север",
	"east": "Восток",
	"south": "Юг",
	"west": "Запад",
}

# Сбор и старение (M4). Ключи ROLE_NAMES совпадают с Gamestate.ROLE_*.
const MATERIALS_LABEL := "Материалы"
const ROLE_NAMES := {
	"scout": "Разведчик",
	"worker": "Рабочий",
	"soldier": "Солдат",
}
const AGING_WARNING := "Старение: %s скоро умрёт"

# Инкубация (M5). «Не хватает еды на вылуп» — точная формулировка из ТЗ, раздел 7.
const HATCH_TITLE := "Инкубация"
const HATCH_COUNT := "×%d"
const HATCH_INFO := "Стоимость: %d еды · Созревание: %d сек"
const HATCH_ORDER_BUTTON := "Заказать вылуп"
const HATCH_STATUS := "Зреет: %d · Свободно: %d из %d"
const HATCH_NOT_ENOUGH_FOOD := "Не хватает еды на вылуп"
const HATCH_REFUSED_LIMIT := "Лимит колонии достигнут"
const HATCH_REFUSED_DEAD := "Колония мертва"

# Финал и подсказка разведчика (M5 шаг 5.3).
# GAME_OVER_LABEL — формулировка из ТЗ, раздел 7.
const GAME_OVER_LABEL := "Колония продержалась %d сек. Причина: %s"
const GAME_OVER_REASON_COLONY_EMPTY := "колония потеряна"
const RESTART_BUTTON := "Заново"
const SCOUT_HINT := "Закажи разведчика"


static func format_seconds(total_seconds: int) -> String:
	@warning_ignore("integer_division")
	var minutes: int = total_seconds / 60
	var seconds: int = total_seconds % 60
	return "%02d:%02d" % [minutes, seconds]

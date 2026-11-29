extends CanvasLayer
# HUD M2: еда, резерв (замок/отсчёт), голод/кнопка сброса, таймер раунда.
# Строится программно, main.tscn не трогаем.

const UI_MARGIN := 16.0
const BAR_WIDTH := 220.0
const BAR_HEIGHT := 20.0
const PANEL_GAP := 8.0
# Пульсация кнопки голода — косметика, не игровое число.
const PULSE_PERIOD_SEC := 0.8

var _active_bar: ProgressBar
var _reserve_bar: ProgressBar
var _active_label: Label
var _reserve_label: Label
var _reserve_lock_label: Label
var _time_label: Label
var _ants_label: Label
var _reset_button: Button
var _pulse_time: float = 0.0


func _ready() -> void:
	layer = 10
	_build_ui()
	_bind_state()
	_refresh_all()


func _process(delta: float) -> void:
	_update_time_label()
	_update_reserve_lock_label()
	_update_reset_button_pulse(delta)


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.offset_left = UI_MARGIN
	panel.offset_top = UI_MARGIN
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", int(PANEL_GAP))
	panel.add_child(vbox)

	_time_label = _make_label(Texts.ROUND_TIME_LABEL)
	vbox.add_child(_time_label)

	_ants_label = _make_label(Texts.ANTS_LABEL)
	vbox.add_child(_ants_label)

	_active_label = _make_label(Texts.ACTIVE_FOOD_LABEL)
	vbox.add_child(_active_label)
	_active_bar = _make_bar(Color(0.35, 0.75, 0.35))
	vbox.add_child(_active_bar)

	_reserve_label = _make_label(Texts.RESERVE_FOOD_LABEL)
	vbox.add_child(_reserve_label)
	_reserve_bar = _make_bar(Color(0.85, 0.75, 0.25))
	vbox.add_child(_reserve_bar)

	_reserve_lock_label = _make_label("")
	vbox.add_child(_reserve_lock_label)

	_reset_button = Button.new()
	_reset_button.text = Texts.STARVATION_RESET_BUTTON
	_reset_button.visible = false
	_reset_button.custom_minimum_size = Vector2(BAR_WIDTH, 0.0)
	_reset_button.pressed.connect(_on_reset_pressed)
	vbox.add_child(_reset_button)


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _make_bar(fill_color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 0.0
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	_round_corners(fill)
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.15, 0.15, 0.15, 0.9)
	_round_corners(bg)
	bar.add_theme_stylebox_override("background", bg)
	return bar


func _round_corners(box: StyleBoxFlat) -> void:
	box.corner_radius_top_left = 3
	box.corner_radius_top_right = 3
	box.corner_radius_bottom_right = 3
	box.corner_radius_bottom_left = 3


func _bind_state() -> void:
	Gamestate.food_changed.connect(_refresh_food)
	Gamestate.reserve_unlocked_changed.connect(_update_reserve_lock_label)
	Gamestate.starving_changed.connect(_on_starving_changed)
	Gamestate.ants_changed.connect(_refresh_ants)


func _refresh_all() -> void:
	_refresh_food()
	_refresh_ants()
	_update_reserve_lock_label()
	_on_starving_changed(Gamestate.starving)
	_update_time_label()


# Максимум шкалы — стартовое значение из balance.json (потолок для M2).
func _refresh_food() -> void:
	var active_max: float = maxf(Balance.start_active_food, 0.0001)
	var reserve_max: float = maxf(Balance.start_reserve_food, 0.0001)
	_active_bar.max_value = active_max
	_active_bar.value = clampf(Gamestate.active_food, 0.0, active_max)
	_active_label.text = "%s: %.1f / %.1f" % [
		Texts.ACTIVE_FOOD_LABEL, Gamestate.active_food, Balance.start_active_food
	]

	_reserve_bar.max_value = reserve_max
	_reserve_bar.value = clampf(Gamestate.reserve_food, 0.0, reserve_max)
	_reserve_label.text = "%s: %.1f / %.1f" % [
		Texts.RESERVE_FOOD_LABEL, Gamestate.reserve_food, Balance.start_reserve_food
	]


func _refresh_ants() -> void:
	_ants_label.text = "%s: %d" % [Texts.ANTS_LABEL, Gamestate.ants.size()]


func _update_time_label() -> void:
	_time_label.text = "%s: %s" % [
		Texts.ROUND_TIME_LABEL, Texts.format_seconds(int(Gamestate.elapsed_sec))
	]


func _update_reserve_lock_label() -> void:
	if Gamestate.reserve_unlocked:
		_reserve_lock_label.text = Texts.RESERVE_UNLOCK_ICON + " " + Texts.RESERVE_UNLOCKED
		return
	var left: int = maxi(int(ceilf(Balance.reserve_unlock_sec - Gamestate.elapsed_sec)), 0)
	_reserve_lock_label.text = Texts.RESERVE_LOCK_ICON + " " + (Texts.RESERVE_LOCKED % left)


func _on_starving_changed(is_starving: bool) -> void:
	_reset_button.visible = is_starving
	if not is_starving:
		_pulse_time = 0.0
		_reset_button.modulate = Color.WHITE


func _update_reset_button_pulse(delta: float) -> void:
	if not _reset_button.visible:
		return
	_pulse_time += delta
	var t: float = (sin(_pulse_time * TAU / PULSE_PERIOD_SEC) + 1.0) * 0.5
	# Пульсация от тёмно-красного к яркому, чтобы кнопка была заметна в голоде.
	_reset_button.modulate = Color(1.0, 0.25 + t * 0.55, 0.25 + t * 0.55, 1.0)


func _on_reset_pressed() -> void:
	var main_node := get_tree().current_scene
	if main_node != null and main_node.has_method("starvation_reset_by_player"):
		main_node.starvation_reset_by_player()
	else:
		push_warning("UI: у current_scene нет starvation_reset_by_player()")

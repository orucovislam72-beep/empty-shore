class_name StatBars
extends Control
## Полоски здоровья, сытости и воды с иконками. Обновляются только при изменении значений
## (HUD передаёт значения 4 раза в секунду).

const BAR_W: float = 190.0
const BAR_H: float = 22.0
const ROW_H: float = 32.0
const ICON: float = 26.0
## Края спрайта полосы (пиксели текстуры) не растягиваются — скругление сохраняется при любой длине.
const BAR_MARGIN: int = 8
const COLORS: Array[Color] = [Color(0.85, 0.33, 0.36), Color(0.9, 0.66, 0.26), Color(0.36, 0.64, 0.85)]
const ICON_PATHS: Array[String] = ["res://assets/icons/hud/health.svg", "res://assets/icons/hud/hunger.svg", "res://assets/icons/hud/thirst.svg"]

var _values: PackedFloat32Array = PackedFloat32Array([1.0, 1.0, 1.0])
var _bars: Array[TextureProgressBar] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(ICON + 8.0 + BAR_W, ROW_H * 3.0)
	size = custom_minimum_size
	for i: int in 3:
		var y: float = float(i) * ROW_H
		var icon: TextureRect = TextureRect.new()
		icon.texture = load(ICON_PATHS[i]) as Texture2D
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.position = Vector2(0.0, y + (ROW_H - ICON) * 0.5)
		icon.size = Vector2(ICON, ICON)
		add_child(icon)
		# Полоса: тёмная подложка и светлая заливка (спрайты Kenney Mobile Controls, CC0), заливка тонируется.
		var bar: TextureProgressBar = TextureProgressBar.new()
		bar.texture_under = UiSkin.BAR_TRACK
		bar.texture_progress = UiSkin.BAR_FILL
		bar.nine_patch_stretch = true
		bar.stretch_margin_left = BAR_MARGIN
		bar.stretch_margin_right = BAR_MARGIN
		bar.stretch_margin_top = BAR_MARGIN
		bar.stretch_margin_bottom = BAR_MARGIN
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.0
		bar.value = 1.0
		bar.tint_progress = COLORS[i]
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.position = Vector2(ICON + 8.0, y + (ROW_H - BAR_H) * 0.5)
		bar.size = Vector2(BAR_W, BAR_H)
		add_child(bar)
		_bars.append(bar)


## Значения 0..1: здоровье, сытость, вода.
func set_values(health: float, hunger: float, thirst: float) -> void:
	var changed: bool = absf(_values[0] - health) > 0.002 or absf(_values[1] - hunger) > 0.002 or absf(_values[2] - thirst) > 0.002
	if not changed:
		return
	_values[0] = health
	_values[1] = hunger
	_values[2] = thirst
	for i: int in _bars.size():
		var v: float = clampf(_values[i], 0.0, 1.0)
		_bars[i].value = v
		_bars[i].tint_progress = COLORS[i].lerp(Color(0.95, 0.3, 0.25), 0.5) if v < 0.2 else COLORS[i]
